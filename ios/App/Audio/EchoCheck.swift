#if DEBUG || PREVIEW_BYPASS
import SwiftUI
import AVFoundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES`，正式包里没有）：真的开话筒、真的放一段声音，走面对面那条路，不连服务器。
/// 看的是接线：接到话筒那个引擎上能放完、中途关掉话筒接着放、按话筒停播时话筒不断。
/// 消得干不干净只能在真手机上听。
@MainActor @Observable
final class EchoCheck {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "LTEchoCheck") }

    private(set) var report = "正在查"
    @ObservationIgnored private let player = TTSPlayer()
    @ObservationIgnored private var microphone: ConversationMicrophone?
    @ObservationIgnored private var opened = 0
    @ObservationIgnored private var heard = 0
    @ObservationIgnored private var rests = 0
    @ObservationIgnored private var failure: String?
    @ObservationIgnored private var stops: [String] = []
    @ObservationIgnored private var watcher: NSObjectProtocol?
    @ObservationIgnored private let began = Date()

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        let microphone = ConversationMicrophone(recorder: AudioRecorder(), player: player)
        self.microphone = microphone
        microphone.onOpen = { [weak self] in self?.opened += 1 }
        player.onRest = { [weak self] in self?.rests += 1 }
        var lines: [String] = []
        watcher = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
            let engine = note.object as? AVAudioEngine, isRunning = engine?.isRunning == true
            MainActor.assumeIsolated {
                guard let self else { return }
                let out = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType.rawValue).joined(separator: "+")
                let name = engine === self.player.ownEngine ? "播放" : "话筒"
                var shape = ""
                if name == "话筒", let engine {
                    let mic = engine.inputNode.outputFormat(forBus: 0), speaker = engine.outputNode.outputFormat(forBus: 0)
                    shape = "(收\(Int(mic.sampleRate))x\(mic.channelCount)放\(Int(speaker.sampleRate))x\(speaker.channelCount))"
                }
                self.stops.append(String(format: "%.1f秒%@%@%@%@", Date().timeIntervalSince(self.began), name, isRunning ? "还开着" : "停了", out, shape))
            }
        }

        open()
        guard await wait(until: { self.opened > 0 }) else {
            report = "没查成：话筒打不开 \(failure ?? "没有回答")"
            return
        }
        // 刚开就被系统停一次时，会先离开再回来：等它回来再看。
        lines.append(await wait(until: { self.player.isOnMicrophone }) ? "消回声：开" : "消回声：没开")
        let id = UUID()
        microphone.begin(id)
        lines.append(await wait(until: { self.heard > 0 }) ? "收到声音：是" : "收到声音：否")
        await pause(2.5)
        let first = opened

        // 一、话筒开着，放完一段。
        var rested = rests
        speak(seconds: 1)
        lines.append(await wait(until: { self.rests > rested }) ? "放完：是" : "放完：否")
        // 二、放到一半按话筒停播：马上停，话筒还在收。
        speak(seconds: 3)
        await pause(0.5)
        player.stop()
        let before = heard
        let isQuiet = !player.isPlaying
        let stillHears = await wait(until: { self.heard > before })
        lines.append(isQuiet && stillHears ? "停播后还在收：是" : "停播后还在收：否")
        // 三、放到一半关掉话筒：换到自己的引擎，接着放完。
        rested = rests
        speak(seconds: 2)
        await pause(0.5)
        microphone.end(id)
        microphone.suspend()
        let keeps = player.isPlaying && !player.isOnMicrophone
        let endsAlone = await wait(until: { self.rests > rested })
        lines.append(keeps && endsAlone ? "关话筒接着放：是" : "关话筒接着放：否")
        // 四、放到一半打开话筒：换过去，接着放完。
        rested = rests
        let was = opened, held = player.holds, started = Date()
        speak(seconds: 4)
        await pause(0.3)
        open()
        let isOpen = await wait(until: { self.opened > was })
        let isMoved = await wait(until: { self.player.isOnMicrophone || !self.player.isPlaying }) && player.isOnMicrophone && player.isPlaying
        let endsTogether = await wait(until: { self.rests > rested })
        lines.append(isOpen && isMoved && endsTogether ? "开话筒接着放：是" : "开话筒接着放：否")
        // 4 秒的声音，念完还要等 1 秒才算停：不到 4.5 秒就是中间丢了一截。
        let took = Date().timeIntervalSince(started)
        lines.append(endsTogether && took > 4.5 ? "4 秒都念了：是" : "4 秒都念了：否")
        lines.append(String(format: "开成%d换过去%d念完%d用了%.1f秒，留着%d次", isOpen ? 1 : 0, isMoved ? 1 : 0, endsTogether ? 1 : 0, took, player.holds - held))
        lines.append("头一次开了\(first)回，念着时开了\(opened - was)回")
        lines.append(player.isOnMicrophone ? "最后还消着：是" : "最后还消着：否")
        microphone.stop()
        report = "查完了，" + lines.joined(separator: "，") + "。开过 \(opened) 次；引擎变动：" + (stops.isEmpty ? "没有" : stops.joined(separator: "、"))
    }

    /// 念到一半来电话（`-LTEchoCall YES`）：系统停掉引擎、发「打断开始」，挂断后发「打断结束」。
    /// 先在播放自己的引擎上念，再在话筒的引擎上念。
    func call() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        let microphone = ConversationMicrophone(recorder: AudioRecorder(), player: player)
        self.microphone = microphone
        microphone.onOpen = { [weak self] in self?.opened += 1 }
        var lines: [String] = []
        for place in ["自己的引擎", "话筒的引擎"] {
            if place == "话筒的引擎" {
                open()
                guard await wait(until: { self.opened > 0 && self.player.isOnMicrophone }) else { report = "没查成：话筒打不开 \(failure ?? "没有回答")"; return }
                microphone.begin(UUID())
                await pause(3)
            }
            speak(seconds: 6)
            await pause(0.6)
            let wasOn = player.isPlaying && player.isOnMicrophone == (place == "话筒的引擎")
            player.lineEngine.stop()
            interrupt(.began)
            await pause(0.5)
            let isQuiet = !player.isPlaying
            await pause(1)
            let before = heard
            interrupt(.ended)
            await pause(2)
            lines.append("\(place)：先在念\(wasOn ? "是" : "否")，打断就停\(isQuiet ? "是" : "否")，挂断不接着念\(player.isPlaying ? "否" : "是")")
            if place == "话筒的引擎" { lines.append(await wait(until: { self.heard > before }) ? "挂断后话筒还在收：是" : "挂断后话筒还在收：否") }
            // 挂断以后新来的一句照常念完。
            let rested = rests
            player.onRest = { [weak self] in self?.rests += 1 }
            player.stop()
            speak(seconds: 1)
            lines.append(await wait(until: { self.rests > rested }) ? "新的一句念完：是" : "新的一句念完：否")
        }
        microphone.stop()
        report = "查完了，" + lines.joined(separator: "，")
    }

    private func interrupt(_ type: AVAudioSession.InterruptionType) {
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
                                        userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue])
    }

    private func open() {
        microphone?.start(onAudio: { [weak self] _, samples, _ in self?.heard += samples.count },
                          onFailure: { [weak self] error in self?.failure = "\(error)" })
    }

    private func speak(seconds: Double) {
        let tone = RecordingFiles.sampleTone(seconds: seconds)
        for start in stride(from: 0, to: tone.count, by: 3_200) {
            player.enqueue(PCMPacketizer.encode(Array(tone[start..<min(start + 3_200, tone.count)])), speaker: .near)
        }
    }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private func wait(until done: () -> Bool) async -> Bool {
        for _ in 0..<150 {
            if done() { return true }
            await pause(0.1)
        }
        return done()
    }
}

struct EchoCheckView: View {
    @State private var check = EchoCheck()
    @State private var call = UserDefaults.standard.string(forKey: "LTEchoCall").flatMap { CallCheck(kind: $0) }
    @State private var link = UserDefaults.standard.string(forKey: "LTEchoCall") == "link" ? LinkCheck() : nil
    @State private var through = UserDefaults.standard.string(forKey: "LTEchoCall") == "through" ? ThroughCheck() : nil
    @State private var end = UserDefaults.standard.string(forKey: "LTEchoCall") == "end" ? EndCheck() : nil
    @State private var record = UserDefaults.standard.string(forKey: "LTEchoCall") == "record" ? RecordCheck() : nil
    @State private var full = UserDefaults.standard.string(forKey: "LTEchoCall") == "full" ? FullCheck() : nil
    @State private var late = UserDefaults.standard.string(forKey: "LTEchoCall") == "late" ? LateCheck() : nil
    @State private var press = UserDefaults.standard.string(forKey: "LTEchoCall") == "press" ? PressCheck() : nil
    @State private var sides = UserDefaults.standard.string(forKey: "LTEchoCall") == "sides" ? SidesCheck() : nil
    @State private var replay = UserDefaults.standard.string(forKey: "LTEchoCall") == "replay" ? ReplayCheck() : nil
    @State private var text = UserDefaults.standard.string(forKey: "LTEchoCall") == "text" ? TextCheck() : nil
    @State private var leave = UserDefaults.standard.string(forKey: "LTEchoCall") == "leave" ? LeaveCheck() : nil
    @State private var plans = UserDefaults.standard.string(forKey: "LTEchoCall") == "plans" ? PlansCheck() : nil
    @State private var pages = UserDefaults.standard.string(forKey: "LTEchoCall") == "pages" ? PagesCheck() : nil
    @State private var blank = UserDefaults.standard.string(forKey: "LTEchoCall") == "blank" ? BlankCheck() : nil

    var body: some View {
        ZStack(alignment: .top) {
            if let stage = blank?.stage {
                MainView(translator: stage, faceToFace: true, conversation: true).id(ObjectIdentifier(stage))
            }
            Text(report)
                .padding()
                .accessibilityIdentifier("debug.echo")
                .allowsHitTesting(false)
        }
        .task { await run() }
    }

    private var report: String {
        if let record { return record.report }
        if let press { return press.report }
        if let sides { return sides.report }
        if let replay { return replay.report }
        if let text { return text.report }
        if let leave { return leave.report }
        if let plans { return plans.report }
        if let pages { return pages.report }
        if let blank { return blank.report }
        if let full { return full.report }
        if let late { return late.report }
        if let through { return through.report }
        if let end { return end.report }
        if let link { return link.report }
        if let call { return call.report }
        return check.report
    }

    private func run() async {
        if let record { return await record.run() }
        if let press { return await press.run() }
        if let sides { return await sides.run() }
        if let replay { return await replay.run() }
        if let text { return await text.run() }
        if let leave { return await leave.run() }
        if let plans { return await plans.run() }
        if let pages { return await pages.run() }
        if let blank { return await blank.run() }
        if let full { return await full.run() }
        if let late { return await late.run() }
        if let through { return await through.run() }
        if let end { return await end.run() }
        if let link { return await link.run() }
        if let call { return await call.run() }
        if UserDefaults.standard.bool(forKey: "LTEchoCall") { return await check.call() }
        await check.run()
    }
}
#endif

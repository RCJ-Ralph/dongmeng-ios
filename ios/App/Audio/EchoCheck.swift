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

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        let microphone = ConversationMicrophone(recorder: AudioRecorder(), player: player)
        self.microphone = microphone
        microphone.onOpen = { [weak self] in self?.opened += 1 }
        player.onRest = { [weak self] in self?.rests += 1 }
        var lines: [String] = []

        // 对照：话筒没开时，从自己的引擎放一段。
        lines.append(await plays(seconds: 1, "没开话筒先放一段"))

        open()
        guard await wait(until: { self.opened == 1 }) else {
            report = "没查成：话筒打不开 \(failure ?? "没有回答")"
            return
        }
        lines.append(player.isOnMicrophone ? "消回声：开" : "消回声：没开")
        let id = UUID()
        microphone.begin(id)
        lines.append(await wait(until: { self.heard > 0 }) ? "收到声音：是" : "收到声音：否")

        // 一、话筒开着，放完一段。
        lines.append(await plays(seconds: 1, "放完"))
        // 二、放到一半按话筒停播：马上停，话筒还在收。
        speak(seconds: 3)
        await pause(0.5)
        player.stop()
        let before = heard
        let isQuiet = !player.isPlaying
        let stillHears = await wait(until: { self.heard > before })
        lines.append(isQuiet && stillHears ? "停播后还在收：是" : "停播后还在收：否")
        // 三、放到一半关掉话筒：换到自己的引擎，接着放完。
        var base = rests
        speak(seconds: 2)
        await pause(0.5)
        microphone.end(id)
        microphone.suspend()
        let keeps = player.isPlaying && !player.isOnMicrophone
        let endsAlone = await wait(until: { self.rests > base })
        lines.append(keeps && endsAlone ? "关话筒接着放：是" : "关话筒接着放：否（接着\(keeps) 放完\(endsAlone) \(player.debugState)）")
        player.stop()
        // 四、放到一半打开话筒：换过去，接着放完。
        base = rests
        speak(seconds: 4)
        await pause(0.3)
        open()
        let isOpen = await wait(until: { self.opened == 2 })
        let isMoved = player.isOnMicrophone && player.isPlaying
        let endsTogether = await wait(until: { self.rests > base })
        lines.append(isOpen && isMoved && endsTogether ? "开话筒接着放：是"
                     : "开话筒接着放：否（打开\(isOpen) 换过去\(isMoved) 放完\(endsTogether) \(player.debugState)）")
        microphone.stop()
        report = "查完了，" + lines.joined(separator: "，")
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

    /// 放一段，等它放完；没放完就写下 1 秒、5 秒和最后各是什么样。
    private func plays(seconds: Double, _ name: String) async -> String {
        let base = rests
        speak(seconds: seconds)
        await pause(1)
        let early = player.debugState
        await pause(4)
        let later = player.debugState
        if await wait(until: { self.rests > base }) { return "\(name)：是" }
        let last = player.debugState
        player.stop()
        return "\(name)：否（1秒 \(early)；5秒 \(later)；最后 \(last)）"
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

    var body: some View {
        Text(check.report)
            .padding()
            .accessibilityIdentifier("debug.echo")
            .task { await check.run() }
    }
}
#endif

#if DEBUG || PREVIEW_BYPASS
import AVFoundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall link`，正式包里没有）：单向翻译断网以后，录音停没停、多久接一次、什么时候算失败。
/// 话筒和重连都是真的；服务器地址指到本机一个没人听的端口，每次都连不上，和断网一样。
@MainActor @Observable
final class LinkCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }

        // 没在录音：和以前一样，20 秒接不上就算失败。
        guard let plain = await open() else { return }
        plain.cutForTest(after: 60)
        await pause(17)
        note("没录音：还在接", plain.phase == .listening && plain.showsConnecting)
        await pause(6)
        note("没录音：20 秒后停下", hasFailed(plain))

        // 没在录音，刚接上又断：也接着试，10 秒到点就停（2027-01-02）。
        guard let short = await open() else { return }
        var began = Date()
        let before = short.triesForTest
        short.cutForTest(after: 3)
        note("刚接上又断：先不提示", short.phase == .listening)
        await pause(1.5)
        note("刚接上又断：写着正在连接", short.phase == .listening && short.showsConnecting)
        await pause(7)
        let quick = short.triesForTest - before
        note("刚接上又断：大约每秒一次", (5...12).contains(quick))
        var spent = await untilFailed(short, since: began)
        note("刚接上又断：10 秒到点就停", (9.8...12).contains(spent))
        lines.append(String(format: "8.5 秒里试了 %d 次，%.1f 秒停下", quick, spent))

        // 接上又断、再接上又断：不重新算。
        guard let flapping = await open() else { return }
        began = Date()
        flapping.cutForTest(after: 3)
        for _ in 0..<2 {
            await pause(4)
            flapping.cutForTest(after: 2)
        }
        let isStillTrying = flapping.phase == .listening
        spent = await untilFailed(flapping, since: began)
        note("又断一次还是同一个 10 秒", isStillTrying && (9.8...12).contains(spent))
        lines.append(String(format: "来回断 %.1f 秒停下", spent))

        // 刚接上又断，这时来电话：打电话的时间不算在 10 秒里，挂断以后重新算。
        guard let called = await open() else { return }
        called.cutForTest(after: 3)
        await pause(1)
        interrupt(.began)
        await pause(4)
        let wasPaused = called.isPaused
        interrupt(.ended)
        await pause(7.5)
        note("断着时来电话：挂断以后接着试", wasPaused && !called.isPaused && called.phase == .listening && called.showsConnecting)
        called.stop()

        // 打着电话又断了一次：不在电话里就说失败。
        guard let calling = await open() else { return }
        calling.cutForTest(after: 3)
        await pause(1)
        interrupt(.began)
        await pause(10)
        calling.cutForTest(after: 2)
        note("打着电话又断：这一段还在", calling.isPaused && calling.phase == .listening)
        interrupt(.ended)
        calling.stop()

        // 刚接上就说没连上翻译引擎：可能是没配好，再试也一样。
        guard let broken = await open() else { return }
        broken.errorForTest("QWEN_CONNECT_FAILED", after: 3)
        note("没配好：马上提示", hasFailed(broken))

        // 正在录音：一直接，间隔拉开，录音不停。
        guard let solo = await open() else { return }
        solo.startRecording(.solo)
        solo.cutForTest(after: 3)
        await pause(26)
        note("录着音：没停", solo.phase == .listening && solo.recordingSince != nil && solo.showsConnecting)
        let tries = solo.triesForTest
        await pause(30)
        note("录着音：还没停", solo.phase == .listening && solo.recordingSince != nil)
        let more = solo.triesForTest - tries
        note("录着音：接着试、不猛连（30 秒 \(more) 次）", (1...4).contains(more))

        // 停了录音，再给 20 秒。
        solo.stopRecording()
        await pause(15)
        note("停录音 15 秒：还在接", solo.phase == .listening)
        await pause(8)
        note("停录音 20 秒后停下", hasFailed(solo))
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func open() async -> TranslationController? {
        let tokens = InMemoryTokenStore(AuthTokens(accessToken: "test", refreshToken: "test"))
        let solo = TranslationController(api: CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: tokens), installId: "test")
        _ = await solo.listenForTest()
        guard solo.phase == .listening else { report = "没查成：单向没开起来"; return nil }
        return solo
    }

    /// 过了几秒才停；20 秒还没停就不等了。
    private func untilFailed(_ solo: TranslationController, since began: Date) async -> Double {
        while !hasFailed(solo), Date().timeIntervalSince(began) < 20 { await pause(0.05) }
        return Date().timeIntervalSince(began)
    }

    private func hasFailed(_ solo: TranslationController) -> Bool {
        if case .failed = solo.phase { true } else { false }
    }

    /// 和系统来电话、挂断发的是同一个通知。
    private func interrupt(_ type: AVAudioSession.InterruptionType) {
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
                                        userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue])
    }

    private func note(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

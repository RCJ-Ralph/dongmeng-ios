#if DEBUG || PREVIEW_BYPASS
import Foundation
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

        // 没在录音，刚接上又断：照旧马上提示。
        guard let short = await open() else { return }
        short.cutForTest(after: 3)
        note("没录音刚接上又断：停下", hasFailed(short))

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

    private func hasFailed(_ solo: TranslationController) -> Bool {
        if case .failed = solo.phase { true } else { false }
    }

    private func note(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

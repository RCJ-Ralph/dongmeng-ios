#if DEBUG || PREVIEW_BYPASS
import UIKit
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall leave`，正式包里没有）：单向还在「正在连接」时按回主页，过一会儿再回来。
/// 离开、回来是真的；翻译授权由假服务器给，故意一直不回，停在「正在连接」。
@MainActor @Observable
final class LeaveCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        let grants = GrantServer()
        grants.delay = 300
        let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore(TestServer.tokens), transport: grants)
        let solo = TranslationController(api: api, installId: "test")
        Task { await solo.start(source: "zh", target: "en") }
        guard await wait(5, until: { grants.asked == 1 }), solo.phase == .connecting else { report = "没查成：没停在正在连接"; return }
        report = "可以离开了"
        guard await wait(60, until: { UIApplication.shared.applicationState == .background }) else { report = "没查成：没离开"; return }
        guard await wait(120, until: { UIApplication.shared.applicationState == .active }) else { report = "没查成：没回来"; return }
        await pause(2)
        note("回来还在连，没说失败", solo.phase == .connecting)
        note("重新去连了一次", grants.asked == 2)
        // 回来以后照样有个头：一直连不上，20 秒后说失败。
        await pause(14)
        note("回来 16 秒还在连", solo.phase == .connecting)
        await pause(8)
        note("一直连不上还是会停", solo.phase == .failed(AppModel.describe(URLError(.timedOut))))
        report = "查完了；" + lines.joined(separator: "；") + "；最后 \(solo.phase)；申请了 \(grants.asked) 次"
    }

    private func wait(_ seconds: Double, until isDone: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return true }
            await pause(0.1)
        }
        return isDone()
    }

    private func note(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

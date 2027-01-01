#if DEBUG || PREVIEW_BYPASS
import Foundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall press`，正式包里没有）：面对面第一次按下话筒，是不是当下就去开、多久收到第一段声音。
/// 话筒是真的；授权由假服务器给，连接只记下来，不真的连。模拟器开话筒的快慢和真手机不一样，毫秒数只记不判。
@MainActor @Observable
final class PressCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore(TestServer.tokens), transport: GrantServer())
        let session = FaceToFaceSession(api: api, installId: "test", history: nil, player: TTSPlayer(), recorder: AudioRecorder()) { _ in nil }
        session.unlinkForTest()
        await pause(0.5)
        // 没按就不开：手机顶上的橙点不能提前亮。
        note("没按不开话筒", !session.hasStartedForTest)

        // 和主屏第一次按下一样：同一下里先开始对话，再按下。中间不让出主线程。
        session.prepare(source: "zh", target: "en")
        session.press(.near, source: "zh", target: "en")
        note("一按下就去开话筒", session.hasStartedForTest && session.recordingForTest != nil)
        note("第一次收到声音", await hears(session))
        session.release(.near)
        await pause(1)

        session.press(.far, source: "zh", target: "en")
        note("开着时再按收到声音", await hears(session))
        session.release(.far)
        await pause(1)

        // 离开再回来：不等人按，回来就去开。
        session.setInputVisible(false)
        note("离开就关", !session.hasStartedForTest)
        await pause(1)
        session.setInputVisible(true)
        note("回来就去开", session.hasStartedForTest)
        session.press(.near, source: "zh", target: "en")
        note("回来马上按收到声音", await hears(session))
        session.release(.near)
        await pause(1)
        session.dropTalksForTest()
        session.stop()
        #if PERF_PANEL
        lines += MicTiming.lines
        #endif
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func hears(_ session: FaceToFaceSession) async -> Bool {
        let until = Date().addingTimeInterval(15)
        while Date() < until {
            if let id = session.recordingForTest, session.soundsForTest[id]?.isEmpty == false { return true }
            await pause(0.02)
        }
        return false
    }

    private func note(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

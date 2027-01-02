#if DEBUG || PREVIEW_BYPASS
import Foundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall sides`，正式包里没有）：面对面两边挨着用、抢着用，句子归不归得对边、存不存得下来，没翻成的说不说得出来。
/// 话筒、按下、松手、存档都是真的，只有声音、译文和断线是编的，不连服务器。
@MainActor @Observable
final class SidesCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []
    @ObservationIgnored private let history = HistoryStore(api: nil, fileURL: FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString + ".json"), recordingsFolder: nil)

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore())
        let talk = TranslationController(api: api, installId: "test", history: history)
        guard let session = talk.talkForTest() else { report = "没查成：面对面没开始"; return }
        session.soundForTest = { samples in samples.indices.map { $0 / 20 % 2 == 0 ? 6_000 : -6_000 } }
        func press(_ side: SubtitleTranscript.Side) { talk.setMicrophone(side, pressed: true, source: "zh", target: "en") }
        func lift(_ side: SubtitleTranscript.Side) { talk.setMicrophone(side, pressed: false, source: "zh", target: "en") }

        // 我按着的时候对方也按下、又松开：都不算，我这句接着收。
        press(.near)
        guard await hears(session), let mine = session.recordingForTest else { report = "没查成：没收到声音"; return }
        press(.far)
        check("抢着按：先按的接着收", session.recordingForTest == mine && talk.side == .near)
        lift(.far)
        check("抢着按：后按的松手不打断", session.recordingForTest == mine && talk.phase == .listening)
        await pause(0.8)

        // 我一松手对方马上按下，我这句的译文这时才到。
        lift(.near)
        press(.far)
        guard let theirs = session.recordingForTest, theirs != mine else { report = "没查成：对方没按上"; return }
        await pause(0.8)
        check("马上换人：我那句照样送去翻", session.isSealedForTest(mine))
        session.textForTest("我说的", id: mine)
        check("马上换人：归我这边", talk.lines.first { $0.translation == "我说的" }?.side == .near)
        check("马上换人：对方接着收", session.recordingForTest == theirs && talk.phase == .listening)

        // 对方锁着，我按下：那句收住，换我说。对方的字晚到。
        talk.lockMicrophone(.far)
        lift(.far)
        press(.near)
        guard let second = session.recordingForTest, second != theirs else { report = "没查成：锁着时没换过来"; return }
        await pause(0.8)
        check("锁着时换人：那句照样送去翻", session.isSealedForTest(theirs))
        lift(.near)
        await pause(0.5)
        session.textForTest("我又说", id: second)
        session.textForTest("对方说的", id: theirs)
        check("字倒着到：照说的先后排", talk.lines.map(\.translation) == ["我说的", "对方说的", "我又说"])
        check("字倒着到：各归各边", talk.lines.map(\.side) == [.near, .far, .near])
        for id in [mine, theirs, second] { session.completeForTest(id) }

        // 我那句没翻成，对方正在说：先不打断；对方一松手我马上又按下，提示不能一闪就没了。
        press(.near)
        await pause(0.8)
        guard let lost = session.recordingForTest else { report = "没查成：没在收音"; return }
        lift(.near)
        press(.far)
        await pause(0.8)
        session.failForTest(lost, .networkConnectionLost)
        check("没翻成：不打断正在说的", talk.phase == .listening && session.isGoneForTest(lost))
        lift(.far)
        press(.near)
        await pause(0.8)
        check("没翻成：又开口了也不打断", talk.phase == .listening)
        lift(.near)
        check("没翻成：停下来就提示", hasFailed(talk))
        // 看过了，再说就不再提。
        await pause(1.5)
        press(.near)
        await pause(0.8)
        lift(.near)
        check("没翻成：看过的不再提", talk.phase == .idle)

        await pause(0.5)
        session.dropTalksForTest()
        talk.closeConversation()
        let saved = history.library.sessions.flatMap(\.turns)
        check("存档：三句都在", saved.map(\.translatedText) == ["我说的", "对方说的", "我又说"])
        check("存档：各归各边", saved.map { $0.isFar == true } == [false, true, false])
        check("存档：语言没反", saved.map { "\($0.sourceLanguage)>\($0.targetLanguage)" } == ["zh>en", "en>zh", "zh>en"])

        // 说得很轻、没听出来：屏幕上没有字，可这句还在翻。这时停录音，不能当作一句都没说过，把它一起收掉。
        let low = TranslationController(api: api, installId: "test", history: history)
        guard let soft = low.talkForTest() else { report = "没查成：第二段没开始"; return }
        soft.soundForTest = { samples in samples.map { _ in 0 } }
        check("还没说话：停录音就回到没开始的样子", low.isBlank)
        low.setMicrophone(.near, pressed: true, source: "zh", target: "en")
        guard await hears(soft), let faint = soft.recordingForTest else { report = "没查成：第二段没收到声音"; return }
        await pause(0.8)
        low.setMicrophone(.near, pressed: false, source: "zh", target: "en")
        await pause(0.5)
        check("说得很轻：还没出字也不算没说过", low.lines.isEmpty && !low.isBlank)
        soft.textForTest("很轻", id: faint)
        check("说得很轻：出了字照样显示", low.lines.map(\.translation) == ["很轻"])
        soft.dropTalksForTest()
        low.closeConversation()
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func hasFailed(_ talk: TranslationController) -> Bool {
        if case .failed = talk.phase { return true }
        return false
    }

    private func hears(_ session: FaceToFaceSession) async -> Bool {
        let until = Date().addingTimeInterval(15)
        while Date() < until {
            if let id = session.recordingForTest, session.soundsForTest[id]?.isEmpty == false { return true }
            await pause(0.02)
        }
        return false
    }

    private func check(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

#if DEBUG || PREVIEW_BYPASS
import Foundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall late`，正式包里没有）：译文晚到时，那一句回不回得到屏幕上。
/// 存档、点回旧记录、换语言都是真的，只有译文是编的，不连服务器。
@MainActor @Observable
final class LateCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []
    @ObservationIgnored private let history = HistoryStore(api: nil, fileURL: FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString + ".json"), recordingsFolder: nil)
    @ObservationIgnored private let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore())

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }

        // 单向：第二句还没翻好就点「新建翻译」，又点回刚才那条，译文这时才到。
        let solo = TranslationController(api: api, installId: "test", history: history)
        solo.sentenceForTest("单一")
        solo.halfForTest("单二")
        let second = solo.lastForTest()
        solo.closeSolo()
        guard let talk = resumed("单一") else { report = "没查成：单向那条没存"; return }
        solo.continueTalk(talk)
        check("单向：点回来先有翻好的", texts(solo) == ["单一"])
        finish(second, "单二")
        check("单向：晚到的回到屏幕上", texts(solo) == ["单一", "单二"])
        solo.sentenceForTest("单三")
        check("单向：新说的排在后面", texts(solo) == ["单一", "单二", "单三"])
        solo.closeSolo()
        check("单向：存档里一句一份", saved("单二") == [["单一", "单二", "单三"]])

        // 点开的是别的记录：晚到的只存，不串过来。
        solo.sentenceForTest("别一")
        solo.halfForTest("别二")
        let stray = solo.lastForTest()
        solo.closeSolo()
        guard let other = resumed("单一") else { report = "没查成：单向那条没了"; return }
        solo.continueTalk(other)
        finish(stray, "别二")
        check("单向：不串到别的记录里", texts(solo) == ["单一", "单二", "单三"] && saved("别二") == [["别一", "别二"]])
        solo.closeSolo()

        // 刚开口、字还没出来就关了麦，马上又开麦接着说：上一句出来一半时新的一句也来了，两句都要在。
        let quick = TranslationController(api: api, installId: "test", history: history)
        quick.waitForTest()
        let cut = quick.lastForTest()
        quick.againForTest()
        cut.take(.success(.string(#"{"type":"source_partial","message":"快一"}"#)))
        quick.sentenceForTest("快二")
        finish(cut, "快一")
        check("单向：关了马上又开，两句都在", texts(quick) == ["快一", "快二"] && Set(quick.lines.map(\.id)).count == 2)
        quick.closeSolo()
        check("单向：关了马上又开，两句都存", saved("快二") == [["快一", "快二"]])

        // 换语言：上一句还没翻好就换了语言又开口，字还在屏幕上，译文要补上，也不能存进新的那条。
        let turned = TranslationController(api: api, installId: "test", history: history)
        turned.speakForTest("zh", "en")
        turned.sentenceForTest("换一")
        turned.halfForTest("换二")
        let before = turned.lastForTest()
        turned.speakForTest("zh", "fr")
        finish(before, "换二")
        check("换语言：晚到的译文补上", texts(turned) == ["换一", "换二"])
        turned.closeSolo()
        check("换语言：没存两份", saved("换二") == [["换一", "换二"]])

        // 面对面：两句没翻好就结束又点回来，一句在开口之前到，一句在又开始说以后到。
        let face = TranslationController(api: api, installId: "test", history: history)
        guard let first = face.talkForTest() else { report = "没查成：面对面没开始"; return }
        say("面一", in: first, first.turnForTest(.near))
        let early = first.turnForTest(.far), late = first.turnForTest(.near)
        face.closeConversation()
        guard let back = resumed("面一") else { report = "没查成：面对面那条没存"; return }
        face.continueTalk(back)
        say("面二", in: first, early)
        check("面对面：晚到的回到屏幕上", texts(face) == ["面一", "面二"])
        check("面对面：还是对方说的", face.lines.map(\.side) == [.near, .far])
        guard let again = face.talkForTest() else { report = "没查成：面对面没接着"; return }
        say("面四", in: again, again.turnForTest(.near))
        say("面三", in: first, late)
        check("面对面：又开口以后才到的也在，按说的先后", texts(face) == ["面一", "面二", "面三", "面四"])
        say("面五", in: again, again.turnForTest(.far))
        check("面对面：再说也不掉", texts(face) == ["面一", "面二", "面三", "面四", "面五"])
        face.closeConversation()
        check("面对面：存档里一句一份", saved("面三") == [["面一", "面二", "面三", "面四", "面五"]])
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func finish(_ last: LastSentence, _ text: String) {
        for kind in ["source_final", "translation_final"] {
            last.take(.success(.string(#"{"type":"\#(kind)","message":"\#(text)"}"#)))
        }
        last.end()
    }

    private func say(_ text: String, in session: FaceToFaceSession, _ id: UUID) {
        session.textForTest(text, id: id)
        session.completeForTest(id)
    }

    private func resumed(_ first: String) -> ResumedTalk? {
        history.library.sessions.first { $0.turns.first?.translatedText == first }.flatMap { ResumedTalk($0, mine: ["zh"]) }
    }

    private func texts(_ controller: TranslationController) -> [String] { controller.lines.map(\.translation) }

    /// 存档里有这一句的每一条，各有哪些句子。
    private func saved(_ text: String) -> [[String]] {
        history.library.sessions.map { $0.turns.map(\.translatedText) }.filter { $0.contains(text) }
    }

    private func check(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
}
#endif

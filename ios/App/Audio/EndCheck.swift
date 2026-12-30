#if DEBUG || PREVIEW_BYPASS
import Foundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall end`，正式包里没有）：这一段结束以后，最后一句等多久、存到哪一段。
/// 话筒、收尾和存档都是真的，只有译文是编的，不连服务器。
@MainActor @Observable
final class EndCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []
    @ObservationIgnored private let player = TTSPlayer()
    @ObservationIgnored private let recorder = AudioRecorder()
    @ObservationIgnored private let history = HistoryStore(api: nil, fileURL: FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString + ".json"), recordingsFolder: nil)

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }

        // 面对面：8 秒以后才翻好，这时已经开始了下一段。
        let first = open()
        guard let late = await say(first) else { return }
        var isClosed = false
        first.close(project: nil) { isClosed = true }
        let second = open()
        // 进来以后过了一会儿才开口：时间从开口算。
        await pause(3)
        let spoken = Date()
        guard let next = await say(second) else { return }
        await pause(4)
        check("面对面：8 秒还在等", !isClosed)
        first.textForTest("上一段", id: late)
        second.textForTest("新的", id: next)
        check("面对面：存回原来那段", texts(first.whole) == ["上一段"])
        check("面对面：没串到新的里", second.unsavedCount == 1 && texts(second.whole).isEmpty)
        check("面对面：留底的时间从开口算", second.draft.map { abs($0.startedAt.timeIntervalSince(spoken)) < 1.5 } == true)
        first.completeForTest(late)
        check("面对面：翻完就断开", isClosed)
        second.stop()
        await pause(1)

        // 一直翻不好：20 秒就不等了。
        let stuck = open()
        guard await say(stuck) != nil else { return }
        var isOver = false
        stuck.close(project: nil) { isOver = true }
        await pause(17)
        check("面对面：17 秒还在等", !isOver)
        await pause(6)
        check("面对面：20 秒后不等了", isOver)

        // 单向：只关麦等 5 秒，这一段结束了等 20 秒。
        let place = FaceToFaceSession.Archive()
        var ends: [String] = []
        let plain = wait { ends.append("关麦") }, kept = wait { ends.append("保存") }
        kept.keep(in: place, project: nil)
        await pause(8)
        check("单向：只关麦 5 秒", ends == ["关麦"])
        for kind in ["source_final", "translation_final"] {
            kept.take(.success(.string(#"{"type":"\#(kind)","message":"晚到"}"#)))
        }
        check("单向：晚到的存进去", texts(place) == ["晚到"])
        await pause(15)
        check("单向：20 秒后不等了", ends == ["关麦", "保存"])
        plain.end()

        // 单向没录音的一段：时间从第一句算，不从上次清屏算。
        let solo = TranslationController(api: api, installId: "test", history: history)
        await pause(4)
        let began = Date()
        solo.sentenceForTest("单向一句")
        await pause(3)
        solo.sentenceForTest("单向两句")
        solo.closeSolo()
        let saved = history.library.sessions.first { $0.turns.map(\.translatedText) == ["单向一句", "单向两句"] }
        check("单向：时间从第一句算", saved.map { abs($0.createdAt.timeIntervalSince(began)) < 1.5 } == true)
        check("单向：存了就清屏", solo.lines.isEmpty && !solo.hasUnsaved)
        report = "查完了；" + lines.joined(separator: "；")
    }

    @ObservationIgnored private let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore())

    private func open() -> FaceToFaceSession {
        let session = FaceToFaceSession(api: api, installId: "test", history: history, player: player, recorder: recorder) { _ in nil }
        session.openForTest()
        return session
    }

    /// 按着说 1.5 秒，返回是哪一轮。
    private func say(_ session: FaceToFaceSession) async -> UUID? {
        session.press(.near, source: "zh", target: "en")
        await pause(1.5)
        let id = session.recordingForTest
        if id == nil { report = "没查成：没在收音" }
        return id
    }

    private func wait(_ done: @escaping () -> Void) -> LastSentence {
        let socket = URLSession.shared.webSocketTask(with: URL(string: "ws://127.0.0.1:9")!)
        let last = LastSentence(socket: socket, source: "zh", target: "en", transcript: SubtitleTranscript(), turns: [:],
                                isWaiting: true, archive: nil, history: history)
        last.onEnd = { [weak last] _ in
            done()
            last?.release()
        }
        return last
    }

    private func texts(_ archive: FaceToFaceSession.Archive) -> [String] {
        history.library.sessions.first { $0.id == archive.id }?.turns.map(\.translatedText) ?? []
    }

    private func check(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

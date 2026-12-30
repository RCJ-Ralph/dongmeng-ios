#if DEBUG || PREVIEW_BYPASS
import Foundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall record`，正式包里没有）：一段对话只存一条记录，录音是里面的分段（2026-12-30 Ralph 定）。
/// 话筒、录音和存档都是真的，只有译文是编的，不连服务器。
@MainActor @Observable
final class RecordCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []
    @ObservationIgnored private let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore())
    @ObservationIgnored private let history: HistoryStore = {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return HistoryStore(api: nil, fileURL: folder.appendingPathComponent("history.json"), recordingsFolder: folder.appendingPathComponent("recordings"))
    }()

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }

        // 单向：说一句，录一段，停了再说一句，再录一段。
        let solo = TranslationController(api: api, installId: "test", history: history)
        solo.setLanguages(source: "zh", target: "en")
        _ = await solo.listenForTest()
        let began = Date()
        solo.sentenceForTest("录音前")
        await pause(2)
        guard await record(solo, during: { solo.sentenceForTest("录音时") }) else { return }
        solo.sentenceForTest("录音后")
        check("单向：录完就有一条", history.library.sessions.map(\.recordings.count) == [1])
        guard await record(solo, during: {}) else { return }
        check("单向：第二段录音还是这一条", history.library.sessions.map(\.recordings.count) == [2])
        check("单向：录音前后的都在，按说的先后", sentences == [["录音前", "录音时", "录音后"]])
        check("单向：从第一句算起", history.library.sessions.first.map { abs($0.createdAt.timeIntervalSince(began)) < 1.5 } == true)

        // 换了语言，再录：另起一条，前面那条不动。
        solo.setLanguages(source: "zh", target: "fr")
        guard await record(solo, during: { solo.sentenceForTest("换语言后") }) else { return }
        check("单向：换了语言另起一条", sentences == [["换语言后"], ["录音前", "录音时", "录音后"]])
        // 停了录音接着说，结束时存回这一条。
        solo.sentenceForTest("结束前")
        solo.closeSolo()
        check("单向：结束时存回这一条", sentences == [["换语言后", "结束前"], ["录音前", "录音时", "录音后"]])
        check("单向：存了就清屏", solo.lines.isEmpty && !solo.hasUnsaved)

        // 录到一半以后，这一条被删掉：再说的另起一条，删掉的不回来。
        _ = await solo.listenForTest()
        guard await record(solo, during: { solo.sentenceForTest("要删的") }) else { return }
        if let id = history.library.sessions.first(where: { $0.turns.first?.translatedText == "要删的" })?.id { history.delete(id) }
        solo.sentenceForTest("删了以后")
        solo.closeSolo()
        check("单向：删了以后再说的另起一条", sentences.contains(["删了以后"]) && !sentences.joined().contains("要删的"))
        report = "查完了；" + lines.joined(separator: "；")
    }

    private var sentences: [[String]] { history.library.sessions.map { $0.turns.map(\.translatedText) } }

    /// 录 3 秒，中间做一件事。
    private func record(_ solo: TranslationController, during action: () -> Void) async -> Bool {
        solo.startRecording(.solo)
        guard solo.recordingSince != nil else { report = "没查成：没在录音"; return false }
        await pause(1.5)
        action()
        await pause(1.5)
        solo.stopRecording()
        return true
    }

    private func check(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

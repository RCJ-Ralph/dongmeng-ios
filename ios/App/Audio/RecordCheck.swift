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
        guard await deletedElsewhere(solo) else { return }
        report = "查完了；" + lines.joined(separator: "；")
    }

    /// 正录着，这一条在另一台手机上被删了：声音跟着另起的那条走。这时 App 被关掉、手机没电，再打开录音还在，不能当成删掉的清掉。
    private func deletedElsewhere(_ solo: TranslationController) async -> Bool {
        _ = await solo.listenForTest()
        let known = Set(history.library.sessions.map(\.id))
        solo.startRecording(.solo)
        guard solo.recordingSince != nil, let files = history.recordings else { report = "没查成：没在录音"; return false }
        await pause(1.5)
        solo.sentenceForTest("别处要删的")
        guard let id = history.library.sessions.first(where: { !known.contains($0.id) })?.id else { report = "没查成：没存进去"; return false }
        history.update { $0.delete(id) }
        check("单向：录着时在别处删了，声音换到新的一条", isLiveKept(files))
        await pause(1.5)
        solo.stopRecording()
        solo.startRecording(.solo)
        await pause(2)
        check("单向：再录一段，也存进新的一条", isLiveKept(files))
        // 当作 App 这时被关掉：照手机里留下的文件重新打开一份。
        let again = HistoryStore(api: nil, fileURL: files.folder.deletingLastPathComponent().appendingPathComponent("history.json"),
                                 recordingsFolder: files.folder)
        let found = again.library.sessions.filter { !known.contains($0.id) }
        let seconds = found.first?.recordings.map(\.seconds) ?? []
        check("单向：这时被关掉，再打开两段都在", found.count == 1 && seconds.count == 2)
        check("单向：再打开时长也对", seconds.count == 2 && (2...5).contains(seconds[0]) && (1...4).contains(seconds[1]))
        lines.append("两段 " + seconds.map { String(format: "%.1f 秒", $0) }.joined(separator: "、"))
        return true
    }

    /// 正在写的声音文件在，而且不在删掉的那条名下。
    private func isLiveKept(_ files: RecordingFiles) -> Bool {
        guard let take = history.liveTake else { return false }
        return !history.library.tombstones.contains(take.sessionId) && FileManager.default.fileExists(atPath: files.raw(take).path)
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

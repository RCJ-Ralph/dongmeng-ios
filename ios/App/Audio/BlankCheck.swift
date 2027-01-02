#if DEBUG || PREVIEW_BYPASS
import Foundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall blank`，正式包里没有）：面对面说得很轻就停录音，主屏什么时候回到没开始的样子。
/// 主屏、话筒、录音、松手都是真的，「停止录音」由界面测试来点；只有声音、译文和断线是编的，不连服务器。
@MainActor @Observable
final class BlankCheck {
    private(set) var report = "正在查"
    /// 这一回摆出来的主屏。
    private(set) var stage: TranslationController?
    @ObservationIgnored private var lines: [String] = []
    @ObservationIgnored private var round = 0
    @ObservationIgnored private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    private struct Failure: Error { let reason: String }

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try await saidNothing()
            try await heardNothing()
            try await heardLate()
            try await spokeAgain()
            try await notTranslated()
        } catch {
            stage = nil
            report = "没查成：" + ((error as? Failure)?.reason ?? "\(error)")
            return
        }
        stage = nil
        report = "查完了；" + lines.joined(separator: "；")
    }

    /// 一句都没说过：当场收掉。
    private func saidNothing() async throws {
        let (talk, session) = try await open()
        try await stopRecording(talk)
        await pause(1)
        check("没说过：停录音就收掉", !talk.hasConversation)
        close(talk, session)
    }

    /// 说得很轻，翻完一句都没有。
    private func heardNothing() async throws {
        let (talk, session) = try await open()
        let faint = try await whisper(talk, session)
        try await stopRecording(talk)
        await pause(1)
        check("说得很轻：还在翻就先不收", talk.hasConversation && !session.isGoneForTest(faint))
        session.completeForTest(faint)
        await pause(1.5)
        check("翻完一句都没有：照样收掉", !talk.hasConversation)
        close(talk, session)
    }

    /// 说得很轻，可最后翻出来了。
    private func heardLate() async throws {
        let (talk, session) = try await open()
        let faint = try await whisper(talk, session)
        try await stopRecording(talk)
        session.textForTest("很轻", id: faint)
        session.completeForTest(faint)
        await pause(1.5)
        check("翻出来了：对话接着", talk.hasConversation && talk.lines.map(\.translation) == ["很轻"])
        close(talk, session)
    }

    /// 停了录音又开口：对话还要用，前一句翻完没有字也不收。
    private func spokeAgain() async throws {
        let (talk, session) = try await open()
        let faint = try await whisper(talk, session)
        try await stopRecording(talk)
        talk.setMicrophone(.near, pressed: true, source: "zh", target: "en")
        await pause(0.8)
        session.completeForTest(faint)
        await pause(1)
        check("又开口了：正说着不收", talk.hasConversation && talk.phase == .listening)
        talk.setMicrophone(.near, pressed: false, source: "zh", target: "en")
        await pause(0.5)
        session.dropTalksForTest()
        await pause(1.5)
        check("又开口了：说完也不收", talk.hasConversation)
        close(talk, session)
    }

    /// 没翻成：要提示，不能跟着收掉。
    private func notTranslated() async throws {
        let (talk, session) = try await open()
        let faint = try await whisper(talk, session)
        try await stopRecording(talk)
        session.failForTest(faint, .networkConnectionLost)
        await pause(1.5)
        var hasFailed = false
        if case .failed = talk.phase { hasFailed = true }
        check("没翻成：提示还在", hasFailed && session.isGoneForTest(faint))
        close(talk, session)
    }

    /// 摆好主屏，面对面已经开始，正在录音。
    private func open() async throws -> (TranslationController, FaceToFaceSession) {
        round += 1
        let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore())
        let history = HistoryStore(api: nil, fileURL: nil, recordingsFolder: folder.appendingPathComponent("\(round)", isDirectory: true))
        let talk = TranslationController(api: api, installId: "test", history: history)
        guard let session = talk.talkForTest() else { throw Failure(reason: "第 \(round) 回面对面没开始") }
        session.soundForTest = { samples in samples.map { _ in 0 } }
        talk.startRecording()
        guard talk.recordingSince != nil else { throw Failure(reason: "第 \(round) 回没在录音") }
        stage = talk
        await pause(1)
        return (talk, session)
    }

    /// 按着说了 0.8 秒，声音几乎没有，松手。
    private func whisper(_ talk: TranslationController, _ session: FaceToFaceSession) async throws -> UUID {
        talk.setMicrophone(.near, pressed: true, source: "zh", target: "en")
        let until = Date().addingTimeInterval(15)
        var id: UUID?
        while id == nil, Date() < until {
            if let now = session.recordingForTest, session.soundsForTest[now]?.isEmpty == false { id = now }
            await pause(0.02)
        }
        guard let heard = id else { throw Failure(reason: "第 \(round) 回没收到声音") }
        await pause(0.8)
        talk.setMicrophone(.near, pressed: false, source: "zh", target: "en")
        await pause(0.6)
        guard session.isSealedForTest(heard) else { throw Failure(reason: "第 \(round) 回那一句没送去翻") }
        return heard
    }

    /// 等界面测试点「停止录音」。
    private func stopRecording(_ talk: TranslationController) async throws {
        report = "等停录音 \(round)"
        let until = Date().addingTimeInterval(60)
        while talk.recordingSince != nil, Date() < until { await pause(0.02) }
        report = "第 \(round) 回在查"
        guard talk.recordingSince == nil else { throw Failure(reason: "第 \(round) 回没点到停止录音") }
    }

    private func close(_ talk: TranslationController, _ session: FaceToFaceSession) {
        session.dropTalksForTest()
        talk.closeConversation()
    }

    private func check(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

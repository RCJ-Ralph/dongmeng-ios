import UIKit
import LiveTransCore

/// 单向翻译的一句：说的时候是哪两种语言，跟着哪一段录音存。
struct SoloTurn {
    let source: String
    let target: String
    private(set) var archive: FaceToFaceSession.Archive?
    /// 什么时候开始出字的。
    let began = Date()
    private var isDone = false

    init(source: String, target: String) {
        self.source = source
        self.target = target
    }

    /// 说这句时录音开着，就跟着存进那一段；已经翻完的不再归到后来的录音里。
    mutating func follow(_ line: SubtitleTranscript.Line, recording: FaceToFaceSession.Archive?) {
        if archive == nil, !isDone { archive = recording }
        isDone = line.completedAt != nil
    }

    /// 已经存进这一条了。
    mutating func settle(in archive: FaceToFaceSession.Archive) { self.archive = archive }

    /// 翻完、却没跟着录音存进存档。
    func isUnsaved(_ line: SubtitleTranscript.Line) -> Bool { archive == nil && record(line) != nil }

    /// 原文和译文都定稿了才存。
    func record(_ line: SubtitleTranscript.Line) -> HistoryTurnRecord? {
        guard line.isSourceFinal, let completedAt = line.completedAt, !line.source.isEmpty, !line.translation.isEmpty else { return nil }
        return HistoryTurnRecord(id: line.id.uuidString.lowercased(), sourceLanguage: source, targetLanguage: target,
                                 sourceText: line.source, translatedText: line.translation, completedAt: completedAt)
    }

    @MainActor
    func save(_ line: SubtitleTranscript.Line, in archive: FaceToFaceSession.Archive, history: HistoryStore?,
              project: HistoryStore.ReservedProject? = nil) {
        guard let history, let record = self.record(line) else { return }
        history.record(record, sessionId: archive.id, kind: .solo, startedAt: archive.startedAt, project: project)
    }
}

/// 切到后台也把手头的事做完再停。系统给的时间到了先收尾，一定会放手。
@MainActor
final class BackgroundHold {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(onExpire: @escaping @MainActor () -> Void) {
        id = UIApplication.shared.beginBackgroundTask {
            MainActor.assumeIsolated {
                onExpire()
                self.release()
            }
        }
    }

    func release() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// 单向翻译关掉麦克风：收音和播报马上停，正在翻的最后一句最多再等 5 秒，翻完再断开。这一段结束了就最多等 20 秒。
/// 接手原来那条连接和那次会话，主屏可以照常做别的。
@MainActor
final class LastSentence {
    let socket: URLSessionWebSocketTask
    let source: String
    let target: String
    private(set) var transcript: SubtitleTranscript
    private(set) var turns: [UUID: SoloTurn]
    /// 关麦时正在录的那一段；最后一句跟着它存。
    private let archive: FaceToFaceSession.Archive?
    /// 这一段结束了：没录音的也存进这一条。
    private var rest: (archive: FaceToFaceSession.Archive, project: HistoryStore.ReservedProject?)?
    private weak var history: HistoryStore?
    private var characters = 0
    private var isOver = false
    /// 关麦时听到有人在说、字还没出来；出了新的一句就不算了。
    private var isWaiting: Bool
    /// 关完麦克风就锁屏，也要把这几秒走完。
    private var background = UIBackgroundTaskIdentifier.invalid
    private var limit: Task<Void, Never>?
    let began = Date()
    /// 又翻出来一些，屏幕上还留着这几句的话跟着更新。参数是哪一句、这一段本来的先后。
    var onUpdate: ((SubtitleTranscript.Line, [UUID]) -> Void)?
    /// 收完了，结算完要调 `release()`。参数是等的这段时间多翻出来的字数。
    var onEnd: ((Int) -> Void)?

    init(socket: URLSessionWebSocketTask, source: String, target: String, transcript: SubtitleTranscript, turns: [UUID: SoloTurn],
         isWaiting: Bool, archive: FaceToFaceSession.Archive?, history: HistoryStore?) {
        self.socket = socket
        self.isWaiting = isWaiting
        self.source = source
        self.target = target
        self.transcript = transcript
        self.turns = turns
        self.archive = archive
        self.history = history
        background = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated {
                self?.end()
                self?.release()
            }
        }
        wait(5)
    }

    private func wait(_ seconds: TimeInterval) {
        limit?.cancel()
        limit = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(seconds))) != nil, !Task.isCancelled else { return }
            self?.end()
        }
    }

    /// 晚到了有地方存：跟着录音，或者这一段已经结束。
    var hasPlace: Bool { archive != nil || rest != nil }

    /// 最后一句还没翻完，也没有地方会存它。
    var isUnsaved: Bool {
        guard !isOver, !hasPlace else { return false }
        return isWaiting || transcript.lines.last.map { $0.completedAt == nil } == true
    }

    /// 结束这一段：晚到的这一句也存进去，现在一个字都没有也算。
    func keep(in archive: FaceToFaceSession.Archive, project: HistoryStore.ReservedProject?) {
        guard !isOver, rest == nil else { return }
        rest = (archive, project)
        wait(TalkTurn.lastWait)
    }

    /// 原来那次收消息的回调也交到这里，不然等的第一条会漏掉。
    func take(_ result: Result<URLSessionWebSocketTask.Message, Error>) {
        guard !isOver else { return }
        switch result {
        case .failure:
            return end()
        case .success(.string(let text)):
            handle(text)
        case .success:
            break
        }
        guard !isOver else { return }
        socket.receive { [weak self] result in
            Task { @MainActor in self?.take(result) }
        }
    }

    /// 换了账户：这一句不要了。
    func discard() {
        history = nil
        onUpdate = nil
        end()
    }

    func end() {
        guard !isOver else { return }
        isOver = true
        limit?.cancel()
        socket.cancel(with: .normalClosure, reason: nil)
        onUpdate = nil
        if let onEnd { onEnd(characters) } else { release() }
        onEnd = nil
    }

    func release() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    private func handle(_ text: String) {
        guard let event = try? AgentProtocol.parse(text) else { return }
        switch event {
        case .subtitle(let kind, let text, let segmentId, _):
            guard let update = transcript.apply(kind: kind, text: text, segmentId: segmentId, side: .near) else { return }
            characters += update.characterDelta
            let line = update.line
            if turns[line.id] == nil { isWaiting = false }
            var turn = turns[line.id] ?? SoloTurn(source: source, target: target)
            turn.follow(line, recording: archive)
            turns[line.id] = turn
            if let place = turn.archive {
                turn.save(line, in: place, history: history)
            } else if let rest {
                turn.save(line, in: rest.archive, history: history, project: rest.project)
                // 存过了就记下：字还在屏幕上的话，换了语言以后不会又存进新的那条。
                if turn.record(line) != nil { turns[line.id]?.settle(in: rest.archive) }
            }
            onUpdate?(line, transcript.lines.map(\.id))
        case .finished, .sessionTerminated, .error:
            end()
        case .ready, .ttsSegment, .detectedLanguage:
            break
        }
    }
}

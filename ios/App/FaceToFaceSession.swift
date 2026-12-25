import Foundation
import LiveTransCore

/// 一个话筒收音，多轮独立连接。松开只结束本轮输入，结果与播报可以晚于下一次按下。
@MainActor
final class FaceToFaceSession {
    typealias Side = SubtitleTranscript.Side
    private final class Authorization {
        let grant: TranslationSessionGrant
        var samples = 0
        var characters = 0
        init(_ grant: TranslationSessionGrant) { self.grant = grant }
    }

    private final class Turn {
        let id: UUID
        let side: Side
        let source: String
        let target: String
        let socket: ConversationSocket
        var authorization: Authorization?
        var waitingForTail = false
        var sealed = false
        var samples = 0

        init(id: UUID, side: Side, source: String, target: String, socket: ConversationSocket) {
            self.id = id
            self.side = side
            self.source = source
            self.target = target
            self.socket = socket
        }
    }

    private let api: CloudAPIClient
    private let installId: String
    private let history: HistoryStore?
    private let microphone = ConversationMicrophone()
    private let player: TTSPlayer
    private let historyId = UUID().uuidString.lowercased()
    private let startedAt = Date()
    private var timeline = ConversationTimeline()
    private var turns: [UUID: Turn] = [:]
    private var recording: Turn?
    private var held: Side?
    private var enabled = false
    private(set) var stopped = false
    private var inputVisible = true
    private var authorization: Authorization?
    private var opening: Task<Void, Never>?
    private var limit: Task<Void, Never>?
    var onCapture: ((Side?) -> Void)?
    var onLines: (([SubtitleTranscript.Line]) -> Void)?
    var onError: ((String) -> Void)?

    init(api: CloudAPIClient, installId: String, history: HistoryStore?, player: TTSPlayer) {
        self.api = api
        self.installId = installId
        self.history = history
        self.player = player
    }

    func prepare(source: String, target: String) {
        Task { [weak self] in
            let granted = await AudioSessionSetup.requestMicrophone()
            guard let self, !stopped else { return }
            guard granted else {
                stop()
                onError?(TranslationController.microphoneDenied)
                return
            }
            enabled = true
            if inputVisible { startInput() }
            guard !stopped else { return }
            // 在进入面对面时预取授权。按下话筒时不等这个请求。
            requestAuthorization()
            if let held { record(held, source: source, target: target) }
        }
    }

    private func startInput() {
        microphone.start(onAudio: { [weak self] id, samples, isLast in
            guard let self, let turn = turns[id], !turn.sealed else { return }
            if !samples.isEmpty {
                turn.samples += samples.count
                turn.socket.append(samples)
            }
            if isLast { seal(turn) }
        }, onFailure: { [weak self] error in
            guard let self, !stopped else { return }
            stop()
            onError?(AppModel.describe(error))
        })
    }

    func setInputVisible(_ visible: Bool) {
        guard !stopped, inputVisible != visible else { return }
        inputVisible = visible
        if !visible, let held { release(held) }
        guard enabled else { return }
        if visible { startInput() }
        else { microphone.suspend() }
    }

    func press(_ side: Side, source: String, target: String) {
        guard !stopped, inputVisible, held == nil else { return }
        held = side
        if enabled { record(side, source: source, target: target) }
    }

    private func record(_ side: Side, source: String, target: String) {
        let id = UUID()
        let socket = ConversationSocket(
            onEvent: { [weak self] event in self?.handle(event, id: id) },
            onAudio: { [weak self] data in self?.audio(data, id: id) },
            onFailure: { [weak self] error in self?.failTurn(id, error: error) })
        let turn = Turn(id: id, side: side, source: side == .near ? source : target,
                        target: side == .near ? target : source, socket: socket)
        microphone.begin(id)
        recording = turn
        turns[id] = turn
        timeline.begin(id, side: side)
        onCapture?(side)
        // 按住够久才先占一句的位置（两边显示三个点）；一碰就松开的不算。
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(TalkTurn.minimum))
            guard let self, recording?.id == id else { return }
            timeline.reveal(id)
            onLines?(timeline.shown)
        }
        limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(TalkTurn.limit))
            guard let self, recording?.id == id else { return }
            release(side)
        }
        if let authorization, authorization.grant.canStartNextTurn(at: Date()) {
            connect(turn, using: authorization)
        } else {
            requestAuthorization()
        }
    }

    func release(_ side: Side) {
        guard held == side else { return }
        held = nil
        guard let turn = recording else { return }
        turn.waitingForTail = true
        microphone.end(turn.id)
        clearRecording()
        // 切后台或系统音频中断时可能不再收到下一帧。只给这一轮兜底，不阻塞下一次按下。
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) { [weak self, weak turn] in
            guard let self, let turn, turn.waitingForTail else { return }
            self.microphone.cancel(turn.id)
            self.seal(turn)
        }
    }

    private func seal(_ turn: Turn) {
        guard turn.waitingForTail, turns[turn.id] === turn else { return }
        turn.waitingForTail = false
        turn.sealed = true
        // 误碰：收到的声音太短，不送去翻译。
        if turn.samples < Int(TalkTurn.minimum * Double(AudioFormat.sampleRate)) { complete(turn.id) }
        else { turn.socket.seal() }
    }

    private func clearRecording() {
        limit?.cancel()
        limit = nil
        recording = nil
        onCapture?(nil)
    }

    private func requestAuthorization() {
        guard opening == nil else { return }
        opening = Task { [weak self, api, installId] in
            do {
                let grant = try await api.createTranslationSession(installId: installId)
                guard let self, !stopped else {
                    try? await api.endTranslationSession(grant.sessionId)
                    return
                }
                opening = nil
                let previous = authorization
                let current = Authorization(grant)
                authorization = current
                if let previous { retireIfUnused(previous) }
                for turn in turns.values where turn.authorization == nil {
                    connect(turn, using: current)
                }
            } catch {
                guard let self, !stopped else { return }
                opening = nil
                let pending = turns.values.filter { $0.authorization == nil }
                for turn in pending { complete(turn.id) }
                onError?(AppModel.describe(error))
            }
        }
    }

    private func connect(_ turn: Turn, using authorization: Authorization) {
        turn.authorization = authorization
        let grant = authorization.grant
        let start = StartMessage(sessionId: grant.sessionId, sourceLanguage: turn.source, targetLanguage: turn.target,
                                 userId: grant.userId, installId: grant.installId)
        turn.socket.connect(request: api.translationSocketRequest(token: grant.token), start: start)
    }

    private func handle(_ event: AgentEvent, id: UUID) {
        guard let turn = turns[id] else { return }
        switch event {
        case .subtitle(let kind, let text, let segmentId, _):
            guard let update = timeline.apply(id, kind: kind, text: text, segmentId: segmentId) else { return }
            turn.authorization?.characters += update.characterDelta
            onLines?(timeline.shown)
            let line = update.line
            if line.isSourceFinal, let date = line.completedAt, !line.source.isEmpty, !line.translation.isEmpty {
                let record = HistoryTurnRecord(id: line.id.uuidString.lowercased(), sourceLanguage: turn.source,
                                               targetLanguage: turn.target, sourceText: line.source,
                                               translatedText: line.translation, completedAt: date)
                history?.record(record, sessionId: historyId, kind: .faceToFace, startedAt: startedAt)
            }
        case .finished:
            complete(id)
        case .error(let code, let message):
            complete(id)
            onError?(AgentProtocol.errorText(code: code, message: message))
        case .sessionTerminated(let reason):
            stop()
            onError?(reason == .replaced ? "已在另一台设备开始翻译" : "翻译已结束")
        case .ready, .ttsSegment, .detectedLanguage:
            // 另一轮的译音正在播放时，仍允许按住话筒收音。
            break
        }
    }

    private func audio(_ data: Data, id: UUID) {
        for item in timeline.audio(id, data: data) {
            player.enqueue(item.data, speaker: item.side)
        }
    }

    private func failTurn(_ id: UUID, error: Error) {
        guard turns[id] != nil else { return }
        complete(id)
        if error is TurnAudioBuffer.BufferError || (error as? URLError)?.code == .timedOut {
            onError?("翻译连接超时，请重新说一次")
        } else {
            onError?(AppModel.describe(error))
        }
    }

    private func complete(_ id: UUID) {
        guard let turn = turns.removeValue(forKey: id) else { return }
        microphone.cancel(id)
        if recording === turn {
            held = nil
            clearRecording()
        }
        turn.socket.cancel()
        if let owner = turn.authorization {
            owner.samples += turn.samples
            retireIfUnused(owner)
        }
        for item in timeline.finish(id) where !stopped {
            player.enqueue(item.data, speaker: item.side)
        }
        // 没等到文字的占位句在这里消失。
        onLines?(timeline.shown)
    }

    /// 一份授权只能上报一次。等使用它的最后一轮结束后再结算。
    private func retireIfUnused(_ owner: Authorization) {
        guard authorization !== owner, !turns.values.contains(where: { $0.authorization === owner }) else { return }
        let id = owner.grant.sessionId
        let seconds = owner.samples / AudioFormat.sampleRate
        let characters = owner.characters
        Task { [api] in
            try? await api.recordUsage(sessionId: id, audioSeconds: seconds, characters: characters)
            try? await api.endTranslationSession(id)
        }
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        held = nil
        opening?.cancel()
        opening = nil
        for id in Array(turns.keys) { complete(id) }
        if let current = authorization {
            authorization = nil
            retireIfUnused(current)
        }
        player.stop()
        microphone.stop()
    }
}

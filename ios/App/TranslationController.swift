import AVFoundation
import OSLog
import UIKit
import LiveTransCore

/// 一次翻译会话：向 Cloud API 申请令牌 → 连翻译服务 WebSocket → 推音频、收字幕和播报。
@MainActor
final class TranslationController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case connecting
        case listening
        case failed(String)
    }

    /// 没给麦克风权限。文案照 Figma `21:17876`；主屏按这句给「去设置」。
    nonisolated static let microphoneDenied = "麦克风权限已关闭"

    /// `near` 是拿手机的人，`far` 是对面的人。单向翻译用 `near`。
    typealias Side = SubtitleTranscript.Side
    typealias Line = SubtitleTranscript.Line

    @Published private(set) var phase: Phase = .idle
    /// 这次会话是谁在说（面对面切换说话方时会变）。
    @Published private(set) var side: Side = .near
    @Published private var transcript = SubtitleTranscript()
    var lines: [Line] { transcript.lines }
    /// 单向翻译这一段收了多久音，来电话时停着算。见 `SessionStatus`。
    @Published private(set) var status = SessionStatus()
    /// 单向翻译听到有人在说、字还没出来：先占一行，等字来了就是同一行。
    @Published private(set) var waitingID: UUID?
    /// 单向翻译屏幕上的句子，最后可能是占着位的那一行。
    var soloLines: [Line] { waitingID.map { lines + [Line(id: $0)] } ?? lines }
    /// 单向翻译关了麦克风，正在等最后一句翻完。
    @Published private(set) var isFinishing = false

    var isActive: Bool { phase == .connecting || phase == .listening }
    /// 麦克风停了，会话还在（没有 finish、没有 /end）。
    var isPaused: Bool { status.isPaused }
    /// 顶上换成「正在连接」。断线重连时正好来了电话就不提示。
    var showsConnecting: Bool { phase == .connecting || (isWaitingForService && !status.isPaused) }
    /// 录音从什么时候开始；nil 是没在录。面对面和有没有人按着话筒无关（2026-12-25 Ralph 定），单向翻译关了麦克风就停。
    @Published private(set) var recordingSince: Date?
    /// 按了话筒、还没连上翻译服务。
    @Published private(set) var isWaitingForService = false
    /// 面对面锁住以后太久没人说话，蓝边正在收短，收完就结束。
    @Published private(set) var isTalkEnding = false
    /// 正在念译文的是屏幕上哪一句。
    @Published private(set) var voicedLine: UUID?

    enum RecordingOutcome: Equatable { case saved, cut }
    /// 上一段录音存好没有；胶囊看过以后清掉。
    @Published var recordingOutcome: RecordingOutcome?
    private let recorder = AudioRecorder()
    /// 这一段真正开始录的时间，用来分辨「点了一下就停」和「录了却没声音」。
    private var recorderStarted: Date?

    private let api: CloudAPIClient?
    private let installId: String
    private let history: HistoryStore?
    /// 单向翻译这一段的语言，断线重连时还用它。
    private var soloLanguages: (source: String, target: String)?
    /// 现在这次会话是按哪两种语言申请的；和上面不一样，就是听着的时候换了语言，要换一次会话。
    private var linkedLanguages: (source: String, target: String)?
    /// 现在这条连接要的是字幕加声音，还是只要字幕。
    private var linkedMode = StartMessage.Mode.speech
    /// 后端认不认「只要字幕」。退出登录再登录也记着，关掉 App 才重新试。
    private static var subtitlesOnly = SubtitlesOnly()
    /// 屏幕上单向翻译的每一句。
    private var soloTurns: [UUID: SoloTurn] = [:]
    /// 单向翻译正在录的那一段，一段录音在存档里一条，和面对面一样。
    private var soloArchive: FaceToFaceSession.Archive?
    /// 没录音、最后点「结束并保存」时，这些句子存进这一条。
    private var soloWhole = FaceToFaceSession.Archive()
    /// 单向翻译关了麦克风，还在等最后一句的。
    private var lastSentences: [LastSentence] = [] {
        didSet { if isFinishing == lastSentences.isEmpty { isFinishing = !lastSentences.isEmpty } }
    }
    /// 听有没有人在说，和最近一次听到的时间。
    private var ear = TalkPace()
    private var heardAt = Date.distantPast
    private var socket: URLSessionWebSocketTask?
    private var grant: TranslationSessionGrant?
    private let capture = AudioCapture()
    private var audioObservers: [NSObjectProtocol] = []
    /// 是电话、闹钟让它暂停的，不是用户按的。
    private var pausedByInterruption = false
    /// 电话、闹钟正占着话筒。系统不保证结束时一定通知到。
    private var isInterrupted = false
    /// 重新开收音没开成，等着再试。
    private var reopening: Task<Void, Never>?
    /// 锁着屏、在别的 App 里时，也把这几次试完。
    private var reopenHold: BackgroundHold?
    /// 还没结算完的会话。下一次开始前先等它们，退出登录时用旧令牌结掉。
    private var unsettled: [SessionSettlement] = []
    private let player = TTSPlayer()
    private var conversation: FaceToFaceSession?
    /// 有人正按着话筒说话时，前一句翻译失败了：先记着，松手再提示，不然那一句就无声无息地没了。
    private var missedError: String?
    /// 已经结束、但还有句子没存的对话；选了「结束并保存」才写进存档。
    private var ended: [FaceToFaceSession] = []
    /// 点了「结束并保存」，还在等最后一句的。
    private var closing: [FaceToFaceSession] = []
    /// 截图用：没有真的对话，但主屏要停在对话中。
    private var previewsConversation = false
    var hasConversation: Bool { conversation != nil || previewsConversation }
    /// 单向翻译要发的声音；译文定稿前都留着，断线后重发。
    private var audio = LiveAudioBuffer()
    /// 单向翻译断线以后自己接回来，见 `reconnect()`。
    /// 这次连上翻译服务的时间；断着时是 nil。
    private var linkedAt: Date?
    /// 正在接的那条新连接。
    private var linking: URLSessionWebSocketTask?
    /// 刚接上、正在补发的那条连接；补完是 nil。
    private var catchingUp: URLSessionWebSocketTask?
    /// 断掉的那次会话，还没结算。先结束它再申请新的，不然服务器会把同一账户的另一台设备挤下线。
    private var cutSession: (grant: TranslationSessionGrant, usage: Usage)?
    /// 重连时服务器说人太多、或者没连上翻译引擎的那句话；一直没接上就照它提示。
    private var refusal: String?
    /// 刚要开始就没连上翻译引擎：自己再试一次。
    private var startRetry = TurnRetry()
    /// 盯着连接是不是还通，见 `watchLink()`。
    private var watching: Task<Void, Never>?
    private var lastSign = Date()
    /// 一直连不上的倒计时。
    private var connectLimit: Task<Void, Never>?
    /// 最近一次收到字幕或译音的时间。到期前趁停顿换会话时用。
    private var lastHeard = Date()
    /// 第几次断线、第几次重试；过期的倒计时和重试看到变了就作废。
    private var outage = 0
    private var linkTry = 0
    /// 已经随断掉的那次会话报过的用量。
    private var counted = Usage(seconds: 0, characters: 0)
    /// 外放译文期间不往上推音频，避免把自己的播报再翻一遍。戴耳机时照常。放没放完、插没插耳机都由 `player` 看着。
    private var muted: Bool { player.echoes }

    /// 设置里刚关掉「单向翻译念出译文」：正在念的马上停，接着听。
    /// 刚打开：这条连接只要了字幕的话不会有声音，换一条接着听，没翻完的那句重发。
    func soloVoiceChanged(speaks: Bool) {
        if !speaks { player.hushSolo() } else if phase == .listening { changeLink() }
    }

    #if DEBUG
    /// 界面测试：当作刚收到一块译音（没有声音的），看它放没放、收音停没停。
    func feedVoiceForTest(isFace: Bool) -> (isPlaying: Bool, isDeaf: Bool) {
        player.enqueue(PCMPacketizer.encode([Int16](repeating: 0, count: 8_000)), speaker: isFace ? .near : nil)
        return (player.isPlaying, muted)
    }
    #endif

    private var characters = 0
    /// 每次 `start()` 领一个号；`teardown()`（停止、失败、结束都会走）把号作废。
    /// `start()` 每个 await 回来都核对一次：号变了说明用户已经取消或换了一次新的，这次尝试拿到的东西自己收拾掉。
    private var attempt = 0
    private static let timing = Logger(subsystem: "com.livetrans.ios", category: "TranslationStartup")
    private var stageStarted = ContinuousClock.now

    private func markStage(_ stage: String) {
        let now = ContinuousClock.now
        let elapsed = (now - stageStarted).components
        let ms = elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000
        Self.timing.info("\(stage, privacy: .public) \(ms, privacy: .public) ms")
        stageStarted = now
    }

    /// 上报给 POST usage 的用量：秒数只算麦克风开着的时间（见 `SessionStatus.activeSeconds`）。
    private struct Usage {
        var seconds: Int
        var characters: Int
    }

    init(api: CloudAPIClient?, installId: String, history: HistoryStore? = nil) {
        self.api = api
        self.installId = installId
        self.history = history
        // 手机空间满了：马上停下并提示，不让录音键空亮着。
        recorder.onFailure = { [weak self] in
            self?.stopRecording()
        }
        player.onVoice = { [weak self] in self?.voicedLine = $0 }
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 界面测试用：屏幕上留着几句翻好、没存的话（和主屏现在的模式可以不一样），再停在一种失败上。
    func leaveForTest(solo: [(String, String)], face: [(String, String)], failure: String?) {
        guard let api else { return }
        let now = Date()
        func made(_ texts: [(String, String)], from start: Int) -> [Line] {
            texts.enumerated().map { Line(source: $1.0, translation: $1.1, completedAt: now.addingTimeInterval(Double(start + $0) - 60)) }
        }
        let soloLines = made(solo, from: 0), faceLines = made(face, from: solo.count)
        for line in soloLines { soloTurns[line.id] = SoloTurn(source: "zh", target: "en") }
        if !faceLines.isEmpty {
            let session = FaceToFaceSession(api: api, installId: installId, history: history, player: player,
                                            recorder: recorder) { [weak self] in self?.settle($0) }
            session.leaveForTest(faceLines)
            retire(session)
        }
        transcript = SubtitleTranscript(lines: soloLines + faceLines)
        if let failure { phase = .failed(failure) }
    }
    #endif

    /// 截图和预览用的假数据。
    static func preview() -> TranslationController {
        let controller = TranslationController(api: nil, installId: "preview")
        controller.transcript = SubtitleTranscript(lines: [
            Line(source: "中途会在新加坡停靠一天。", translation: "It will stop in Singapore for a day on the way."),
            Line(source: "这批货为什么延迟了？", translation: "Why has this shipment been delayed?"),
            Line(source: "海关最近查得比较严。", translation: "Customs inspections have been stricter recently."),
            Line(source: "您好，请问这批货什么时候到港？", translation: "Hello, when will this shipment arrive at the port?"),
            Line(source: "提单和装箱单都要准备好。", translation: "Please prepare the bill of lading and the packing list."),
        ])
        controller.phase = .listening
        return controller
    }

    /// 截图用：固定停在某个阶段（连接中、出错）。`conversation`：面对面对话还在进行，只是这一句失败了。
    static func preview(phase: Phase, conversation: Bool = false) -> TranslationController {
        let controller = TranslationController(api: nil, installId: "preview")
        controller.previewsConversation = conversation
        controller.phase = phase
        return controller
    }

    /// 面对面翻译中的截图数据：设计稿 21:15858 的句子，两边轮流说；`talking` 这一方正在收音。
    /// `live`：没人在说，按住任意一侧话筒会多出一句，界面测试用。
    static func conversationPreview(talking: Side, live: Bool = false, history: HistoryStore? = nil) -> TranslationController {
        let controller = TranslationController(api: nil, installId: "preview", history: history)
        let now = Date()
        controller.transcript = SubtitleTranscript(lines: [
            Line(side: .far, source: "Customs inspections have been stricter recently.", translation: "海关最近查得比较严。", completedAt: now),
            Line(side: .near, source: "货物可能要在港口多停几天。", translation: "The goods may stay at the port for a few more days.", completedAt: now),
            Line(side: .near, source: "有新消息我会马上通知您。", translation: "I will let you know as soon as there is news.", completedAt: now),
            Line(side: .far, source: "Hello, when will this shipment arrive at the port?", translation: "您好，请问这批货什么时候到港？", completedAt: now),
            Line(side: .near, source: "预计下周三到达。", translation: "It is expected to arrive next Wednesday.", completedAt: now),
            Line(side: .far, source: "What documents should be prepared in advance?", translation: "需要提前准备哪些文件？", completedAt: now),
            Line(side: .near, source: "提单和装箱单都要准备好。", translation: "Please prepare the bill of lading and the packing list.", completedAt: now),
        ])
        controller.side = talking
        controller.phase = live ? .idle : .listening
        controller.previewsTurns = live
        // `live` 从没录音开始，录音键由测试来按。
        if !live { controller.startRecording() }
        return controller
    }

    /// 和画板「我方状态胶囊 · 整屏效果」同一批句子，新的在前。截图逐屏对照用。
    private static let boardLines: [(Side, String, String)] = [
        (.near, "提单和装箱单都要准备好。", "Please prepare the bill of lading and the packing list."),
        (.far, "需要提前准备哪些文件？", "What documents should be prepared in advance?"),
        (.near, "预计下周三到达。", "It is expected to arrive next Wednesday."),
        (.far, "您好，请问这批货什么时候到港？", "Hello, when will this shipment arrive at the port?"),
        (.near, "不用，直接过来就行。", "No, just come over."),
        (.far, "需要预约吗？", "Do I need an appointment?"),
        (.near, "可以，请带上身份证。", "Yes, please bring your ID."),
        (.far, "可以明天早上来取吗？", "Can I pick it up tomorrow morning?"),
        (.near, "下午六点。", "At six in the evening."),
        (.far, "仓库今天几点关门？", "What time does the warehouse close today?"),
        (.near, "有新消息我会马上通知您。", "I will let you know as soon as there is news."),
        (.near, "货物可能要在港口多停几天。", "The goods may stay at the port for a few more days."),
        (.near, "海关最近查得比较严。", "Customs inspections have been stricter recently."),
        (.far, "这批货为什么延迟了？", "Why has this shipment been delayed?"),
        (.near, "请把箱号发给我。", "Please send me the container number."),
        (.near, "好的，我们马上安排。", "OK, we will arrange it right away."),
        (.far, "运费已经付过了。", "The freight has already been paid."),
        (.far, "我是上周下的单。", "I placed the order last week."),
        (.near, "没关系，慢慢来。", "No problem, take your time."),
        (.far, "发票上有，我找一下。", "It is on the invoice, let me find it."),
        (.near, "订单号是多少？", "What is the order number?"),
        (.near, "请稍等，我帮您查。", "One moment, let me check for you."),
        (.far, "你好，我想查一下货物的情况。", "Hello, I would like to check on my shipment."),
        (.near, "早上好，有什么可以帮您？", "Good morning, how can I help you?"),
    ]

    /// 高过半页的一句，截图和界面测试用。
    private static let longSentence = (
        near: "这批货本来上周五就该到港的，但是因为台风，船在外海多等了三天，昨天晚上才靠泊。现在码头上排队的柜子很多，海关又临时加了一次抽查，所以最快也要到下周二才能提货。您这边需要先把提单正本、装箱单、发票和原产地证明准备好，发给我们核对一遍，没有问题我们就提前去预约拖车。另外仓库下周三要盘点，下午不收货，最好安排在上午十点以前送到。如果时间实在来不及，也可以先放在我们的临时仓库，前三天不收费，超过三天按每个柜子每天两百块计算。费用我们会提前跟您确认，不会直接扣款，您放心，有任何变化我都会第一时间打电话通知您。",
        far: "This shipment was supposed to arrive last Friday, but because of the typhoon the ship had to wait offshore for three more days and only docked last night. There is a long queue of containers at the terminal, and customs has added an extra inspection, so the earliest you can pick it up is next Tuesday. Please prepare the original bill of lading, the packing list, the invoice and the certificate of origin, and send them to us to check. If everything is fine, we will book the truck in advance. The warehouse is also doing a stock count next Wednesday and will not accept deliveries in the afternoon, so it is best to deliver before ten in the morning.")

    /// 截图用：面对面对话中有 `count` 句。`talking` 这一方正按着话筒，nil 是没人在说。
    /// `long` 是第几句（0 是最新）换成高过半页的一句；`grows` 是最新一句从头开始一点点出字；`waits` 是刚开口、还没有字。
    static func boardPreview(count: Int, talking: Side? = nil, recording: Bool = false,
                             long: Int? = nil, isThree: Bool = false, grows: Bool = false, waits: Bool = false,
                             voices: Bool = false) -> TranslationController {
        let controller = TranslationController(api: nil, installId: "preview")
        let now = Date()
        var waiting = ConversationTimeline()
        if waits {
            let id = UUID()
            waiting.begin(id, side: talking ?? .near)
            waiting.reveal(id)
        }
        var board = Array(boardLines.prefix(count))
        if let long, board.indices.contains(long) { board[long] = (board[long].0, longSentence.near, longSentence.far) }
        if isThree, !board.isEmpty {
            board[0] = (board[0].0, "请您再确认一下这批货的数量和到港时间，没有问题我们下午就安排车去提货。",
                        "Please confirm the quantity and arrival time, then we can pick it up.")
        }
        controller.transcript = SubtitleTranscript(lines: board.reversed().map { side, near, far in
            side == .near ? Line(side: .near, source: near, translation: far, completedAt: now)
                : Line(side: .far, source: far, translation: near, completedAt: now)
        } + waiting.shown)
        controller.previewsConversation = true
        controller.previewsTurns = true
        if let talking {
            controller.side = talking
            controller.phase = .listening
        }
        if recording { controller.startRecording() }
        if grows { controller.previewGrowth() }
        // 当作正在念最新那句的译文。
        if voices { controller.voicedLine = controller.transcript.lines.last { $0.completedAt != nil }?.id }
        return controller
    }

    /// 单向翻译的截图：`count` 句，句子和画板一样。`grows` 是最新一句慢慢变长到高过一屏，`waits` 是下一句刚开口。
    static func soloPreview(count: Int, talking: Bool = false, recording: Bool = false, long: Int? = nil,
                            grows: Bool = false, waits: Bool = false) -> TranslationController {
        let controller = TranslationController(api: nil, installId: "preview")
        let now = Date()
        controller.transcript = SubtitleTranscript(lines: (0..<count).map { index in
            let all = count > 12 ? boardLines.count : 12
            var (_, near, far) = boardLines[all - 1 - index % all]
            if let long, index == count - 1 - long { (near, far) = (longSentence.near, longSentence.far) }
            return Line(source: near, translation: far, completedAt: now)
        })
        if talking { controller.phase = .listening }
        if recording { controller.startRecording(.solo) }
        if waits { controller.waitingID = UUID() }
        if grows { controller.previewGrowth() }
        return controller
    }

    /// 预览没有麦克风：打开以后停一会儿就来一句，界面测试用。
    private func previewListening() {
        phase = .listening
        previewTalk = Task { [weak self] in
            var index = 0
            while true {
                guard (try? await Task.sleep(for: .seconds(1.5))) != nil, !Task.isCancelled, let self else { return }
                let id = UUID()
                waitingID = id
                guard (try? await Task.sleep(for: .seconds(0.8))) != nil, !Task.isCancelled else { return }
                let (_, near, far) = Self.boardLines[11 - index % 12]
                waitingID = nil
                transcript = SubtitleTranscript(lines: lines + [Line(id: id, source: near, translation: far, completedAt: Date())])
                index += 1
            }
        }
    }

    private var previewTalk: Task<Void, Never>?

    /// 最新一句像真的在翻译那样，每 0.2 秒多几个字。
    private func previewGrowth() {
        let earlier = lines, id = UUID()
        Task {
            for step in 1...40 {
                try? await Task.sleep(for: .seconds(0.2))
                func part(_ text: String) -> String { String(text.prefix(text.count * step / 40)) }
                transcript = SubtitleTranscript(lines: earlier + [Line(id: id, side: .near, source: part(Self.longSentence.near),
                                                                       translation: part(Self.longSentence.far),
                                                                       completedAt: step == 40 ? Date() : nil)])
            }
        }
    }

    private var previewsTurns = false
    private var previewTurnID: UUID?

    /// 界面测试用的一轮：按住先出占位句，松手后原文和译文一起到。
    private func previewTurn(_ side: Side, pressed: Bool) {
        if pressed {
            let id = UUID()
            var timeline = ConversationTimeline()
            timeline.begin(id, side: side)
            timeline.reveal(id)
            let waiting = timeline.shown
            previewTurnID = id
            Task {
                try? await Task.sleep(for: .seconds(TalkTurn.minimum))
                guard previewTurnID == id else { return }
                transcript = SubtitleTranscript(lines: lines + waiting)
            }
        } else if let id = previewTurnID {
            previewTurnID = nil
            guard lines.last?.id == id else { return }
            let isNear = side == .near
            let done = Line(id: id, side: side, source: isNear ? "好的，我马上整理。" : "How many copies do we need?",
                            translation: isNear ? "OK, I will get them ready now." : "一共需要几份？", completedAt: Date())
            transcript = SubtitleTranscript(lines: Array(lines.dropLast()) + [done])
        }
    }

    func beginConversation(source: String, target: String) {
        guard !isActive, conversation == nil, let api else { return }
        for last in lastSentences { last.end() }
        phase = .idle
        missedError = nil
        let previous = lines
        let session = FaceToFaceSession(api: api, installId: installId, history: history, player: player,
                                        recorder: recorder) { [weak self] in self?.settle($0) }
        session.onLines = { [weak self] newLines in
            self?.transcript = SubtitleTranscript(lines: previous + newLines)
        }
        session.onCapture = { [weak self] speaker in
            guard let self else { return }
            if let speaker { side = speaker }
            phase = speaker == nil ? .idle : .listening
            if speaker == nil, let message = missedError {
                missedError = nil
                phase = .failed(message)
            }
        }
        session.onEnding = { [weak self] in self?.isTalkEnding = $0 }
        session.onError = { [weak self, weak session] message in
            guard let self, let session, conversation === session else { return }
            guard !isActive else {
                missedError = message
                return
            }
            if session.stopped {
                stopRecording()
                // 没给麦克风权限就没有声音可存，只提示权限。
                if message == Self.microphoneDenied { recordingOutcome = nil }
                retire(session)
                conversation = nil
            }
            phase = .failed(message)
        }
        session.onWaiting = { [weak self] waiting in
            guard let self, isWaitingForService != waiting else { return }
            isWaitingForService = waiting
        }
        conversation = session
        session.prepare(source: source, target: target)
    }

    /// 屏幕上这一段在存档里是哪几条；还没存的也算，只是现在还找不到。
    var ongoingRecords: Set<String> {
        Set([soloArchive?.id, soloWhole.id, conversation?.archive?.id, conversation?.whole.id].compactMap { $0 })
    }

    // MARK: - 录音

    /// 开始录音：整段麦克风的声音写进手机，这期间说的句子跟着存进存档。随时可以开始、随时可以停。
    /// 单向翻译只有麦克风开着才能录。
    func startRecording(_ kind: HistorySessionRecord.Kind = .faceToFace) {
        guard recordingSince == nil, conversation != nil || phase == .listening || api == nil else { return }
        let archive = FaceToFaceSession.Archive()
        recordingOutcome = nil
        recorderStarted = Date()
        recorder.start(RecordingName(sessionId: archive.id, kind: kind, startedAt: archive.startedAt), in: history?.recordings)
        history?.liveRecording = archive.id
        if kind == .solo { soloArchive = archive } else { conversation?.archive = archive }
        recordingSince = archive.startedAt
    }

    /// 停止录音，自动存好，不问（2026-12-25 Ralph 定）。对话不受影响。
    func stopRecording() {
        guard recordingSince != nil else { return }
        recordingSince = nil
        soloArchive = nil
        conversation?.archive = nil
        #if DEBUG || PREVIEW_BYPASS
        // 预览没有麦克风，写一段提示音，走同一条保存的路。
        if api == nil { recorder.append(RecordingFiles.sampleTone(seconds: 3)) }
        #endif
        finishRecording()
    }

    private func finishRecording() {
        let started = recorderStarted
        recorderStarted = nil
        let recorded = recorder.finish()
        history?.liveRecording = nil
        guard let result = recorded else { return }
        guard let history else {
            // 截图用的控制器没有存档。
            recordingOutcome = .saved
            return
        }
        guard result.seconds >= 1 else {
            history.recordings?.discard(result.name)
            // 点一下就停的不算；写不进去，或者录了一会儿却没有声音，要说一声。
            if result.isCut || started.map({ Date().timeIntervalSince($0) > 2 }) == true { recordingOutcome = .cut }
            return
        }
        // 录的时候把这一条删掉了：没有存，也不说「已保存」。
        guard history.saveRecording(result.name, seconds: result.seconds) else { return }
        recordingOutcome = result.isCut ? .cut : .saved
    }

    /// 面对面「结束并保存」：屏幕马上清空，正在翻的最后一句翻完再存。
    func closeConversation(keepsText: Bool = false) {
        stopRecording()
        let hasLines = conversation != nil || hasUnsaved || !lastSentences.isEmpty
        let project = hasLines ? history?.reservePendingProject() : nil
        saveLeftovers(in: project)
        if let session = conversation {
            conversation = nil
            closing.append(session)
            session.close(project: project) { [weak self, weak session] in self?.closing.removeAll { $0 === session } }
        }
        missedError = nil
        isWaitingForService = false
        phase = .idle
        clearLines(keepsText: keepsText)
    }

    /// 单向翻译「结束并保存」：没跟着录音存的句子存成一条，屏幕清空。
    func closeSolo(keepsText: Bool = false) {
        stopListening()
        saveLeftovers(in: history?.reservePendingProject())
        clearLines(keepsText: keepsText)
    }

    /// 屏幕上还没存的都存下来，不管是哪种模式里说的：登录过期、重新登录以后主屏回到默认的模式，上面可能还是另一种模式的句子。
    /// 面对面和单向各存一条，进同一个项目。
    private func saveLeftovers(in project: HistoryStore.ReservedProject?) {
        for session in ended { session.saveUnsaved(in: project) }
        ended = []
        for line in lines {
            guard let turn = soloTurns[line.id], turn.isUnsaved(line) else { continue }
            turn.save(line, in: soloWhole, history: history, project: project)
        }
        // 刚开口、还没出字的也留着，等出了字再存。
        for last in lastSentences { last.keep(in: soloWhole, project: project) }
    }

    /// 换了账户：上一个人的句子不能留在屏幕上，也不能存进下一个人的存档。返回还没结算完的会话。
    @discardableResult
    func forget() -> [SessionSettlement] {
        stop()
        for session in closing { session.discard() }
        closing = []
        for last in lastSentences { last.discard() }
        clearLines()
        recordingOutcome = nil
        clearFailure()
        return unsettled
    }

    /// 收掉屏幕上的句子，没存的也不再留着。`keepsText`：存好了，字先留着，等切换动画淡完再收。
    func clearLines(keepsText: Bool = false) {
        ended = []
        soloTurns = [:]
        soloWhole = FaceToFaceSession.Archive()
        waitingID = nil
        if !keepsText { transcript = SubtitleTranscript() }
    }

    /// 有翻好了、却没跟着录音存进存档的句子。
    var hasUnsaved: Bool {
        !ended.isEmpty || conversation?.hasUnsaved == true || lines.contains { soloTurns[$0.id]?.isUnsaved($0) == true }
    }
    /// 上面这些有几句，退出登录会一起丢掉。还没翻好的不算。
    var unsavedCount: Int {
        ended.reduce(conversation?.unsavedCount ?? 0) { $0 + $1.unsavedCount } + lines.filter { soloTurns[$0.id]?.isUnsaved($0) == true }.count
    }
    /// 面对面还有话没翻完。
    var isTranslating: Bool { conversation?.hasPending == true }
    /// 刚说完、还没翻好的句子。
    var hasPending: Bool { conversation?.hasPending == true || lastSentences.contains(where: \.isUnsaved) }

    private func retire(_ session: FaceToFaceSession) {
        isTalkEnding = false
        if session.hasUnsaved { ended.append(session) }
        isWaitingForService = false
    }

    func setConversationInputVisible(_ visible: Bool) {
        // 系统不保证通话结束一定通知到，回到主屏时再试一次。
        if visible, pausedByInterruption { resume() }
        conversation?.setInputVisible(visible)
    }

    /// 换了语言。面对面提前换好授权，按下话筒时不用等；单向翻译正听着，就换一次会话接着听，没翻完的那句用新语言重翻。
    func setLanguages(source: String, target: String) {
        if let conversation { return conversation.setLanguages(source: source, target: target) }
        guard isActive, let current = soloLanguages, current != (source, target) else { return }
        soloLanguages = (source, target)
        if phase == .listening { changeLink() }
    }

    private func changeLink() {
        guard let linkedLanguages, let soloLanguages,
              linkedLanguages != soloLanguages || SubtitlesOnly.mustRelink(linked: linkedMode, speaks: SoloVoice.isOn()) else { return }
        if !reconnect(isForced: true), linkedAt == nil, !status.isPaused { relink() }
    }

    func setMicrophone(_ side: Side, pressed: Bool, source: String, target: String) {
        if let conversation {
            if pressed { conversation.press(side, source: source, target: target) }
            else { conversation.release(side) }
        } else if api == nil {
            // 截图和界面测试预览不打开真实麦克风。
            previewQuiet?.cancel()
            isTalkEnding = false
            self.side = side
            phase = pressed ? .listening : .idle
            if previewsTurns { previewTurn(side, pressed: pressed) }
        }
    }

    /// 短频快：按着不放，滑过去换另一方说。
    func turnMicrophone(to side: Side, source: String, target: String) {
        if let conversation {
            conversation.turn(to: side, source: source, target: target)
        } else if api == nil, phase == .listening, side != self.side {
            if previewsTurns { previewTurn(self.side, pressed: false) }
            self.side = side
            if previewsTurns { previewTurn(side, pressed: true) }
        }
    }

    /// 换到了短频快，那里没有锁：听完锁着的这一句就收。`keepLock`：又切回了讨论。
    func endLockSoon() {
        if let conversation { return conversation.endLockSoon() }
        guard api == nil, previewsTurns, phase == .listening else { return }
        previewQuiet?.cancel()
        isTalkEnding = true
        let side = self.side
        previewQuiet = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(min(DuoTalk.lastWords, Self.previewQuietSeconds)))) != nil, !Task.isCancelled else { return }
            self?.setMicrophone(side, pressed: false, source: "", target: "")
        }
    }

    func keepLock() {
        if let conversation { return conversation.keepLock() }
        guard isTalkEnding else { return }
        previewQuiet?.cancel()
        isTalkEnding = false
    }

    /// 锁住：松手也接着收，再点一下才结束。
    func lockMicrophone(_ side: Side) {
        if let conversation {
            conversation.lock(side)
        } else if api == nil, previewsTurns {
            // 预览里没有声音，当成一直没人说话。
            previewQuiet = Task { [weak self] in
                guard (try? await Task.sleep(for: .seconds(Self.previewQuietSeconds))) != nil, !Task.isCancelled else { return }
                self?.isTalkEnding = true
                guard (try? await Task.sleep(for: .seconds(TalkTurn.ending))) != nil, !Task.isCancelled else { return }
                self?.setMicrophone(side, pressed: false, source: "", target: "")
            }
        }
    }

    private var previewQuiet: Task<Void, Never>?
    /// 界面测试用 `-LTTalkQuiet 1` 缩短。
    private static var previewQuietSeconds: Double {
        let override = UserDefaults.standard.double(forKey: "LTTalkQuiet")
        return override > 0 ? override : TalkTurn.quiet
    }

    /// 单向翻译：打开麦克风。面对面的连接和音频由 FaceToFaceSession 独立处理。
    func start(source: String, target: String) async {
        guard !isActive, conversation == nil else { return }
        guard let api else { return previewListening() }
        // 上一段的最后一句还没等到：不等了，服务器同一时间只留一次会话。
        for last in lastSentences { last.end() }
        stageStarted = .now
        attempt += 1
        let attempt = self.attempt
        phase = .connecting
        side = .near
        transcript.beginSession()
        soloLanguages = (source, target)
        startRetry = TurnRetry()
        guard await AudioSessionSetup.requestMicrophone() else {
            if attempt == self.attempt {
                finish()
                phase = .failed(Self.microphoneDenied)
            }
            return
        }
        guard attempt == self.attempt else { return }
        limitConnecting()
        await openFirst(attempt)
    }

    /// 刚要开始就没连上：还没开始收音，换一次会话再试一次。
    private func retryStart(after delay: TimeInterval) {
        attempt += 1
        let attempt = self.attempt
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        releaseSession()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, attempt == self.attempt else { return }
            await openFirst(attempt)
        }
    }

    private func openFirst(_ attempt: Int) async {
        await waitForSettlement()
        guard attempt == self.attempt, let api, let (source, target) = soloLanguages else { return }
        linkedLanguages = (source, target)
        markStage("prepare")
        do {
            // 语言只用来按语言统计用量。
            let grant = try await api.createTranslationSession(installId: installId, sourceLanguage: source, targetLanguage: target)
            guard attempt == self.attempt else {
                endSession(grant)
                return
            }
            self.grant = grant
            markStage("create-grant")
            let request = api.translationSocketRequest(token: grant.token)
            let socket = URLSession.shared.webSocketTask(with: request)
            self.socket = socket
            socket.resume()
            linkedMode = Self.subtitlesOnly.mode(speaks: SoloVoice.isOn())
            let start = StartMessage(sessionId: grant.sessionId, sourceLanguage: source, targetLanguage: target,
                                     userId: grant.userId, installId: grant.installId, mode: linkedMode)
            try await socket.send(.string(start.jsonString()))
            guard attempt == self.attempt else {
                // 发 start 期间取消了：grant 已经由 stop() → finish() 取走并 /end，这里只确保连接关掉。
                socket.cancel(with: .normalClosure, reason: nil)
                return
            }
            markStage("socket-start")
            receive()
        } catch {
            guard attempt == self.attempt else { return }
            fail(error)
        }
    }

    /// 一直连不上也有个头，和面对面一样 20 秒。
    private func limitConnecting() {
        connectLimit?.cancel()
        connectLimit = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(20))) != nil, !Task.isCancelled, let self, phase == .connecting else { return }
            fail(URLError(.timedOut))
        }
    }

    /// 上一次会话还没结算完就申请新的，会把别的设备挤下线。最多等 2 秒，不耽误开始。
    private func waitForSettlement() async {
        let deadline = Date().addingTimeInterval(2)
        while !unsettled.isEmpty, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// 单向翻译：关掉麦克风。录音一起停、存好；正在翻的最后一句最多再等 5 秒（2026-12-26 Ralph 定）。
    func stopListening() {
        let archive = soloArchive
        let isWaiting = waitingID != nil
        stopRecording()
        waitingID = nil
        previewTalk?.cancel()
        previewTalk = nil
        guard api != nil else {
            if isActive { phase = .idle }
            return
        }
        guard isActive else { return }
        capture.stop()
        handOverLastSentence(archive, isWaiting: isWaiting)
        stop()
    }

    /// 正在翻的最后一句交给 `LastSentence` 等着，这边照常停下。断着线时没什么可等。
    private func handOverLastSentence(_ archive: FaceToFaceSession.Archive?, isWaiting: Bool) {
        guard phase == .listening, linkedAt != nil, let socket, let grant, let languages = soloLanguages,
              let usage = currentUsage() else { return }
        finishStream()
        let last = LastSentence(socket: socket, source: languages.source, target: languages.target, transcript: transcript,
                                turns: soloTurns, isWaiting: isWaiting, archive: archive, history: history)
        let whole = soloWhole
        last.onUpdate = { [weak self] last in
            // 屏幕上还是这一段才更新；已经清掉、或者开始了新的一段就只存不显示。
            guard let self, !isActive, conversation == nil, soloWhole == whole else { return }
            transcript = last.transcript
            soloTurns = last.turns
        }
        last.onEnd = { [weak self, weak last] extra in
            guard let last else { return }
            guard let self else { return last.release() }
            let characters = usage.characters + extra
            lastSentences.removeAll { $0 === last }
            settle(SessionSettlement(sessionId: grant.sessionId, audioSeconds: usage.seconds, characters: characters)) { last.release() }
        }
        lastSentences.append(last)
        self.socket = nil
        self.grant = nil
    }

    /// 来电话时先停一下：停止收音、不再推音频；会话保留，不发 finish、不调 /end。
    /// 后端会话不支持暂停 / 恢复，所以只在 App 端停麦克风。正在播的译文照常播完。
    private func pause() {
        guard phase == .listening, status.pause(at: Date()) else { return }
        stopReopening()
        capture.stop()
        audio.flush()
        sendQueued()
    }

    /// 继续：在同一个会话上重新开麦克风。没开成就照 `plan` 再试。
    private func resume(_ plan: ReopenPlan = ReopenPlan()) {
        // 试完这一次再放手。
        let hold = reopenHold
        reopenHold = nil
        defer { hold?.release() }
        stopReopening()
        guard phase == .listening, status.isPaused else { return }
        do {
            // 来过电话的话，音频会话已经被系统关掉，要重新打开。
            try AudioSessionSetup.activate()
            try capture.start()
            status.resume(at: Date())
            pausedByInterruption = false
            isInterrupted = false
            // 暂停的时候断了，或者还没接上：现在重新接。
            if linkedAt == nil { relink() }
        } catch {
            capture.stop()
            reopenLater(after: error, plan)
        }
    }

    /// 刚挂电话、刚插拔耳机时，话筒常常要过一会儿才开得了。
    private func reopenLater(after error: Error, _ plan: ReopenPlan = ReopenPlan()) {
        var plan = plan
        let inBackground = UIApplication.shared.applicationState == .background
        switch plan.next(isTaken: isInterrupted || AudioSessionSetup.isTaken(error), inBackground: inBackground) {
        case .retry(let delay):
            if inBackground, reopenHold == nil { reopenHold = BackgroundHold { [weak self] in self?.reopenHold = nil } }
            reopening = Task { [weak self, plan] in
                guard (try? await Task.sleep(for: .seconds(delay))) != nil, !Task.isCancelled, let self else { return }
                resume(plan)
            }
        case .wait:
            // 电话还没挂断，或者还在后台：留在「已暂停」，不结束这一段，回到主屏时再试。
            break
        case .fail:
            fail(error)
        }
    }

    private func stopReopening() {
        reopening?.cancel()
        reopening = nil
        reopenHold?.release()
        reopenHold = nil
    }

    /// 单向翻译时来电话、闹钟响：先暂停（不计用量），结束后自己接着收。插拔耳机会让收音引擎停下，换上新的输入格式重开。
    private func watchAudio() {
        stopWatchingAudio()
        let center = NotificationCenter.default
        audioObservers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
                MainActor.assumeIsolated {
                    self?.interruptionChanged(began: raw == AVAudioSession.InterruptionType.began.rawValue)
                }
            },
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: capture.engine, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.restartCapture() }
            },
        ]
    }

    private func stopWatchingAudio() {
        audioObservers.forEach(NotificationCenter.default.removeObserver)
        audioObservers = []
        pausedByInterruption = false
        isInterrupted = false
        stopReopening()
    }

    private func interruptionChanged(began: Bool) {
        isInterrupted = began
        if began {
            stopReopening()
            guard phase == .listening else { return }
            // 没念完的译文不会再有「念完了」的回调，不清掉就一直不收音。
            player.stop()
            guard !status.isPaused else { return }
            pause()
            pausedByInterruption = true
        } else if pausedByInterruption {
            resume()
        }
    }

    private func restartCapture() {
        guard phase == .listening, !status.isPaused, !capture.engine.isRunning else { return }
        capture.stop()
        do {
            try capture.start()
        } catch {
            pause()
            pausedByInterruption = true
            reopenLater(after: error)
        }
    }

    /// 用户看过失败提示，收掉胶囊。
    func clearFailure() {
        if case .failed = phase { phase = .idle }
    }

    private func finishStream() {
        audio.flush()
        catchingUp = nil
        sendQueued()
        socket?.send(.string(AgentProtocol.finishMessage)) { _ in }
    }

    func stop() {
        stopRecording()
        if let conversation {
            conversation.stop()
            retire(conversation)
            self.conversation = nil
            missedError = nil
            phase = .idle
            return
        }
        guard isActive || grant != nil else { return }
        finishStream()
        finish()
    }

    // MARK: - 私有

    private func receive() {
        guard let socket else { return }
        let attempt = self.attempt
        socket.receive { [weak self] result in
            Task { @MainActor in
                if let last = self?.lastSentences.first(where: { $0.socket === socket }) { return last.take(result) }
                guard let self, self.attempt == attempt, self.socket === socket else { return }
                self.lastSign = Date()
                switch result {
                case .failure(let error):
                    if self.isActive, !self.reconnect() { self.fail(error) }
                case .success(.string(let text)):
                    self.handle(text)
                    self.receive()
                case .success(.data(let data)):
                    self.player.enqueue(data, speaker: nil)
                    self.receive()
                case .success:
                    self.receive()
                }
            }
        }
    }

    // MARK: - 断线重连（单向翻译）

    /// 听讲座、开会时换了网络、信号断了一下，不用重新开始：收音、录音、计时都不停，断着的这段先存着。
    /// 接上后从还没译完的那句重发。20 秒还接不上才算失败。刚接上不到 10 秒又断的不再试，免得一直来回。
    /// `noticeAfter`：过多久还没接上才提示「正在连接」。`isForced`：不是断了，是自己要换一次（换了语言）。
    private func reconnect(noticeAfter: Double = 0.8, isForced: Bool = false) -> Bool {
        guard phase == .listening, let linkedAt, isForced || Date().timeIntervalSince(linkedAt) > 10 else { return false }
        // 断掉的那次会话算到这里，后面的算在新会话上。取用量要在 `linkedAt` 清掉之前。
        if let grant, let usage = currentUsage() {
            cutSession = (grant, usage)
            counted.seconds += usage.seconds
            counted.characters += usage.characters
        }
        grant = nil
        self.linkedAt = nil
        catchingUp = nil
        watching?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        audio.rewind()
        // 暂停着就先不接，点继续再接。
        if !status.isPaused { relink(noticeAfter: noticeAfter) }
        return true
    }

    /// 网络断了一半时，收发都不报错，也什么都不来。连着时每 5 秒问一声，
    /// 12 秒既没有回音也没有消息，就当断线接回来。没人说话、外放时没在送声音，回音照样有，不会误判。
    private func watchLink() {
        watching?.cancel()
        guard let socket else { return }
        lastSign = Date()
        watching = Task { [weak self] in
            var looked = Date()
            var ticks = 0
            while (try? await Task.sleep(for: .seconds(1))) != nil {
                guard let self, self.socket === socket, linkedAt != nil else { return }
                let now = Date()
                // 刚才被系统挂起过，或者正在补发攒下的声音、回音排在后面：不算没回音。
                if now.timeIntervalSince(looked) > 3 || catchingUp != nil { lastSign = now }
                looked = now
                if now.timeIntervalSince(lastSign) > 12 {
                    if !reconnect() { fail(URLError(.timedOut)) }
                    return
                }
                ticks += 1
                guard ticks % 5 == 0 else { continue }
                socket.sendPing { [weak self] error in
                    guard error == nil else { return }
                    Task { @MainActor in
                        guard let self, self.socket === socket else { return }
                        self.lastSign = Date()
                    }
                }
            }
        }
    }

    /// 快到期、或者连接快用满 1 小时：趁没人说话、译文也念完了，换一次新的，听的人察觉不到。
    /// 一直没有停顿就等服务端断开，由 `handle` 接着换。
    private func renewBeforeExpiry() {
        guard let wait = grant?.renewalDelay(at: Date()), let socket else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            while let self, self.socket === socket, linkedAt != nil {
                if isQuiet { _ = reconnect(noticeAfter: 3); return }
                try? await Task.sleep(for: .seconds(0.25))
            }
        }
    }

    private var isQuiet: Bool {
        !muted && !player.isPlaying && catchingUp == nil && Date().timeIntervalSince(lastHeard) > 1.2
            && transcript.lines.last.map { $0.completedAt != nil } != false
    }

    private func relink(noticeAfter: Double = 0.8) {
        outage += 1
        refusal = nil
        let outage = self.outage
        Task {
            // 断线和面对面一样，过了 0.8 秒才提示「正在连接」；到期换会话多等一会儿。
            try? await Task.sleep(for: .seconds(noticeAfter))
            guard outage == self.outage, linkedAt == nil else { return }
            isWaitingForService = true
        }
        Task {
            try? await Task.sleep(for: .seconds(20))
            guard outage == self.outage, linkedAt == nil else { return }
            guard status.isPaused else {
                guard let refusal else { return fail(URLError(.timedOut)) }
                finish()
                phase = .failed(refusal)
                return
            }
            // 等的时候来了电话或者点了暂停：存下的声音留着，继续时再接。
            dropLink()
            releaseSession()
        }
        tryLink(after: 0.3)
    }

    private func isLinking(_ ticket: Int) -> Bool { ticket == linkTry && linkedAt == nil }

    /// 接一次。失败了、或者 8 秒没动静，就放下这次重新来；申请到一半的会话回来后自己结束。
    private func tryLink(after delay: Double) {
        linkTry += 1
        let ticket = linkTry
        linking?.cancel(with: .normalClosure, reason: nil)
        linking = nil
        releaseSession()
        Task {
            try? await Task.sleep(for: .seconds(delay + 8))
            if isLinking(ticket) { tryLink(after: 0.2) }
        }
        Task {
            try? await Task.sleep(for: .seconds(delay))
            guard isLinking(ticket) else { return }
            do {
                try await openLink(ticket)
            } catch {
                guard isLinking(ticket) else { return }
                // 登录失效、没有时长：再试也一样。
                if let status = (error as? CloudAPIError)?.statusCode, (400..<500).contains(status), status != 408, status != 429 {
                    return fail(error)
                }
                // 人太多：隔几秒再问，别催得太紧，也别和别人同时来。
                if let error = error as? AgentProtocolError, AgentProtocol.isBusy(code: error.description) {
                    return tryLink(after: .random(in: 3...5))
                }
                // 没连上翻译引擎：之前连得上，说明没配错，接着试；一直不行就照它的话提示。
                if !AgentProtocol.isConnectFailure(code: (error as? AgentProtocolError)?.description ?? "") { refusal = nil }
                tryLink(after: min(2, delay * 2))
            }
        }
    }

    private func openLink(_ ticket: Int) async throws {
        guard let api, let languages = soloLanguages else { return }
        if let cut = cutSession {
            do {
                try await api.settleSession(cut.grant.sessionId, audioSeconds: cut.usage.seconds, characters: cut.usage.characters)
            } catch is CloudAPIError {
                // 连得上、只是没报成：放到后台再报，不耽误接回来。
                endSession(cut.grant, reporting: cut.usage)
            }
            guard isLinking(ticket) else { return }
            cutSession = nil
        }
        linkedLanguages = languages
        let fresh = try await api.createTranslationSession(installId: installId, sourceLanguage: languages.source,
                                                           targetLanguage: languages.target)
        guard isLinking(ticket) else { return endSession(fresh) }
        grant = fresh
        let socket = URLSession.shared.webSocketTask(with: api.translationSocketRequest(token: fresh.token))
        linking = socket
        socket.resume()
        linkedMode = Self.subtitlesOnly.mode(speaks: SoloVoice.isOn())
        let start = StartMessage(sessionId: fresh.sessionId, sourceLanguage: languages.source, targetLanguage: languages.target,
                                 userId: fresh.userId, installId: fresh.installId, mode: linkedMode)
        try await socket.send(.string(start.jsonString()))
        while true {
            let message = try await socket.receive()
            guard isLinking(ticket) else { return }
            guard case .string(let text) = message, let event = try? AgentProtocol.parse(text) else { continue }
            switch event {
            case .ready: return linked(socket)
            // 服务端明确拒绝：和平时一样提示，不再试。
            // 上游还没缓过来：和没接上一样再试，20 秒到了才算失败。
            case .error(let code, let message) where AgentProtocol.isUpstreamDrop(code: code, message: message):
                if AgentProtocol.isConnectFailure(code: code) { refusal = AgentProtocol.errorText(code: code, message: message) }
                throw AgentProtocolError(code)
            case .error(let code, let message) where AgentProtocol.isBusy(code: code):
                refusal = AgentProtocol.errorText(code: code, message: message)
                throw AgentProtocolError(code)
            // 后端还不认「只要字幕」：马上照原来的要法再接，存着的声音不动。
            case .error(let code, _) where Self.subtitlesOnly.fallsBack(from: linkedMode, code: code):
                return tryLink(after: 0)
            case .error, .sessionTerminated: return handle(text)
            default: break
            }
        }
    }

    private func linked(_ socket: URLSessionWebSocketTask) {
        linking = nil
        self.socket = socket
        linkedAt = Date()
        isWaitingForService = false
        transcript.restartSession()
        catchingUp = socket
        receive()
        renewBeforeExpiry()
        watchLink()
        Task {
            // 按约四倍速度补发，避免一次灌满网关的队列；补发时新收到的排在后面。
            while catchingUp === socket {
                guard let packet = audio.nextPacket() else {
                    catchingUp = nil
                    return
                }
                socket.send(.data(packet)) { _ in }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    /// 不再接了。存下的声音留着，`teardown()` 才清。
    private func dropLink() {
        outage += 1
        linkTry += 1
        linkedAt = nil
        catchingUp = nil
        watching?.cancel()
        watching = nil
        linking?.cancel(with: .normalClosure, reason: nil)
        linking = nil
        isWaitingForService = false
    }

    private func handle(_ text: String) {
        let event: AgentEvent
        do { event = try AgentProtocol.parse(text) } catch { return }
        switch event {
        case .ready:
            markStage("waiting-ready")
            beginCapture()
        case .finished:
            finish()
        case .ttsSegment:
            // 要不要停下收音看声音是不是真的在外放，见 `muted`。
            lastHeard = Date()
        case .subtitle(let kind, let text, let segmentId, _):
            lastHeard = Date()
            // 没有新东西就不写回，不然整个主屏跟着重算一遍。
            var next = transcript
            if let update = next.apply(kind: kind, text: text, segmentId: segmentId, side: side) {
                transcript = next
                characters += update.characterDelta
                if update.line.completedAt != nil {
                    audio.completed(update.line.id)
                } else if update.line.isSourceFinal {
                    audio.heard(update.line.id)
                }
                if waitingID != nil { waitingID = nil }
                keep(update.line)
            }
        case .sessionTerminated(let reason):
            // 到期了：换一次新的接着翻，和断线一样，用户不用管。方案真的到期时，申请新的会被拒绝，照那时的提示。
            if reason == .ended, let grant, grant.hasExpired(at: Date()), reconnect(noticeAfter: 3) { return }
            // 服务端结束了会话（暂停中也可能收到）：照样上报已收音的时长，并 /end 一次。
            // 用量要在 teardown() 清掉计时和字数之前取。
            let usage = currentUsage()
            phase = .failed(reason.userMessage)
            teardown()
            releaseSession(reporting: usage)
        case .error(let code, let message):
            // 后端还不认「只要字幕」：还没开始收音，照原来的要法再连一次，不提示。
            if phase == .connecting, Self.subtitlesOnly.fallsBack(from: linkedMode, code: code) { return retryStart(after: 0) }
            // 上游自己断开了：和断线一样接回来，用户不用管。刚接上又断的照常提示。
            if AgentProtocol.isUpstreamDrop(code: code, message: message), reconnect() { return }
            if phase == .connecting, AgentProtocol.isConnectFailure(code: code), let delay = startRetry.next(.dropped, at: Date()) {
                return retryStart(after: delay)
            }
            // 例如 INVALID_START：会话已在 Cloud 建好，也要 /end 释放名额。
            finish()
            phase = .failed(AgentProtocol.errorText(code: code, message: message))
        case .detectedLanguage:
            break
        }
    }

    /// 正在录音时说的句子，原文和译文都定稿后写进那一段录音的存档。服务端修订有片段号的行时覆盖同一条记录。
    private func keep(_ line: Line) {
        guard let languages = soloLanguages else { return }
        var turn = soloTurns[line.id] ?? SoloTurn(source: languages.source, target: languages.target)
        turn.follow(line, recording: soloArchive)
        soloTurns[line.id] = turn
        if let archive = turn.archive { turn.save(line, in: archive, history: history) }
    }

    /// 上一句翻完以后又有人开口：先占一行，字来了就写在这一行里。4 秒没再听到、字也没来就撤掉。
    private func listen(_ samples: [Int16]) {
        ear.beginSegment()
        _ = ear.feed(samples, timeLeft: nil)
        if ear.hasSpeech {
            heardAt = Date()
            guard waitingID == nil, lines.last.map({ $0.completedAt != nil }) != false else { return }
            let id = UUID()
            transcript.nextLineID = id
            waitingID = id
        } else if waitingID != nil, Date().timeIntervalSince(heardAt) > 4 {
            waitingID = nil
        }
    }

    private func beginCapture() {
        do {
            try AudioSessionSetup.activate()
            let turn = attempt
            capture.onSamples = { [weak self, recorder] samples in
                recorder.append(samples)
                Task { @MainActor in
                    guard let self, self.attempt == turn else { return }
                    self.push(samples)
                }
            }
            try capture.start()
            status.begin(at: Date())
            linkedAt = Date()
            connectLimit?.cancel()
            renewBeforeExpiry()
            watchLink()
            counted = Usage(seconds: 0, characters: 0)
            watchAudio()
            markStage("audio")
            phase = .listening
            // 连着的时候换过语言。
            changeLink()
        } catch {
            fail(error)
        }
    }

    /// 只管送去翻译；录音在收音线程里已经先写下了，外放时也不断。
    private func push(_ samples: [Int16]) {
        guard phase == .listening, !muted, !status.isPaused else { return }
        listen(samples)
        do { try audio.append(samples) } catch { return fail(URLError(.timedOut)) }
        sendQueued()
    }

    /// 断着、正在接、正在补发的时候只排队。
    private func sendQueued() {
        guard linkedAt != nil, catchingUp == nil, let socket else { return }
        while let packet = audio.nextPacket() { socket.send(.data(packet)) { _ in } }
    }

    private func finish() {
        // 用量要在 teardown() 清掉计时和字数之前取。
        let usage = currentUsage()
        teardown()
        phase = .idle
        releaseSession(reporting: usage)
    }

    /// nil：断着，这时手上就算有新会话也还没翻译过，不能把等的时间算给它。
    private func currentUsage() -> Usage? {
        if phase == .listening, linkedAt == nil { return nil }
        return Usage(seconds: max(0, status.activeSeconds(at: Date()) - counted.seconds),
                     characters: max(0, characters - counted.characters))
    }

    /// 取走 grant 再结束 Cloud 会话：同一个会话只 /end 一次（正常结束、失败、出错、被服务端结束哪条先到算哪条）。
    /// 失败时也要调，免得失败的会话占着名额到令牌过期（约 5 分钟）。没建成会话（grant 为 nil）就什么都不做。
    private func releaseSession(reporting usage: Usage? = nil) {
        guard let grant else { return }
        self.grant = nil
        endSession(grant, reporting: usage)
    }

    /// 后台先上报用量（给了的话）再 /end，没网时会再试几次。
    private func endSession(_ grant: TranslationSessionGrant, reporting usage: Usage? = nil) {
        settle(SessionSettlement(sessionId: grant.sessionId, audioSeconds: usage?.seconds, characters: usage?.characters ?? 0))
    }

    @discardableResult
    private func settle(_ session: SessionSettlement, then done: (() -> Void)? = nil) -> Task<Void, Never>? {
        guard let api else {
            done?()
            return nil
        }
        unsettled.append(session)
        return Task { [weak self] in
            await api.closeSession(session.sessionId, audioSeconds: session.audioSeconds, characters: session.characters)
            self?.unsettled.removeAll { $0.sessionId == session.sessionId }
            done?()
        }
    }

    private func teardown() {
        // 正在连接的那次 start() 回来后看到号变了，就不会再接着连。
        attempt += 1
        connectLimit?.cancel()
        connectLimit = nil
        dropLink()
        if let cut = cutSession {
            cutSession = nil
            endSession(cut.grant, reporting: cut.usage)
        }
        stopWatchingAudio()
        capture.stop()
        stopRecording()
        waitingID = nil
        player.stop()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        audio = LiveAudioBuffer()
        AudioSessionSetup.deactivate()
        status.end()
        characters = 0
        counted = Usage(seconds: 0, characters: 0)
    }

    private func fail(_ error: Error) {
        finish()
        phase = .failed(AppModel.describe(error))
    }
}

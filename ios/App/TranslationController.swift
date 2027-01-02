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
    /// 正在念译文的是屏幕上哪几句。一人一只耳机时两边可以同时在念。
    @Published private(set) var voicedLines: Set<UUID> = []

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
    /// 单向翻译正在录音：说的句子马上存进这一条。
    private var soloArchive: FaceToFaceSession.Archive?
    /// 屏幕上这一段存成的那一条，录音是里面的分段（2026-12-30 Ralph：一段对话只存一条记录）。
    private var soloWhole = FaceToFaceSession.Archive()
    private var faceWhole = FaceToFaceSession.Archive()
    /// 屏幕上的字还在、但换了语言分出去的那几条：晚到的译文还要补到屏幕上。
    private var splitRecords: Set<String> = []
    /// 这一段是用哪两种语言说的。
    private var spoken: Set<String>?
    /// 屏幕上是点回来接着翻的哪条旧记录：新句子、录音都存进它，不另起一条。
    private var continued: ResumedTalk?
    var continuedID: String? { continued?.id }
    /// 主屏上选着的两种语言。
    private var chosen: (source: String, target: String)?
    /// 这次打开 App 以后，每条是什么时候离开的。
    private var leftAt: [String: Date] = [:]
    /// 单向翻译关了麦克风，还在等最后一句的。
    private var lastSentences: [LastSentence] = [] {
        didSet { if isFinishing == lastSentences.isEmpty { isFinishing = !lastSentences.isEmpty } }
    }
    /// 听有没有人在说，和最近一次听到的时间。
    private var ear = TalkPace()
    private var heardAt = Date.distantPast
    private var socket: URLSessionWebSocketTask?
    private var grant: TranslationSessionGrant?
    /// 单向翻译的话筒，和面对面是同一套，听着的时候才有。整段都算一轮，一直收。
    private var microphone: ConversationMicrophone?
    private var microphoneTurn = UUID()
    private var audioObservers: [NSObjectProtocol] = []
    /// 是电话、闹钟让它暂停的，不是用户按的。
    private var pausedByInterruption = false
    /// 电话、闹钟正占着话筒。系统不保证结束时一定通知到。
    private var isInterrupted = false {
        didSet {
            guard oldValue, !isInterrupted, EchoFix.dropsLateSpeech else { return }
            // 占着的时候文字可能还在来：这些也算旧的。
            speechCut.mark(transcript.lines)
            player.isBlocked = false
        }
    }
    /// 念到一半被打断过（来电话、插拔耳机）：断掉的不补念。
    private var speechCut = SpeechCut()
    /// 说到一半来电话、又切走了：留几秒等那半句翻完。
    private var cutHold: BackgroundHold?
    /// 重新开收音没开成，等着再试。
    private var reopening: Task<Void, Never>?
    /// 锁着屏、在别的 App 里时，也把这几次试完。
    private var reopenHold: BackgroundHold?
    /// 正在重新开收音：没开成时接着照它试。
    private var resuming: ReopenPlan?
    /// 还没结算完的会话。下一次开始前先等它们，退出登录时用旧令牌结掉。
    private var unsettled: [SessionSettlement] = []
    private let player = TTSPlayer()
    /// 连没连耳机、怎么戴：胶囊看这里。
    private(set) lazy var headphones = HeadphoneStage(player: player)
    private var conversation: FaceToFaceSession?
    /// 有人正按着话筒说话时，前一句翻译失败了：先记着，松手再提示，不然那一句就无声无息地没了。
    private var missedError: String?
    /// 上面那句什么时候提示出来的。一松手马上又有人按下，提示一闪就被盖掉，等于没说：再记着，下次停下来补说。
    private var missedShown: (message: String, at: Date)?
    /// 提示亮了这么久就算看到了。
    private static let missedGlance: TimeInterval = 1
    /// 已经结束、但还有句子没存的对话；这一段结束时才写进存档。
    private var ended: [FaceToFaceSession] = []
    /// 这一段结束了，还在等最后一句的。
    private var closing: [FaceToFaceSession] = []
    /// 截图用：没有真的对话，但主屏要停在对话中。
    private var previewsConversation = false
    var hasConversation: Bool { conversation != nil || previewsConversation }
    /// 单向翻译要发的声音；译文定稿前都留着，断线后重发。
    private var audio = LiveAudioBuffer()
    /// 单向翻译断线以后自己接回来，见 `reconnect()`。
    /// 这次连上翻译服务的时间；断着时是 nil。
    private var linkedAt: Date?
    /// 只在「正在连接」时看着有没有切走。
    private var leavingObservers: [NSObjectProtocol] = []
    private var connectsOnReturn = false
    /// 正在接的那条新连接。
    private var linking: URLSessionWebSocketTask?
    /// 刚接上、正在补发的那条连接；补完是 nil。
    private var catchingUp: URLSessionWebSocketTask?
    /// 断掉的那次会话，还没结算。先结束它再申请新的，不然服务器会把同一账户的另一台设备挤下线。
    private var cutSession: (grant: TranslationSessionGrant, usage: Usage)?
    /// 隔多久接一次、接到什么时候为止。接上没几秒又断的，接着原来的间隔往下拉。
    private var pace = RelinkPace(at: .distantPast)
    /// 没在录音，刚接上不到 10 秒又断：接上又断、再接上又断，都从第一次算起。
    private var shortLinks = ShortLinks()
    /// 刚接上又断的那个原因：到点了还没接上，照它提示。
    private var shortReason: String?
    /// 断网太久丢掉的声音有几包：没翻过，用量里扣掉。
    private var skippedPackets = 0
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
    /// 外放译文、又没有回声消除时不往上推音频，避免把自己的播报再翻一遍。消着回声、戴耳机时照常。都由 `player` 看着。
    private var muted: Bool { player.echoes }

    /// 设置里刚关掉「单向翻译念出译文」：正在念的马上停，接着听。
    /// 刚打开：这条连接只要了字幕的话不会有声音，换一条接着听，没翻完的那句重发。
    func soloVoiceChanged(speaks: Bool) {
        microphone?.speaks = speaks
        if !speaks {
            // 念到一半关掉，很快又打开：不从半句接着念。
            if player.isPlaying { speechCut.mark(transcript.lines) }
            player.hushSolo()
        } else if phase == .listening { changeLink() }
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 没连服务器，收到的声音没处送，攒满了会当成断线。
    private var dropsSamples = false

    /// 测试来电话用（见 `CallCheck`）：当作单向翻译正听着，真的开话筒、走真的来电处理，只是不连服务器。
    func listenForTest() async -> TTSPlayer {
        dropsSamples = true
        beginCapture()
        for _ in 0..<100 where phase != .listening { try? await Task.sleep(for: .seconds(0.1)) }
        return player
    }
    /// 送去翻译的声音有多少，和现在是不是停着不送。
    private(set) var heardForTest = 0
    var isDeafForTest: Bool { muted }
    /// 测试断网用（见 `LinkCheck`）：当作连了 `seconds` 秒以后断了，断线和平时走同一条路。
    func cutForTest(after seconds: TimeInterval) {
        soloLanguages = ("zh", "en")
        linkedAt = Date().addingTimeInterval(-seconds)
        if !reconnect() { fail(URLError(.networkConnectionLost)) }
    }
    var triesForTest: Int { linkTry }
    /// 当作连了 `seconds` 秒以后，翻译服务报了这个错。
    func errorForTest(_ code: String, after seconds: TimeInterval) {
        soloLanguages = ("zh", "en")
        linkedAt = Date().addingTimeInterval(-seconds)
        handle(#"{"type":"error","code":"\#(code)","message":""}"#)
    }
    func textForTest(_ text: String) { handle(#"{"type":"translation_final","message":"\#(text)"}"#) }
    func halfForTest(_ text: String) { handle(#"{"type":"source_partial","message":"\#(text)"}"#) }
    /// 说完、翻好的一句。
    func sentenceForTest(_ text: String) {
        soloLanguages = ("zh", "en")
        for kind in ["source_final", "translation_final"] { handle(#"{"type":"\#(kind)","message":"\#(text)"}"#) }
    }
    /// 当作开口说这两种语言（见 `LateCheck`）。
    func speakForTest(_ source: String, _ target: String) {
        chosen = (source, target)
        splitIfChanged()
    }
    /// 当作关了麦，最后一句交给 `LastSentence` 等着，和平时走同一条路，只是不连服务器。
    func lastForTest() -> LastSentence {
        let last = LastSentence(socket: URLSession.shared.webSocketTask(with: URL(string: "ws://127.0.0.1:9")!), source: "zh", target: "en",
                                transcript: transcript, turns: soloTurns, isWaiting: false, archive: nil, history: history)
        last.onEnd = { [weak self, weak last] _ in
            self?.lastSentences.removeAll { $0 === last }
            last?.release()
        }
        follow(last)
        return last
    }
    /// 当作开始了一段面对面，不连服务器。
    func talkForTest() -> FaceToFaceSession? {
        let session = openConversation(source: "zh", target: "en")
        session?.openForTest()
        return session
    }
    var queuedForTest: Int { audio.queuedCount }
    /// 当作话筒收到了这一段，只写进录音（见 `FullCheck`）。
    func recordForTest(_ samples: [Int16]) { recorder.append(samples) }
    func voiceForTest(_ data: Data) { speak(data) }
    #endif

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
        player.onVoice = { [weak self] in self?.voicedLines = $0 }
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
            session.write(to: faceWhole, isContinued: false)
            session.leaveForTest(faceLines)
            retire(session)
        }
        transcript = SubtitleTranscript(lines: soloLines + faceLines)
        keepUnsaved()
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
        if voices { controller.voicedLines = Set(controller.transcript.lines.last { $0.completedAt != nil }.map { [$0.id] } ?? []) }
        return controller
    }

    /// 单向翻译的截图：`count` 句，句子和画板一样。`grows` 是最新一句慢慢变长到高过一屏，`waits` 是下一句刚开口。
    static func soloPreview(count: Int, talking: Bool = false, recording: Bool = false, long: Int? = nil,
                            grows: Bool = false, waits: Bool = false, words: Bool = false) -> TranslationController {
        let controller = TranslationController(api: nil, installId: "preview")
        let now = Date()
        // 四种文字断行各看一次：译文语言由 `-LTLanguage` 定。
        let asked = ProcessInfo.processInfo.arguments.drop { $0 != "-LTLanguage" }.dropFirst().first ?? "en"
        controller.transcript = SubtitleTranscript(lines: (0..<count).map { index in
            let all = count > 12 ? boardLines.count : 12
            var (_, near, far) = boardLines[all - 1 - index % all]
            if let long, index == count - 1 - long { (near, far) = (longSentence.near, longSentence.far) }
            if words, index == count - 1, let long = wordy[asked] { (near, far) = (wordySource, long) }
            return Line(source: near, translation: far, completedAt: now)
        })
        if talking { controller.phase = .listening }
        if recording { controller.startRecording(.solo) }
        if waits { controller.waitingID = UUID() }
        if grows { controller.previewGrowth() }
        return controller
    }

    /// 一句三四行的话，四种文字各一份，看断行用。
    private static let wordySource = "我想把回程的机票改到下周五，另外麻烦您看一下靠窗的座位还有没有。"
    private static let wordy = [
        "en": "I would like to change my return flight to next Friday, and could you also check whether a window seat is still free?",
        "zh": "我想把回程的机票改到下周五，另外麻烦您看一下靠窗的座位还有没有，没有的话走道也可以，谢谢。",
        "ar": "أود تغيير رحلة العودة إلى يوم الجمعة القادم، رقم الحجز هو LT 4821، وهل لا يزال المقعد بجانب النافذة متاحًا؟",
        "th": "ฉันอยากเปลี่ยนเที่ยวบินขากลับเป็นวันศุกร์หน้า และช่วยตรวจสอบให้หน่อยได้ไหมว่าที่นั่งริมหน้าต่างยังว่างอยู่หรือเปล่า",
    ]

    /// 预览没有麦克风：打开以后停一会儿就来一句，界面测试用。
    private func previewListening() {
        phase = .listening
        previewTalk = Task { [weak self] in
            var index = 0
            // 界面测试用 `-LTFeed 6`：来满这么多句就不再来，话筒还开着。
            let most = UserDefaults.standard.integer(forKey: "LTFeed")
            while most == 0 || index < most {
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

    /// 点回一条旧记录：屏幕换成它的句子，停在最后一句，话筒不开。前面那段要先存好。
    /// 返回要不要画「New」：离开不到五分钟又点回来的不画。
    @discardableResult
    func continueTalk(_ talk: ResumedTalk) -> Bool {
        let showsMark = NewMark.shows(leftAt: leftAt[talk.id], lastAt: talk.lastAt, now: Date())
        clearLines()
        clearFailure()
        continued = talk
        soloWhole = .init(id: talk.id, startedAt: talk.startedAt)
        faceWhole = soloWhole
        spoken = [talk.source, talk.target]
        history?.continueWriting(to: talk.id)
        transcript = SubtitleTranscript(lines: talk.lines)
        return showsMark
    }

    /// 换了语言：说过的存进原来那条，从这里起另起一条，录音也另开一段。字还留在屏幕上。
    /// 转盘拨过去又拨回来不算，真的开口、开始录音时才看。两种语言对调也不算。
    private func splitIfChanged() {
        guard let chosen else { return }
        let now: Set = [chosen.source, chosen.target]
        let before = spoken
        spoken = now
        guard let before, before != now, !lines.isEmpty || recordingSince != nil else { return }
        let kind = recordingSince == nil ? nil : history?.liveTake?.kind
        if kind != nil {
            stopRecording()
            recordingOutcome = nil
        }
        let place = soloPlace
        splitRecords.insert(place.id)
        saveLeftovers(in: nil)
        for id in Array(soloTurns.keys) where soloTurns[id]?.archive == nil { soloTurns[id]?.settle(in: place) }
        for id in ongoingRecords { leftAt[id] = Date() }
        soloWhole = .init()
        faceWhole = .init()
        conversation?.beginAnotherRecord(faceWhole)
        continued = nil
        history?.stopWriting()
        keepUnsaved()
        if let kind { startRecording(kind) }
    }

    func beginConversation(source: String, target: String) {
        openConversation(source: source, target: target)?.prepare(source: source, target: target)
    }

    private func openConversation(source: String, target: String) -> FaceToFaceSession? {
        guard !isActive, conversation == nil, let api else { return nil }
        chosen = (source, target)
        splitIfChanged()
        makeRoom(keepsLoose: false)
        phase = .idle
        missedError = nil
        let session = FaceToFaceSession(api: api, installId: installId, history: history, player: player,
                                        recorder: recorder) { [weak self] in self?.settle($0) }
        session.earlier = SubtitleTranscript(lines: lines)
        session.onLines = { [weak self, weak session] newLines in
            guard let self, let session else { return }
            transcript = SubtitleTranscript(lines: session.earlier.lines + newLines)
        }
        session.onCapture = { [weak self] speaker in
            guard let self else { return }
            if let speaker {
                side = speaker
                if let shown = missedShown, phase == .failed(shown.message), Date().timeIntervalSince(shown.at) < Self.missedGlance {
                    missedError = missedError ?? shown.message
                }
                missedShown = nil
            }
            phase = speaker == nil ? .idle : .listening
            if speaker == nil, let message = missedError {
                missedError = nil
                missedShown = (message, Date())
                phase = .failed(message)
            }
        }
        session.onEnding = { [weak self] in self?.isTalkEnding = $0 }
        session.onUnsaved = { [weak self] in self?.keepUnsaved() }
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
        session.write(to: faceWhole, isContinued: continued != nil)
        conversation = session
        return session
    }

    /// 屏幕上这一段在存档里是哪几条；还没存的也算，只是现在还找不到。
    var ongoingRecords: Set<String> {
        [soloWhole.id, faceWhole.id]
    }

    // MARK: - 录音

    /// 开始录音：整段麦克风的声音写进手机，这期间说的句子跟着存进存档。随时可以开始、随时可以停。
    /// 单向翻译只有麦克风开着才能录。
    func startRecording(_ kind: HistorySessionRecord.Kind = .faceToFace) {
        guard recordingSince == nil, conversation != nil || phase == .listening || api == nil else { return }
        splitIfChanged()
        // 这一段对话的那一条里多一段录音。
        let archive = FaceToFaceSession.Archive(id: (kind == .solo ? soloWhole : faceWhole).id)
        history?.keepWriting(to: archive.id)
        // 录音前说的先存进去：这一条从第一句算起，句子也排在前面。
        if kind == .solo { saveSolo(in: nil) } else { saveFace() }
        keepUnsaved()
        recordingOutcome = nil
        recorderStarted = Date()
        // 这一条在别处删过、已经另起了一条的，声音文件用新的那条的编号。
        let take = RecordingName(sessionId: history?.library.current(archive.id) ?? archive.id, kind: kind, startedAt: archive.startedAt)
        recorder.start(take, in: history?.recordings)
        history?.liveTake = take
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
        var recorded = recorder.finish()
        // 录的时候换过名字的，用新的。
        if let take = history?.liveTake { recorded?.name = take }
        history?.liveTake = nil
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

    /// 面对面结束这一段：屏幕马上清空，正在翻的最后一句翻完再存。
    func closeConversation(keepsText: Bool = false) {
        stopRecording()
        let hasLines = conversation != nil || hasUnsaved || !lastSentences.isEmpty
        let project = hasLines ? history?.reservePendingProject() : nil
        saveLeftovers(in: project)
        if let session = conversation {
            conversation = nil
            closing.append(session)
            session.onLate = { [weak self] in self?.addLate($0, from: $1) }
            session.close(project: project) { [weak self, weak session] in self?.closing.removeAll { $0 === session } }
        }
        missedError = nil
        isWaitingForService = false
        phase = .idle
        clearLines(keepsText: keepsText)
    }

    /// 面对面晚到的一句已经存好了；现在屏幕上就是那条记录，补到它该在的地方。
    private func addLate(_ id: UUID, from record: String) {
        guard let continued, continued.id == record, let library = history?.library,
              let session = library.session(library.current(record)), let talk = ResumedTalk(session, mine: [continued.source]),
              let line = talk.lines.first(where: { $0.id == id }) else { return }
        let order = talk.lines.map(\.id)
        conversation?.earlier.settle(line, in: order)
        transcript.settle(line, in: order)
    }

    /// 单向翻译结束这一段：没跟着录音存的句子存成一条，屏幕清空。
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
        saveSolo(in: project)
    }

    private func saveFace() {
        for session in ended { session.saveUnsaved() }
        ended = []
        conversation?.saveUnsaved()
    }

    private func saveSolo(in project: HistoryStore.ReservedProject?) {
        let place = soloPlace
        for line in lines {
            guard let turn = soloTurns[line.id], turn.isUnsaved(line) else { continue }
            turn.save(line, in: place, history: history, project: project)
            soloTurns[line.id]?.settle(in: place)
        }
        // 刚开口、还没出字的也留着，等出了字再存。
        for last in lastSentences { last.keep(in: place, project: project) }
    }

    /// 单向这一段存成的那一条。时间从第一句开口算，不从上次清屏算：App 可能一直开着没关。
    private var soloPlace: FaceToFaceSession.Archive {
        var place = soloWhole
        guard continued == nil else { return place }
        let first = soloTurns.values.filter { $0.archive == nil }.map(\.began).min()
        if let first = first ?? lastSentences.first(where: { !$0.hasPlace })?.began { place.startedAt = first }
        return place
    }

    /// 换了账户：上一个人的句子不能留在屏幕上，也不能存进下一个人的存档。返回还没结算完的会话。
    @discardableResult
    func forget() -> [SessionSettlement] {
        stop()
        for session in closing { session.discard() }
        closing = []
        for last in lastSentences { last.discard() }
        clearLines()
        leftAt = [:]
        recordingOutcome = nil
        clearFailure()
        return unsettled
    }

    /// 收掉屏幕上的句子，没存的也不再留着。`keepsText`：存好了，字先留着，等切换动画淡完再收。
    func clearLines(keepsText: Bool = false) {
        for id in ongoingRecords { leftAt[id] = Date() }
        continued = nil
        spoken = nil
        ended = []
        soloTurns = [:]
        splitRecords = []
        soloWhole = .init()
        faceWhole = .init()
        history?.stopWriting()
        waitingID = nil
        if !keepsText { transcript = SubtitleTranscript() }
        keepUnsaved()
    }

    /// 没存的句子在手机里留一份底：App 被关掉，下次打开直接存进存档（2026-12-30 Ralph：「不弹窗，自动存」）。
    private func keepUnsaved() {
        guard let history else { return }
        var talks = (ended + [conversation].compactMap { $0 }).compactMap(\.draft)
        let solo = lines.compactMap { line -> HistoryTurnRecord? in
            guard let turn = soloTurns[line.id], turn.isUnsaved(line) else { return nil }
            return turn.record(line)
        }
        if !solo.isEmpty {
            let place = soloPlace
            talks.append(UnsavedTalk(id: place.id, kind: .solo, startedAt: place.startedAt, turns: solo,
                                     isContinued: continued == nil ? nil : true))
        }
        history.keepUnsaved(talks)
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
        chosen = (source, target)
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

    func setMicrophone(_ side: Side, pressed: Bool, source: String, target: String, isDuo: Bool = false) {
        if pressed { splitIfChanged() }
        if let conversation {
            if pressed { conversation.press(side, source: source, target: target, isDuo: isDuo) }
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
        chosen = (source, target)
        splitIfChanged()
        guard let api else { return previewListening() }
        makeRoom(keepsLoose: true)
        stageStarted = .now
        attempt += 1
        let attempt = self.attempt
        phase = .connecting
        side = .near
        transcript.beginSession()
        soloLanguages = (source, target)
        startRetry = TurnRetry()
        watchLeaving()
        await connect(attempt)
    }

    private func connect(_ attempt: Int) async {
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

    /// 还在「正在连接」就切走了：系统不让在后台开始收音，连上也开不了话筒。先停下这一次，回来再从头连。
    private func watchLeaving() {
        stopWatchingLeaving()
        let center = NotificationCenter.default
        leavingObservers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.leftWhileConnecting() }
            },
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.returnedWhileConnecting() }
            },
        ]
    }

    private func stopWatchingLeaving() {
        leavingObservers.forEach(NotificationCenter.default.removeObserver)
        leavingObservers = []
        connectsOnReturn = false
    }

    private func leftWhileConnecting() {
        guard phase == .connecting, !connectsOnReturn else { return }
        connectsOnReturn = true
        // 正在等的那几步回来后看到号变了，就不会再接着连。
        attempt += 1
        connectLimit?.cancel()
        connectLimit = nil
        microphone?.stop()
        microphone = nil
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        releaseSession()
    }

    private func returnedWhileConnecting() {
        guard connectsOnReturn, phase == .connecting else { return }
        connectsOnReturn = false
        attempt += 1
        startRetry = TurnRetry()
        let attempt = self.attempt
        Task { [weak self] in await self?.connect(attempt) }
    }

    /// 要开新的一段，上一段的最后一句可能还在等。同一账户最多两个会话，再多服务器会结束最早的：
    /// 只留最近一段接着等，加上新开的正好两个，更早的不等了（2026-12-30）。
    /// `keepsLoose`：这一段还没结束、也没录音的那句留不留。接着单向翻译时屏幕还是原来那些，补得回去；换成面对面就没有地方放。
    private func makeRoom(keepsLoose: Bool) {
        for last in lastSentences where !keepsLoose && !last.hasPlace { last.end() }
        var waiting: [(Date, () -> Void)] = lastSentences.map { last in (last.began, { last.end() }) }
        waiting += closing.map { session in (session.closedAt, { session.finishClosing() }) }
        for (_, end) in waiting.sorted(by: { $0.0 < $1.0 }).dropLast() { end() }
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

    /// 单向翻译：关掉麦克风。录音一起停、存好；正在翻的最后一句最多再等 5 秒（2026-12-26 Ralph 定），这一段结束的等 20 秒。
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
        microphone?.suspend()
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
        last.onEnd = { [weak self, weak last] extra in
            guard let last else { return }
            guard let self else { return last.release() }
            let characters = usage.characters + extra
            lastSentences.removeAll { $0 === last }
            settle(SessionSettlement(sessionId: grant.sessionId, audioSeconds: usage.seconds, characters: characters)) { last.release() }
        }
        follow(last)
        self.socket = nil
        self.grant = nil
    }

    /// 晚到的字补到屏幕上。
    private func follow(_ last: LastSentence) {
        let whole = soloWhole
        last.onUpdate = { [weak self, weak last] line, order in
            // 屏幕上的字还在才更新，换了语言的也在；已经清掉、换成面对面了就只存不显示。接着又开了麦克风的，只补这一句，不动新说的。
            guard let self, let last, conversation == nil, soloWhole.id == whole.id || splitRecords.contains(whole.id) else { return }
            // 离开又点回来的：翻好了再补，翻不完的存档里也没有。
            if continued != nil, !lines.contains(where: { $0.id == line.id }), last.turns[line.id]?.record(line) == nil { return }
            transcript.settle(line, in: order)
            soloTurns[line.id] = last.turns[line.id]
            keepUnsaved()
        }
        lastSentences.append(last)
    }

    /// 来电话时先停一下：停止收音、不再推音频；会话保留，不发 finish、不调 /end。
    /// 后端会话不支持暂停 / 恢复，所以只在 App 端停麦克风。正在播的译文照常播完。
    private func pause() {
        guard phase == .listening, status.pause(at: Date()) else { return }
        // 打电话的时间不算在「刚接上又断」的那 10 秒里：停着时又断了、挂断以后再接，都重新算。
        shortLinks.reset()
        stopReopening()
        microphone?.suspend()
        closeSentence()
        audio.flush()
        sendQueued()
    }

    /// 说到一半停下：已经说的照样翻、照样存（2026-12-30 Ralph 定）。补一小段安静，服务器才会把这半句收尾，不然要等挂断以后接着说。
    private func closeSentence() {
        guard waitingID != nil || lines.last.map({ $0.completedAt == nil }) == true else { return }
        skippedPackets += audio.appendLatest([Int16](repeating: 0, count: Int(TalkTurn.hush * Double(AudioFormat.sampleRate))))
        releaseCutHold()
        cutHold = BackgroundHold { [weak self] in self?.cutHold = nil }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            self?.releaseCutHold()
        }
    }

    private func releaseCutHold() {
        cutHold?.release()
        cutHold = nil
    }

    /// 继续：在同一个会话上重新开麦克风。没开成就照 `plan` 再试。来过电话的话，音频会话已经被系统关掉，会重新打开。
    private func resume(_ plan: ReopenPlan = ReopenPlan()) {
        // 试完这一次再放手。
        let hold = reopenHold
        reopenHold = nil
        stopReopening()
        guard phase == .listening, status.isPaused else {
            hold?.release()
            return
        }
        reopenHold = hold
        resuming = plan
        openMicrophone()
    }

    private func resumed() {
        stopReopening()
        status.resume(at: Date())
        pausedByInterruption = false
        isInterrupted = false
        releaseCutHold()
        // 停下前听到有人在说、一直没出字：不占着了。
        if waitingID != nil { waitingID = nil }
        // 暂停的时候断了，或者还没接上：现在重新接。
        shortLinks.reset()
        if linkedAt == nil { relink() }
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
        resuming = nil
        reopenHold?.release()
        reopenHold = nil
    }

    /// 单向翻译时来电话、闹钟响：先暂停（不计用量），结束后自己接着收。插拔耳机、换喇叭由话筒自己重开。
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
            // 没念完的译文不会再有「念完了」的回调，不清掉就一直不收音。剩下的声音晚到也不念。
            if EchoFix.dropsLateSpeech {
                // 正说着、还没翻出来的那半句也算：翻好了只出文字。
                let half = transcript.lines.last.flatMap { $0.translation.isEmpty ? $0.id : nil }
                speechCut.mark(transcript.lines, speaking: half ?? waitingID)
                player.isBlocked = true
            } else {
                player.stop()
            }
            if status.isPaused {
                // 正在重新开的那一次也不算了。
                microphone?.suspend()
                return
            }
            pause()
            pausedByInterruption = true
        } else if pausedByInterruption {
            resume()
        }
    }

    private func speak(_ data: Data) {
        guard speechCut.passes(transcript.lines) else { return }
        player.enqueue(data, speaker: nil)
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
                    if self.isActive, !self.reconnect(reason: AppModel.describe(error)) { self.fail(error) }
                case .success(.string(let text)):
                    self.handle(text)
                    self.receive()
                case .success(.data(let data)):
                    self.speak(data)
                    self.receive()
                case .success:
                    self.receive()
                }
            }
        }
    }

    // MARK: - 断线重连（单向翻译）

    /// 听讲座、开会时换了网络、信号断了一下，不用重新开始：收音、录音、计时都不停，断着的这段先存着。
    /// 接上后从还没译完的那句重发。20 秒还接不上才算失败。
    /// 刚接上不到 10 秒又断的也接着试，从第一次算起最多 10 秒（`QuickRetry`），不会一直来回。
    /// 正在录音时不停：一直接下去，间隔慢慢拉开；存着的声音最多 90 秒，多的只在录音里（2026-12-30 Ralph 定）。
    /// `noticeAfter`：过多久还没接上才提示「正在连接」。`isForced`：不是断了，是自己要换一次（换了语言）。
    /// `reason`：刚接上又断、到点还没接上时怎么提示。`isSetup`：可能是服务没配好，刚接上就这样的不试。
    private func reconnect(noticeAfter: Double = 0.8, isForced: Bool = false, reason: String? = nil, isSetup: Bool = false) -> Bool {
        guard phase == .listening, let linkedAt else { return false }
        let now = Date(), isShort = ShortLinks.isShort(now.timeIntervalSince(linkedAt))
        if !isShort { shortLinks.reset() }
        if isShort, !isForced, recordingSince == nil {
            guard !isSetup, shortLinks.dropped(at: now) != nil else { return false }
            shortReason = reason
        }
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
        if !status.isPaused { relink(noticeAfter: noticeAfter, keepsPace: isShort && !isForced) }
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

    private func relink(noticeAfter: Double = 0.8, keepsPace: Bool = false) {
        outage += 1
        // 没在录音、刚接上又断的那 10 秒里：换了语言也不重新算。
        let short = recordingSince == nil ? shortLinks.current(at: Date()) : nil
        if let short {
            if pace.shortSince != short { pace = RelinkPace(at: short, isShort: true) }
        } else if !keepsPace || pace.shortSince != nil {
            pace = RelinkPace(at: Date())
        }
        refusal = nil
        let outage = self.outage
        Task {
            // 断线和面对面一样，过了 0.8 秒才提示「正在连接」；到期换会话多等一会儿。
            try? await Task.sleep(for: .seconds(noticeAfter))
            guard outage == self.outage, linkedAt == nil else { return }
            isWaitingForService = true
        }
        Task {
            while true {
                try? await Task.sleep(for: .seconds(min(0.5, max(0.01, pace.timeLeft(at: Date())))))
                guard outage == self.outage, linkedAt == nil else { return }
                let now = Date()
                if status.isPaused, pace.isDue(at: now) {
                    // 等的时候来了电话或者点了暂停：存下的声音留着，继续时再接。
                    dropLink()
                    return releaseSession()
                }
                guard pace.isOver(at: now, isRecording: recordingSince != nil) else { continue }
                guard let refusal = refusal ?? (pace.shortSince == nil ? nil : shortReason) else { return fail(URLError(.timedOut)) }
                finish()
                phase = .failed(refusal)
                return
            }
        }
        tryLink(after: pace.next(at: Date()))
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
            if isLinking(ticket) { tryLink(after: pace.next(at: Date(), isStuck: true)) }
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
                    return tryLink(after: max(.random(in: 3...5), pace.next(at: Date())))
                }
                // 没连上翻译引擎：之前连得上，说明没配错，接着试；一直不行就照它的话提示。
                if !AgentProtocol.isConnectFailure(code: (error as? AgentProtocolError)?.description ?? "") { refusal = nil }
                tryLink(after: pace.next(at: Date()))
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
        // 断得太久，说到一半那句的声音已经不在了：字留着，照样存。
        for line in transcript.restartSession(keepsText: audio.hasGap) { keep(line) }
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
                    releaseCutHold()
                    audio.completed(update.line.id)
                } else if update.line.isSourceFinal {
                    audio.heard(update.line.id)
                }
                if waitingID != nil { waitingID = nil }
                keep(update.line)
            }
        case .sessionTerminated(let reason):
            // 到期了：换一次新的接着翻，和断线一样，用户不用管。方案真的到期时，申请新的会被拒绝，照那时的提示。
            if reason == .ended, let grant, grant.hasExpired(at: Date()), reconnect(noticeAfter: 3, reason: reason.userMessage) { return }
            // 服务端结束了会话（暂停中也可能收到）：照样上报已收音的时长，并 /end 一次。
            // 用量要在 teardown() 清掉计时和字数之前取。
            let usage = currentUsage()
            phase = .failed(reason.userMessage)
            teardown()
            releaseSession(reporting: usage)
        case .error(let code, let message):
            // 后端还不认「只要字幕」：还没开始收音，照原来的要法再连一次，不提示。
            if phase == .connecting, Self.subtitlesOnly.fallsBack(from: linkedMode, code: code) { return retryStart(after: 0) }
            // 上游自己断开了：和断线一样接回来，用户不用管。刚接上就说没连上翻译引擎的，可能是没配好，照常提示。
            if AgentProtocol.isUpstreamDrop(code: code, message: message),
               reconnect(reason: AgentProtocol.errorText(code: code, message: message), isSetup: AgentProtocol.isConnectFailure(code: code)) { return }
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
        if let archive = turn.archive { turn.save(line, in: archive, history: history) } else if turn.isUnsaved(line) { keepUnsaved() }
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
        microphone?.stop()
        let microphone = ConversationMicrophone(recorder: recorder, player: player)
        self.microphone = microphone
        microphoneTurn = UUID()
        microphone.speaks = SoloVoice.isOn()
        microphone.begin(microphoneTurn)
        // 中途自己重开也会报：正听着就什么都不用做。
        microphone.onOpen = { [weak self] in
            guard let self else { return }
            if phase != .listening { captureBegan() } else if resuming != nil { resumed() }
        }
        openMicrophone()
    }

    private func openMicrophone() {
        // 念到一半插拔耳机：剩下的声音晚到也不念。面对面的由 `FaceToFaceSession` 自己接。
        player.onCut = { [weak self] _ in
            guard let self, conversation == nil else { return }
            speechCut.mark(transcript.lines)
        }
        microphone?.start(onAudio: { [weak self] turn, samples, _ in
                              guard let self, turn == microphoneTurn else { return }
                              push(samples)
                          },
                          onFailure: { [weak self] in self?.captureFailed($0) })
    }

    private func captureBegan() {
        status.begin(at: Date())
        linkedAt = Date()
        connectLimit?.cancel()
        stopWatchingLeaving()
        renewBeforeExpiry()
        watchLink()
        counted = Usage(seconds: 0, characters: 0)
        skippedPackets = 0
        pace = RelinkPace(at: Date())
        shortLinks.reset()
        watchAudio()
        markStage("audio")
        phase = .listening
        // 连着的时候换过语言。
        changeLink()
    }

    private func captureFailed(_ error: Error) {
        guard phase == .listening else { return fail(error) }
        let plan = resuming ?? ReopenPlan(), hold = reopenHold
        resuming = nil
        reopenHold = nil
        defer { hold?.release() }
        if status.isPaused {
            microphone?.suspend()
        } else {
            // 听着的时候引擎停了，重开又没开成。
            pause()
            pausedByInterruption = true
        }
        reopenLater(after: error, plan)
    }

    /// 只管送去翻译；录音在收音线程里已经先写下了，外放时也不断。
    private func push(_ samples: [Int16]) {
        guard phase == .listening, !muted, !status.isPaused else { return }
        #if DEBUG || PREVIEW_BYPASS
        heardForTest += samples.count
        if dropsSamples { return }
        #endif
        listen(samples)
        if linkedAt == nil || recordingSince != nil {
            skippedPackets += audio.appendLatest(samples)
        } else {
            do { try audio.append(samples) } catch { return fail(URLError(.timedOut)) }
        }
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
        let skipped = skippedPackets * AudioFormat.samplesPerPacket / AudioFormat.sampleRate
        return Usage(seconds: max(0, status.activeSeconds(at: Date()) - counted.seconds - skipped),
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
        stopWatchingLeaving()
        dropLink()
        if let cut = cutSession {
            cutSession = nil
            endSession(cut.grant, reporting: cut.usage)
        }
        stopWatchingAudio()
        releaseCutHold()
        speechCut = SpeechCut()
        microphone?.stop()
        microphone = nil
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
        skippedPackets = 0
    }

    private func fail(_ error: Error) {
        finish()
        phase = .failed(AppModel.describe(error))
    }
}

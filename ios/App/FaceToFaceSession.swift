import UIKit
import LiveTransCore

/// 一个话筒收音，多轮独立连接。松开只结束本轮输入，结果与播报可以晚于下一次按下。
@MainActor
final class FaceToFaceSession {
    typealias Side = SubtitleTranscript.Side
    private struct Languages: Equatable {
        var near: String
        var far: String
    }

    private final class Authorization {
        let grant: TranslationSessionGrant
        /// 按语言统计用量用的，我方在前。
        let languages: Languages
        var samples = 0
        var characters = 0
        init(_ grant: TranslationSessionGrant, languages: Languages) {
            self.grant = grant
            self.languages = languages
        }
    }

    private final class Turn {
        let id: UUID
        let side: Side
        let source: String
        let target: String
        var socket: ConversationSocket
        /// 断线、人多、服务重启，各试了几次、等了多久。
        var retry = TurnRetry()
        /// 握手被拒绝，已经换过一份授权。
        var hasChangedGrant = false
        /// 有一句翻完了，或者开始念了：再从头来会重复，断线就不重连。
        var hasResult = false
        /// 上一次为什么没成；重连以后还是不行，就按这句提示。
        var refusal: String?
        /// 断线的那个错：到点了还没接上，照它提示。
        var loss: Error?
        /// 到点就停的倒计时。
        var lossLimit: Task<Void, Never>?
        var characters = 0
        var authorization: Authorization?
        /// 说这句时录音开着，就跟着存进那一段录音。
        var archive: Archive?
        var waitingForTail = false
        var sealed = false
        var samples = 0
        /// 锁住以后一直没人说话，自己结束的：这一段不用翻。
        var isIdle = false
        /// 说完那一刻听到了什么：最后一小段声音到了，再定这一轮有没有人说话。每一轮各记各的。
        var ear: TalkPace?
        /// 短频快滑过去的：还没听到人说话，先不去连，声音照样录着。见 `TalkTurn.linkAfter`。
        var waitsForSpeech = false
        /// 该去连、还没连上。先不去连的不算。
        var needsLink: Bool { authorization == nil && !waitsForSpeech }
        /// 断了还没接回来：隔一会儿试一次，正在试的时候也算，「正在连接」不一闪一闪。
        var isOffline: Bool { needsLink || (retry.isLost && !waitsForSpeech) }
        /// 接着前一段说的：前面已经收到过声音。
        var isRest = false
        /// 什么时候说完的。
        var endedAt: Date?
        var isSaid: Bool { TalkTurn.isSaid(samples: samples) }
        /// 什么时候开口的：存档按这个排先后，不看谁先翻完。
        let began = Date()

        init(id: UUID, side: Side, source: String, target: String, socket: ConversationSocket) {
            self.id = id
            self.side = side
            self.source = source
            self.target = target
            self.socket = socket
        }
    }

    /// 存档里的一条：一段对话一条，录音是里面的分段。`startedAt`：这一条、或者这一段录音从什么时候算起。
    struct Archive: Equatable {
        var id = UUID().uuidString.lowercased()
        var startedAt = Date()
    }

    private let api: CloudAPIClient
    private let installId: String
    private let history: HistoryStore?
    private let recorder: AudioRecorder
    /// 结算一次会话，由 `TranslationController` 统一记着：退出登录时要用旧令牌结掉。
    private let settle: (SessionSettlement) -> Task<Void, Never>?
    private var settling: Task<Void, Never>?
    private let microphone: ConversationMicrophone
    private let player: TTSPlayer
    /// 这一段对话存成的那一条。录音时说的马上存进去，其余的结束时存。
    private(set) var whole = Archive()
    /// 时间从没录音的第一句开口算，不从进这个模式算。
    private var hasBegun = false
    /// 点回一条旧记录接着翻的。
    private var isContinued = false
    /// 翻完但没跟着录音存的句子，按说的先后。
    private var unsaved: [HistoryTurnRecord] = [] {
        didSet { onUnsaved?() }
    }
    /// 上面那些变了，留底跟着换。
    var onUnsaved: (() -> Void)?
    /// 留底用：没存的这些句子。
    var draft: UnsavedTalk? {
        unsaved.isEmpty ? nil : UnsavedTalk(id: whole.id, kind: .faceToFace, startedAt: whole.startedAt, turns: unsaved,
                                                    isContinued: isContinued ? true : nil)
    }
    /// 正在录的那一段。按着话筒时开始录，正在说的这句也算进去。
    var archive: Archive? {
        didSet {
            if let archive, let recording, recording.archive == nil { recording.archive = archive }
            // 安静一分钟后麦克风会关掉，开始录音时重新打开。
            if archive != nil, enabled, inputVisible { startInput() }
            restIfQuiet()
            if archive == nil, !inputVisible { closeInput() }
        }
    }
    private var timeline = ConversationTimeline()
    private var turns: [UUID: Turn] = [:]
    private var recording: Turn?
    private var held: Side?
    /// 锁住了：松手也接着收。
    private var isLocked = false
    /// 这一次是在短频快里按下的。
    private var isDuo = false
    private var pace = TalkPace()
    /// 换到短频快时还锁着：听完正在说的这句就收。
    private var lockEnd = DuoLockEnd()
    private var isEnding = false
    private var enabled = false
    private(set) var stopped = false
    private var inputVisible = true
    #if PERF_PANEL
    /// 刚按下、还没收到声音：什么时候按的，那时话筒开没开着。
    private var pressedAt: (at: Double, wasOpen: Bool)?
    #endif
    private var authorization: Authorization?
    private var languages: Languages?
    private var changing: Task<Void, Never>?
    private var opening: Task<Void, Never>?
    private var rest: Task<Void, Never>?
    var onCapture: ((Side?) -> Void)?
    /// 锁住以后太久没人说话，快要自己结束了；又有人说话就取消。
    var onEnding: ((Bool) -> Void)?
    var onLines: (([SubtitleTranscript.Line]) -> Void)?
    /// 开始这一段之前屏幕上就有的句子；点回旧记录以后，晚到的那句也补在这里。
    var earlier = SubtitleTranscript()
    /// 这一段结束以后又存进去一句：哪一句、哪一条记录。又点回那条的，屏幕上要补上。
    var onLate: ((UUID, String) -> Void)?
    var onError: ((String) -> Void)?
    /// 话已经说了、还没连上翻译服务，过了 0.8 秒才报，免得每次一闪。
    var onWaiting: ((Bool) -> Void)?
    private var waiting: Task<Void, Never>?
    var hasUnsaved: Bool { !unsaved.isEmpty }
    var unsavedCount: Int { unsaved.count }
    /// 还有话没翻完。
    var hasPending: Bool { !turns.isEmpty }
    /// 这一段结束了，在等最后一句翻完；不再出声，也不再更新屏幕。
    private var isClosing = false
    private var isMuted = false
    private var closed: (() -> Void)?
    /// 什么时候结束的。
    private(set) var closedAt = Date.distantPast
    /// 收尾时锁屏、切走，也要把这几秒走完。
    private var hold: BackgroundHold?
    /// 说完就锁屏、切走，等这几句翻完。
    private var tail: BackgroundHold?
    /// 话筒停了又没开成，隔一会儿再试。
    private var reopen = ReopenPlan()
    private var reopening: Task<Void, Never>?
    private var reopenHold: BackgroundHold?
    private var backgrounding: NSObjectProtocol?
    /// 收尾时定好放进哪个项目。
    private var project: HistoryStore.ReservedProject?

    init(api: CloudAPIClient, installId: String, history: HistoryStore?, player: TTSPlayer, recorder: AudioRecorder,
         settle: @escaping (SessionSettlement) -> Task<Void, Never>?) {
        self.api = api
        self.installId = installId
        self.history = history
        self.player = player
        self.recorder = recorder
        self.settle = settle
        microphone = ConversationMicrophone(recorder: recorder, player: player)
        microphone.onOpen = { [weak self] in
            self?.endReopening()
            self?.yieldIfNeeded()
        }
        player.onRest = { [weak self] in self?.releaseAudio() }
        // 来电话：断掉的、排着的都不念，剩下的声音晚到也不念。
        microphone.onInterruption = { [weak self] in
            guard let self else { return }
            if EchoFix.dropsLateSpeech { timeline.cutSpeech() }
            if microphone.isInterrupted { cutTalk() }
            yieldIfNeeded()
        }
        player.onCut = { [weak self] turns in self?.timeline.cutSpeech(turns: turns) }
        player.onHeadphones = { [weak self] in self?.headphonesChanged() }
        headphonesChanged()
        backgrounding = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseAudio() }
        }
    }

    /// 在后台，没在录音、没有话在翻、也念完了：不占着手机的声音。回来时 `startInput` 会重新打开。
    private func releaseAudio() {
        guard !stopped, !recorder.isOn, turns.isEmpty, !player.isPlaying, player.isResting,
              UIApplication.shared.applicationState == .background else { return }
        endReopening()
        microphone.rest()
    }

    func prepare(source: String, target: String) {
        languages = Languages(near: source, far: target)
        // 平时都给过权限了：这一下就去开话筒。界面马上显示在听，再绕一圈去问，开头就多少收一截。
        if AudioSessionSetup.isMicrophoneAllowed { return begin(source: source, target: target) }
        Task { [weak self] in
            let granted = await AudioSessionSetup.requestMicrophone()
            guard let self, !stopped else { return }
            guard granted else {
                stop()
                onError?(TranslationController.microphoneDenied)
                return
            }
            begin(source: source, target: target)
        }
    }

    private func begin(source: String, target: String) {
        enabled = true
        if inputVisible || recorder.isOn { startInput() }
        restIfQuiet()
        guard !stopped else { return }
        // 在进入面对面时预取授权。按下话筒时不等这个请求。
        requestAuthorization()
        if let held { record(held, source: source, target: target) }
    }

    /// 转盘拨动时会连着变，停下半秒再换授权。
    /// 还有话没翻完就先不换，等下次按话筒：账号最多同时两个会话，多开会挤掉正在用的那个。
    func setLanguages(source: String, target: String) {
        guard !stopped, !isClosing else { return }
        languages = Languages(near: source, far: target)
        changing?.cancel()
        changing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled, let self, !stopped, !isClosing, enabled, turns.isEmpty,
                  usableAuthorization == nil else { return }
            requestAuthorization()
        }
    }

    /// 时间够说完一句、语言也对得上的授权；没有就要先申请。
    private var usableAuthorization: Authorization? {
        guard let authorization, authorization.languages == languages, authorization.grant.canStartNextTurn(at: Date()) else { return nil }
        return authorization
    }

    private func startInput() {
        microphone.start(onAudio: { [weak self] id, samples, isLast in
            guard let self, let turn = turns[id], !turn.sealed else { return }
            #if DEBUG || PREVIEW_BYPASS
            let sound = soundForTest?(samples) ?? samples
            if countsLinks { soundsForTest[id, default: []] += sound }
            take(sound, for: turn)
            #else
            take(samples, for: turn)
            #endif
            if isLast { seal(turn) }
        }, onFailure: { [weak self] error in
            guard let self, !stopped else { return }
            // 电话、闹钟占着麦克风：对话和录音都留着，等它结束再接着收。
            if microphone.isInterrupted {
                // 挂断以后重新数次数。后台时间先不还：电话很短的话，挂断了还接得上。
                reopening?.cancel()
                reopening = nil
                reopen = ReopenPlan()
                reportTaken()
                return
            }
            if microphone.hasOpened, reopenLater(after: error) { return }
            stop()
            onError?(AppModel.describe(error))
        })
    }

    private func take(_ samples: [Int16], for turn: Turn) {
        guard !samples.isEmpty else { return }
        #if PERF_PANEL
        if let pressed = pressedAt, turn === recording {
            pressedAt = nil
            MicTiming.heard(since: pressed.at, wasOpen: pressed.wasOpen, samples: samples.count)
        }
        #endif
        turn.samples += samples.count
        turn.socket.append(samples)
        follow(turn, samples)
        linkIfDue(turn)
    }

    /// 滑过去的这一轮听到人说话了，或者录满了：去连，声音从头发。
    private func linkIfDue(_ turn: Turn) {
        guard turn.waitsForSpeech, turns[turn.id] === turn,
              TalkTurn.isWorthLinking(heard: (turn.ear ?? pace).hasSpeech, samples: turn.samples) else { return }
        turn.waitsForSpeech = false
        joinLoss(turn)
        link(turn)
    }

    /// 说到一半来电话：已经说的照样翻、照样存，只出文字不念（2026-12-30 Ralph 定）。
    /// 电话没接，还锁着、按着的话接着收，算新的一段，翻好照常念。
    private func cutTalk() {
        // 切走时先当成松了手，再收到「被打断」：也是说到一半。
        let now = Date()
        timeline.silence(turns: Set(turns.values.filter { turn in
            turn.endedAt.map { now.timeIntervalSince($0) < 2 } ?? (turn === recording && turn.isSaid)
        }.map(\.id)))
        if let recording, recording.isSaid { carryOn(from: recording) }
    }

    /// 话筒被占着，这一句收不下去了。一点声音都没收到才请人再说一次。
    private func reportTaken() {
        guard let recording else { return }
        if recording.isSaid { return release(recording.side) }
        let isRest = recording.isRest
        complete(recording.id)
        if !isRest { onError?("麦克风正被占用，通话或闹钟结束后再说一次") }
    }

    /// 刚挂电话、刚插拔耳机时，话筒常常要过一会儿才开得了：对话和录音都留着，再试几次。false 是真的不行了。
    private func reopenLater(after error: Error) -> Bool {
        let inBackground = UIApplication.shared.applicationState == .background
        switch reopen.next(isTaken: AudioSessionSetup.isTaken(error), inBackground: inBackground) {
        case .retry(let delay):
            if inBackground, reopenHold == nil { reopenHold = BackgroundHold { [weak self] in self?.reopenHold = nil } }
            reopening?.cancel()
            reopening = Task { [weak self] in
                guard (try? await Task.sleep(for: .seconds(delay))) != nil, !Task.isCancelled, let self, !stopped else { return }
                microphone.retry()
            }
            return true
        case .wait:
            // 回到主屏、再按话筒、占着的那个结束，都会重新打开。
            endReopening()
            if !inBackground { reportTaken() }
            return true
        case .fail:
            return false
        }
    }

    private func endReopening() {
        reopening?.cancel()
        reopening = nil
        reopen = ReopenPlan()
        reopenHold?.release()
        reopenHold = nil
    }

    private func closeInput() {
        endReopening()
        microphone.suspend()
    }

    /// 还有话没翻完就切走了：没在录音时系统几秒后会停掉 App，先占着，翻完就放。
    private func keepTail(_ wanted: Bool) {
        if wanted {
            if tail == nil { tail = BackgroundHold { [weak self] in self?.tail = nil } }
        } else {
            tail?.release()
            tail = nil
        }
    }

    func setInputVisible(_ visible: Bool) {
        guard !stopped else { return }
        guard inputVisible != visible else {
            // 锁着时盖住又回来：系统不保证通话结束一定通知到，收音停了就再开。
            if visible, enabled, held != nil { startInput() }
            return
        }
        inputVisible = visible
        if !visible, let held { release(held) }
        keepTail(!visible && hasPending)
        guard enabled else { return }
        if visible { startInput() }
        // 录音开着时，切到别的 App、锁屏都接着录。
        else if !recorder.isOn { closeInput() }
        restIfQuiet()
    }

    /// 一分钟没人说话、也没在录音，就把麦克风关掉，手机顶上的橙点跟着灭；再按话筒时重新打开。
    private func restIfQuiet() {
        rest?.cancel()
        rest = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled, let self, !stopped, held == nil, archive == nil else { return }
            closeInput()
        }
    }

    func press(_ side: Side, source: String, target: String, isDuo: Bool = false) {
        guard !stopped, inputVisible, held == nil else { return }
        #if PERF_PANEL
        pressedAt = (MicTiming.now, microphone.isCancelling != nil)
        #endif
        held = side
        self.isDuo = isDuo
        isLocked = false
        lockEnd.cancel()
        if enabled { record(side, source: source, target: target) }
    }

    private func record(_ side: Side, source: String, target: String) {
        rest?.cancel()
        // 讨论：正在念的那句停掉、不补念，后面排着的接着念。短频快消着回声时边听边念，不停（2026-12-30 Ralph 定）。
        // 连着耳机时两种用法一样：只停按下的人正在听的那边，见 `EarQueue.talk`（2026-12-30 Ralph 定）。
        if !isDuo, !mustYield, !player.link.isOn {
            timeline.silence(player.playing)
            if player.isPlaying { player.skip() }
        }
        yieldIfNeeded(talking: side)
        languages = Languages(near: source, far: target)
        startInput()
        let turn = makeTurn(side, source: side == .near ? source : target, target: side == .near ? target : source)
        let id = turn.id
        pace = TalkPace()
        pace.isLocked = isLocked
        microphone.begin(id)
        recording = turn
        onCapture?(side)
        revealSoon(id)
        joinLoss(turn)
        link(turn)
        if lockEnd.isOn { endLockSoon() }
    }

    /// 外放又没有回声消除：念出来的会被话筒收进去再翻一遍。
    private var mustYield: Bool {
        EchoCancelling.mustYield(isCancelling: !microphone.hearsSpeaker, headphones: AudioSessionSetup.usesHeadphones)
    }

    /// 这时有人按着话筒就不出声，念到一半的不补念，新到的等松手再念。话筒开好、重开、松手都要再看一次。
    private func yieldIfNeeded(talking: Side? = nil) {
        // 整段对话要停了，`stop` 会一起收。
        guard !stopped, !isClosing else { return }
        let talking = talking ?? recording?.side
        let cut = player.listen(to: talking, isCancelling: !microphone.hearsSpeaker)
        timeline.cutSpeech(turns: cut)
        let yields = talking != nil && mustYield
        if yields, !player.yields { timeline.silence(player.playing) }
        player.yield(yields)
    }

    /// 连上、断开耳机，换了戴法。「一人一只」时两边各念各的，不用等对方那句念完。
    private func headphonesChanged() {
        let link = player.link
        microphone.sharesSpeaker = link.isOn && link.use == .onlyMe
        yieldIfNeeded()
        for item in timeline.split(link.isOn && link.use == .oneEach) where !stopped && !isMuted {
            player.enqueue(item.data, speaker: item.side, line: item.line, turn: item.turn)
        }
    }

    /// 按住够久才先占一句的位置（两边显示三个点）；一碰就松开的不算。
    private func revealSoon(_ id: UUID) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(TalkTurn.minimum))
            guard let self, recording?.id == id else { return }
            timeline.reveal(id)
            onLines?(timeline.shown)
        }
    }

    /// 短频快：手指按着不放滑到另一边，换那一方说。话筒不断，前一句照常收尾去翻；正在念的译文不停，靠回声消除（2026-12-29 Ralph 定）。
    func turn(to side: Side, source: String, target: String) {
        guard !stopped, let previous = held, previous != side else { return }
        held = side
        // 话筒还没开起来：开了直接收这一方。
        guard let turn = recording else { return }
        let next = makeTurn(side, source: side == .near ? source : target, target: side == .near ? target : source)
        microphone.hand(turn.id, to: next.id)
        recording = next
        let heard = pace
        pace = TalkPace()
        onCapture?(side)
        yieldIfNeeded()
        revealSoon(next.id)
        finishInput(turn, heard: heard)
        next.waitsForSpeech = true
        link(next)
    }

    private func makeTurn(_ side: Side, source: String, target: String) -> Turn {
        let id = UUID()
        let turn = Turn(id: id, side: side, source: source, target: target, socket: makeSocket(id))
        turn.archive = archive
        turns[id] = turn
        timeline.begin(id, side: side)
        return turn
    }

    #if DEBUG || PREVIEW_BYPASS
    private var isUnlinked = false
    /// 界面测试用：把话筒收到的换成定好的声音，模拟器的话筒听到什么说不准。
    var soundForTest: (([Int16]) -> [Int16])?
    /// 界面测试用：授权照样申请，连接只记下来，不真的连。
    private var countsLinks = false
    private(set) var linksForTest: [(id: UUID, at: Date)] = []
    /// 每一轮收到了哪些声音。
    private(set) var soundsForTest: [UUID: [Int16]] = [:]
    #endif

    private func link(_ turn: Turn) {
        #if DEBUG || PREVIEW_BYPASS
        if isUnlinked, !countsLinks { return }
        #endif
        if let authorization = usableAuthorization {
            // 还没听到人说话的先不连。授权不够用的照旧马上申请，不等开口。
            if !turn.waitsForSpeech { connect(turn, using: authorization) }
        } else {
            requestAuthorization()
        }
        reportWaiting()
    }

    /// 按住、锁住都不限时（2026-12-26 Ralph 定）。说得很久就在停顿的地方换一条连接；锁住以后太久没人说话就结束。
    private func follow(_ turn: Turn, _ samples: [Int16]) {
        guard recording === turn else {
            _ = turn.ear?.feed(samples, timeLeft: nil)
            return
        }
        let left = turn.authorization?.grant.expiresAt?.timeIntervalSinceNow
        let next = pace.feed(samples, timeLeft: left)
        reportEnding(pace.isEnding || lockEnd.isOn)
        if lockEnd.feed(Double(samples.count) / Double(AudioFormat.sampleRate), quiet: pace.quietFor) {
            turn.isIdle = !pace.hasSpeech
            return release(turn.side)
        }
        switch next {
        case .keep: break
        case .split: carryOn(from: turn)
        case .end:
            turn.isIdle = !pace.hasSpeech
            release(turn.side)
        }
    }

    private func reportEnding(_ ending: Bool) {
        guard isEnding != ending else { return }
        isEnding = ending
        onEnding?(ending)
    }

    /// 换一条连接接着收，话筒不断；前一段在后面翻完。屏幕上不先占位置，有了文字才多出一句。
    private func carryOn(from turn: Turn) {
        guard recording === turn else { return }
        let next = makeTurn(turn.side, source: turn.source, target: turn.target)
        next.isRest = true
        next.retry = turn.retry.carriedOn()
        next.loss = turn.loss
        next.refusal = turn.retry.isLost ? turn.refusal : nil
        microphone.hand(turn.id, to: next.id)
        recording = next
        let heard = pace
        pace.beginSegment()
        finishInput(turn, heard: heard)
        link(next)
        limitLoss(next)
    }

    /// 手指往锁那边滑到头：松手也接着收，再点一下才结束。
    func lock(_ side: Side) {
        guard held == side else { return }
        isLocked = true
        pace.isLocked = true
    }

    /// 换到了短频快，那里没有锁：锁着的这一方，听完正在说的这句就收，最多 3 秒；没人在说马上收。
    func endLockSoon() {
        guard isLocked, held != nil else { return }
        // 话筒还没开起来时先记着，开了再从头数（`record`）。
        let ticket = lockEnd.begin()
        reportEnding(true)
        // 声音停了不来，也不能一直锁着。
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(DuoTalk.lastWords + 0.2))
            guard let self, lockEnd.isDue(ticket), let turn = recording else { return }
            turn.isIdle = !pace.hasSpeech
            release(turn.side)
        }
    }

    /// 又切回了讨论：接着锁着。
    func keepLock() {
        guard lockEnd.isOn else { return }
        lockEnd.cancel()
        reportEnding(pace.isEnding)
    }

    private func makeSocket(_ id: UUID, buffer: TurnAudioBuffer = TurnAudioBuffer()) -> ConversationSocket {
        ConversationSocket(
            buffer: buffer,
            onEvent: { [weak self] event in self?.handle(event, id: id) },
            onAudio: { [weak self] data in self?.audio(data, id: id) },
            onFailure: { [weak self] error in self?.failTurn(id, error: error) })
    }

    private func reportWaiting() {
        guard !stopped, turns.values.contains(where: \.isOffline) else {
            waiting?.cancel()
            waiting = nil
            onWaiting?(false)
            return
        }
        guard waiting == nil else { return }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled else { return }
            self?.onWaiting?(true)
        }
    }

    func release(_ side: Side) {
        guard held == side else { return }
        held = nil
        guard let turn = recording else {
            lockEnd.cancel()
            return reportEnding(false)
        }
        microphone.end(turn.id)
        let heard = pace
        clearRecording()
        finishInput(turn, heard: heard)
    }

    /// 等最后一帧到了再收尾。
    private func finishInput(_ turn: Turn, heard: TalkPace) {
        turn.waitingForTail = true
        turn.ear = heard
        turn.endedAt = Date()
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
        // 误碰：收到的声音太短，不送去翻译。短频快滑过去又没说话、还没去连的也一样。
        if turn.isIdle || !turn.isSaid || turn.waitsForSpeech {
            complete(turn.id)
            return returnSpare()
        }
        if turn.ear?.hasSpeech == false { giveUpPlace(turn.id) }
        turn.socket.seal()
    }

    /// 没听到有人说话：三个点马上收掉，也不挡后面几句念出来。声音照样送去翻，说得很轻的，出了字再显示。
    private func giveUpPlace(_ id: UUID) {
        for item in timeline.unheard(id) where !stopped && !isMuted {
            player.enqueue(item.data, speaker: item.side, line: item.line, turn: item.turn)
        }
        onLines?(timeline.shown)
    }

    private func clearRecording() {
        recording = nil
        yieldIfNeeded()
        isLocked = false
        lockEnd.cancel()
        reportEnding(false)
        restIfQuiet()
        onCapture?(nil)
    }

    private func requestAuthorization() {
        guard opening == nil, let languages else { return }
        opening = Task { [weak self, api, installId, settle] in
            do {
                let grant = try await api.createTranslationSession(installId: installId, sourceLanguage: languages.near,
                                                                   targetLanguage: languages.far)
                // 等的时候已经取消了：结掉它，不动后来的那次申请。
                guard let self, !stopped, !Task.isCancelled else {
                    _ = settle(SessionSettlement(sessionId: grant.sessionId))
                    return
                }
                opening = nil
                let previous = authorization
                let current = Authorization(grant, languages: languages)
                authorization = current
                if let previous { retireIfUnused(previous) }
                for turn in turns.values where turn.needsLink {
                    connect(turn, using: current)
                }
                reportWaiting()
            } catch {
                // 已经取消的不算失败：不盖掉真正的原因，也不动后来的那次申请。
                guard let self, !stopped, !Task.isCancelled else { return }
                opening = nil
                // 服务正在重启：等着的句子声音都还在，隔几秒再申请，和连不上时一样最多等 20 秒；连上过又没网的最多 10 秒。等够了的那句才提示。
                var delay: TimeInterval?, hasLost = false
                for turn in turns.values where turn.needsLink {
                    if let cause = turn.retry.sessionCause(of: error), let next = turn.retry.next(cause, at: Date()) {
                        delay = min(next, delay ?? next)
                        turn.loss = error
                        limitLoss(turn)
                    } else {
                        complete(turn.id)
                        hasLost = true
                    }
                }
                // 只有还没去连的：先不提示，听到人说话会再申请，还不行那时才说。
                let isEarly = delay == nil && turns.values.contains(where: \.waitsForSpeech)
                if hasLost || (delay == nil && !isEarly) { onError?(AppModel.describe(error)) }
                if let delay { requestAuthorization(after: delay) }
            }
        }
    }

    private func requestAuthorization(after delay: TimeInterval) {
        reportWaiting()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            // 这一会儿里可能已经申请到了，或者等着的句子都没了。
            guard let self, !stopped, usableAuthorization == nil, turns.values.contains(where: \.needsLink) else { return }
            requestAuthorization()
        }
    }

    private func connect(_ turn: Turn, using authorization: Authorization) {
        turn.authorization = authorization
        #if DEBUG || PREVIEW_BYPASS
        if countsLinks { return linksForTest.append((id: turn.id, at: Date())) }
        #endif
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
            turn.characters += update.characterDelta
            onLines?(timeline.shown)
            // 声音很轻、没听出来时，出了字也算有人在说。
            if recording === turn, kind.isSource {
                pace.heard()
                reportEnding(lockEnd.isOn)
            }
            let line = update.line
            if line.completedAt != nil { turn.hasResult = true }
            if line.isSourceFinal, let date = line.completedAt, !line.source.isEmpty, !line.translation.isEmpty {
                let record = HistoryTurnRecord(id: line.id.uuidString.lowercased(), sourceLanguage: turn.source,
                                               targetLanguage: turn.target, sourceText: line.source,
                                               translatedText: line.translation, completedAt: date, spokenAt: turn.began,
                                               isFar: turn.side == .far)
                if turn.archive == nil {
                    whole.startedAt = hasBegun ? min(whole.startedAt, turn.began) : turn.began
                    hasBegun = true
                }
                // 这一段已经结束：出来一句存一句，不等全部收完。
                if let archive = turn.archive ?? (isClosing ? whole : nil) {
                    save(record, in: archive)
                    if isClosing { onLate?(line.id, archive.id) }
                } else if let index = unsaved.firstIndex(where: { $0.id == record.id }) {
                    unsaved[index] = record
                } else {
                    unsaved.append(record)
                }
            }
        case .finished:
            continueIfTalking(turn)
            complete(id)
        case .error(let code, let message):
            // 不认这份授权：以后也不用它了。
            let isRefused = code == AgentProtocol.invalidAuthorization
            if isRefused, let used = turn.authorization, authorization === used { authorization = nil }
            // 上游没连上、自己断开、服务重启、授权不认：声音都还在，自动再翻一次；还不行才提示。用的人太多就隔几秒再试。
            if TurnRetry.cause(code: code, message: message) != nil {
                turn.refusal = AgentProtocol.errorText(code: code, message: message)
                if reconnect(turn, after: AgentProtocolError(code)) { return }
            }
            let continues = continueIfTalking(turn)
            complete(id)
            if !continues { onError?(AgentProtocol.errorText(code: code, message: message)) }
        case .sessionTerminated(.ended) where turn.authorization?.grant.hasExpired(at: Date()) == true:
            // 说得太久，这份授权到点了：不是在别处被结束的，换一份接着收。
            if authorization === turn.authorization { authorization = nil }
            let isTalking = recording === turn
            carryOn(from: turn)
            complete(id)
            if !isTalking, !turn.hasResult { onError?("翻译连接超时，请重新说一次") }
        case .sessionTerminated where isClosing:
            // 收尾时可能还占着两份授权：断的是哪一份，就只收掉用它的那几句。
            for other in Array(turns.values) where other.authorization === turn.authorization { complete(other.id) }
        case .sessionTerminated(let reason):
            // 录音和翻译各管各的：正在录就只断开翻译，下次按话筒重新连。
            if archive == nil { stop() } else { disconnect() }
            onError?(reason.userMessage)
        case .ready:
            turn.retry.linked()
            turn.lossLimit?.cancel()
            reportWaiting()
        case .ttsSegment, .detectedLanguage:
            // 另一轮的译音正在播放时，仍允许按住话筒收音。
            break
        }
    }

    /// 还在说，翻译服务先断了：已经翻出过句子，就换一条连接接着收，不打断说话的人。
    /// 一句都没翻出来的照常报错，不会一直换。
    @discardableResult
    private func continueIfTalking(_ turn: Turn) -> Bool {
        guard recording === turn, turn.hasResult else { return false }
        carryOn(from: turn)
        return true
    }

    private func disconnect() {
        opening?.cancel()
        opening = nil
        for id in Array(turns.keys) { complete(id) }
        guard let current = authorization else { return }
        authorization = nil
        retireIfUnused(current)
    }

    /// 结束这一段：马上停止收音和播报，正在翻的那句最多再等 20 秒，一起存好再断开。这时可能已经开始了新的一段。
    func close(project: HistoryStore.ReservedProject?, _ done: @escaping () -> Void) {
        guard !stopped, !isClosing else { return }
        self.project = project
        // 已经翻好的马上存，不等最后一句：这几秒里 App 被关掉也不丢。
        saveUnsaved()
        if let held { release(held) }
        onCapture = nil
        onEnding = nil
        onLines = nil
        onError = nil
        onWaiting = nil
        rest?.cancel()
        microphone.stop()
        _ = player.listen(to: nil)
        player.stop()
        isMuted = true
        isClosing = true
        closedAt = Date()
        closed = done
        guard hasPending else { return finishClosing() }
        returnSpare()
        hold = BackgroundHold { [weak self] in self?.finishClosing() }
        Task {
            try? await Task.sleep(for: .seconds(TalkTurn.lastWait))
            finishClosing()
        }
    }

    /// 收尾时，备着没用上的授权先还回去，把名额让给下一段。
    /// 滑过去还没去连的，最后一小段声音里可能才听到人说话：等它定了去不去连再还，最多 0.35 秒。
    private func returnSpare() {
        guard isClosing, !stopped, !turns.values.contains(where: { $0.authorization == nil }) else { return }
        opening?.cancel()
        opening = nil
        guard let current = authorization, !turns.values.contains(where: { $0.authorization === current }) else { return }
        authorization = nil
        retireIfUnused(current)
    }

    /// 等到了、等够了，或者要给别的让出名额：不再等，断开。
    func finishClosing() {
        guard isClosing else { return }
        isClosing = false
        stop()
        closed?()
        closed = nil
        guard let hold else { return }
        self.hold = nil
        Task { [settling] in
            await settling?.value
            hold.release()
        }
    }

    /// 换了账户：没存的都不要了。
    func discard() {
        isClosing = false
        onLate = nil
        closed = nil
        unsaved = []
        for turn in turns.values { turn.archive = nil }
        stop()
        unsaved = []
        hold?.release()
        hold = nil
    }

    private func save(_ record: HistoryTurnRecord, in archive: Archive) {
        history?.record(record, sessionId: archive.id, kind: .faceToFace, startedAt: archive.startedAt, project: project)
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 界面测试用：当作说过这几句，都没存。
    func leaveForTest(_ lines: [SubtitleTranscript.Line]) {
        unsaved = lines.map {
            HistoryTurnRecord(id: $0.id.uuidString.lowercased(), sourceLanguage: "zh", targetLanguage: "en", sourceText: $0.source,
                              translatedText: $0.translation, completedAt: $0.completedAt ?? Date())
        }
    }

    /// 测试来电话用（见 `CallCheck`）：开话筒、来文字和译音、说完一轮，走的都是真的那条路，只是不连服务器。
    func openForTest(countsLinks: Bool = false) {
        enabled = true
        self.countsLinks = countsLinks
        isUnlinked = true
        startInput()
    }
    /// 界面测试用：`prepare`、`press` 走真的，连接只记下来。
    func unlinkForTest() {
        countsLinks = true
        isUnlinked = true
    }
    var hasStartedForTest: Bool { microphone.hasStartedForTest }
    func turnForTest(_ side: Side) -> UUID { makeTurn(side, source: "zh", target: "en").id }
    func textForTest(_ text: String, id: UUID) {
        handle(.subtitle(kind: .sourceFinal, text: text, segmentId: nil, targetLanguage: nil), id: id)
        handle(.subtitle(kind: .translationFinal, text: text, segmentId: nil, targetLanguage: nil), id: id)
    }
    /// 界面测试用：当作这一轮的连接通了、断了。
    func readyForTest(_ id: UUID) { handle(.ready, id: id) }
    func failForTest(_ id: UUID, _ code: URLError.Code) { failTurn(id, error: URLError(code)) }
    func errorForTest(_ id: UUID, _ code: String) { handle(.error(code: code, message: ""), id: id) }
    var recordingForTest: UUID? { recording?.id }
    func isSealedForTest(_ id: UUID) -> Bool { turns[id]?.sealed == true }
    func isGoneForTest(_ id: UUID) -> Bool { turns[id] == nil }
    /// 这一轮连上以后会从头发出去的声音。
    func packetsForTest(_ id: UUID) -> Data {
        guard var buffer = turns[id]?.socket.recording() else { return Data() }
        var data = Data()
        while let packet = buffer.nextPacket() { data += packet }
        return data
    }
    func takeMicrophoneForTest() { reportTaken() }
    func voiceForTest(_ data: Data, id: UUID) { audio(data, id: id) }
    func completeForTest(_ id: UUID) { complete(id) }
    /// 按话筒、滑过去、松手用真的 `press`、`turn`、`release`，说的话没处送，用完在这里收掉。
    func dropTalksForTest() { for id in Array(turns.keys) { complete(id) } }
    var hearsSpeakerForTest: Bool { microphone.isCancelling == false }
    var cancelsEchoForTest: Bool { microphone.isCancelling == true }
    #endif

    /// 都存进这一条。`isContinued`：是点回来接着翻的旧记录。
    func write(to archive: Archive, isContinued: Bool) {
        whole = archive
        hasBegun = isContinued
        self.isContinued = isContinued
    }

    /// 换了语言：前面的存好，后面的另起一条。有话没翻完时换不了语言，不会有半句落在中间。
    func beginAnotherRecord(_ archive: Archive) {
        saveUnsaved()
        whole = archive
        hasBegun = false
        isContinued = false
    }

    /// 没跟着录音存的句子也存进这一条。
    /// `project`：已经停了的那一段，这时才定放进哪个项目。
    func saveUnsaved(in project: HistoryStore.ReservedProject? = nil) {
        if let project { self.project = project }
        for record in unsaved { save(record, in: whole) }
        unsaved = []
    }

    private func audio(_ data: Data, id: UUID) {
        turns[id]?.hasResult = true
        guard !isMuted else { return }
        for item in timeline.audio(id, data: data) {
            player.enqueue(item.data, speaker: item.side, line: item.line, turn: item.turn)
        }
    }

    private func failTurn(_ id: UUID, error: Error) {
        guard let turn = turns[id] else { return }
        if reconnect(turn, after: error) { return }
        if error is URLError { turn.retry.broke(at: Date()) }
        if continueIfTalking(turn) { return complete(id) }
        complete(id)
        report(error, of: turn)
    }

    private func report(_ error: Error, of turn: Turn) {
        if error is TurnAudioBuffer.BufferError || (error as? URLError)?.code == .timedOut {
            onError?("翻译连接超时，请重新说一次")
        } else {
            onError?(turn.refusal ?? AppModel.describe(error))
        }
    }

    /// 连上过又断了的：从断的那一刻算，到点还没接上就停、就提示，卡在握手、申请会话里的也一样。接上了的不算在内。
    private func limitLoss(_ turn: Turn) {
        turn.lossLimit?.cancel()
        guard let deadline = turn.retry.deadline else { return }
        turn.lossLimit = Task { [weak self, weak turn] in
            guard (try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow) + 0.01))) != nil, let self, let turn else { return }
            // 手机的时间刚往回调过：还没到，再等。
            if turn.retry.isOver(at: Date()) { endLost() } else { limitLoss(turn) }
        }
    }

    /// 前一句连上过、断了还在接着试，这时又有人接着说：网是断的，不是从头就没有。
    /// 新的这句和它从同一刻算起，一起接着试；到点一起停，只提示一次。
    private func joinLoss(_ turn: Turn) {
        let others = turns.values.filter { $0 !== turn && $0.retry.deadline != nil }
        guard let lost = others.max(by: { ($0.retry.deadline ?? .distantPast) < ($1.retry.deadline ?? .distantPast) }) else { return }
        turn.retry = lost.retry.carriedOn()
        turn.loss = lost.loss
        turn.refusal = lost.refusal
        limitLoss(turn)
    }

    /// 前后两段一起断着的，一起停，只提示一次。
    private func endLost() {
        guard !stopped else { return }
        let now = Date(), lost = turns.values.filter { $0.retry.isOver(at: now) }.sorted { $0.began < $1.began }
        guard let first = lost.first else { return }
        for turn in lost { complete(turn.id) }
        // 还在申请的那一次没人等了：不留着，免得过一会儿又提示一遍。
        if opening != nil, !turns.values.contains(where: \.needsLink) {
            opening?.cancel()
            opening = nil
        }
        report(first.loss ?? URLError(.networkConnectionLost), of: first)
    }

    /// 一句话中途断线（换了网络、信号闪断）：声音都还在，换一条连接从头再翻一次，不用请人重说。
    /// 上游自己断开也一样。只试一次，用的人太多、服务正在重启时最多等 20 秒；说到一半换网络的，大约每秒试一次，最多 10 秒（`QuickRetry`）。从头就没有网、等超时了、已经出了结果的，照常提示。还按着话筒也不影响，接着收。
    private func reconnect(_ turn: Turn, after error: Error) -> Bool {
        guard !stopped, !turn.hasResult, let old = turn.authorization,
              !(error is TurnAudioBuffer.BufferError) else { return false }
        guard let cause = turn.retry.cause(of: error), let delay = turn.retry.next(cause, at: Date()) else { return false }
        turn.socket = makeSocket(turn.id, buffer: turn.socket.recording())
        turn.authorization = nil
        old.characters -= turn.characters
        turn.characters = 0
        timeline.restart(turn.id)
        onLines?(timeline.shown)
        // 握手就被拒绝：可能是这份授权用不了了，换一份；刚换过还被拒绝，就是服务还没起来，不再换。
        if (error as? URLError)?.code == .badServerResponse, !turn.hasChangedGrant {
            turn.hasChangedGrant = true
            if authorization === old { authorization = nil }
        }
        retireIfUnused(old)
        turn.loss = error
        limitLoss(turn)
        reportWaiting()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, turns[turn.id] === turn, turn.authorization == nil else { return }
            if let authorization = usableAuthorization {
                connect(turn, using: authorization)
                reportWaiting()
            } else {
                requestAuthorization()
            }
        }
        return true
    }

    private func complete(_ id: UUID) {
        guard let turn = turns.removeValue(forKey: id) else { return }
        microphone.cancel(id)
        turn.lossLimit?.cancel()
        if recording === turn {
            held = nil
            clearRecording()
        }
        turn.socket.cancel()
        reportWaiting()
        if let owner = turn.authorization {
            owner.samples += turn.samples
            retireIfUnused(owner)
        }
        for item in timeline.finish(id) where !stopped && !isMuted {
            player.enqueue(item.data, speaker: item.side, line: item.line, turn: item.turn)
        }
        // 没等到文字的占位句在这里消失。
        onLines?(timeline.shown)
        if isClosing, !stopped, turns.isEmpty { finishClosing() }
        if turns.isEmpty { keepTail(false) }
        releaseAudio()
    }

    /// 一份授权只能上报一次。等使用它的最后一轮结束后再结算。
    private func retireIfUnused(_ owner: Authorization) {
        guard authorization !== owner, !turns.values.contains(where: { $0.authorization === owner }) else { return }
        settling = settle(SessionSettlement(sessionId: owner.grant.sessionId, audioSeconds: owner.samples / AudioFormat.sampleRate,
                                            characters: owner.characters))
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        held = nil
        rest?.cancel()
        endReopening()
        opening?.cancel()
        opening = nil
        for id in Array(turns.keys) { complete(id) }
        if let current = authorization {
            authorization = nil
            retireIfUnused(current)
        }
        // 收尾时已经停过，这时播放的可能是下一段对话。
        if !isMuted {
            _ = player.listen(to: nil)
            player.stop()
        }
        microphone.stop()
        if let backgrounding { NotificationCenter.default.removeObserver(backgrounding) }
        backgrounding = nil
        if isClosing { finishClosing() }
    }
}

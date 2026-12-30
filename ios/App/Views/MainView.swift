import SwiftUI
import LiveTransCore

/// 主界面：单向翻译和面对面。底部面板两种模式共用（`FaceToFaceBar`），换模式时底下不动，只有白圈滑过去；
/// 上面的问候语、分隔线、顶栏一起变过去，见 `ModeStage`、`GreetingScene`（2026-12-26 Ralph 定）。
///
/// 单向翻译的字幕在 `SoloSubtitles`；面对面上下分屏在 `FaceToFaceSplitView`，两边各一个话筒轮流说。
/// 要点的提示都用同一枚状态胶囊（`NoticeCapsule`）：面对面从菜单键里分裂出来，单向翻译在顶栏右边原地出现。
/// 菜单键或向右滑打开侧边菜单（80:6848，`SideMenuPanel`），菜单底部账户行进设置首页（466:35768，`SettingsHomeView`）。
/// 菜单里的「翻译存档」全屏打开存档（`ArchiveScreen`，Figma 存档页 8:146：月历、单日时间轴、记录详情）。
struct MainView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var translator: TranslationController
    /// 后端开通的语言。进主界面取，没取到回前台再试；截图模式固定内置四种、不联网。
    @ObservedObject private var languages = SupportedLanguagesStore.app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    /// 正接着开场或登录进来；从别的路进来是 nil。
    @Environment(LaunchStage.self) private var launch: LaunchStage?

    @State private var source = DialLanguage.chinese
    @State private var target = DialLanguage.english
    /// 底栏上面那几行翻译卡胶囊。
    @State private var capsules = CapsuleStage()
    /// 底栏上的名字：点胶囊换一对时滑过去。
    @State private var names = NameSwipe()
    /// 在转盘上选的、还没有卡的那一对：排在最前面，虚线边，点加号存成卡。换一对就换掉，重开 App 就没了。
    @State private var loose: CardPair?
    /// 刚点过加号：在胶囊下次让开以前，它先留在最前面。
    @State private var keepsFront = false
    /// 刚存好，绿色的勾停一下。
    @State private var showsSaved = false
    @State private var saveTicks = 0
    /// 自己选过语言了：云端晚到的翻译卡不再替他换。
    @State private var hasChosen = false
    /// 正用着的卡被删了，或者换了默认：等没人说话时换成第一张。
    @State private var followsDefault = false
    @State private var editing: DialSide?
    /// 语言转盘停在哪：转盘和商标键一起转。
    @State private var spin: DialSpin
    /// 没开始时的问候语，用那一边的语言；单向翻译正中那句就是我方这一句。
    @State private var nearGreeting = Greeting(language: "zh")
    @State private var farGreeting = Greeting(language: "en")
    /// 底部是弧形，碰一下别处就压成一条。2026-12-27 起打开 App 直接是一条，弧形只在测试和截图里还用。
    @State private var arc = false
    @State private var mode: MainMode = .broadcast
    /// 换模式的动画走到哪了。
    @State private var modeStage: ModeStage
    /// 屏幕上的句子是哪种模式里说的。换走以后先淡掉，动画停稳了再收。
    @State private var linesMode: MainMode = .broadcast
    /// 屏幕上那些已经结束、存好了，等动画停稳就收。
    @State private var linesAreClosed = false
    /// 单向翻译每开始一次加一，字幕回到最新一句。
    @State private var listenTicks = 0
    @State private var showArchive = false
    /// 从侧边菜单「最近使用」点进来时直接打开的那条。
    @State private var archiveSession: String?
    /// 项目弹层（侧边菜单「项目」、分组标题）。
    @State private var showProjects = false
    /// 分组标题点进来时直接打开的项目。
    @State private var projectToOpen: String?
    /// 「在此项目新建翻译」：等项目页收走了再开始。
    @State private var projectToPrepare: HistoryProject?
    /// 设置首页（侧边菜单底部账户行进入）。
    @State private var accountCenter: AccountCenterModel?
    /// 侧边菜单用的账户数据，第一次打开菜单时建。
    @State private var menuAccount: AccountCenterModel?
    /// 侧边菜单开到哪了。
    @State private var menu: MenuStage
    /// 面对面的翻译连接开着。按过话筒或录音键就开，和有没有在录音无关。
    @State private var inConversation = false
    /// 正按着哪一侧的话筒。只认先按下的手指，两侧共用。
    @State private var heldMic: TranslationController.Side?
    /// 一方正在说时另一方已经按住了话筒：等那边松手，从那时起收这一方。
    @State private var waitingMic: TranslationController.Side?
    @State private var lock: TalkLock
    /// 面对面是讨论还是短频快（2026-12-29 Ralph 定）。
    @State private var duo: DuoStage
    /// 短频快里现在这一方是从什么时候开始说的，按触摸自己的时刻算。
    @State private var duoSince = Date.distantPast
    @AppStorage(DuoTalk.leftKey) private var isLeftHanded = false
    @State private var pressedAt = Date.distantPast
    /// 还没有句子时只轻点了一下话筒：「按住话筒说话」多留一会儿，不然一闪就没了。每点一次加一，留完归零。
    @State private var tapHint = 0
    /// 系统里的麦克风权限关着。进主屏、回到前台、开口失败时各看一次。
    @State private var microphoneDenied = false
    /// 切到过后台，或者刚打开：回来时才去问套餐、同步。只是拉一下通知中心不算。
    @State private var wasAway = true
    /// 权限关着时又按了话筒或录音键：让提示胶囊重新展开。
    @State private var micReminder = 0
    /// 点提示胶囊的文字后，看原因和错误代码的弹窗。内容单独存一份，关闭动画期间标题不会变空。
    @State private var openedNotice: CapsuleNotice?
    /// 同时有几种状态时先说哪个，和胶囊正画成什么样。
    @State private var notices = NoticeQueue()
    @State private var noticeStage: NoticeStage
    /// 单向翻译菜单键右边的详情键。
    @State private var detail: DetailStage
    /// 单向翻译屏幕上这一段在存档里的编号，也是副本；还没存进去就是 nil。
    @State private var soloSaved: String?
    @ScaledMetric(relativeTo: .body) private var fontScale: CGFloat = 1
    /// 连着耳机时，耳机那团和提醒怎么排；`holdsCapsule`：手指按在胶囊上。
    @State private var ears = HeadphoneCapsule(hasAsked: HeadphoneUse.hasAsked)
    @State private var holdsCapsule = false
    @AppStorage(SoloVoice.key) private var speaksSolo = true
    /// 商标键展开了没有、在不在专注界面；它们没停稳时胶囊先等着。
    @State private var keys: KeyStage
    /// 录音时间：平时在面板里，专注时装进键里。
    @State private var clocks: ClockStage
    @State private var showsNotice = false
    /// 面对面那条中线拉到哪了，和两句问候语各多高。
    @State private var pull = MidlineStage()
    @State private var greetingRoom: MidlinePage.Greeting?
    /// 点回一条旧记录：上次停的地方那条「New」。
    @State private var newMarks = NewMarkStage()
    /// `app.history.saveFailed` 的副本：主屏不直接观察存档，变了要自己收。
    @State private var saveFailed = false
    /// 云端历史满了、还没点过「去清理」，也是副本。
    @State private var showsCloudFull = false
    /// 只给截图入口用：底栏录音键固定在「录音中」，呼吸冻结在某一刻。
    private let keyPreview: RecordKeyPreview?
    /// 用量已用完时点「查看」打开用量页。
    @State private var usageAccount: AccountCenterModel?
    /// 存档、项目、设置、用量盖着主屏，或者正往下收：提示先等着，和菜单开着一样。
    @State private var isCovered = false
    /// 只给截图入口用：固定显示这一种提示胶囊。
    private let noticePreview: CapsuleNotice?
    /// 截图入口摆出来的提示，点了「知道了」。
    @State private var hidesPreview = false
    /// 只给截图入口用：一进来就打开侧边菜单。
    private let opensMenu: Bool

    init(translator: TranslationController, opensDial: Bool = false, faceToFace: Bool = false,
         initialSource: DialLanguage? = nil, initialTarget: DialLanguage? = nil, keyPreview: RecordKeyPreview? = nil, opensMenu: Bool = false,
         conversation: Bool = false, arc: Bool = LaunchScreen.opensArc, noticePreview: CapsuleNotice? = nil,
         lockPreview: TalkLock? = nil, keysPreview: KeyStage.Still? = nil, menuPreview: MenuStage.Still? = nil, switchFrames: Int? = nil, clockSeconds: Int? = nil,
         duoPreview: DuoStage.Still? = nil) {
        self.translator = translator
        self.opensMenu = opensMenu
        self.keyPreview = keyPreview
        let target = Self.launchLanguage("-LTLanguage") ?? initialTarget ?? .english
        _target = State(initialValue: target)
        _spin = State(initialValue: DialSpin(position: CGFloat(DialLanguage.index(of: target))))
        if let language = Self.launchLanguage("-LTSourceLanguage") ?? initialSource { _source = State(initialValue: language) }
        if opensDial { _editing = State(initialValue: .target) }
        _modeStage = State(initialValue: ModeStage(isFace: faceToFace, stillFrames: switchFrames))
        if faceToFace {
            _mode = State(initialValue: .faceToFace)
            _linesMode = State(initialValue: .faceToFace)
        }
        if conversation { _inConversation = State(initialValue: true) }
        if arc { _arc = State(initialValue: true) }
        let lock = lockPreview ?? TalkLock(), noticeStage = NoticeStage()
        _lock = State(initialValue: lock)
        _noticeStage = State(initialValue: noticeStage)
        _detail = State(initialValue: DetailStage(notices: noticeStage))
        let clocks = ClockStage(still: clockSeconds ?? (conversation ? 192 : nil))
        _clocks = State(initialValue: clocks)
        let menu = MenuStage(still: opensMenu ? menuPreview ?? .init() : nil, motion: MotionStill.current)
        let keys = KeyStage(notices: noticeStage, lock: lock, clocks: clocks, still: keysPreview, menuFold: menu.fold, motion: MotionStill.current)
        let duo = DuoStage(isFace: faceToFace, lock: lock, still: duoPreview)
        keys.use(duo: duo.isDuo)
        _duo = State(initialValue: duo)
        // 商标跟着菜单收成「×」；菜单一动，小键赶紧收。
        menu.onMove = { [weak menu] in
            if let menu { keys.follow(fold: menu.fold, isHurried: menu.isLeading) }
        }
        _menu = State(initialValue: menu)
        _keys = State(initialValue: keys)
        self.noticePreview = noticePreview
    }

    private var isFace: Bool { mode == .faceToFace }

    /// 胶囊那一行现在说的：连着耳机时可能是耳机那团。
    private var shownNotice: NoticeQueue.Front? {
        let phones = translator.headphones
        return ears.first(notices.front, use: phones.use, sounding: phones.places, isFocused: modeStage.showsFaceCapsule && keys.isFocused,
                          isSwapped: phones.isSwapped)
    }

    /// 耳机那团先别弹：有人正在说、按着话筒，转盘开着，正在换一种翻译。
    private var isBusyForEars: Bool {
        isFace && (talkingSide != nil || heldMic != nil) || panelIsOpen || modeStage.isMoving
    }

    /// 底栏正展开成转盘，或者是弧形。
    private var panelIsOpen: Bool { editing != nil || arc }

    /// 正在录音。
    private var isRecording: Bool { translator.recordingSince != nil }

    /// 单向翻译的麦克风开着（含正在连接）。
    private var isListening: Bool { !isFace && translator.isActive }

    /// 单向翻译屏幕上的句子，最后可能是占着位、还没有字的那一行。
    private var soloLines: [SubtitleTranscript.Line] { linesMode == .broadcast ? translator.soloLines : [] }
    private var faceLines: [SubtitleTranscript.Line] { linesMode == .faceToFace ? translator.lines : [] }

    /// 点面板外面、开始说话、开始或结束对话、打开菜单，都把转盘缩回去。
    private func collapsePanel() {
        guard panelIsOpen else { return }
        withAnimation(LT.Motion.panel(reduceMotion)) {
            editing = nil
            arc = false
        }
    }

    private func setConversation(_ active: Bool) {
        collapsePanel()
        inConversation = active
    }

    /// 没有字幕就一直显示问候语。拒绝麦克风只是失败，不能把问候语收掉。
    private var scene: ModeSwitch.Scene {
        let showsHint = inConversation && tapHint > 0
        let isTalking = isFace && (isRecording || talkingSide != nil || heldMic != nil || showsHint)
        return ModeSwitch.Scene(greetsSolo: soloLines.isEmpty && !isListening, greetsFace: faceLines.isEmpty && !isTalking,
                                isCalm: reduceMotion)
    }

    private var conversationInputVisible: Bool {
        scenePhase == .active && !hasCover
    }

    /// 讨论里锁住了话筒：拉一下通知中心、控制中心不断，真的切走才断（2026-12-30 Ralph 定）。没锁、手指按着的照旧。
    private var keepsTalking: Bool { scenePhase == .inactive && lock.isLocked && heldMic != nil && !hasCover }

    private var hasCover: Bool { showArchive || showProjects || accountCenter != nil || usageAccount != nil }

    /// 话筒用不了：变暗（面对面两只一起），提示胶囊一直在。
    private var isMicOff: Bool {
        let denied = TranslationController.microphoneDenied
        if let noticePreview { return noticePreview == .failure(denied) }
        return microphoneDenied || translator.phase == .failed(denied)
    }

    /// 截图和界面测试的固定画面不看这台机器的权限。
    private func refreshMicrophoneAccess() {
        guard LaunchScreen.name == nil else { return }
        let wasDenied = microphoneDenied
        microphoneDenied = AudioSessionSetup.isMicrophoneDenied
        if wasDenied, !microphoneDenied, translator.phase == .failed(TranslationController.microphoneDenied) {
            translator.clearFailure()
        }
    }

    /// 正在收音、录音：这时手机不自己震，声音会被收进去。出错停下来的不算。
    private var isHearing: Bool {
        if case .failed = translator.phase { return false }
        return isListening || talkingSide != nil || heldMic != nil || isRecording
    }

    /// 面对面里正在收音的一方。
    private var talkingSide: TranslationController.Side? {
        inConversation && translator.isActive ? translator.side : nil
    }

    /// 这一方的话筒现在按了没用：另一方正按着说，先按的优先。
    /// 另一方锁住了就不算：一按就结束那一句、换这一方说（2026-12-26 Ralph 定）。
    private func isBlocked(_ side: TranslationController.Side) -> Bool {
        // 短频快里我这枚一直按得到：对方还没说完时圈顿一下，锁着的一按就接过来。
        if duo.isDuo, side == .near { return false }
        let other: TranslationController.Side = side == .near ? .far : .near
        // 刚按下、还在连服务时 talkingSide 还是空的，所以也看手指按着哪一只。
        return !lock.isLocked && heldMic != side && (heldMic == other || talkingSide == other)
    }

    // MARK: - 侧边菜单（80:6848）

    /// 主屏整块右移露出侧边菜单。菜单键点开；从字幕上往右划也能拉开，跟手。
    /// 从哪个键打开就从哪个键关上；点露出来的主屏、按住它的边或者在菜单上往左划，也关上（2026-12-26 Ralph 定）。
    var body: some View {
        // 在这里就读：只在里面那层、菜单露出来以后才读的话，点菜单键那一刻才填上的账户不会让主页重画，菜单开出来是空的。
        let account = menuAccount
        return GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let u = w / 393
            ZStack(alignment: .topLeading) {
                LT.Color.page
                if menu.isShown, let account {
                    menuPanel(account, unit: u, titleY: Self.topRowY * h / 852)
                        .frame(width: SideMenuLayout.panelWidth * u, height: h)
                        .allowsHitTesting(menu.isOpen)
                }
                screen
                    .frame(width: w, height: h)
                    .modifier(MenuPage(menu: menu, unit: u, isRoundScreen: h > 2 * w))
                MenuDrag(menu: menu, travel: SideMenuLayout.panelWidth * u,
                         canOpen: { menuDragArea(h).contains($0.y) && !isOnCapsules($0.y, size: proxy.size) },
                         isFree: { editing == nil && heldMic == nil && !keys.isOpen },
                         seen: { seenNotice }, onBegin: readyMenu, onOpen: refreshMenu)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .modifier(HandTrace())
        .onAppear {
            if opensMenu || MotionStill.current?.showsMenu == true, menuAccount == nil { menuAccount = app.makeAccountCenter() }
        }
    }

    private func menuPanel(_ account: AccountCenterModel, unit: CGFloat, titleY: CGFloat) -> some View {
        SideMenuPanel(history: app.history, account: account, menu: menu, ongoing: ongoing, unit: unit, titleY: titleY,
                      opened: showProjects ? projectToOpen : nil,
                      onNewTranslation: newTranslation,
                      onOngoing: { menu.close(hit: SideMenuPanel.ongoingID) },
                      onArchive: { openArchive(nil) },
                      onProjects: { openProjects(nil) },
                      onOpenProject: { openProjects($0) },
                      onOpenSession: continueRecord,
                      onNewInProject: startInProject,
                      onAccount: { accountCenter = account })
    }

    /// `y`：手指按在屏幕上哪个高度，菜单从那里荡开。
    private func openMenu(from y: CGFloat) {
        let seen = seenNotice
        readyMenu()
        keys.close()
        menu.open(from: y, seen: seen)
        refreshMenu()
    }

    private func readyMenu() {
        collapsePanel()
        if menuAccount == nil { menuAccount = app.makeAccountCenter() }
    }

    /// 别的设备上新说的、删掉的，菜单里也跟着变。
    private func refreshMenu() {
        if let model = menuAccount { Task { await model.refresh() } }
        Task { await app.history.sync() }
    }

    /// 点了开关菜单的那枚键。
    private func toggleMenu(from y: CGFloat) {
        guard !menu.hasDragged else { return }
        if menu.isOpen { menu.close() } else { openMenu(from: y) }
    }

    /// 胶囊正开着的那一条，已经看到过了。
    private var seenNotice: String? {
        if keys.isOpen { return keys.seen }
        return noticeStage.isCircle ? nil : noticeStage.notice?.text
    }

    /// 正在进行的这一段：菜单「最近使用」的第一行。
    private var ongoing: MenuOngoing? {
        let lines = isFace ? faceLines : soloLines
        guard !linesAreClosed, !lines.isEmpty || translator.isActive || isRecording else { return nil }
        // 点回来的旧记录，还没接着说：它就是列表里那一条，留在原处。
        let continued = translator.continuedID
        guard continued == nil || needsEnding else { return nil }
        let library = app.history.library
        let title = continued.flatMap { library.session(library.current($0))?.title } ?? ""
        let home = DialLanguage.prefersEnglish ? "en" : "zh"
        return MenuOngoing(isFaceToFace: isFace, language: title.isEmpty ? (target.id == home ? source : target).displayName : title,
                           sentence: (continued == nil ? lines.first { !$0.source.isEmpty } : lines.last { !$0.source.isEmpty })?.source ?? "", isRecording: isRecording,
                           recordIDs: Set(translator.ongoingRecords.map(library.current)))
    }

    /// 从哪一段往右滑能拉开菜单：转盘以上。面对面时上半屏是对方的，只认中线以下，
    /// 和菜单键挪到我方这边同一个道理，免得对方误开（2026-12-26）。
    private func menuDragArea(_ h: CGFloat) -> Range<CGFloat> {
        // 单向顶上那一排键下面才算。
        if isFace {
            let area = MidlinePage.menuArea(below: Double(pull.middle(keys.isFocused ? 1 : 0)), isFocused: keys.isFocused)
            return CGFloat(area.lowerBound) * h / 852 ..< CGFloat(area.upperBound) * h / 852
        }
        let top: CGFloat = 110
        // 专注时面板不在，字幕一直铺到最底下那排键上面。
        return top * h / 852 ..< (keys.isFocused ? Self.focusKeysTop : FaceToFaceLayout.panelTop) * h / 852
    }

    private func openArchive(_ session: String?) {
        // 连点两行只进一页。
        guard !showArchive, !showProjects else { return }
        // 菜单留在底下，返回时回到菜单（2026-12-28 Ralph 定）。
        archiveSession = session
        // 点开的一条自己从右边进来；整个存档照旧从下面盖上来。
        if session == nil { showArchive = true } else { EdgeDoor.still { showArchive = true } }
    }

    /// 单向翻译屏幕上这一段，存档里已经有的那一条；还没存的没有详情可看。
    private var detailRecord: String? {
        isFace || linesAreClosed ? nil : soloSaved
    }

    /// 存档变了，或者屏幕上换了一段。
    private func noteSolo(_ library: HistoryLibrary) {
        let id = library.current(translator.soloRecord), saved = library.session(id) == nil ? nil : id
        if soloSaved != saved { soloSaved = saved }
    }

    /// 单向的胶囊最多多长才碰不到详情键。
    private func roomBesideDetail(_ width: CGFloat) -> CGFloat {
        let unit = width / 393, key = ArchiveTopBarMetrics.key
        return width - (Self.menuX * unit + DetailKeyMotion.travel + key / 2 + 8) - (ArchiveTopBarMetrics.inset * unit + key + NoticeRow.gap)
    }

    /// 单向的胶囊最多多长：左边离菜单键 12、右边离缩放键 12。
    private func soloRoom(_ width: CGFloat) -> CGFloat {
        let unit = width / 393, key = ArchiveTopBarMetrics.key
        return width - (Self.menuX * unit + key / 2 + NoticeRow.gap) - (ArchiveTopBarMetrics.inset * unit + key + NoticeRow.gap)
    }

    /// 胶囊正要展开，拉满了会碰到详情键。
    private func coversDetail(_ front: NoticeQueue.Front?, width: CGFloat) -> Bool {
        guard let front, !front.isCircle, !isFace else { return false }
        return NoticeCapsule.fullLength(front.notice, scale: fontScale, maxLength: soloRoom(width)) > roomBesideDetail(width)
    }

    private func detailInput(_ width: CGFloat) -> DetailStage.Input {
        let isWanted = detailRecord != nil && menu.isAway && !modeStage.isMoving
        return .init(isWanted: isWanted, isBlocked: isWanted && !noticesWait && coversDetail(shownNotice, width: width),
                     room: roomBesideDetail(width), isCalm: reduceMotion, haste: noticeHaste)
    }

    /// 交给胶囊画的：会碰到详情键的，等它融回菜单键再展开；这时已经是小圆的先还是小圆。
    private func waitingForDetail(_ front: NoticeQueue.Front?, width: CGFloat) -> NoticeQueue.Front? {
        guard var front, !detail.isClear, coversDetail(front, width: width) else { return front }
        guard noticeStage.notice != nil else { return nil }
        front.isCircle = true
        return front
    }

    /// 看这条记录的详情。正在录的音先停下来，一起存进去。
    private func openDetail() {
        guard let id = detailRecord else { return }
        collapsePanel()
        if isRecording { translator.stopRecording() }
        openArchive(id)
    }

    /// 点「最近使用」里的一条：正在翻的自动存好，回到那条的主屏，语言相同，停在上次最后一句，话筒不开（2026-12-30 Ralph 看过小样定的）。
    /// 不知道是哪种主屏的、只有录音没有字的，照旧打开详情。
    private func continueRecord(_ id: String) {
        guard !showArchive, !showProjects else { return }
        // 屏幕上就是它：收起菜单就行。
        guard id != translator.continuedID.map(app.history.library.current) else { return menu.close(hit: id) }
        let mine = [source.id] + app.preferences.current.languagePairs.map(\.sourceLanguage)
        guard let session = app.history.library.session(id), let talk = ResumedTalk(session, mine: mine) else { return openArchive(id) }
        closeCurrent()
        app.history.pendingProject = nil
        let isFaceToFace = talk.kind == .faceToFace
        if isFace != isFaceToFace {
            // 菜单还盖着，直接换过去，不播切换的动画。
            if keys.isFocused { keys.setFocus(false) }
            mode = isFaceToFace ? .faceToFace : .broadcast
            duo.show(isFace: isFaceToFace)
            modeStage.settle(isFace: isFaceToFace)
        }
        linesMode = mode
        linesAreClosed = false
        // 有一种现在用不了：语言不换，接着说就另起一条。
        if let from = usable(talk.source), let to = usable(talk.target), from != to {
            source = from
            target = to
            noteChoice()
        }
        translator.setLanguages(source: source.bcp47, target: target.bcp47)
        if translator.continueTalk(talk) { newMarks.show(after: talk.lines, isStill: reduceMotion) } else { newMarks.clear() }
        menu.close(hit: id)
    }

    /// 屏幕上这一段收掉：没存的自动存好，正在翻的最后一句翻完也存，正在录的音停下来一起存。
    private func closeCurrent() {
        if !needsEnding {
            startOver()
        } else if isFace {
            translator.closeConversation()
            setConversation(false)
        } else {
            translator.closeSolo()
            collapsePanel()
        }
        translator.headphones.startOver()
    }

    private func openProjects(_ project: String?) {
        guard !showArchive, !showProjects else { return }
        projectToOpen = project
        if project == nil { showProjects = true } else { EdgeDoor.still { showProjects = true } }
    }

    /// 「在此项目新建翻译」：回主屏，语言换成项目的默认语言，下一段翻译放进这个项目。
    /// 正在翻的自动存好，不问（2026-12-30 Ralph 定，和「新建翻译」一样）。
    private func startInProject(_ project: HistoryProject) {
        // 从菜单点开的那个项目已经往右退出去了，不再往下收一遍。
        let isOut = showProjects && projectToOpen != nil
        if isOut { EdgeDoor.still { showProjects = false } } else { showProjects = false }
        if isOut {
            // 等它真的收走：和收菜单的动画挤在一起，页面会被带着又往下收一遍（52530533601、52563078654）。
            projectToPrepare = project
        } else {
            DispatchQueue.main.async { begin(in: project) }
        }
    }

    private func begin(in project: HistoryProject) {
        closeCurrent()
        prepare(in: project)
        menu.close()
    }

    private func projectsClosed() {
        if let project = projectToPrepare {
            projectToPrepare = nil
            begin(in: project)
        }
    }

    /// 正在翻译、正在录音，或者还有没翻完、没存的句子：收掉以前要先存好。
    private var needsEnding: Bool {
        translator.isActive || isRecording || translator.hasUnsaved || translator.hasPending
    }

    /// 没什么要存的，直接回到没开始的样子。
    private func startOver() {
        if isFace { endConversation() } else { translator.stopListening() }
        translator.clearLines()
        // 之前选过「在此项目新建翻译」却没翻：这次是普通的新建，不再放进那个项目。
        app.history.pendingProject = nil
    }

    private func usable(_ id: String?) -> DialLanguage? {
        let enabled = languages.enabledCodes
        return DialLanguage.all.first { $0.id == id && $0.isEnabled(in: enabled) }
    }

    private func prepare(in project: HistoryProject) {
        // 只换成后端开通了的语言；两边一样或没开通就保持现在的。
        if let from = usable(project.sourceLanguage), let to = usable(project.targetLanguage), from != to {
            source = from
            target = to
            noteChoice()
        }
        app.history.pendingProject = project.id
    }

    /// 「新建翻译」：正在翻的自动存好，不问（2026-12-30 Ralph：「当前的也要自动保留啊」）。
    private func newTranslation() {
        closeCurrent()
        menu.close()
    }

    /// 画面和各种反应分成几段写，编译器一口气算不完一整串。
    private var screen: some View {
        covers(watch(cards(greet(duoWatch(page)))))
            #if DEBUG || PREVIEW_BYPASS
            .overlay(alignment: .topLeading) { EdgeTraceElement() }
            .overlay(alignment: .topLeading) { RowTraceElement() }
            #endif
    }

    private var page: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            // 393×852 画板坐标。CI 固定用 iPhone 15 Pro，这里按画板比例铺到实际屏幕。
            let sx = w / 393
            let sy = h / 852
            ZStack(alignment: .topLeading) {
                LT.Color.page
                // 换模式的途中两边都在，各自跟着动画淡入淡出。
                if isFace || modeStage.isTurning {
                    FaceToFaceSplitView(lines: faceLines, talking: talkingSide, inConversation: inConversation,
                                        near: source, far: target, keys: keys, pull: pull, duo: duo, marks: newMarks, sx: sx, sy: sy)
                        .environment(\.voicedLines, duo.isDuo ? translator.voicedLines : [])
                        .opacity(scene.greetsFace ? 0 : 1)
                        .animation(LT.Motion.appear, value: scene.greetsFace)
                        .modifier(ModeFade(stage: modeStage) { $0.faceOpacity })
                        .allowsHitTesting(isFace && !scene.greetsFace)
                        .accessibilityHidden(!isFace || scene.greetsFace)
                }
                if !isFace || modeStage.isTurning {
                    solo(sx: sx, sy: sy)
                        .opacity(scene.greetsSolo ? 0 : 1)
                        .animation(LT.Motion.appear, value: scene.greetsSolo)
                        .modifier(ModeFade(stage: modeStage) { $0.soloOpacity })
                        .allowsHitTesting(!isFace && !scene.greetsSolo)
                        .accessibilityHidden(isFace || scene.greetsSolo)
                }
                if panelIsOpen {
                    // 手指一碰到面板外面就缩回；这一下不带动字幕滚动。
                    Color.clear
                        .frame(width: w, height: h)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in collapsePanel() })
                        .accessibilityHidden(true)
                }
                // 排在上面那层之后：弧形、转盘开着时，语言名照样点得到。
                PanelBending(isOpen: panelIsOpen, ring: hasRing ? 1 : 0, headStart: capsules.headStart) { progress, ring in
                    GreetingScene(stage: modeStage, isFace: isFace, near: source, far: target, soloText: soloGreeting,
                                  nearText: greetingText(.near), farText: greetingText(.far), editing: editing,
                                  progress: progress, ring: ring, capsules: capsuleRoom(CGSize(width: w, height: h)),
                                  keys: keys, pull: pull, duo: duo, marks: faceLines.isEmpty ? nil : newMarks, sx: sx, sy: sy,
                                  canEdit: languagesEnabled, onSide: editLanguage)
                }
                .onPreferenceChange(GreetingRoom.self) { greetingRoom = $0 }
                if isFace { midline(CGSize(width: w, height: h), sx: sx, sy: sy) }
                LaunchCover(unit: sx)
                if isFace {
                    KeyShade(keys: keys) { faceRow(0, 0, size: CGSize(width: w, height: h), sx: sx, focus: $0) }
                }
                // 翻译卡胶囊：底边离底栏 12。面板上来时选中的那枚跟着走，画在面板上面。
                CapsuleLayer(stage: capsules)
                    .frame(width: w, height: CapsuleStage.bandHeight)
                    .offset(y: Self.barTop(CGSize(width: w, height: h)) - CapsuleStage.bandHeight)
                FocusGlow(keys: keys, clocks: clocks, spots: focusSpots(w, sx: sx, sy: sy), growing: 1)
                bar.environment(\.capsuleStage, capsules).environment(\.nameSwipe, names).modifier(LaunchRise(unit: sx))
                PanelBending(isOpen: panelIsOpen, ring: 0, headStart: capsules.headStart) { progress, _ in
                    CapsuleFlight(stage: capsules, progress: progress, language: pointed, size: CGSize(width: w, height: h), unit: sx)
                }
                CapsuleFollower(stage: capsules, keys: keys, notices: noticeStage, menu: menu, spin: spin, isFace: isFace, language: pointed,
                                width: w, inset: ArchiveTopBarMetrics.inset * sx, unit: sx)
                // 录音时间在面板里、两种语言正中间；贴着屏幕底边量，和面板一样（2026-12-27 做进 App）。
                PanelBending(isOpen: panelIsOpen, ring: 0, headStart: capsules.headStart) { progress, _ in
                    PanelClock(clocks: clocks, keys: keys, dial: progress, unit: sx, isFace: isFace)
                }
                .frame(width: w, height: h, alignment: .bottomLeading)
                // 顶栏排在转盘后面画：转盘的旁白分组有整屏大，盖在上面时旁白和测试都点不到对方话筒。
                // 面对面时菜单键在我方右下角：左上角就在对方手边，容易误按（2026-12-26 Ralph 定）。
                // 胶囊在菜单键底下：面对面时它从菜单键里分裂出来，连着时菜单键的底也归它画。两个都沿着同一条线，跟着转盘一起弯。
                PanelBending(isOpen: panelIsOpen, ring: hasRing ? 1 : 0, headStart: capsules.headStart) { progress, ring in
                    let size = CGSize(width: w, height: h)
                    FocusMoving(keys: keys) { focus in
                        noticeLayer(faceRow: faceRow(progress, ring, size: size, sx: sx, focus: focus), size: size, sx: sx, sy: sy)
                    }
                }
                Group { topKeys(CGSize(width: w, height: h), sx: sx, sy: sy) }.modifier(LaunchKeys())
                // 菜单打开时压暗整页，只有开关菜单的那枚键还亮着。
                MenuVeil(menu: menu)
                Group { menuKeys(CGSize(width: w, height: h), sx: sx, sy: sy) }.modifier(LaunchKeys())
                // 点了别处小键就收起来；这一下照样算数，按话筒就直接开始说。
                TouchWatch(onDown: { touchedAway($0, size: CGSize(width: w, height: h), sx: sx, sy: sy) }, onMove: { _ in }, onUp: {})
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(width: w, height: h)
            .onChange(of: capsuleInput(CGSize(width: w, height: h)), initial: true) { _, input in capsules.update(input) }
        }
        .ignoresSafeArea()
        .onAppear { Hand.ready() }
        .onChange(of: clockInput, initial: true) { _, input in clocks.show(input) }
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: detailInput(proxy.size.width), initial: true) { _, input in detail.show(input) }
            }
            .ignoresSafeArea()
        }
        // 小键展开和大转盘展开，同时只有一个。
        .onChange(of: keys.isOpen) { _, isOpen in if isOpen { collapsePanel() } }
        .onChange(of: isNearTalking, initial: true) { _, isTalking in keys.isNearTalking = isTalking }
    }

    /// 顶栏那一行：左上角对方话筒，右上角缩放键。单向的菜单键在 `menuKeys`。
    @ViewBuilder private func topKeys(_ size: CGSize, sx: CGFloat, sy: CGFloat) -> some View {
        let w = size.width
        if isFace, showsFarMic {
            TalkLockKey(side: .far, lock: lock, isTalking: talkingSide == .far, isEnding: translator.isTalkEnding,
                        isDimmed: isBlocked(.far) || isMicOff) { touchMic(.far, .toggle) }
                .modifier(HeldScale(isHeld: heldMic == .far && !lock.far.isOut))
                .position(x: ArchiveTopBarMetrics.inset * sx + FaceToFaceLayout.farMicWidth / 2, y: Self.topRowY * sy)
        }
        // 左上角：单向翻译是菜单键，面对面是对方话筒；换模式时原地拉长、线弯过去，途中由 `MenuMicKey` 画。
        if modeStage.isMoving {
            MenuMicKey(stage: modeStage, menuX: Self.menuX * sx - ArchiveTopBarMetrics.key / 2,
                       micX: ArchiveTopBarMetrics.inset * sx,
                       flip: duo.showsFlip ? FlipMic(round: 1, flip: duo.isFlipped ? 1 : 0) : nil)
                .frame(width: w)
                .position(x: w / 2, y: Self.topRowY * sy)
        }
        // 短频快：长胶囊收成「翻正」。排在对方话筒底下：换回讨论的途中一按话筒，蓝边马上亮在上面。
        if isFace, duo.showsFlip {
            FlipKey(duo: duo, isHidden: modeStage.isMoving) { duo.toggleFlip() }
                .padding(.leading, ArchiveTopBarMetrics.inset * sx)
                .frame(width: w, alignment: .leading)
                .position(x: w / 2, y: Self.topRowY * sy)
                .transition(.identity)
        }
        if isFace, showsFarMic {
            farMic
                .padding(.leading, ArchiveTopBarMetrics.inset * sx)
                .frame(width: w, alignment: .leading)
                .position(x: w / 2, y: Self.topRowY * sy)
        }
        if !isFace || modeStage.isTurning {
            ZoomKey(keys: keys, stage: noticeStage) {
                collapsePanel()
                keys.zoom()
            }
            .modifier(ModeZoom(stage: modeStage))
            .allowsHitTesting(!isFace)
            .accessibilityHidden(isFace)
            .position(x: w - ArchiveTopBarMetrics.inset * sx - ArchiveTopBarMetrics.key / 2, y: Self.topRowY * sy)
        }
    }

    /// 开关菜单的那枚键：面对面是商标键，单向是左上角的菜单键。画在压暗的那层上面。
    @ViewBuilder private func menuKeys(_ size: CGSize, sx: CGFloat, sy: CGFloat) -> some View {
        if isFace || modeStage.isTurning {
            PanelBending(isOpen: panelIsOpen, ring: hasRing ? 1 : 0, headStart: capsules.headStart) { progress, ring in
                brandKey(size: size) { faceRow(progress, ring, size: size, sx: sx, focus: $0) }
            }
            .modifier(MenuKeyShift(menu: menu, keys: keys, unit: sx))
        }
        if !isFace {
            DetailKey(stage: detail, action: openDetail)
                .position(x: Self.menuX * sx, y: Self.topRowY * sy)
                .opacity(modeStage.isMoving ? 0 : 1)
            // 点偏到圆角外面一点也算（方框的左上角离圆心 30），和商标键一样四周放宽 8，样子不变。
            menuButton(from: Self.topRowY * sy) { menuFace().opacity(modeStage.isMoving ? 0 : 1).contentShape(Circle().inset(by: -8)).contentShape(.accessibility, Circle()) }
                .position(x: Self.menuX * sx, y: Self.topRowY * sy)
        }
    }

    // MARK: - 翻译卡胶囊（画板「自定义」，2026-12-27 做进 App）

    private var pair: CardPair { CardPair(source, target) }

    /// 转盘指针指着的那一种。
    private var pointed: DialLanguage { editing == .source ? source : target }

    /// 底栏上沿离屏幕顶多远。
    private static func barTop(_ size: CGSize) -> CGFloat {
        size.height - (FaceToFaceLayout.pageHeight - FaceToFaceLayout.barTop) * size.width / FaceToFaceLayout.pageWidth
    }

    private func isOnCapsules(_ y: CGFloat, size: CGSize) -> Bool {
        capsules.isHome && y >= Self.barTop(size) - CapsuleStage.clearance - capsules.height
    }

    /// 存过的卡，按「自定义」里的顺序；还没有卡的那一对排在最前面。
    private var cardCapsules: [CardCapsule] {
        let saved = app.preferences.current, enabled = languages.enabledCodes
        func capsule(_ pair: CardPair, _ style: CardCapsule.Style) -> CardCapsule? {
            guard let two = pair.languages else { return nil }
            return CardCapsule(pair: pair, style: style, isUsable: languages.source == .fixed || (two.source.isEnabled(in: enabled) && two.target.isEnabled(in: enabled)))
        }
        var all = saved.languagePairs.compactMap { capsule($0, .card) }
        guard let loose else { return all }
        let isSaved = saved.contains(loose)
        guard !isSaved || keepsFront else { return all }
        if isSaved { all.removeAll { $0.pair.matches(loose) } }
        if let front = capsule(loose, showsSaved ? .justSaved : isSaved ? .card : .loose(canSave: !saved.isFull)) { all.insert(front, at: 0) }
        return all
    }

    /// 屏幕矮，少一行，不压到问候语。
    private static func capsuleLimit(_ size: CGSize) -> Int { size.height < 1.9 * size.width ? 2 : 3 }

    /// 单向翻译时胶囊那几行占多高，问候语按它让位。胶囊暂时让开（面板、专注）另有算法，这里只跟卡的数量走，位置不会跳两次。
    private func capsuleRoom(_ size: CGSize) -> CGFloat {
        guard cardCapsules.count > 1 else { return 0 }
        let rows = CapsuleFlow.rowCount(cardCapsules.count, isFace: false, limit: Self.capsuleLimit(size))
        return CGFloat(rows) * CapsuleFlow.pitch - CapsuleFlow.gap + CapsuleStage.clearance
    }

    private func capsuleInput(_ size: CGSize) -> CapsuleStage.Input {
        let greets = isFace ? scene.greetsFace : scene.greetsSolo
        return .init(capsules: cardCapsules, pair: pair, isFace: isFace,
                     limit: Self.capsuleLimit(size), page: size.width,
                     isWanted: greets && !keys.isFocused && launch?.isLanded != false,
                     isPanelOpen: panelIsOpen, isTurning: editing == .source, canFlow: conversationInputVisible && menu.isAway && usageAccount == nil && !showsNotice,
                     stillTurn: modeStage.stillTime)
    }

    private func cards(_ content: some View) -> some View {
        content
            .feel(.saved, trigger: saveTicks)
            .onAppear {
                capsules.onSelect = pick
                capsules.onSave = saveLoose
                capsules.turnTime = { [modeStage] in modeStage.turn.turnTime(toFace: $0) }
                capsules.keyGrowth = { [modeStage] in modeStage.turn.key }
            }
            // 这两样抓着整个主页，退出登录时松开。
            .onDisappear {
                capsules.onSelect = { _ in }
                capsules.onSave = {}
            }
            .onChange(of: app.preferences.current.languagePairs) { old, new in cardsChanged(from: old, to: new) }
            .onChange(of: canFollowDefault) { _, can in if can { adoptDefault() } }
            // 刚存好的那张等胶囊让开了，再回到它在列表里的位置。
            .onChange(of: capsules.isHome) { _, isHome in
                // 只是换模式、几行合成一行：没让开，不动。
                if !isHome, capsules.merge == nil, keepsFront {
                    keepsFront = false
                    showsSaved = false
                    loose = nil
                }
            }
    }

    /// 点了一枚胶囊：排在后面的，名字从右边进来；排在前面的从左边。
    private func pick(_ next: CardPair) {
        guard languagesEnabled else { return }
        let places = cardCapsules.map(\.pair), old = pair
        let step = (places.firstIndex { $0.matches(next) } ?? 0) < (places.firstIndex { $0.matches(old) } ?? 0) ? -1 : 1
        names.pass(step) { choose(next) }
    }

    private func choose(_ pair: CardPair) {
        guard languagesEnabled, let next = pair.languages else { return }
        hasChosen = true
        followsDefault = false
        source = next.source
        target = next.target
    }

    /// 转盘上、项目里选了一对：没有卡就排一枚虚线的，有卡就不用。
    private func noteChoice() {
        hasChosen = true
        followsDefault = false
        keepsFront = false
        showsSaved = false
        loose = app.preferences.current.contains(pair) ? nil : pair
    }

    private func saveLoose() {
        guard let loose, !app.preferences.current.isFull, !app.preferences.current.contains(loose) else { return }
        keepsFront = true
        showsSaved = true
        saveTicks += 1
        app.preferences.edit { _ = $0.add(loose) }
        Task {
            try? await Task.sleep(for: .seconds(0.62))
            showsSaved = false
        }
    }

    /// 「自定义」里改了卡，或者别的手机上改的到了。
    private func cardsChanged(from old: [CardPair], to new: [CardPair]) {
        // 刚从虚线那枚存成卡、又删掉了：那枚虚线的也不留。
        if let loose, old.contains(where: { $0.matches(loose) }), !new.contains(where: { $0.matches(loose) }) {
            self.loose = nil
            keepsFront = false
            showsSaved = false
        }
        // 正用着的这张因为满了没加上：语言不换，当成还没建卡的那一对。
        if app.preferences.takeCrowdedOut().contains(where: { $0.matches(pair) }) {
            loose = pair
            return
        }
        let isGone = old.contains { $0.matches(pair) } && !new.contains { $0.matches(pair) }
        let isNewDefault = old.first != new.first && (accountCenter != nil || !hasChosen)
        guard isGone || isNewDefault else { return }
        followsDefault = true
        if canFollowDefault { adoptDefault() }
    }

    /// 有人在说、屏幕上还有字时不换语言，等回到问候语。
    private var canFollowDefault: Bool { languagesEnabled && !panelIsOpen && (isFace ? scene.greetsFace : scene.greetsSolo) }

    private func adoptDefault() {
        guard followsDefault else { return }
        let cards = cardCapsules.filter { !$0.isLoose }
        // 新手机上，翻译卡可能比语言名单先到：先用后面能用的那张，名单到了再看一次第一张。
        followsDefault = languages.source == .builtIn && cards.first?.isUsable == false
        guard let first = cards.first(where: \.isUsable)?.pair.languages else { return }
        source = first.source
        target = first.target
    }

    /// 橙点还没落到话筒上：主页垫在底下，看不见。登录着打开、登录成功以后（邮箱、Apple）都是，
    /// 减弱动态效果时也是（2026-12-30 Jason：「主页没露出来之前，问候语打字一律不震，落下以后也不补」）。
    private var isUnderOpening: Bool { launch?.isLanded == false }

    /// 语言、问候语、换模式。
    private func greet(_ content: some View) -> some View {
        content
            .task { await loadLanguages() }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    refreshGreeting()
                }
            }
            // 开场放完再读：手头这两种和翻译卡里的先读，打开转盘再读其余开通了的。
            .task {
                try? await Task.sleep(for: .seconds(1.5))
                GreetingWarm.up([source, target] + app.preferences.current.languagePairs.compactMap(\.languages).flatMap { [$0.source, $0.target] })
            }
            .onChange(of: panelIsOpen) { _, isOpen in
                if isOpen { GreetingWarm.up(DialLanguage.all.filter { $0.isEnabled(in: languages.enabledCodes) }) }
            }
            .onChange(of: scene, initial: true) { _, scene in modeStage.look(scene, isCovered: isUnderOpening) }
            .onChange(of: phrase(soloGreeting, .near), initial: true) { _, next in
                modeStage.say(next, at: .solo, typesFirst: launch == nil, isCovered: isUnderOpening)
            }
            .onChange(of: phrase(greetingText(.near), .near), initial: true) { _, next in
                modeStage.say(next, at: .near, isCovered: isUnderOpening)
            }
            .onChange(of: phrase(greetingText(.far), .far), initial: true) { _, next in
                modeStage.say(next, at: .far, isCovered: isUnderOpening)
            }
            .onChange(of: modeStage.isTurning) { _, isTurning in
                if !isTurning { dropOldLines() }
            }
            // 有了字幕、问候语收起来以后就换好，回来时直接是新的一句。
            .onChange(of: translator.lines.isEmpty) { _, isEmpty in
                if !isEmpty { refreshGreeting(always: true) }
            }
            .onChange(of: newMarks.isOn ? translator.lines.lazy.filter { $0.completedAt != nil }.count : 0) { _, _ in
                newMarks.update(translator.lines, isStill: reduceMotion)
            }
            .onChange(of: source, initial: true) { _, _ in languagesChanged() }
            .onChange(of: target, initial: true) { _, _ in languagesChanged() }
        #if DEBUG
            .task { await changeWordsForTest() }
        #endif
        #if DEBUG || PREVIEW_BYPASS
            // CI 录屏用：`-LTOpenSettings` 启动 2.5 秒后弹出设置，逐帧看弹出动画（正式包里没有）。
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-LTOpenSettings") else { return }
                try? await Task.sleep(for: .seconds(2.5))
                accountCenter = app.makeAccountCenter()
            }
        #endif
            .modifier(StaysAwake(isBusy: translator.isActive && !translator.isPaused, isOpen: inConversation || isRecording,
                                 latest: translator.lines.last?.id))
    }

    #if DEBUG
    /// 界面测试用：`-LTNewWords opening` 开屏放到一半时换两边的语言，`after` 等落下以后再换。换的那一刻记进震动记录。
    private func changeWordsForTest() async {
        guard let when = UserDefaults.standard.string(forKey: "LTNewWords"),
              let french = DialLanguage.all.first(where: { $0.id == "fr" }) else { return }
        if when == "after" {
            while launch?.isLanded == false { try? await Task.sleep(for: .seconds(0.05)) }
        }
        try? await Task.sleep(for: .seconds(when == "after" ? 2 : 0.2))
        HandLog.shared.note("test.words", when)
        followsDefault = false
        target = source
        source = french
    }
    #endif

    /// 说话、录音、提示、回到前台。
    private func watch(_ content: some View) -> some View {
        content
            .onChange(of: conversationInputVisible, initial: true) { _, visible in
                if visible { refreshMicrophoneAccess() } else { keys.close() }
                modeStage.feelsTyping = visible
            }
            .onChange(of: [conversationInputVisible, keepsTalking], initial: true) { _, now in
                // 锁着、只是被盖住：什么都不动。回来时照样再看一眼收音停没停。
                if now[0] { translator.setConversationInputVisible(true) } else if !now[1] { translator.setConversationInputVisible(false) }
            }
            .onDisappear {
                if let heldMic { pressMic(heldMic, down: false) }
                translator.setConversationInputVisible(false)
            }
            // 锁住以后太久没人说话、或者出错时控制器自己停，手指还按着也要清掉。
            .onChange(of: talkingSide) { previous, current in
                // 锁住以后太久没人说话，它自己结束：像一口气慢慢放掉，代替松开那一下。
                let isFading = previous == heldMic && lock.isLocked
                if previous == heldMic, current == nil {
                    heldMic = nil
                    lock.end()
                    Hand.release(.lock)
                }
                // 直接换到另一边时，那边开口已经震过一下，不叠两下。
                // 出错停下的，胶囊那边会震「不行」，也不叠。
                // 短频快松手不震。
                if previous != nil, current == nil, !duo.isDuo {
                    if case .failed = translator.phase {} else { Hand.play(isFading ? .fade : .up) }
                }
            }
            .onChange(of: inConversation) { _, active in
                if !active {
                    heldMic = nil
                    waitingMic = nil
                    lock.end()
                    Hand.release(.lock)
                }
            }
            .modifier(PlanWatch(isBusy: translator.isActive || inConversation) { await app.refreshPlan() })
            .modifier(NoticeFeed(active: activeNotices, reminder: micReminder, queue: $notices, isHeld: noticesWait, isOpen: keys.isOpen || !menu.isAway,
                                 isListening: isHearing))
            .onChange(of: isHearing) { _, isOn in launch?.isHearing = isOn }
            .modifier(HeadphoneFeed(phones: translator.headphones, isFace: modeStage.showsFaceCapsule, speaksSolo: speaksSolo, front: notices.front,
                                    isBusy: isBusyForEars, isHeld: holdsCapsule, capsule: $ears))
            .modifier(QuietTimer(phones: translator.headphones, front: noticesWait ? nil : shownNotice))
            .modifier(MicHandover(held: heldMic, waiting: $waitingMic) { pressMic($0, down: true) })
            .task(id: tapHint) {
                guard tapHint > 0, (try? await Task.sleep(for: .seconds(2.5))) != nil, !Task.isCancelled else { return }
                tapHint = 0
            }
            .onReceive(translator.$phase) { phase in
                if case .failed = phase, inConversation, !translator.hasConversation { setConversation(false) }
                if phase == .failed(TranslationController.microphoneDenied) { refreshMicrophoneAccess() }
            }
            // 第一次没取到（例如国区联网授权弹窗还没点）时，回到前台再试；已经取到过就不再联网。
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { wasAway = true }
                if phase == .active {
                    Task { await loadLanguages() }
                    // 名单还没取到过，多半是刚允许联网，别的也跟着再取一次。
                    guard wasAway || languages.source == .builtIn else { return }
                    wasAway = false
                    Task { await app.refreshPlan() }
                    Task { await app.history.sync() }
                    Task { await app.preferences.sync() }
                } else if let heldMic, !(phase == .inactive && lock.isLocked) {
                    pressMic(heldMic, down: false)
                }
            }
            .onChange(of: languages.list) { _, _ in
                reconcileSelection()
                if canFollowDefault { adoptDefault() }
            }
    }

    /// 盖在上面的页面和弹窗。
    private func covers(_ content: some View) -> some View {
        content
            .fullScreenCover(isPresented: $showArchive) { [archiveSession] in
                ArchiveScreen(store: app.history, openSession: archiveSession,
                              micBusy: translator.isActive || isRecording, onClose: { showArchive = false })
            }
            .fullScreenCover(isPresented: $showProjects, onDismiss: projectsClosed) { [projectToOpen] in
                ProjectsScreen(store: app.history, micBusy: translator.isActive || isRecording, initialProject: projectToOpen,
                               onNewTranslation: startInProject, onClose: { showProjects = false })
            }
            .fullScreenCover(item: $accountCenter) { model in
                SettingsHomeView(model: model).preferredColorScheme(.dark)
            }
            .onReceive(app.history.$saveFailed) { saveFailed = $0 }
            .onReceive(app.history.$showsCloudFull) { showsCloudFull = $0 }
            .onReceive(app.history.$library) { noteSolo($0) }
            .onChange(of: translator.soloRecord) { _, _ in noteSolo(app.history.library) }
            .fullScreenCover(item: $usageAccount) { model in
                NavigationStack {
                    AccountUsagePage(model: model)
                        .modifier(UsageCloseButton())
                }
                .preferredColorScheme(.dark)
            }
            .task(id: hasCover) {
                if hasCover {
                    isCovered = true
                } else if isCovered {
                    // 等那一页收完再出来，不在它底下先冒完。
                    guard (try? await Task.sleep(for: .seconds(0.4))) != nil, !Task.isCancelled else { return }
                    isCovered = false
                }
            }
            .onChange(of: translator.recordingOutcome) { _, outcome in
                if outcome == .saved { AccessibilityNotification.Announcement(CapsuleNotice.saved.text).post() }
            }
            .task(id: SavedTimer(outcome: translator.recordingOutcome, isShown: !noticesWait)) {
                // 存好了只说一声，自己消失；小键开着时先等着，出来以后才开始算（2026-12-27 Ralph 定）。
                guard translator.recordingOutcome == .saved, !noticesWait else { return }
                try? await Task.sleep(for: .seconds(NoticeTiming.saved))
                guard !Task.isCancelled else { return }
                translator.recordingOutcome = nil
            }
            .alert(openedNotice?.text ?? "", isPresented: $showsNotice, presenting: openedNotice) { _ in
                Button("好", role: .cancel) {}
            } message: { notice in
                if let explanation = notice.explanation { Text(explanation) }
            }
    }

    // MARK: - 顶栏

    /// 顶部一行（菜单键、状态胶囊）的中心 y，393×852 坐标。
    /// 2026-12-16 Ralph 定：从设计稿的 111 往上挪到 82（Claude App 侧栏顶部圆钮量出来的中心），
    /// 和存档页顶栏同一行，左右边距都 16。
    static let topRowY: CGFloat = 82

    /// 左上角：整枚胶囊是对方话筒，从对方那头看是自己的右手边，和我方话筒对称（2026-12-26 Ralph 从右上角挪过来）。
    /// 切到面对面就在，不用等开始翻译；没开始时按住它就开始，并直接说这一句（2026-12-25 Ralph 定，取代切换视图键）。
    private var farMic: some View {
        let isTalking = talkingSide == .far
        let shape = Capsule(style: .circular)
        // 换模式的途中由 `MenuMicKey` 画，这里只留着能按；一开始说话就换回来，好让蓝边马上亮。
        let ink: Double = modeStage.isMoving && !isTalking ? 0 : 1, base: Double = duo.showsFlip ? 0 : ink
        return ZStack {
            // 图标倒过来，朝向对面的人；蓝边也从对方看到的正上方开始收短。
            FigmaIcon.mic(color: LT.Color.icon)
                .frame(width: 21, height: 21)
                .opacity(duo.showsFlip ? 0 : 1)
            TalkEdge(isTalking: isTalking, isEnding: translator.isTalkEnding)
                .modifier(HidesUnderGooEdge(lock: lock, side: .far, isEnding: translator.isTalkEnding))
        }
        .rotationEffect(.degrees(180))
        .opacity(ink)
        .frame(width: FaceToFaceLayout.farMicWidth, height: ArchiveTopBarMetrics.key)
        // 玻璃亮边在蓝边底下，说话时不会从蓝边外沿露出来。
        .background {
            ZStack {
                shape.fill(LT.Color.glassTint)
                shape.strokeBorder(LT.glassEdge, lineWidth: 0.75)
            }
            .modifier(HidesUnderGoo(lock: lock, side: .far))
            .opacity(base)
        }
        // 专注时点按范围大一圈，离开字幕、一直到屏幕边。
        .contentShape(ReachShape(top: 8, right: 14, bottom: 10, left: 16, share: keys.isFocused ? 1 : 0))
        .contentShape(.accessibility, Capsule(style: .circular))
        .modifier(TalkKey(side: .far, isTalking: isTalking, isHeld: heldMic == .far,
                          isLocked: lock.isLocked(.far),
                          isBlocked: isBlocked(.far), isOff: isMicOff, touch: { touchMic(.far, $0) }))
        .modifier(DimmedMic(isActive: isBlocked(.far) || isMicOff))
        // 对方那半页的字会排到顶栏后面，垫一层页面底色，字不透上来。
        .background {
            shape.fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
                .modifier(HidesUnderGoo(lock: lock, side: .far))
                .opacity(base)
        }
        .modifier(LockSwell(lock: lock, side: .far))
        .modifier(HeldScale(isHeld: heldMic == .far && !lock.far.isOut))
    }

    /// 左上角还是对方话筒：讨论，或者刚换到短频快、上一句还没收完。
    private var showsFarMic: Bool { !(duo.isDuo && duo.showsFlip) }

    /// 菜单键的中心，393 坐标。
    private static let menuX: CGFloat = ArchiveTopBarMetrics.inset + 22

    /// 466:31136 菜单键：44×44（2026-12-16 Ralph 定：原 52 偏大，参照 Claude 改 44，图标 26→20），
    /// 中心 (38, 82)（同日 Ralph 定：边距 16，往上挪到和 Claude App 一样的高度），
    /// 填充 rgba(249,249,247,0.2)，阴影 0 4 14。
    private func menuButton(from y: CGFloat, @ViewBuilder label: () -> some View) -> some View {
        // 订阅方案页 2026-12-06 撤下（Ralph：先别做），代码留在 App/Subscriptions，入口去掉。
        // 打开侧边菜单（80:6848）；设置、退出登录、删除账户从菜单底部的账户行进。
        Button {
            Hand.press()
            toggleMenu(from: y)
        } label: { label() }
            .buttonStyle(FeltStyle(PuffStyle()))
            .accessibilityLabel(menu.isOpen ? "关闭菜单" : "菜单")
            .accessibilityIdentifier("solo.menu")
    }

    private func menuFace() -> some View {
        keyFace {
            PuffInk { MenuBarsArt(menu: menu, color: $0) }
        }
        .overlay { KeyHint(color: hint) }
    }

    private func keyFace(@ViewBuilder _ icon: () -> some View) -> some View {
        icon()
            .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
            .background {
                MenuKeyFace(isHidden: detail.isMoving)
                PuffGlow()
            }
    }

    // MARK: - 面对面：商标键、小键、专注

    /// 专注时最底下那排键从哪里开始，393×852 坐标。
    private static let focusKeysTop: CGFloat = 760

    /// 面对面商标键和胶囊那一行：转盘展开时跟着弯，进专注时落到最底下。
    private func faceRow(_ progress: CGFloat, _ ring: CGFloat, size: CGSize, sx: CGFloat, focus: CGFloat) -> NoticeRow {
        NoticeRow(bend: PanelBend(progress), ring: ring, size: size, unit: sx, inset: ArchiveTopBarMetrics.inset * sx, focus: focus)
    }

    /// 面对面：上下拉中线。排在键和胶囊底下，从键上起手的不算。
    private func midline(_ size: CGSize, sx: CGFloat, sy: CGFloat) -> some View {
        let canPull = !panelIsOpen && !modeStage.isTurning && menu.isAway && !hasCover && !isCovered
        return MidlineHandle(pull: pull, keys: keys, menu: menu, page: midlinePage(size, sx: sx, sy: sy), isOn: canPull,
                             hasFarBar: faceLines.count > 1 && !duo.isTurned, hasNearBar: faceLines.count > 1, sx: sx, sy: sy)
            #if DEBUG
            .overlay(alignment: .topLeading) { MidlineCount(pull: pull) }
            .overlay(alignment: .topLeading) { AwayCount() }
            #endif
    }

    /// 中线拉到两头要让开的：对方话筒、商标键、问候语。换算到画布上，各种屏幕同一条规则。
    private func midlinePage(_ size: CGSize, sx: CGFloat, sy: CGFloat) -> MidlinePage {
        func keyTop(_ focus: CGFloat) -> Double {
            let row = faceRow(0, 0, size: size, sx: sx, focus: focus)
            return Double((row.spot(row.key).point.y - ArchiveTopBarMetrics.key / 2) / sy)
        }
        var page = MidlinePage()
        page.line = Double(SubtitleStyle.lineHeight(text: "", isLarge: true) / sy)
        page.micBottom = Double(Self.topRowY + ArchiveTopBarMetrics.key / 2 / sy)
        page.keyTop = keyTop(0)
        page.focusKeyTop = keyTop(1)
        page.greeting = scene.greetsFace ? greetingRoom : nil
        return page
    }

    /// 面对面的商标键（`BrandKey`），换模式时在自己的位置上长出来。
    private func brandKey(size: CGSize, row: @escaping (CGFloat) -> NoticeRow) -> some View {
        let rest = row(keys.isFocused ? 1 : 0), at = rest.spot(rest.key).point
        return ModeMoving(stage: modeStage) { turn, scene in
            BrandKey(keys: keys, stage: noticeStage, clocks: clocks, spin: spin, row: row, size: size, hint: hint,
                     bloom: turn.keyBloom(isCalm: scene.isCalm), isRecording: isRecording,
                     isTalking: isNearTalking, isMicOff: isMicOff, isActive: isFace, menu: menu, onDown: collapsePanel,
                     onPetal: { run($0, from: at.y) }, onMenu: { toggleMenu(from: at.y) })
                .scaleEffect(turn.keyScale(isCalm: scene.isCalm), anchor: UnitPoint(x: at.x / size.width, y: at.y / size.height))
                .opacity(turn.keyOpacity(isCalm: scene.isCalm))
        }
    }

    /// 小键展开着、菜单开着，又来了红的或者黄的：「×」亮起同色的边。展开的时候已经在屏幕上的那条不算。
    private var hint: Color? {
        guard let front = notices.front, !front.isCircle, front.notice.tone == .danger || front.notice.tone == .warning else { return nil }
        let text = front.notice.text
        let isLit = menu.isAway ? keys.isOpen && !keys.isHolding && text != keys.seen : text != menu.seen
        return isLit ? front.notice.tone.color : nil
    }

    /// 选了一个小键。
    private func run(_ role: KeyStage.Role, from y: CGFloat) {
        switch role {
        case .zoom:
            keys.zoom()
        case .menu:
            openMenu(from: y)
        case .record:
            keys.close()
            toggleRecording()
        case .toDuo:
            keys.turn { useDuo(true) }
        case .toTalk:
            keys.turn { useDuo(false) }
        }
    }

    /// 点在商标键、小键以外就收起来。对方碰他那半边不算（2026-12-26 Ralph 定）。
    private func touchedAway(_ point: CGPoint, size: CGSize, sx: CGFloat, sy: CGFloat) {
        guard keys.isOpen, !UIAccessibility.isVoiceOverRunning,
              point.y >= pull.middle(keys.focus) * sy else { return }
        let clock = clocks.clock, pill = clock.pill(focus: keys.fan.focus)
        let pose = KeyFanPose(keys.fan, isOpen: true, pill: pill, time: keys.focus > 0.5 ? clock.width * clock.shown : 0) { faceRow(0, 0, size: size, sx: sx, focus: $0) }
        let reach = NoticeRow.height / 2 + 6
        func isOn(_ center: CGPoint, tail: CGFloat = 0) -> Bool {
            let x = min(max(point.x, center.x), center.x + tail)
            return hypot(point.x - x, point.y - center.y) <= reach
        }
        guard !isOn(pose.center, tail: pill), !pose.keys.contains(where: { isOn($0.center, tail: $0.tail) }) else { return }
        keys.close()
    }

    /// 胶囊先等着：面对面是小键开着、正在进出专注；单向不用等。菜单开着、整页盖着时都等，关到快到位再出来。
    /// 面对面手指正按着翻译卡那一行时，要展开的也等，免得把卡从手指底下推走；已经收成圆的不挡它，照样留着。
    private var noticesWait: Bool {
        hasCover || isCovered || !menu.isAway || isFace && (!keys.isClear || capsules.isHeld && shownNotice?.isCircle != true)
    }

    /// 菜单打开时胶囊收得快一点，给它让路。
    private var noticeHaste: Double { !menu.isLeading ? 1 : isFace ? 0.58 : 0.7 }

    /// 录音时间现在该在哪。面对面专注时装在商标键里，胶囊展开、小键开着时先让位。
    private var clockInput: ClockStage.Input {
        let isCapsuleOpen = !noticesWait && shownNotice.map { !$0.isCircle } == true
        return .init(since: translator.recordingSince, isCarried: keys.isFocused && !keys.isOpen && !isCapsuleOpen && menu.isAway, isFace: isFace)
    }

    /// 我方正在说，或者正按着话筒：专注时胶囊把地方让给锁。
    private var isNearTalking: Bool { isFace && (talkingSide == .near || heldMic == .near) }

    /// 专注时三枚键在哪，底下各垫一圈页面底色。
    private func focusSpots(_ width: CGFloat, sx: CGFloat, sy: CGFloat) -> [CGRect] {
        let key = ArchiveTopBarMetrics.key, inset = ArchiveTopBarMetrics.inset * sx, mic = FaceToFaceLayout.farMicWidth
        let row = faceRow(0, 0, size: CGSize(width: width, height: FaceToFaceLayout.pageHeight * sy), sx: sx, focus: 1).apex.y - key / 2
        let low = [CGRect(x: width - inset - mic, y: row, width: mic, height: key), CGRect(x: inset, y: row, width: key, height: key)]
        return isFace ? low + [CGRect(x: inset, y: Self.topRowY * sy - key / 2, width: mic, height: key)] : low
    }

    /// 现在还没好的有哪几种，先显示哪个由 `NoticeQueue` 排；两种模式同一套（2026-12-26 Ralph 定）。
    private var activeNotices: [CapsuleNotice] {
        if let noticePreview { return hidesPreview ? [] : [noticePreview] }
        var active: [CapsuleNotice] = []
        if case .failed(let message) = translator.phase { active.append(.failure(message)) }
        if isMicOff { active.append(.failure(TranslationController.microphoneDenied)) }
        // 单向翻译中途断线、正在接回来时，也换成「连接中」。
        if translator.showsConnecting { active.append(.connecting) }
        if translator.headphones.isQuiet, isFace { active.append(.quiet) }
        if translator.recordingOutcome == .cut { active.append(.recordingCut) }
        if translator.recordingOutcome == .saved { active.append(.saved) }
        if saveFailed { active.append(.textCut) }
        if showsCloudFull { active.append(.cloudFull) }
        if let plan = app.planEnding?.notice(at: Date()) { active.append(plan) }
        if let usage = app.usedPercent.flatMap({ CapsuleNotice.usage(percent: $0) }) { active.append(usage) }
        return active
    }

    /// 面对面的胶囊在我方这边、底栏上面 12，和菜单键同一条线，转盘展开时一起弯；
    /// 单向翻译的在顶栏，和菜单键同一行，在原地出现。换模式时旧的先淡完，新的才浮出来。
    private func noticeLayer(faceRow: NoticeRow, size: CGSize, sx: CGFloat, sy: CGFloat) -> some View {
        let key = NoticeRow.height
        let inset = ArchiveTopBarMetrics.inset * sx
        let isFace = modeStage.showsFaceCapsule
        // 单向翻译左边离菜单键至少 12、右边离缩放键 12；面对面左边距也是 16，专注时右边不碰到话筒。
        let leading = isFace ? inset : Self.menuX * sx + key / 2 + NoticeRow.gap
        let trailing = inset + (isFace && faceRow.isFocused ? FaceToFaceLayout.farMicWidth : key) + NoticeRow.gap
        let phones = translator.headphones, shown = shownNotice, isEar = shown?.notice.headphones != nil
        return NoticeCapsule(front: noticesWait ? nil : waitingForDetail(shown, width: size.width), stage: noticeStage, clocks: clocks,
                             row: isFace ? faceRow : NoticeRow(straightAt: Self.topRowY * sy, width: size.width, inset: inset), size: size,
                             maxLength: max(key, size.width - leading - trailing), slides: isFace,
                             side: noticesWait ? nil : ears.second(notices.front, isFocused: isFace && faceRow.isFocused),
                             isExplaining: showsNotice, haste: noticeHaste, nudges: ears.isFirstAsk,
                             onFold: { isTimeUp in
                                 if !isEar { notices.fold() } else if isTimeUp { ears.rest() } else { ears.fold() }
                             },
                             onOpen: { isEar ? ears.ask() : notices.open() }, onAction: press, onDetails: showDetails,
                             onSide: {
                                 ears.yield()
                                 notices.open()
                             },
                             onUse: { use in
                                 let changes = use != phones.use
                                 phones.choose(use, partner: target.bcp47)
                                 ears.choose(use, changed: changes)
                             },
                             onHold: { holdsCapsule = $0 })
            // 两种模式里是两枚，切换时不从一处飞到另一处。
            .id(isFace)
            .modifier(ModeFade(stage: modeStage) { isFace ? $0.faceOpacity : $0.soloOpacity })
    }

    private func showDetails(_ notice: CapsuleNotice) {
        openedNotice = notice
        showsNotice = true
    }

    /// 提示胶囊的白色按键。点不掉的（没权限、账户停用、用量、套餐）只收成圆，提醒还在，让后面的先出来。
    private func press(_ notice: CapsuleNotice) {
        if notice.staysAfterAction { notices.acknowledge(notice) }
        if !notice.staysAfterDismiss { act(on: notice) }
    }

    private func act(on notice: CapsuleNotice) {
        switch notice.action {
        case nil:
            break
        case .dismiss:
            hidesPreview = noticePreview != nil
            if notice == .recordingCut {
                translator.recordingOutcome = nil
            } else if notice == .textCut {
                app.history.saveFailed = false
            } else if case .failed(let message) = translator.phase, CapsuleNotice.failure(message).text == notice.text {
                // 点的可能是正往回收的那一种，别把刚来的红色一起收掉。
                translator.clearFailure()
            }
        case .openSettings:
            // 改了麦克风权限系统会重启 App；没改就回来，胶囊收成圆留着，按话筒会重新展开。
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        case .restart:
            translator.clearFailure()
            if isFace { beginConversation() } else { startListening() }
        case .login:
            app.relogin()
        case .openArchive:
            app.history.dismissCloudFull()
            // 从首页打开，不停在上次从菜单点开的那条记录。
            archiveSession = nil
            showArchive = true
        case .showUsage:
            usageAccount = app.makeAccountCenter()
        }
    }

    // MARK: - 问候语 / 字幕

    /// `-LTGreeting` 指定的问候语：单向翻译的，和面对面对方那一半的。
    private static let launchGreeting: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-LTGreeting"), index + 1 < args.count else { return nil }
        return args[index + 1]
    }()

    /// 截图把状态栏锁在 9:41，问候语固定成早上的第一句。
    private static let fixesGreeting = LaunchScreen.name.map { name in
        ["main", "f2f-lines-", "solo-"].contains(where: name.hasPrefix)
    } == true

    /// 单向翻译正中那句：和面对面我方那句是同一句，切换时只是换了位置（2026-12-26 Ralph 定）。
    private var soloGreeting: String { Self.launchGreeting ?? greetingText(.near) }

    /// 每一边用自己的语言，按时段从语言库里随机挑。
    private func greetingText(_ side: TranslationController.Side) -> String {
        if side == .far, let text = Self.launchGreeting { return text }
        if Self.fixesGreeting {
            let language = side == .near ? source : target
            return GreetingLibrary.phrases(for: language.id, at: .morning).first ?? ""
        }
        return side == .near ? nearGreeting.text : farGreeting.text
    }

    /// 语言跟着那一句走，不跟着刚选的语言：选了新语言，问候语晚一拍才换。
    private func phrase(_ text: String, _ side: TranslationController.Side) -> ModeStage.Phrase {
        .init(text: text, language: side == .near ? nearGreeting.language : farGreeting.language)
    }

    private func languagesChanged() {
        if panelIsOpen { noteChoice() }
        refreshGreeting()
        translator.setLanguages(source: source.bcp47, target: target.bcp47)
    }

    /// 同一时段里不变，免得看着看着跳字；过了时段、换了语言，或者一次翻译把它收掉之后，才换一句。
    private func refreshGreeting(always: Bool = false) {
        let time = GreetingTime(date: Date())
        func next(_ current: Greeting, _ language: String) -> Greeting {
            guard always || time != current.time || language != current.language else { return current }
            return Greeting(language: language, time: time, avoiding: current.text)
        }
        nearGreeting = next(nearGreeting, source.id)
        farGreeting = next(farGreeting, target.id)
    }

    private struct Greeting {
        let language: String
        let time: GreetingTime
        let text: String

        init(language: String, time: GreetingTime = GreetingTime(date: Date()), avoiding last: String? = nil) {
            var generator = SystemRandomNumberGenerator()
            self.language = language
            self.time = time
            text = GreetingLibrary.pick(for: language, at: time, avoiding: last, using: &generator)
        }
    }

    /// `-LTLanguage uk` / `-LTSourceLanguage de` 让截图把转盘停在指定语言上。
    private static func launchLanguage(_ flag: String) -> DialLanguage? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
        let token = args[index + 1]
        return DialLanguage.all.first { $0.id == token || $0.code.compare(token, options: .caseInsensitive) == .orderedSame }
    }

    // MARK: - 单向翻译

    private func solo(sx: CGFloat, sy: CGFloat) -> some View {
        let lines = soloLines
        let showsHint = isListening && lines.isEmpty && !translator.showsConnecting
        return ZStack(alignment: .topLeading) {
            SoloSubtitles(lines: lines, source: source, target: target,
                          isBusy: translator.isActive || translator.isFinishing || translator.waitingID != nil,
                          isPanelOpen: panelIsOpen, hasRing: hasRing, keys: keys, marks: newMarks, toLatest: listenTicks, sx: sx, sy: sy)
            if showsHint {
                SoloHint(language: source, isPanelOpen: panelIsOpen, hasRing: hasRing, keys: keys, sx: sx, sy: sy)
                    .transition(.opacity)
            }
        }
        .animation(LT.Motion.appear, value: showsHint)
    }

    /// 语言环长出来了，不只是弧形。
    private var hasRing: Bool { editing != nil || !arc }

    private var bar: some View {
        FaceToFaceBar(mode: mode,
                      stage: modeStage,
                      source: $source,
                      target: $target,
                      editing: $editing,
                      spin: spin,
                      keys: keys,
                      clocks: clocks,
                      arc: $arc,
                      languagesEnabled: languagesEnabled,
                      enabledLanguages: languages.enabledCodes,
                      isRecording: isRecording || keyPreview != nil,
                      // 只有录音键能开始、停止录音；按话筒不会带亮它（2026-12-25 Ralph 定）。
                      isBreathing: isRecording || keyPreview != nil,
                      breathFrozenAt: keyPreview?.frozenAt,
                      canRecord: isFace || translator.phase == .listening || keyPreview != nil,
                      onRecord: toggleRecording,
                      onMode: switchMode,
                      modeLocked: isRecording || translator.isActive || heldMic != nil,
                      dimsOtherMode: isListening || (isFace && isRecording && talkingSide == nil && heldMic == nil && !lock.near.isOut),
                      isTalking: isListening || talkingSide == .near,
                      isBlocked: isFace && isBlocked(.near),
                      isMicOff: isMicOff,
                      isHeld: heldMic == .near,
                      isEnding: isFace && translator.isTalkEnding,
                      lock: lock,
                      onTalk: { touchMic(.near, $0) },
                      onMic: toggleMic,
                      duo: duo,
                      onDuo: touchDuo)
    }

    /// 翻译进行中不能换语言（2026-12-27 做进 App）：单向是话筒开着，停下来才能换；面对面是有人在说、或者这句译文还没出完，
    /// 两句之间可以。只是在录音、没人说话时，可以换。
    private var languagesEnabled: Bool { !translator.isActive && heldMic == nil && !translator.isTranslating }

    /// 点两边的语言名：没开着就展开，换一边，再点同一边收起。专注时面板不在，先点缩放键退出来再换。
    private func editLanguage(_ side: DialSide) {
        guard languagesEnabled, !keys.isFocused else { return }
        if editing == side {
            collapsePanel()
        } else {
            // 没开着是展开，和点底栏展开一样轻轻一下；开着是换一边，和点转盘上的一样是刻度。
            if editing == nil { Hand.press() } else { Hand.tick() }
            withAnimation(LT.Motion.panel(reduceMotion).delay(editing == nil ? capsules.headStart : 0)) { editing = side }
        }
    }

    /// 换模式：底下不动，上面的动画见 `ModeStage`。正在翻译、正在录音时不换。没存的自动存好，不问（2026-12-30 Ralph 定）。
    private func switchMode(to next: MainMode) {
        guard !translator.isActive, !isRecording, heldMic == nil, mode != next else { return }
        // 半路又切回来：句子还是原来那边的，没有要存的。
        if linesMode == mode, !linesAreClosed, translator.hasUnsaved || translator.hasPending {
            // 字先留着，跟着动画淡掉。
            if isFace {
                translator.closeConversation(keepsText: true)
                setConversation(false)
            } else {
                translator.closeSolo(keepsText: true)
            }
            collapsePanel()
            linesAreClosed = true
        } else if inConversation {
            endConversation()
        }
        show(next)
    }

    private func show(_ next: MainMode) {
        guard mode != next else { return }
        // 专注里换模式：先退出来，再播切换的动画。每次都从平时的界面开始。
        if keys.isFocused {
            keys.setFocus(false)
            Task {
                try? await Task.sleep(for: .seconds(reduceMotion ? 0 : 0.42))
                // 退出的这一下里按了话筒，就不换了。
                guard !translator.isActive, !isRecording, heldMic == nil else { return }
                show(next)
            }
            return
        }
        mode = next
        duo.show(isFace: next == .faceToFace)
        modeStage.turn(toFace: next == .faceToFace)
    }

    /// 上一种模式里说的句子：动画停稳了，或者这边已经开始说了，就收掉。
    private func dropOldLines() {
        guard linesMode != mode || linesAreClosed else { return }
        translator.clearLines()
        linesAreClosed = false
        linesMode = mode
    }

    // MARK: - 可用语言

    /// 进主界面、回到前台时取语言名单（成功过就不再取）。预览访客和截图模式不联网（截图模式的名单是固定的，这里直接返回）。
    private func loadLanguages() async {
        #if DEBUG || PREVIEW_BYPASS
        if app.previewGuest != nil { return }
        #endif
        reconcileSelection()
        let api = app.api
        await languages.refreshOnce { try await api.languages() }
    }

    /// 名单变了以后，源或目标语言没开通就换成开通的（优先中文 / 英语）。
    /// 截图和界面测试用固定名单，`-LTLanguage` 指定的语言原样保留。
    private func reconcileSelection() {
        guard languages.source != .fixed, !translator.isActive, heldMic == nil else { return }
        let enabled = languages.enabledCodes
        let usable = DialLanguage.all.filter { $0.isEnabled(in: enabled) }
        if !source.isEnabled(in: enabled) {
            let preferred = DialLanguage.chinese
            source = preferred.isEnabled(in: enabled) && preferred != target ? preferred : (usable.first { $0 != target } ?? source)
        }
        if !target.isEnabled(in: enabled) {
            let preferred = DialLanguage.english
            target = preferred.isEnabled(in: enabled) && preferred != source ? preferred : (usable.first { $0 != source } ?? target)
        }
    }

    // MARK: - 翻译

    /// 按下、往锁那边滑、松开。锁住以后松手不算，再点一下话筒或锁才结束。
    private func touchMic(_ side: TranslationController.Side, _ touch: MicTouch) {
        switch touch {
        case .down:
            // 换到短频快以后，左上角、旧的锁只能把没说完的那句说完。
            if duo.isDuo, heldMic != side { return }
            if lock.isLocked, let locked = heldMic {
                pressMic(locked, down: false)
                // 点的是另一只话筒：那边结束，这边接着说。
                if locked == side { return }
            }
            pressMic(side, down: true)
        case .move(let distance):
            guard heldMic == side, !lock.isLocked else { return }
            if lock.move(side, by: distance) { lockMic(side) } else { Hand.pull(.lock, to: Double(lock[side].push)) }
        case .up:
            if heldMic == side, lock.isLocked { return }
            if duo.isDuo, heldMic == side { return duo.listenOn { pressMic(side, down: false) } }
            pressMic(side, down: false)
        case .toggle:
            if duo.isDuo, heldMic != side { return }
            if let held = heldMic, held == side || lock.isLocked {
                pressMic(held, down: false)
                if held == side { return }
            }
            pressMic(side, down: true)
            // 点一下就开口并锁住：开口那一下已经震过，不叠两下。
            lockMic(side, isFelt: false)
        }
    }

    private func lockMic(_ side: TranslationController.Side, isFelt: Bool = true) {
        guard heldMic == side else { return }
        lock.lock(side)
        Hand.release(.lock)
        if isFelt { Hand.play(.lock) }
        translator.lockMicrophone(side)
    }

    /// 只接受先按下的手指，避免另一侧的松手事件结束本轮。
    private func pressMic(_ side: TranslationController.Side, down: Bool) {
        if down {
            // 旁白是点一下开始、再点一下停，没有手指按着，不排队。
            if let heldMic, heldMic != side, !UIAccessibility.isVoiceOverRunning { waitingMic = side }
            guard mode == .faceToFace, scenePhase == .active, heldMic == nil else { return }
            // 我方一开口小键就收；对方按话筒，键不收。
            if side == .near || isMicOff { keys.close() }
            if isMicOff {
                collapsePanel()
                micReminder += 1
                return
            }
            if inConversation {
                collapsePanel()
            } else {
                // 没开始时直接按住话筒：开始一段对话，这一下就算说话。
                guard !translator.isActive else { return }
                dropOldLines()
                beginConversation()
            }
            heldMic = side
            if !duo.isDuo { lock.begin(side) }
            pressedAt = Date()
        } else {
            if waitingMic == side { waitingMic = nil }
            guard heldMic == side else { return }
            heldMic = nil
            lock.end()
            Hand.release(.lock)
            if translator.lines.isEmpty, Date().timeIntervalSince(pressedAt) < TalkTurn.minimum { tapHint += 1 }
        }
        talk(side, down: down)
    }

    private func talk(_ side: TranslationController.Side, down: Bool) {
        guard inConversation else { return }
        // 短频快一句接一句，按下只轻轻一下。
        if down { if duo.isDuo { Hand.press() } else { Hand.play(.talk) } }
        translator.setMicrophone(side, pressed: down, source: source.bcp47, target: target.bcp47, isDuo: duo.isDuo)
    }

    // MARK: - 短频快

    private func duoWatch(_ content: some View) -> some View {
        content
            .environment(\.talkEnding, duo.isLeaving ? DuoTalk.lastWords : TalkTurn.ending)
            // 没人在说了：圈回到我这边；先前记下要换的、没收完的，这时接着走。
            .onChange(of: talkingSide == nil && heldMic == nil) { _, isQuiet in
                guard isQuiet else { return }
                duo.hold(nil)
                if duo.fellQuiet() { duoTurned() }
            }
            .onChange(of: isLeftHanded) { _, isLeft in duo.use(leftHand: isLeft) }
    }

    /// 换面对面的用法。对话不断，还是同一条记录；撞上有人在说怎么办见 `DuoSwitch`。
    private func useDuo(_ next: Bool) {
        guard isFace else { return }
        let talk: DuoSwitch.Talk = switch heldMic ?? talkingSide {
        case .near?: .near(isLocked: lock.isLocked(.near))
        case .far?: .far(isLocked: lock.isLocked(.far))
        case nil: .nobody
        }
        let before = duo.isDuo, step = duo.ask(next, while: talk)
        if duo.isDuo != before { duoTurned() }
        switch step {
        case .none: break
        case .turned: if !next { translator.keepLock() }
        case .turnedAndEnds: translator.endLockSoon()
        }
    }

    private func duoTurned() {
        keys.use(duo: duo.isDuo)
        // 有人在说时手机不自己震，会被收进去。
        if talkingSide == nil, heldMic == nil { Hand.play(.swap) }
        AccessibilityNotification.Announcement(duo.isDuo ? "短频快" : "讨论").post()
    }

    /// 手指在短频快的话筒上。
    private func touchDuo(_ touch: DuoTouch) {
        switch touch {
        case .down(let time):
            switch duo.canTalk {
            case .refused:
                duo.nudge(DuoMotion.refuse)
                return
            case .takeOver, .talk:
                takeMic(.near)
            }
            guard heldMic == .near else { return }
            duoSince = time
            duo.beginSlide()
        case .move(let distance, let reach, let time):
            guard duo.isSliding, heldMic != nil, let side = duo.move(distance, reach: reach) else { return }
            heldMic = side
            duoSince = time
            pressedAt = Date()
            translator.turnMicrophone(to: side, source: source.bcp47, target: target.bcp47)
            Hand.play(.push)
        case .up(let time):
            guard duo.isSliding, let side = heldMic else { return }
            // 误碰、被来电打断的马上停；正常松手再多听一会儿，话尾不被切掉。
            if let time, time.timeIntervalSince(duoSince) >= TalkTurn.minimum {
                duo.listenOn { if let heldMic { pressMic(heldMic, down: false) } }
            } else {
                pressMic(side, down: false)
            }
        case .peek:
            guard heldMic == nil, !duo.isLeaving else { return }
            if isMicOff {
                collapsePanel()
                micReminder += 1
            } else {
                duo.nudge(DuoMotion.peek)
            }
        case .toggle(let side):
            if heldMic == side, !duo.isLeaving { return pressMic(side, down: false) }
            if duo.canTalk == .refused { return }
            takeMic(side)
            guard heldMic == side else { return }
            duo.hold(side)
            // 旁白没有手指按着：太久没人说话要自己停。
            translator.lockMicrophone(side)
        }
    }

    /// 上一句还开着（锁着的、松手以后还在多听的）先收掉，再换这一方说。
    private func takeMic(_ side: TranslationController.Side) {
        if let heldMic { pressMic(heldMic, down: false) }
        duo.hold(nil)
        if duo.isLeaving { _ = duo.fellQuiet() }
        pressMic(side, down: true)
    }

    private func beginConversation() {
        setConversation(true)
        translator.beginConversation(source: source.bcp47, target: target.bcp47)
    }

    private func endConversation() {
        translator.stop()
        setConversation(false)
    }

    /// 单向翻译的麦克风：点一下开始，再点一下结束，录音一起停、存好（2026-12-26 Ralph 定）。
    private func toggleMic() {
        collapsePanel()
        // 麦克风用不了时只震「不行」那一种，不先震一下「开始了」。
        if !translator.isActive, isMicOff {
            micReminder += 1
            return
        }
        // 开始重一点，停下轻轻一下。
        if translator.isActive {
            Hand.play(.up)
            translator.stopListening()
        } else {
            Hand.play(.talk)
            startListening()
        }
    }

    private func startListening() {
        guard !isFace, !translator.isActive else { return }
        // 从状态胶囊上重新开始时，转盘可能还开着。
        collapsePanel()
        dropOldLines()
        listenTicks += 1
        Task { await translator.start(source: source.bcp47, target: target.bcp47) }
    }

    /// 录音键只管录音，停了自动保存。面对面随时能录，对话接着；一句都没说过就回到没开始的样子。
    /// 单向翻译要麦克风开着才能录。
    private func toggleRecording() {
        if isRecording { Hand.play(.up) } else if !isFace || !isMicOff { Hand.play(.talk) }
        if isRecording {
            collapsePanel()
            translator.stopRecording()
            if isFace, translator.lines.isEmpty, talkingSide == nil, heldMic == nil { endConversation() }
        } else if !isFace {
            collapsePanel()
            translator.startRecording(.solo)
        } else if isMicOff {
            // 没有麦克风也录不了音：只提示原因。
            collapsePanel()
            micReminder += 1
        } else {
            dropOldLines()
            if !inConversation { beginConversation() } else { collapsePanel() }
            translator.startRecording()
        }
    }
}

/// 「录音已保存」从什么时候开始算。
private struct SavedTimer: Equatable {
    let outcome: TranslationController.RecordingOutcome?
    let isShown: Bool
}

/// 打开主屏、翻完一段时问一次套餐和用量；一直在翻就每 5 分钟问一次。
private struct PlanWatch: ViewModifier {
    let isBusy: Bool
    let refresh: () async -> Void

    func body(content: Content) -> some View {
        content.task(id: isBusy) {
            repeat {
                // 刚结束的那一段要先报上去，晚几秒再问。
                guard (try? await Task.sleep(for: .seconds(isBusy ? 300 : 3))) != nil, !Task.isCancelled else { return }
                await refresh()
            } while isBusy
        }
    }
}

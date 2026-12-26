import SwiftUI
import LiveTransCore

/// 主界面：单向翻译和面对面。底部面板两种模式共用（`FaceToFaceBar`），换模式时底下不动，只有白圈滑过去；
/// 上面的问候语、分隔线、顶栏一起变过去，见 `ModeStage`、`GreetingScene`（2026-12-26 Ralph 定）。
///
/// 单向翻译的字幕在 `SoloSubtitles`；面对面上下分屏在 `FaceToFaceSplitView`，两边各一个话筒轮流说。
/// 要点的提示都用同一枚状态胶囊（`NoticeCapsule`）：面对面从菜单键里分裂出来，单向翻译在顶栏右边原地出现。
/// 菜单键或向右滑打开侧边菜单（80:6848，`SideMenuPanel`），菜单底部账户行进设置首页（466:35768，`SettingsHomeView`）。
/// 菜单里的「存档」全屏打开存档（`ArchiveScreen`，Figma 存档页 8:146：月历、单日时间轴、记录详情）。
struct MainView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var translator: TranslationController
    /// 后端开通的语言。进主界面取，没取到回前台再试；截图模式固定内置四种、不联网。
    @ObservedObject private var languages = SupportedLanguagesStore.app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @State private var source = DialLanguage.chinese
    @State private var target = DialLanguage.english
    @State private var editing: DialSide?
    /// 语言转盘停在哪：转盘和商标键一起转。
    @State private var spin: DialSpin
    /// 没开始时的问候语，用那一边的语言；单向翻译正中那句就是我方这一句。
    @State private var nearGreeting = Greeting(language: "zh")
    @State private var farGreeting = Greeting(language: "en")
    /// 刚打开 App：底部先是弧形，再压成一条。
    @State private var arc = false
    @State private var mode: MainMode = .broadcast
    /// 换模式的动画走到哪了。
    @State private var modeStage: ModeStage
    /// 屏幕上的句子是哪种模式里说的。换走以后先淡掉，动画停稳了再收。
    @State private var linesMode: MainMode = .broadcast
    /// 屏幕上那些已经结束、存好了，等动画停稳就收。
    @State private var linesAreClosed = false
    /// 听着的时候换语言，等转盘停下再换会话。
    @State private var languageChange: Task<Void, Never>?
    /// 单向翻译每开始一次加一，字幕回到最新一句。
    @State private var listenTicks = 0
    @State private var showArchive = false
    /// 从侧边菜单「最近使用」点进来时直接打开的那条。
    @State private var archiveSession: String?
    /// 侧边菜单「搜索」直接进存档的搜索页。
    @State private var archiveRoute: ArchiveRoute?
    /// 项目弹层（侧边菜单「项目」、分组标题）。
    @State private var showProjects = false
    /// 分组标题点进来时直接打开的项目。
    @State private var projectToOpen: String?
    /// 正在翻译时点了「在此项目新建翻译」：确认结束后再切过去。
    @State private var projectToStart: HistoryProject?
    /// 设置首页（侧边菜单底部账户行进入）。
    @State private var accountCenter: AccountCenterModel?
    /// 侧边菜单用的账户数据，第一次打开菜单时建。
    @State private var menuAccount: AccountCenterModel?
    @State private var menuOpen = false
    /// 手指拖动中的位移（打开时向右为正，关闭时向左为负）。
    @State private var menuDrag: CGFloat = 0
    /// 这次拖动一开始是不是横着走的。竖着拖字幕、定位条时往右偏，不能把菜单带出来。
    @State private var menuDragIsHorizontal: Bool?
    @GestureState private var isDraggingMenu = false
    @State private var confirmNewTranslation = false
    /// 面对面还有没存的句子时换模式：先问，存好了再换过去。
    @State private var modeToSwitch: MainMode?
    /// 面对面的翻译连接开着。按过话筒或录音键就开，和有没有在录音无关。
    @State private var inConversation = false
    /// 正按着哪一侧的话筒。只认先按下的手指，两侧共用。
    @State private var heldMic: TranslationController.Side?
    /// 一方正在说时另一方已经按住了话筒：等那边松手，从那时起收这一方。
    @State private var waitingMic: TranslationController.Side?
    @State private var lock: TalkLock
    @State private var pressedAt = Date.distantPast
    /// 还没有句子时只轻点了一下话筒：「按住话筒说话」多留一会儿，不然一闪就没了。每点一次加一，留完归零。
    @State private var tapHint = 0
    /// 系统里的麦克风权限关着。进主屏、回到前台、开口失败时各看一次。
    @State private var microphoneDenied = false
    /// 权限关着时又按了话筒或录音键：让提示胶囊重新展开。
    @State private var micReminder = 0
    @State private var recordTicks = 0
    /// 一句说完：松手，再点一下，或者锁住以后太久没人说话自动结束。
    @State private var releaseTicks = 0
    /// 点提示胶囊的文字后，看原因和错误代码的弹窗。内容单独存一份，关闭动画期间标题不会变空。
    @State private var openedNotice: CapsuleNotice?
    /// 同时有几种状态时先说哪个，和胶囊正画成什么样。
    @State private var notices = NoticeQueue()
    @State private var noticeStage: NoticeStage
    /// 商标键展开了没有、在不在专注界面；它们没停稳时胶囊先等着。
    @State private var keys: KeyStage
    @State private var showsNotice = false
    /// `app.history.saveFailed` 的副本：主屏不直接观察存档，变了要自己收。
    @State private var saveFailed = false
    /// 只给截图入口用：底栏录音键固定在「录音中」，呼吸冻结在某一刻。
    private let keyPreview: RecordKeyPreview?
    /// 用量已用完时点「查看」打开用量页。
    @State private var usageAccount: AccountCenterModel?
    /// 只给截图入口用：固定显示这一种提示胶囊。
    private let noticePreview: CapsuleNotice?
    /// 截图入口摆出来的提示，点了「知道了」。
    @State private var hidesPreview = false
    /// 只给截图入口用：录音时长固定在 03:12。
    private let clockFrozen: Bool
    /// 只给截图入口用：一进来就打开侧边菜单。
    private let opensMenu: Bool

    init(translator: TranslationController, opensDial: Bool = false, faceToFace: Bool = false,
         initialTarget: DialLanguage? = nil, keyPreview: RecordKeyPreview? = nil, opensMenu: Bool = false,
         conversation: Bool = false, arc: Bool = LaunchScreen.name == nil, noticePreview: CapsuleNotice? = nil,
         lockPreview: TalkLock? = nil, keysPreview: KeyStage.Still? = nil, switchFrames: Int? = nil, freezesClock: Bool = false) {
        self.translator = translator
        self.opensMenu = opensMenu
        self.keyPreview = keyPreview
        let target = Self.launchLanguage("-LTLanguage") ?? initialTarget ?? .english
        _target = State(initialValue: target)
        _spin = State(initialValue: DialSpin(position: CGFloat(DialLanguage.index(of: target))))
        if let language = Self.launchLanguage("-LTSourceLanguage") { _source = State(initialValue: language) }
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
        _keys = State(initialValue: KeyStage(notices: noticeStage, lock: lock, still: keysPreview))
        self.noticePreview = noticePreview
        clockFrozen = conversation || freezesClock
    }

    private var isFace: Bool { mode == .faceToFace }

    /// 底栏正展开成转盘，或者是刚打开的弧形。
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
        scenePhase == .active && !showArchive && !showProjects && accountCenter == nil
    }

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

    /// 面对面里正在收音的一方。
    private var talkingSide: TranslationController.Side? {
        inConversation && translator.isActive ? translator.side : nil
    }

    /// 这一方的话筒现在按了没用：另一方正按着说，先按的优先。
    /// 另一方锁住了就不算：一按就结束那一句、换这一方说（2026-12-26 Ralph 定）。
    private func isBlocked(_ side: TranslationController.Side) -> Bool {
        let other: TranslationController.Side = side == .near ? .far : .near
        // 刚按下、还在连服务时 talkingSide 还是空的，所以也看手指按着哪一只。
        return !lock.isLocked && heldMic != side && (heldMic == other || talkingSide == other)
    }

    // MARK: - 侧边菜单（80:6848）

    /// 主屏整块右移露出侧边菜单。菜单键点开；主屏上半部（转盘以上）向右滑也能拉开，跟手。
    /// 打开后点右边露出的主屏、或向左滑关上。
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let u = w / 393
            let panel = SideMenuLayout.panelWidth * u
            let x = min(max((menuOpen ? panel : 0) + menuDrag, 0), panel)
            let progress = panel > 0 ? x / panel : 0
            let shape = RoundedRectangle(cornerRadius: SideMenuLayout.cardRadius * u * progress, style: .continuous)
            ZStack(alignment: .topLeading) {
                LT.Color.page
                if progress > 0, let account = menuAccount {
                    // 「搜索」进存档的搜索页（21:12478），关闭键直接回主界面。
                    SideMenuPanel(history: app.history, account: account, unit: u,
                                  onNewTranslation: newTranslation,
                                  onSearch: { openArchive(nil, route: .search("")) },
                                  onArchive: { openArchive(nil) },
                                  onProjects: { openProjects(nil) },
                                  onOpenProject: { openProjects($0) },
                                  onOpenSession: { openArchive($0) },
                                  onAccount: { accountCenter = account })
                    .frame(width: panel, height: h)
                    .allowsHitTesting(menuOpen)
                }
                screen
                    .frame(width: w, height: h)
                    .clipShape(shape)
                    .overlay {
                        if progress > 0 {
                            ZStack {
                                // 遮罩按卡片圆角画；用方块会把圆角外露出的菜单底色压暗，圆角就看不出来（2026-12-16 Ralph 指出）。
                                shape.fill(Color.black.opacity(SideMenuLayout.dimOpacity * progress))
                                shape.strokeBorder(LT.Color.divider.opacity(progress), lineWidth: SideMenuLayout.cardStroke * u)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { setMenu(false) }
                            .gesture(closeDrag(panel: panel))
                            .accessibilityElement()
                            .accessibilityLabel("关闭菜单")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("menu.close")
                        }
                    }
                    .offset(x: x)
                    .simultaneousGesture(openDrag(panel: panel, startY: menuDragArea(h)))
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .onAppear {
            guard opensMenu, !menuOpen else { return }
            menuAccount = app.makeAccountCenter()
            menuOpen = true
        }
        .confirmationDialog("结束当前翻译？", isPresented: $confirmNewTranslation, titleVisibility: .visible) {
            Button("结束并保存") {
                // 换模式时字先留着，跟着动画淡掉。
                let keepsText = modeToSwitch != nil
                if isFace {
                    translator.closeConversation(keepsText: keepsText)
                    setConversation(false)
                } else {
                    translator.closeSolo(keepsText: keepsText)
                    collapsePanel()
                }
                linesAreClosed = keepsText
                if let project = projectToStart { prepare(in: project) }
                projectToStart = nil
                setMenu(false)
                if let next = modeToSwitch { show(next) }
                modeToSwitch = nil
            }
            Button("取消", role: .cancel) {
                projectToStart = nil
                modeToSwitch = nil
            }
        } message: {
            Text(modeToSwitch == nil ? "新建翻译前，先结束正在进行的这一段。" : "换模式前，先结束正在进行的这一段。")
        }
    }

    /// `velocity`：松手时离终点还差的那一段，每秒走几倍；越快甩越快到。
    private func setMenu(_ open: Bool, velocity: CGFloat = 0) {
        if open {
            collapsePanel()
            keys.close()
            if menuAccount == nil { menuAccount = app.makeAccountCenter() }
            if let model = menuAccount { Task { await model.refresh() } }
            // 别的设备上新说的、删掉的，菜单里也跟着变。
            Task { await app.history.sync() }
        }
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .interpolatingSpring(duration: 0.36, bounce: 0.12, initialVelocity: Double(velocity))) {
            menuOpen = open
            menuDrag = 0
        }
    }

    /// 从哪一段往右滑能拉开菜单：转盘以上。面对面时上半屏是对方的，只认中线以下，
    /// 和菜单键挪到我方这边同一个道理，免得对方误开（2026-12-26）。
    private func menuDragArea(_ h: CGFloat) -> Range<CGFloat> {
        let fall: CGFloat = keys.isFocused ? FaceToFaceSplitView.dividerFall : 0
        let top = isFace ? FaceToFaceSplitView.dividerY + fall : 0
        // 专注时面板不在，字幕一直铺到最底下那排键上面。
        return top * h / 852 ..< (keys.isFocused ? Self.focusKeysTop : FaceToFaceLayout.panelTop) * h / 852
    }

    /// 向右滑拉开：只认转盘以上起手、横向为主的拖动，免得和转盘、字幕的拖动打架。
    private func openDrag(panel: CGFloat, startY: Range<CGFloat>) -> some Gesture {
        DragGesture(minimumDistance: Self.menuOpenSlop, coordinateSpace: .global)
            .updating($isDraggingMenu) { _, dragging, _ in dragging = true }
            .onChanged { value in
                if menuDragIsHorizontal == nil {
                    menuDragIsHorizontal = value.translation.width > abs(value.translation.height)
                }
                guard menuDragIsHorizontal == true, !menuOpen, editing == nil, heldMic == nil,
                      startY.contains(value.startLocation.y) else { return }
                if menuAccount == nil { menuAccount = app.makeAccountCenter() }
                // 认出是拖动以前手指已经走了一段，减掉它，起步不跳。
                menuDrag = max(0, value.translation.width - Self.menuOpenSlop)
            }
            .onEnded { value in
                guard !menuOpen, menuDrag > 0 else { return }
                let opens = value.predictedEndTranslation.width > panel / 2 || menuDrag > panel / 3
                setMenu(opens, velocity: fling(value.velocity.width, left: (opens ? panel : 0) - menuDrag))
            }
    }

    private func closeDrag(panel: CGFloat) -> some Gesture {
        // 半路被系统打断由 `openDrag` 那边收尾，它和这个手势一起认。
        DragGesture(minimumDistance: Self.menuCloseSlop, coordinateSpace: .global)
            .onChanged { value in
                guard menuOpen else { return }
                menuDrag = min(0, value.translation.width + Self.menuCloseSlop)
            }
            .onEnded { value in
                guard menuOpen else { return }
                let closes = value.predictedEndTranslation.width < -panel / 2 || menuDrag < -panel / 3
                setMenu(!closes, velocity: fling(value.velocity.width, left: (closes ? -panel : 0) - menuDrag))
            }
    }

    private static let menuOpenSlop: CGFloat = 16
    private static let menuCloseSlop: CGFloat = 10

    /// 手指的速度换成动画的起步速度。往反方向甩的不算；太快的收着点，不冲过头。
    private func fling(_ speed: CGFloat, left: CGFloat) -> CGFloat {
        abs(left) < 1 ? 0 : min(10, max(0, speed / left))
    }

    private func openArchive(_ session: String?, route: ArchiveRoute? = nil) {
        archiveSession = session
        archiveRoute = route
        setMenu(false)
        showArchive = true
    }

    private func openProjects(_ project: String?) {
        projectToOpen = project
        setMenu(false)
        showProjects = true
    }

    /// 「在此项目新建翻译」：回主屏，语言换成项目的默认语言，下一段翻译放进这个项目。
    /// 正在翻译时先问要不要结束并保存（和「新建翻译」一样）。
    private func startInProject(_ project: HistoryProject) {
        showProjects = false
        if needsEnding {
            // 等项目页完全收起再问，两个弹层叠着换，系统会把后一个丢掉。
            projectToStart = project
        } else {
            startOver()
            prepare(in: project)
            setMenu(false)
        }
    }

    /// 正在翻译、正在录音，或者还有没翻完、没存的句子：先问一声再收掉。
    private var needsEnding: Bool {
        translator.isActive || isRecording || translator.hasUnsaved || translator.hasPending
    }

    /// 没什么要存的，直接回到没开始的样子。
    private func startOver() {
        if isFace { endConversation() } else { translator.stopListening() }
        translator.clearLines()
    }

    private func prepare(in project: HistoryProject) {
        // 只换成后端开通了的语言；两边一样或没开通就保持现在的。
        let enabled = languages.enabledCodes
        func usable(_ id: String?) -> DialLanguage? {
            DialLanguage.all.first { $0.id == id && $0.isEnabled(in: enabled) }
        }
        if let from = usable(project.sourceLanguage), let to = usable(project.targetLanguage), from != to {
            source = from
            target = to
        }
        app.history.pendingProject = project.id
    }

    /// 「新建翻译」：没在翻译就关菜单回主屏；正在翻译先问要不要结束并保存（80:6856）。
    private func newTranslation() {
        if needsEnding {
            confirmNewTranslation = true
        } else {
            startOver()
            setMenu(false)
        }
    }

    /// 画面和各种反应分成几段写，编译器一口气算不完一整串。
    private var screen: some View { covers(watch(greet(page))) }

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
                                        near: source, far: target, keys: keys, sx: sx, sy: sy)
                        .opacity(scene.greetsFace ? 0 : 1)
                        .animation(.easeOut(duration: 0.28), value: scene.greetsFace)
                        .modifier(ModeFade(stage: modeStage) { $0.faceOpacity })
                        .allowsHitTesting(isFace && !scene.greetsFace)
                        .accessibilityHidden(!isFace || scene.greetsFace)
                }
                if !isFace || modeStage.isTurning {
                    solo(sx: sx, sy: sy)
                        .opacity(scene.greetsSolo ? 0 : 1)
                        .animation(.easeOut(duration: 0.28), value: scene.greetsSolo)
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
                Bending(progress: panelIsOpen ? 1 : 0, ring: hasRing ? 1 : 0) { progress, ring in
                    GreetingScene(stage: modeStage, isFace: isFace, near: source, far: target, soloText: soloGreeting,
                                  nearText: greetingText(.near), farText: greetingText(.far), editing: editing,
                                  progress: progress, ring: ring, keys: keys, sx: sx, sy: sy, onSide: editLanguage)
                }
                if isFace {
                    KeyShade(keys: keys) { faceRow(0, 0, size: CGSize(width: w, height: h), sx: sx, focus: $0) }
                }
                FocusGlow(keys: keys, spots: focusSpots(w, sx: sx, sy: sy))
                bar
                // 顶栏排在转盘后面画：转盘的旁白分组有整屏大，盖在上面时旁白和测试都点不到对方话筒。
                // 面对面时菜单键在我方右下角：左上角就在对方手边，容易误按（2026-12-26 Ralph 定）。
                // 胶囊在菜单键底下：面对面时它从菜单键里分裂出来，连着时菜单键的底也归它画。两个都沿着同一条线，跟着转盘一起弯。
                Bending(progress: panelIsOpen ? 1 : 0, ring: hasRing ? 1 : 0) { progress, ring in
                    let size = CGSize(width: w, height: h)
                    ZStack {
                        FocusMoving(keys: keys) { focus in
                            noticeLayer(faceRow: faceRow(progress, ring, size: size, sx: sx, focus: focus), size: size, sx: sx, sy: sy)
                        }
                        if isFace || modeStage.isMoving {
                            brandKey(size: size) { faceRow(progress, ring, size: size, sx: sx, focus: $0) }
                        }
                    }
                }
                // 点了别处小键就收起来；这一下照样算数，按话筒就直接开始说。
                TouchWatch(onDown: { touchedAway($0, size: CGSize(width: w, height: h), sx: sx, sy: sy) }, onMove: { _ in }, onUp: {})
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                topKeys(CGSize(width: w, height: h), sx: sx, sy: sy)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .sensoryFeedback(.impact(weight: .medium), trigger: recordTicks)
        .sensoryFeedback(.impact(weight: .light), trigger: releaseTicks)
        .modifier(KeyFeel(keys: keys))
        // 小键展开和大转盘展开，同时只有一个。
        .onChange(of: keys.isOpen) { _, isOpen in if isOpen { collapsePanel() } }
        .onChange(of: isNearTalking, initial: true) { _, isTalking in keys.isNearTalking = isTalking }
    }

    /// 顶栏那一行：左上角菜单键或对方话筒，右上角缩放键。
    @ViewBuilder private func topKeys(_ size: CGSize, sx: CGFloat, sy: CGFloat) -> some View {
        let w = size.width
        if isFace {
            TalkLockKey(side: .far, lock: lock, isTalking: talkingSide == .far, isEnding: translator.isTalkEnding,
                        isDimmed: isBlocked(.far) || isMicOff) { touchMic(.far, .toggle) }
                .modifier(HeldScale(isHeld: heldMic == .far && !lock.far.isOut))
                .position(x: ArchiveTopBarMetrics.inset * sx + FaceToFaceLayout.farMicWidth / 2, y: Self.topRowY * sy)
        }
        // 排在锁后面画：锁周围淡出的那一圈不会压暗它。
        ZStack {
            if let start = translator.recordingSince {
                recordingClock(since: start, width: w, sx: sx)
                    .transition(.opacity)
            }
        }
        .animation(LT.Motion.letter(reduceMotion), value: isRecording)
        .position(x: w / 2, y: Self.topRowY * sy)
        // 左上角：单向翻译是菜单键，面对面是对方话筒；换模式时原地拉长、线弯过去，途中由 `MenuMicKey` 画。
        if modeStage.isMoving {
            MenuMicKey(stage: modeStage, menuX: Self.menuX * sx - ArchiveTopBarMetrics.key / 2,
                       micX: ArchiveTopBarMetrics.inset * sx)
                .frame(width: w)
                .position(x: w / 2, y: Self.topRowY * sy)
        }
        if isFace {
            farMic
                .padding(.leading, ArchiveTopBarMetrics.inset * sx)
                .frame(width: w, alignment: .leading)
                .position(x: w / 2, y: Self.topRowY * sy)
        } else {
            menuButton { menuFace().opacity(modeStage.isMoving ? 0 : 1).contentShape(Circle()) }
                .position(x: Self.menuX * sx, y: Self.topRowY * sy)
        }
        if !isFace || modeStage.isTurning {
            ZoomKey(keys: keys, stage: noticeStage) {
                collapsePanel()
                keys.zoom()
            }
            .modifier(ModeFade(stage: modeStage) { $0.soloOpacity })
            .allowsHitTesting(!isFace)
            .accessibilityHidden(isFace)
            .position(x: w - ArchiveTopBarMetrics.inset * sx - ArchiveTopBarMetrics.key / 2, y: Self.topRowY * sy)
        }
    }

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
            .onChange(of: scene, initial: true) { _, scene in modeStage.look(scene) }
            .onChange(of: soloGreeting, initial: true) { _, text in modeStage.say(text, at: .solo) }
            .onChange(of: greetingText(.near), initial: true) { _, text in modeStage.say(text, at: .near) }
            .onChange(of: greetingText(.far), initial: true) { _, text in modeStage.say(text, at: .far) }
            .onChange(of: modeStage.isTurning) { _, isTurning in
                if !isTurning { dropOldLines() }
            }
            // 有了字幕、问候语收起来以后就换好，回来时直接是新的一句。
            .onChange(of: translator.lines.isEmpty) { _, isEmpty in
                if !isEmpty { refreshGreeting(always: true) }
            }
            .onChange(of: source, initial: true) { _, _ in languagesChanged() }
            .onChange(of: target, initial: true) { _, _ in languagesChanged() }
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

    /// 说话、录音、提示、回到前台。
    private func watch(_ content: some View) -> some View {
        content
            .onChange(of: conversationInputVisible, initial: true) { _, visible in
                if visible { refreshMicrophoneAccess() } else { keys.close() }
                translator.setConversationInputVisible(visible)
            }
            .onDisappear {
                if let heldMic { pressMic(heldMic, down: false) }
                translator.setConversationInputVisible(false)
            }
            // 锁住以后太久没人说话、或者出错时控制器自己停，手指还按着也要清掉。
            .onChange(of: talkingSide) { previous, current in
                if previous == heldMic, current == nil {
                    heldMic = nil
                    lock.end()
                }
                if previous != nil { releaseTicks += 1 }
            }
            .onChange(of: inConversation) { _, active in
                if !active {
                    heldMic = nil
                    waitingMic = nil
                    lock.end()
                }
            }
            .modifier(PlanWatch(isBusy: translator.isActive || inConversation) { await app.refreshPlan() })
            .modifier(NoticeFeed(active: activeNotices, reminder: micReminder, queue: $notices, isHeld: noticesWait, isOpen: keys.isOpen))
            .modifier(MicHandover(held: heldMic, waiting: $waitingMic) { pressMic($0, down: true) })
            .task(id: tapHint) {
                guard tapHint > 0, (try? await Task.sleep(for: .seconds(2.5))) != nil else { return }
                tapHint = 0
            }
            .onReceive(translator.$phase) { phase in
                if case .failed = phase, inConversation, !translator.hasConversation { setConversation(false) }
                if phase == .failed(TranslationController.microphoneDenied) { refreshMicrophoneAccess() }
            }
            // 第一次没取到（例如国区联网授权弹窗还没点）时，回到前台再试；已经取到过就不再联网。
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await loadLanguages() }
                    Task { await app.refreshPlan() }
                } else if let heldMic {
                    pressMic(heldMic, down: false)
                }
            }
            .onChange(of: languages.list) { _, _ in reconcileSelection() }
            .onChange(of: isDraggingMenu) { _, dragging in
                guard !dragging else { return }
                menuDragIsHorizontal = nil
                // 手势被系统打断时没有 `onEnded`，菜单不能停在半路。
                if menuDrag != 0 { setMenu(menuOpen) }
            }
    }

    /// 盖在上面的页面和弹窗。
    private func covers(_ content: some View) -> some View {
        content
            .fullScreenCover(isPresented: $showArchive) {
                ArchiveScreen(store: app.history, openSession: archiveSession, initialRoute: archiveRoute,
                              micBusy: translator.isActive || isRecording, onClose: { showArchive = false })
            }
            .sheet(isPresented: $showProjects, onDismiss: { if projectToStart != nil { confirmNewTranslation = true } }) {
                ProjectsScreen(store: app.history, micBusy: translator.isActive || isRecording, initialProject: projectToOpen,
                               onNewTranslation: startInProject, onClose: { showProjects = false })
            }
            .sheet(item: $accountCenter) { model in
                SettingsHomeView(model: model)
            }
            .onReceive(app.history.$saveFailed) { saveFailed = $0 }
            .fullScreenCover(item: $usageAccount) { model in
                NavigationStack {
                    AccountUsagePage(model: model)
                        .modifier(UsageCloseButton())
                }
                .preferredColorScheme(.dark)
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
        let ink: Double = modeStage.isMoving && !isTalking ? 0 : 1
        return ZStack {
            // 图标倒过来，朝向对面的人；蓝边也从对方看到的正上方开始收短。
            FigmaIcon.mic(color: LT.Color.icon)
                .frame(width: 21, height: 21)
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
            .opacity(ink)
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
                .opacity(ink)
        }
        .modifier(LockSwell(lock: lock, side: .far))
        .modifier(HeldScale(isHeld: heldMic == .far && !lock.far.isOut))
    }

    /// 录音时长，顶栏正中，和左上角的键同一行；只在录音时有（2026-12-25 Ralph 定）。
    private func recordingClock(since start: Date, width: CGFloat, sx: CGFloat) -> some View {
        TimelineView(.periodic(from: start, by: 1)) { context in
            let seconds = clockFrozen ? 192 : max(0, Int(context.date.timeIntervalSince(start)))
            let text = SessionStatus.format(seconds: seconds)
            let label = Text(text)
                .font(LTFont.soraFixed(FaceToFaceLayout.clockSize, .semibold))
                .monospacedDigit()
                .foregroundStyle(LT.Color.archiveSecondary)
                .fixedSize()
                .accessibilityLabel("录音时长")
                .accessibilityValue(text)
                .accessibilityIdentifier(isFace ? "f2f.clock" : "solo.clock")
            if isFace {
                let shift = clockShift(text, width: width, sx: sx)
                LockMoving(lock: lock, side: .far) { motion in
                    label.offset(x: shift * motion.out)
                }
            } else {
                let half = clockWidth(text) / 2
                NoticeMoving(stage: noticeStage) { motion in
                    let place = clockPlace(motion, half: half, width: width, sx: sx)
                    label.offset(x: place.shift).opacity(place.opacity)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func clockWidth(_ text: String) -> CGFloat {
        let font = UIFont(name: LTFont.SoraWeight.semibold.name, size: FaceToFaceLayout.clockSize)
            ?? .monospacedDigitSystemFont(ofSize: FaceToFaceLayout.clockSize, weight: .semibold)
        // 时长用等宽数字，比「0」还窄的数字也占一格。
        let widest = String(text.map { (digit: Character) -> Character in digit.isNumber ? "0" : digit })
        return (widest as NSString).size(withAttributes: [.font: font]).width
    }

    /// 单向翻译：状态胶囊拉长、会压到时长时，时长让到菜单键和胶囊的正中，两边一样远；放不下就淡掉（2026-12-26 Ralph 定）。
    private func clockPlace(_ motion: NoticeMotion, half: CGFloat, width: CGFloat, sx: CGFloat) -> (shift: CGFloat, opacity: Double) {
        let menu = Self.menuX * sx + ArchiveTopBarMetrics.key / 2
        guard motion.notice != nil else { return (0, 1) }
        let length = max(NoticeRow.height, NoticeRow.height + (motion.length - NoticeRow.height) * motion.open)
        let capsule = width - ArchiveTopBarMetrics.inset * sx - (NoticeRow.height + NoticeRow.gap) * motion.out - length
        // 胶囊本来就短的，时长留在正中。
        let gives = min(1, max(0, (motion.length - 118) / 58))
        let shift = gives * min(0, (menu + capsule) / 2 - width / 2)
        let gap = width / 2 + shift - half - menu
        return (shift, Double(min(1, max(0, (gap - 4) / 6))))
    }

    /// 时长平时在正中。屏幕窄、或者录满一小时字变长时，对方的锁出来会碰到它，就往右让开一点；放得下就不动。
    private func clockShift(_ text: String, width: CGFloat, sx: CGFloat) -> CGFloat {
        let half = clockWidth(text) / 2
        let lockEdge = ArchiveTopBarMetrics.inset * sx + FaceToFaceLayout.farMicWidth / 2
            + TalkLockKey.mic(.far).home + ArchiveTopBarMetrics.key / 2
        return max(0, lockEdge + 6 - (width / 2 - half))
    }

    /// 菜单键的中心，393 坐标。
    private static let menuX: CGFloat = ArchiveTopBarMetrics.inset + 22

    /// 466:31136 菜单键：44×44（2026-12-16 Ralph 定：原 52 偏大，参照 Claude 改 44，图标 26→20），
    /// 中心 (38, 82)（同日 Ralph 定：边距 16，往上挪到和 Claude App 一样的高度），
    /// 填充 rgba(249,249,247,0.2)，阴影 0 4 14。
    private func menuButton(@ViewBuilder label: () -> some View) -> some View {
        // 订阅方案页 2026-12-06 撤下（Ralph：先别做），代码留在 App/Subscriptions，入口去掉。
        // 打开侧边菜单（80:6848）；设置、退出登录、删除账户从菜单底部的账户行进。
        Button { setMenu(!menuOpen) } label: { label() }
            .buttonStyle(.plain)
            .accessibilityLabel("菜单")
    }

    private func menuFace() -> some View {
        keyFace {
            FigmaIcon.menu()
                .frame(width: 20, height: 20)
                .scaleEffect(x: 21.33 / 22.0, y: 1, anchor: .center)
        }
    }

    private func keyFace(@ViewBuilder _ icon: () -> some View) -> some View {
        icon()
            .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
            .background { MenuKeyFace(stage: noticeStage) }
            .modifier(MenuKeySwell(stage: noticeStage))
    }

    // MARK: - 面对面：商标键、小键、专注

    /// 专注时最底下那排键从哪里开始，393×852 坐标。
    private static let focusKeysTop: CGFloat = 760

    /// 面对面商标键和胶囊那一行：转盘展开时跟着弯，进专注时落到最底下。
    private func faceRow(_ progress: CGFloat, _ ring: CGFloat, size: CGSize, sx: CGFloat, focus: CGFloat) -> NoticeRow {
        NoticeRow(bend: PanelBend(progress), ring: ring, size: size, unit: sx, inset: ArchiveTopBarMetrics.inset * sx, focus: focus)
    }

    /// 面对面的商标键（`BrandKey`），换模式时在自己的位置上长出来。
    private func brandKey(size: CGSize, row: @escaping (CGFloat) -> NoticeRow) -> some View {
        let rest = row(keys.isFocused ? 1 : 0), at = rest.spot(rest.key).point
        return ModeMoving(stage: modeStage) { turn, scene in
            BrandKey(keys: keys, stage: noticeStage, spin: spin, row: row, size: size, hint: hint, isRecording: isRecording,
                     isMicOff: isMicOff, isActive: isFace, onDown: collapsePanel, onPetal: run)
                .scaleEffect(turn.menuScale(isCalm: scene.isCalm), anchor: UnitPoint(x: at.x / size.width, y: at.y / size.height))
                .opacity(turn.menuOpacity)
        }
    }

    /// 小键展开着，又来了红的或者黄的：「×」亮起同色的边。展开的时候已经在屏幕上的那条不算。
    private var hint: Color? {
        guard keys.isOpen, !keys.isHolding, let front = notices.front, !front.isCircle, front.notice.text != keys.seen,
              front.notice.tone == .danger || front.notice.tone == .warning else { return nil }
        return front.notice.tone.color
    }

    /// 选了一个小键。
    private func run(_ petal: KeyStage.Petal) {
        switch petal {
        case .zoom:
            keys.zoom()
        case .menu:
            keys.close()
            setMenu(true)
        case .record:
            keys.close()
            toggleRecording()
        }
    }

    /// 点在商标键、小键以外就收起来。对方碰他那半边不算（2026-12-26 Ralph 定）。
    private func touchedAway(_ point: CGPoint, size: CGSize, sx: CGFloat, sy: CGFloat) {
        guard keys.isOpen, !UIAccessibility.isVoiceOverRunning,
              point.y >= (FaceToFaceSplitView.dividerY + FaceToFaceSplitView.dividerFall * keys.focus) * sy else { return }
        let pose = KeyFanPose(keys.fan, isOpen: true) { faceRow(0, 0, size: size, sx: sx, focus: $0) }
        let reach = NoticeRow.height / 2 + 6
        func isOn(_ center: CGPoint, tail: CGFloat = 0) -> Bool {
            let x = min(max(point.x, center.x), center.x + tail)
            return hypot(point.x - x, point.y - center.y) <= reach
        }
        guard !isOn(pose.center), !pose.keys.contains(where: { isOn($0.center, tail: $0.tail) }) else { return }
        keys.close()
    }

    /// 胶囊先等着：面对面是小键开着、正在进出专注；单向只有面板正被往下划的时候。
    private var noticesWait: Bool { isFace ? !keys.isClear : keys.isSinking }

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
        if translator.recordingOutcome == .cut { active.append(.recordingCut) }
        if translator.recordingOutcome == .saved { active.append(.saved) }
        if saveFailed { active.append(app.history.isCloudFull ? .cloudFull : .textCut) }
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
        return NoticeCapsule(front: noticesWait ? nil : notices.front, stage: noticeStage,
                             row: isFace ? faceRow : NoticeRow(straightAt: Self.topRowY * sy, width: size.width, inset: inset), size: size,
                             maxLength: max(key, size.width - leading - trailing), slides: isFace, isExplaining: showsNotice,
                             onFold: { notices.fold() }, onOpen: { notices.open() }, onAction: press, onDetails: showDetails)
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
            app.history.saveFailed = false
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

    private func languagesChanged() {
        refreshGreeting()
        languageChange?.cancel()
        languageChange = nil
        guard isListening else { return translator.setLanguages(source: source.bcp47, target: target.bcp47) }
        // 正听着：转盘停下再换，拖过去的那些不算。
        languageChange = Task { @MainActor in
            guard (try? await Task.sleep(for: .seconds(0.8))) != nil else { return }
            translator.setLanguages(source: source.bcp47, target: target.bcp47)
        }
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
                          isPanelOpen: panelIsOpen, hasRing: hasRing, keys: keys, toLatest: listenTicks, sx: sx, sy: sy)
            if showsHint {
                SoloHint(language: source, isPanelOpen: panelIsOpen, hasRing: hasRing, keys: keys, sx: sx, sy: sy)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: showsHint)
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
                      onMic: toggleMic)
    }

    /// 面对面从下一句开始用新语言，有人按着话筒时不能换；单向翻译听着也能换，接着听。
    private var languagesEnabled: Bool { !isFace || (!translator.isActive && heldMic == nil) }

    /// 点两边的语言名：没开着就展开，换一边，再点同一边收起。专注时面板不在，先点缩放键退出来再换。
    private func editLanguage(_ side: DialSide) {
        guard languagesEnabled, !keys.isFocused else { return }
        if editing == side {
            collapsePanel()
        } else {
            withAnimation(LT.Motion.panel(reduceMotion)) { editing = side }
        }
    }

    /// 换模式：底下不动，上面的动画见 `ModeStage`。正在翻译、正在录音时不换；有没存的句子先问。
    private func switchMode(to next: MainMode) {
        guard !translator.isActive, !isRecording, heldMic == nil, mode != next else { return }
        // 半路又切回来：句子还是原来那边的，没有要存的。
        if linesMode == mode, !linesAreClosed, translator.hasUnsaved || translator.hasPending {
            modeToSwitch = next
            confirmNewTranslation = true
            return
        }
        if inConversation { endConversation() }
        show(next)
    }

    private func show(_ next: MainMode) {
        guard mode != next else { return }
        mode = next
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
            if lock.isLocked, let locked = heldMic {
                pressMic(locked, down: false)
                // 点的是另一只话筒：那边结束，这边接着说。
                if locked == side { return }
            }
            pressMic(side, down: true)
        case .move(let distance):
            if heldMic == side, lock.move(side, by: distance) { lockMic(side) }
        case .up:
            if heldMic == side, lock.isLocked { return }
            pressMic(side, down: false)
        case .toggle:
            if let held = heldMic, held == side || lock.isLocked {
                pressMic(held, down: false)
                if held == side { return }
            }
            pressMic(side, down: true)
            lockMic(side)
        }
    }

    private func lockMic(_ side: TranslationController.Side) {
        guard heldMic == side else { return }
        lock.lock(side)
        recordTicks += 1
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
            lock.begin(side)
            pressedAt = Date()
        } else {
            if waitingMic == side { waitingMic = nil }
            guard heldMic == side else { return }
            heldMic = nil
            lock.end()
            if translator.lines.isEmpty, Date().timeIntervalSince(pressedAt) < TalkTurn.minimum { tapHint += 1 }
        }
        talk(side, down: down)
    }

    private func talk(_ side: TranslationController.Side, down: Bool) {
        guard inConversation else { return }
        if down { recordTicks += 1 }
        translator.setMicrophone(side, pressed: down, source: source.bcp47, target: target.bcp47)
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
        recordTicks += 1
        collapsePanel()
        if translator.isActive {
            translator.stopListening()
        } else if isMicOff {
            micReminder += 1
        } else {
            startListening()
        }
    }

    private func startListening() {
        guard !isFace, !translator.isActive else { return }
        dropOldLines()
        listenTicks += 1
        Task { await translator.start(source: source.bcp47, target: target.bcp47) }
    }

    /// 录音键只管录音，停了自动保存。面对面随时能录，对话接着；一句都没说过就回到没开始的样子。
    /// 单向翻译要麦克风开着才能录。
    private func toggleRecording() {
        recordTicks += 1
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

/// 按住商标键：小键长出来震一下，断开时再震一下（2026-12-27 做进 App，建议，待 Ralph 确认）。
private struct KeyFeel: ViewModifier {
    let keys: KeyStage

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.impact(weight: .light), trigger: keys.growTicks)
            .sensoryFeedback(.impact(weight: .light), trigger: keys.splitTicks)
    }
}

/// 打开主屏、翻完一段时问一次套餐和用量；一直在翻就每 5 分钟问一次。
private struct PlanWatch: ViewModifier {
    let isBusy: Bool
    let refresh: () async -> Void

    func body(content: Content) -> some View {
        content.task(id: isBusy) {
            repeat {
                // 刚结束的那一段要先报上去，晚几秒再问。
                guard (try? await Task.sleep(for: .seconds(isBusy ? 300 : 3))) != nil else { return }
                await refresh()
            } while isBusy
        }
    }
}

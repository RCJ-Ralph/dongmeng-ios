import SwiftUI
import LiveTransCore

private struct GreetingWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// 主界面。单向播报空闲态是 466:31136，语言转盘在 `LanguageDial`；
/// 面对面空闲态是 466:32400，底栏在 `FaceToFaceBar`。
///
/// 面对面翻译可以在上下分屏和左右对话气泡间切换，两边各一个话筒轮流说。
/// 分屏的两半各有快速定位条（`FaceToFaceSplitView`）；单向播报的历史刻度条还没做。状态胶囊在 `StatusCapsule`（静态，没有伸缩动效）。
/// 菜单键或向右滑打开侧边菜单（80:6848，`SideMenuPanel`），菜单底部账户行进设置首页（466:35768，`SettingsHomeView`）。
/// 存档键全屏打开存档（`ArchiveScreen`，Figma 存档页 8:146：月历、单日时间轴、记录详情）。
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
    @State private var greeting = Greeting(language: "en")
    /// 面对面没开始时两边各自的问候语，用那一边的语言。
    @State private var nearGreeting = Greeting(language: "zh")
    @State private var farGreeting = Greeting(language: "en")
    /// 刚切进面对面：底部先是弧形。
    @State private var arc = false
    @State private var mode: MainMode = .broadcast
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
    @State private var lock = TalkLock()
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
    @State private var noticeStage = NoticeStage()
    @State private var showsNotice = false
    /// `app.history.saveFailed` 的副本：主屏不直接观察存档，变了要自己收。
    @State private var saveFailed = false
    /// 只给截图入口用：固定显示某一态的胶囊，不看会话状态。
    private let capsulePreview: StatusCapsulePreview?
    /// 只给截图入口用：底栏录音键固定在「录音中」，呼吸冻结在某一刻。
    private let keyPreview: RecordKeyPreview?
    /// 用量已用完时点「查看」打开用量页。
    @State private var usageAccount: AccountCenterModel?
    /// 只给截图入口用：固定显示这一种提示胶囊。
    private let noticePreview: CapsuleNotice?
    /// 只给截图入口用：录音时长固定在 03:12。
    private let clockFrozen: Bool
    /// 只给截图入口用：一进来就打开侧边菜单。
    private let opensMenu: Bool

    init(translator: TranslationController, opensDial: Bool = false, faceToFace: Bool = false,
         initialTarget: DialLanguage? = nil, capsulePreview: StatusCapsulePreview? = nil,
         keyPreview: RecordKeyPreview? = nil, opensMenu: Bool = false, conversation: Bool = false,
         arc: Bool = false, noticePreview: CapsuleNotice? = nil, lockPreview: TalkLock? = nil) {
        self.translator = translator
        self.opensMenu = opensMenu
        self.capsulePreview = capsulePreview
        self.keyPreview = keyPreview
        if let initialTarget { _target = State(initialValue: initialTarget) }
        if let language = Self.launchLanguage("-LTSourceLanguage") { _source = State(initialValue: language) }
        if let language = Self.launchLanguage("-LTLanguage") { _target = State(initialValue: language) }
        if opensDial { _editing = State(initialValue: .target) }
        if faceToFace { _mode = State(initialValue: .faceToFace) }
        if conversation { _inConversation = State(initialValue: true) }
        if arc { _arc = State(initialValue: true) }
        if let lockPreview { _lock = State(initialValue: lockPreview) }
        self.noticePreview = noticePreview
        clockFrozen = conversation
    }

    /// 底栏顶和打开选语言后可点收起的区域高度（393 画板）。
    private var barTop: CGFloat {
        switch mode {
        case .broadcast: 593
        case .faceToFace: FaceToFaceLayout.barTop
        }
    }

    private var openTop: CGFloat {
        switch mode {
        case .broadcast: 520
        case .faceToFace: FaceToFaceLayout.panelTop
        }
    }

    /// 面对面的底栏正展开成转盘，或者是刚切进来的弧形。
    private var panelIsOpen: Bool { mode == .faceToFace && (editing != nil || arc) }

    /// 面对面正在录音。
    private var isRecording: Bool { mode == .faceToFace && translator.recordingSince != nil }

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
    private var showsGreeting: Bool {
        guard translator.lines.isEmpty else { return false }
        let showsHint = inConversation && tapHint > 0
        return mode == .broadcast || (!isRecording && talkingSide == nil && heldMic == nil && !showsHint)
    }

    private var conversationInputVisible: Bool {
        scenePhase == .active && !showArchive && !showProjects && accountCenter == nil
    }

    /// 面对面的两只话筒都用不了：一起变暗，提示胶囊一直在。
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
                if mode == .faceToFace {
                    translator.closeConversation()
                    setConversation(false)
                } else {
                    translator.endAndSave()
                    // 切过来之前面对面说的、还没存的，一起存。
                    translator.saveConversation()
                }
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
        let top = mode == .faceToFace ? FaceToFaceSplitView.dividerY : 0
        return top * h / 852 ..< max(top, min(openTop, barTop)) * h / 852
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

    /// 面对面没什么要存的，直接回到没开始的样子。
    private func startOver() {
        guard mode == .faceToFace else { return }
        endConversation()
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

    private var screen: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            // 393×852 画板坐标。CI 固定用 iPhone 15 Pro，这里按画板比例铺到实际屏幕。
            let sx = w / 393
            let sy = h / 852
            ZStack(alignment: .topLeading) {
                LT.Color.page
                if mode == .faceToFace {
                    FaceToFaceSplitView(lines: translator.lines, talking: talkingSide, inConversation: inConversation,
                                        near: source, far: target, sx: sx, sy: sy)
                        .opacity(showsGreeting ? 0 : 1)
                        .animation(.easeOut(duration: 0.28), value: showsGreeting)
                        .allowsHitTesting(!showsGreeting)
                        .accessibilityHidden(showsGreeting)
                } else if showsGreeting {
                    // 整行居中，标志和文字间距 17。默认 Good morning 时左缘落在 SPEC 的 49.77。
                    HStack(spacing: 17 * sx) {
                        greetingMark
                            .frame(width: 40.46 * sx, height: 35.7 * sy)
                        GreetingLine(text: greetingText, size: 34 * sx, maxWidth: 270 * sx)
                    }
                    .fixedSize()
                    // 字宽按比例收进布局之后，Good morning 落在画板中心。
                    // Night owl 还偏左约 0.67pt，再补这一点。
                    .position(x: w / 2 + (greetingText == "Good morning" ? 0 : 0.67 * sx), y: 319 * sy)
                    .allowsHitTesting(false)
                    Color.clear
                        .frame(width: w, height: (editing == nil ? barTop : openTop) * sy)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard editing != nil else { return }
                            withAnimation(LT.Motion.expand(reduceMotion)) { editing = nil }
                        }
                } else {
                    // TODO: 翻译中的字幕视口、顶部渐隐和右侧刻度条按 466:31655 重做。
                    subtitles
                        .padding(.top, 148 * sy)
                        .padding(.bottom, h - barTop * sy)
                }
                if panelIsOpen {
                    // 手指一碰到面板外面就缩回；这一下不带动字幕滚动。
                    Color.clear
                        .frame(width: w, height: h)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in collapsePanel() })
                        .accessibilityHidden(true)
                }
                if mode == .faceToFace {
                    // 排在上面那层之后：弧形、转盘开着时，语言名照样点得到。
                    FaceToFaceIdleView(near: source, far: target, nearGreeting: greetingText(.near),
                                       farGreeting: greetingText(.far), editing: editing, isShown: showsGreeting,
                                       sx: sx, sy: sy, onSide: editLanguage)
                }
                // 两种模式互相切换都不加动画（466:32400 的转场注释：点同传键返回上一屏，无动画）。
                switch mode {
                case .broadcast:
                    LanguageDial(source: $source,
                                 target: $target,
                                 editing: $editing,
                                 languagesEnabled: !translator.isActive,
                                 enabledLanguages: languages.enabledCodes,
                                 isRecording: translator.isActive || keyPreview != nil,
                                 // 已暂停显示橙点（Figma 21:6237）；只有「录音中」边缘有呼吸的光。
                                 isPaused: translator.isPaused,
                                 isBreathing: translator.capsuleState == .recording || keyPreview != nil,
                                 breathFrozenAt: keyPreview?.frozenAt,
                                 onRecord: toggleRecording,
                                 onArchive: { openArchive(nil) },
                                 onFaceToFace: { switchMode(to: .faceToFace) })
                case .faceToFace:
                    FaceToFaceBar(source: $source,
                                  target: $target,
                                  editing: $editing,
                                  arc: $arc,
                                  // 对话中也能换语言，从下一句开始用；有人按着话筒时不行。
                                  languagesEnabled: !translator.isActive && heldMic == nil,
                                  enabledLanguages: languages.enabledCodes,
                                  isRecording: isRecording || keyPreview != nil,
                                  // 只有录音键能开始、停止录音；按话筒不会带亮它（2026-12-25 Ralph 定）。
                                  isBreathing: isRecording || keyPreview != nil,
                                  breathFrozenAt: keyPreview?.frozenAt,
                                  onRecord: toggleRecording,
                                  onBroadcast: { switchMode(to: .broadcast) },
                                  modeLocked: isRecording || talkingSide != nil || heldMic != nil,
                                  isTalking: talkingSide == .near,
                                  isBlocked: isBlocked(.near),
                                  isMicOff: isMicOff,
                                  isHeld: heldMic == .near,
                                  isEnding: translator.isTalkEnding,
                                  lock: lock,
                                  onTalk: { touchMic(.near, $0) })
                }
                // 顶栏排在转盘后面画：转盘的旁白分组有整屏大，盖在上面时旁白和测试都点不到对方话筒。
                // 面对面时在我方右下角：左上角就在对方手边，容易误按（2026-12-26 Ralph 定）。
                // 胶囊在菜单键底下：面对面时它从菜单键里分裂出来，连着时菜单键的底也归它画。两个都沿着同一条线，跟着转盘一起弯。
                Bending(progress: panelIsOpen ? 1 : 0, ring: editing != nil || !arc ? 1 : 0) { progress, ring in
                    let row = noticeRow(progress, ring, w: w, h: h, sx: sx, sy: sy)
                    let key = row.spot(row.key)
                    let isFace = mode == .faceToFace
                    ZStack {
                        noticeLayer(row: row, size: CGSize(width: w, height: h), sx: sx)
                        menuButton(tilt: isFace ? key.degrees : 0)
                            .position(isFace ? key.point : CGPoint(x: (ArchiveTopBarMetrics.inset + 22) * sx, y: Self.topRowY * sy))
                    }
                }
                if mode == .faceToFace {
                    TalkLockKey(side: .far, lock: lock, isTalking: talkingSide == .far, isEnding: translator.isTalkEnding,
                                isDimmed: isBlocked(.far) || isMicOff) { touchMic(.far, .toggle) }
                        .modifier(HeldScale(isHeld: heldMic == .far && !lock.far.isOut))
                        .position(x: ArchiveTopBarMetrics.inset * sx + FaceToFaceLayout.farMicWidth / 2, y: Self.topRowY * sy)
                    // 排在锁后面画：锁周围淡出的那一圈不会压暗它。
                    ZStack {
                        if let start = translator.recordingSince {
                            recordingClock(since: start, width: w, sx: sx)
                                .transition(.opacity)
                        }
                    }
                    .animation(LT.Motion.letter(reduceMotion), value: isRecording)
                    .position(x: w / 2, y: Self.topRowY * sy)
                    farMic
                        .padding(.leading, ArchiveTopBarMetrics.inset * sx)
                        .frame(width: w, alignment: .leading)
                        .position(x: w / 2, y: Self.topRowY * sy)
                }
                // 状态胶囊：右边距 16（和菜单键左边距对称），高度和菜单键一样是 44，中心同一行，393 原生尺寸。
                // 高度不随屏幕缩放，所以先算中心再减半高，不同机型上才和菜单键齐平。
                statusCapsule
                    .padding(.top, Self.topRowY * sy - ArchiveTopBarMetrics.key / 2)
                    .padding(.trailing, ArchiveTopBarMetrics.inset * sx)
                    .frame(width: w, height: h, alignment: .topTrailing)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .sensoryFeedback(.impact(weight: .medium), trigger: recordTicks)
        .sensoryFeedback(.impact(weight: .light), trigger: releaseTicks)
        .task { await loadLanguages() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                refreshGreeting()
            }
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
        .onChange(of: conversationInputVisible, initial: true) { _, visible in
            if visible { refreshMicrophoneAccess() }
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
        .modifier(NoticeFeed(active: activeNotices, reminder: micReminder, queue: $notices))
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
        .task(id: translator.recordingOutcome) {
            // 存好了只说一声：2 秒后自己消失（2026-12-25 Ralph 定）。
            guard translator.recordingOutcome == .saved else { return }
            AccessibilityNotification.Announcement(CapsuleNotice.saved.text).post()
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
        return ZStack {
            // 图标倒过来，朝向对面的人；蓝边也从对方看到的正上方开始收短。
            FigmaIcon.mic(color: LT.Color.icon)
                .frame(width: 21, height: 21)
            TalkEdge(isTalking: isTalking, isEnding: translator.isTalkEnding)
                .modifier(HidesUnderGooEdge(lock: lock, side: .far, isEnding: translator.isTalkEnding))
        }
        .rotationEffect(.degrees(180))
        .frame(width: FaceToFaceLayout.farMicWidth, height: ArchiveTopBarMetrics.key)
        // 玻璃亮边在蓝边底下，说话时不会从蓝边外沿露出来。
        .background {
            ZStack {
                shape.fill(LT.Color.glassTint)
                shape.strokeBorder(LT.glassEdge, lineWidth: 0.75)
            }
            .modifier(HidesUnderGoo(lock: lock, side: .far))
        }
        .contentShape(shape)
        .modifier(TalkKey(side: .far, isTalking: isTalking, isHeld: heldMic == .far,
                          isLocked: lock.isLocked(.far),
                          isBlocked: isBlocked(.far), isOff: isMicOff, touch: { touchMic(.far, $0) }))
        .modifier(DimmedMic(isActive: isBlocked(.far) || isMicOff))
        // 对方那半页的字会排到顶栏后面，垫一层页面底色，字不透上来。
        .background {
            shape.fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
                .modifier(HidesUnderGoo(lock: lock, side: .far))
        }
        .modifier(LockSwell(lock: lock, side: .far))
        .modifier(HeldScale(isHeld: heldMic == .far && !lock.far.isOut))
    }

    /// 录音时长，顶栏正中，和菜单键、对方话筒同一行；只在录音时有（2026-12-25 Ralph 定）。
    private func recordingClock(since start: Date, width: CGFloat, sx: CGFloat) -> some View {
        TimelineView(.periodic(from: start, by: 1)) { context in
            let seconds = clockFrozen ? 192 : max(0, Int(context.date.timeIntervalSince(start)))
            let text = SessionStatus.format(seconds: seconds)
            let shift = clockShift(text, width: width, sx: sx)
            LockMoving(lock: lock, side: .far) { motion in
                Text(text)
                    .font(LTFont.soraFixed(FaceToFaceLayout.clockSize, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(LT.Color.archiveSecondary)
                    .fixedSize()
                    .accessibilityLabel("录音时长")
                    .accessibilityValue(SessionStatus.format(seconds: seconds))
                    .accessibilityIdentifier("f2f.clock")
                    .offset(x: shift * motion.out)
            }
        }
        .allowsHitTesting(false)
    }

    /// 时长平时在正中。屏幕窄、或者录满一小时字变长时，对方的锁出来会碰到它，就往右让开一点；放得下就不动。
    private func clockShift(_ text: String, width: CGFloat, sx: CGFloat) -> CGFloat {
        let font = UIFont(name: LTFont.SoraWeight.semibold.name, size: FaceToFaceLayout.clockSize)
            ?? .monospacedDigitSystemFont(ofSize: FaceToFaceLayout.clockSize, weight: .semibold)
        // 时长用等宽数字，比「0」还窄的数字也占一格。
        let widest = String(text.map { (digit: Character) -> Character in digit.isNumber ? "0" : digit })
        let half = (widest as NSString).size(withAttributes: [.font: font]).width / 2
        let lockEdge = ArchiveTopBarMetrics.inset * sx + FaceToFaceLayout.farMicWidth / 2
            + TalkLockKey.mic(.far).home + ArchiveTopBarMetrics.key / 2
        return max(0, lockEdge + 6 - (width / 2 - half))
    }

    /// 466:31136 菜单键：44×44（2026-12-16 Ralph 定：原 52 偏大，参照 Claude 改 44，图标 26→20），
    /// 中心 (38, 82)（同日 Ralph 定：边距 16，往上挪到和 Claude App 一样的高度），
    /// 填充 rgba(249,249,247,0.2)，阴影 0 4 14。
    /// `tilt`：面对面转盘展开时，图标跟着弧转多少度（2026-12-26 Ralph 定）。
    private func menuButton(tilt: CGFloat) -> some View {
        // 订阅方案页 2026-12-06 撤下（Ralph：先别做），代码留在 App/Subscriptions，入口去掉。
        // 打开侧边菜单（80:6848）；设置、退出登录、删除账户从菜单底部的账户行进。
        Button {
            setMenu(!menuOpen)
        } label: {
            FigmaIcon.menu()
                .frame(width: 20, height: 20)
                .scaleEffect(x: 21.33 / 22.0, y: 1, anchor: .center)
                .rotationEffect(.degrees(Double(tilt)))
                .frame(width: 44, height: 44)
                .background { MenuKeyFace(stage: noticeStage) }
                .modifier(MenuKeySwell(stage: noticeStage))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("菜单")
    }

    /// 截图入口显示固定胶囊；正常流程只在单向播报、会话已经收音时显示，状态跟着控制器走：
    /// 暂停优先，其次录音中，否则翻译中。计时每秒刷新一次。
    @ViewBuilder private var statusCapsule: some View {
        if let capsulePreview {
            StatusCapsule(state: capsulePreview.state, timer: capsulePreview.timer)
        } else if mode == .broadcast, !translator.showsConnecting, let state = translator.capsuleState {
            // 面对面翻译中（完整原型 80:7513）里胶囊是隐藏的（不透明度 0），所以只在单向播报显示。
            TimelineView(.periodic(from: .now, by: 1)) { context in
                StatusCapsule(state: state,
                              timer: translator.elapsedText(at: context.date),
                              // 胶囊里两个圆键怎么对应「录音」是最小的开关映射，待确认。
                              onStopRecording: { translator.setRecording(false) },
                              onEndAndSave: { translator.endAndSave() },
                              onStartRecording: { translator.setRecording(true) })
            }
        }
    }

    /// 现在还没好的有哪几种，先显示哪个由 `NoticeQueue` 排。
    /// 单向播报收音时这个位置是状态胶囊，存没存好等这一段结束再提示（组件说明：同一屏不要同时出现两条）。
    private var activeNotices: [CapsuleNotice] {
        if let noticePreview { return [noticePreview] }
        var active: [CapsuleNotice] = []
        if case .failed(let message) = translator.phase { active.append(.failure(message)) }
        if mode == .faceToFace, isMicOff { active.append(.failure(TranslationController.microphoneDenied)) }
        // 单向播报中途断线、正在接回来时，也换成「连接中」。
        if translator.showsConnecting { active.append(.connecting) }
        guard mode == .faceToFace || translator.phase == .idle else { return active }
        if translator.recordingOutcome == .cut { active.append(.recordingCut) }
        if translator.recordingOutcome == .saved { active.append(.saved) }
        if saveFailed { active.append(app.history.isCloudFull ? .cloudFull : .textCut) }
        if let plan = app.planEnding?.notice(at: Date()) { active.append(plan) }
        if let usage = app.usedPercent.flatMap({ CapsuleNotice.usage(percent: $0) }) { active.append(usage) }
        return active
    }

    /// 状态胶囊沿着哪条线走。面对面在我方这边、底栏上面 12，和菜单键同一条，转盘展开时一起弯；
    /// 单向播报在顶栏，和菜单键同一行。
    private func noticeRow(_ progress: CGFloat, _ ring: CGFloat, w: CGFloat, h: CGFloat, sx: CGFloat, sy: CGFloat) -> NoticeRow {
        let inset = ArchiveTopBarMetrics.inset * sx
        guard mode == .faceToFace else { return NoticeRow(straightAt: Self.topRowY * sy, width: w, inset: inset) }
        return NoticeRow(bend: PanelBend(progress), ring: ring, size: CGSize(width: w, height: h), unit: sx, inset: inset)
    }

    private func noticeLayer(row: NoticeRow, size: CGSize, sx: CGFloat) -> some View {
        let key = NoticeRow.height
        let inset = ArchiveTopBarMetrics.inset * sx
        let isFace = mode == .faceToFace
        // 单向播报离左边菜单键至少 8；面对面左边距也是 16。
        let leading = isFace ? inset : inset + 22 * sx + key / 2 + NoticeRow.gap
        let trailing = isFace ? inset + key + NoticeRow.gap : inset
        return NoticeCapsule(front: notices.front, stage: noticeStage, row: row, size: size,
                             maxLength: max(key, size.width - leading - trailing), slides: isFace, isExplaining: showsNotice,
                             onFold: { notices.fold() }, onOpen: { notices.open() }, onAction: press, onDetails: showDetails)
            // 两种模式里是两枚，切换时不从一处飞到另一处。
            .id(isFace)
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
            if mode == .faceToFace { beginConversation() } else { toggleRecording() }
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

    /// Literata 34 的墨迹比字框宽，横向收到 233.67/235，并把布局宽度收成墨迹宽度，整行才居中。
    private struct GreetingLine: View {
        var text: String
        var size: CGFloat
        var maxWidth: CGFloat
        private let factor: CGFloat = 233.67 / 235.0
        @State private var rawWidth: CGFloat = 0

        /// 长的一句换成两行，断在词之间，两行尽量一样长；字号不变。
        private var wrapped: String {
            guard let font = UIFont(name: "Literata-Regular", size: size) else { return text }
            let width = { (line: String) in (line as NSString).size(withAttributes: [.font: font]).width }
            let words = text.split(separator: " ").map(String.init)
            guard width(text) > maxWidth, words.count > 1 else { return text }
            let splits = (1..<words.count).map { cut in
                (words[..<cut].joined(separator: " "), words[cut...].joined(separator: " "))
            }
            guard let best = splits.min(by: { max(width($0.0), width($0.1)) < max(width($1.0), width($1.1)) }) else { return text }
            return best.0 + "\n" + best.1
        }

        var body: some View {
            Text(wrapped)
                .font(LTFont.literata(size))
                .foregroundStyle(LT.Color.text)
                .lineLimit(2)
                .fixedSize()
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: GreetingWidthKey.self, value: proxy.size.width)
                    }
                }
                .onPreferenceChange(GreetingWidthKey.self) { rawWidth = $0 }
                .scaleEffect(x: factor, y: 1, anchor: .leading)
                .padding(.trailing, -rawWidth * (1 - factor))
                .accessibilityLabel(text)
                .accessibilityIdentifier("greeting")
        }
    }

    /// 点阵标志在 393 画板上的墨迹框是 (50, 301, 40.5×35.7)，填色用设计稿的橙色。
    private var greetingMark: some View {
        FigmaIcon.logo
            .accessibilityHidden(true)
    }

    /// `-LTGreeting` 指定的问候语：单向播报的，和面对面对方那一半的。
    private static let launchGreeting: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-LTGreeting"), index + 1 < args.count else { return nil }
        return args[index + 1]
    }()

    /// 截图把状态栏锁在 9:41，问候语固定成早上的第一句。
    private static let fixesGreeting = LaunchScreen.name.map { $0.hasPrefix("main") || $0.hasPrefix("f2f-lines-") } == true

    /// 单向播报：问候语按时段从语言库里随机挑，标志旁边这句保持设计稿的英文。
    private var greetingText: String {
        if let text = Self.launchGreeting { return text }
        return Self.fixesGreeting ? "Good morning" : greeting.text
    }

    /// 面对面：每一边用自己的语言。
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
        translator.setConversationLanguages(source: source.bcp47, target: target.bcp47)
    }

    /// 同一时段里不变，免得看着看着跳字；过了时段、换了语言，或者一次翻译把它收掉之后，才换一句。
    private func refreshGreeting(always: Bool = false) {
        let time = GreetingTime(date: Date())
        func next(_ current: Greeting, _ language: String) -> Greeting {
            guard always || time != current.time || language != current.language else { return current }
            return Greeting(language: language, time: time, avoiding: current.text)
        }
        greeting = next(greeting, "en")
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

    private var subtitles: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(translator.lines.enumerated()), id: \.element.id) { index, line in
                        let isLatest = index == translator.lines.count - 1
                        VStack(alignment: .leading, spacing: 6) {
                            Text(line.source)
                                .font(LTFont.han(17, .bold, relativeTo: .body))
                                .foregroundStyle(isLatest ? LT.Color.text : LT.Color.archiveSecondary)
                            if !line.translation.isEmpty {
                                Text(line.translation)
                                    .font(LTFont.sora(17, .semibold))
                                    .foregroundStyle(isLatest ? LT.Color.text : LT.Color.archiveSecondary)
                            }
                        }
                        .id(line.id)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 28)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .onChange(of: translator.lines.last) { previous, latest in
                guard let latest else { return }
                if previous?.id == latest.id {
                    proxy.scrollTo(latest.id, anchor: .bottom)
                } else {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(latest.id, anchor: .bottom) }
                }
            }
        }
    }

    /// 点两边的语言名：没开着就展开，换一边，再点同一边收起。
    private func editLanguage(_ side: DialSide) {
        guard !translator.isActive, heldMic == nil else { return }
        if editing == side {
            collapsePanel()
        } else {
            withAnimation(LT.Motion.panel(reduceMotion)) { editing = side }
        }
    }

    /// 换模式时收起正在改的语言，不带动画。正在翻译、正在录音时不换。
    private func switchMode(to next: MainMode) {
        guard !translator.isActive, !isRecording, heldMic == nil, mode != next else { return }
        if mode == .faceToFace, translator.hasUnsaved || translator.hasPending {
            modeToSwitch = next
            confirmNewTranslation = true
            return
        }
        if inConversation { endConversation() }
        show(next)
    }

    private func show(_ next: MainMode) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            editing = nil
            mode = next
            // 刚切进来还没开始：底部先是弧形，再压成一条。
            arc = next == .faceToFace && translator.lines.isEmpty
        }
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

    private func toggleRecording() {
        recordTicks += 1
        // Figma 21:6108：单向播报会话中点底栏录音键 → 已暂停；已暂停再点 → 继续（DECISIONS 2026-11-27）。
        // 结束只走胶囊里的「结束并保存」。连接中仍可取消。
        if mode == .faceToFace {
            // 面对面：录音键只管录音。停了自动保存，对话接着；一句都没说过就回到没开始的样子。
            if isRecording {
                collapsePanel()
                translator.stopRecording()
                if translator.lines.isEmpty, talkingSide == nil, heldMic == nil { endConversation() }
            } else if isMicOff {
                // 没有麦克风也录不了音：只提示原因。
                collapsePanel()
                micReminder += 1
            } else {
                if !inConversation { beginConversation() } else { collapsePanel() }
                translator.startRecording()
            }
            return
        }
        if mode == .broadcast, translator.phase == .listening {
            if translator.isPaused {
                translator.resume()
            } else {
                translator.pause()
            }
        } else if translator.isActive {
            translator.stop()
        } else {
            Task { await translator.start(source: source.bcp47, target: target.bcp47) }
        }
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

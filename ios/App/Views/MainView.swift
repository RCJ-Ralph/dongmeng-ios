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

    private enum ConversationLayout: String, CaseIterable {
        case conversation = "对话视图"
        case split = "面对面视图"

        var symbol: String {
            switch self {
            case .conversation: "bubble.left.and.bubble.right"
            case .split: "rectangle.split.1x2"
            }
        }
    }

    @State private var source = DialLanguage.chinese
    @State private var target = DialLanguage.english
    @State private var editing: DialSide?
    @State private var mode: MainMode = .broadcast
    @State private var conversationLayout: ConversationLayout = .split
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
    @State private var confirmNewTranslation = false
    /// 面对面对话进行中：录音键是停止，两边各有话筒。中间没人说话（两边都停了）也算进行中。
    @State private var inConversation = false
    /// 这段面对面对话从什么时候开始，顶栏正中按它计时。
    @State private var conversationStart = Date()
    /// 正按着哪一侧的话筒。只认先按下的手指，两侧共用。
    @State private var heldMic: TranslationController.Side?
    @State private var recordTicks = 0
    /// 一句说完：松手，或者到 25 秒自动收住。
    @State private var releaseTicks = 0
    /// 点提示胶囊的文字后，看原因和错误代码的弹窗。内容单独存一份，关闭动画期间标题不会变空。
    @State private var openedNotice: TopNotice?
    @State private var showsNotice = false
    /// `app.history.saveFailed` 的副本：主屏不直接观察存档，变了要自己收。
    @State private var saveFailed = false
    /// 只给截图入口用：固定显示某一态的胶囊，不看会话状态。
    private let capsulePreview: StatusCapsulePreview?
    /// 只给截图入口用：底栏录音键固定在「录音中」，呼吸冻结在某一刻。
    private let keyPreview: RecordKeyPreview?
    /// 只给截图入口用：对话时长固定在 03:12。
    private let clockFrozen: Bool
    /// 只给截图入口用：一进来就打开侧边菜单。
    private let opensMenu: Bool

    init(translator: TranslationController, opensDial: Bool = false, faceToFace: Bool = false,
         initialTarget: DialLanguage? = nil, capsulePreview: StatusCapsulePreview? = nil,
         keyPreview: RecordKeyPreview? = nil, opensMenu: Bool = false, conversation: Bool = false) {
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
        case .faceToFace: FaceToFaceLayout.rulerTop
        }
    }

    /// 对话中底栏正展开成转盘。
    private var panelIsOpen: Bool { mode == .faceToFace && inConversation && editing != nil }

    /// 点面板外面、开始说话，都把转盘缩回去。
    private func collapsePanel() {
        guard panelIsOpen else { return }
        withAnimation(LT.Motion.panel(reduceMotion)) { editing = nil }
    }

    /// 对话开始和结束时都先收起选语言：对话内外点开的样子不一样。
    private func setConversation(_ active: Bool) {
        if panelIsOpen {
            collapsePanel()
        } else if editing != nil {
            withAnimation(LT.Motion.expand(reduceMotion)) { editing = nil }
        }
        inConversation = active
    }

    /// 没有字幕就一直显示问候语。拒绝麦克风只是失败，不能把问候语收掉。
    private var showsGreeting: Bool {
        translator.lines.isEmpty && !inConversation
    }

    private var conversationInputVisible: Bool {
        scenePhase == .active && !showArchive && !showProjects && accountCenter == nil
    }

    /// 面对面里正在收音的一方。
    private var talkingSide: TranslationController.Side? {
        inConversation && translator.isActive ? translator.side : nil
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
                    .simultaneousGesture(openDrag(panel: panel, limitY: min(openTop, barTop) * h / 852))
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
                if inConversation {
                    endConversation()
                } else {
                    translator.endAndSave()
                }
                if let project = projectToStart { prepare(in: project) }
                projectToStart = nil
                setMenu(false)
            }
            Button("取消", role: .cancel) { projectToStart = nil }
        } message: {
            Text("新建翻译前，先结束正在进行的这一段。")
        }
    }

    private func setMenu(_ open: Bool) {
        if open {
            if menuAccount == nil { menuAccount = app.makeAccountCenter() }
            if let model = menuAccount { Task { await model.refresh() } }
        }
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.88)) {
            menuOpen = open
            menuDrag = 0
        }
    }

    /// 向右滑拉开：只认转盘以上起手、横向为主的拖动，免得和转盘、字幕的拖动打架。
    private func openDrag(panel: CGFloat, limitY: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .global)
            .onChanged { value in
                guard !menuOpen, editing == nil, heldMic == nil, value.startLocation.y < limitY,
                      value.translation.width > abs(value.translation.height) else { return }
                if menuAccount == nil { menuAccount = app.makeAccountCenter() }
                menuDrag = value.translation.width
            }
            .onEnded { value in
                guard !menuOpen, menuDrag > 0 else { return }
                setMenu(value.predictedEndTranslation.width > panel / 2 || menuDrag > panel / 3)
            }
    }

    private func closeDrag(panel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                guard menuOpen else { return }
                menuDrag = min(0, value.translation.width)
            }
            .onEnded { value in
                guard menuOpen else { return }
                setMenu(!(value.predictedEndTranslation.width < -panel / 2 || menuDrag < -panel / 3))
            }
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
        if translator.isActive || inConversation {
            projectToStart = project
            confirmNewTranslation = true
        } else {
            prepare(in: project)
            setMenu(false)
        }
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
        if translator.isActive || inConversation {
            confirmNewTranslation = true
        } else {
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
                if showsGreeting {
                    // 整行居中，标志和文字间距 17。默认 Good morning 时左缘落在 SPEC 的 49.77。
                    HStack(spacing: 17 * sx) {
                        greetingMark
                            .frame(width: 40.46 * sx, height: 35.7 * sy)
                        GreetingLine(text: greetingText, size: 34 * sx)
                    }
                    .fixedSize()
                    // 字宽按比例收进布局之后，Good morning 落在画板中心。
                    // Night owl 还偏左约 0.67pt，再补这一点。
                    // 面对面的问候语整行下移 100（466:32400 顶 394）。
                    .position(x: w / 2 + (greetingText == "Good morning" ? 0 : 0.67 * sx),
                              y: (mode == .faceToFace ? FaceToFaceLayout.greetingCenterY : 319) * sy)
                    .allowsHitTesting(false)
                    Color.clear
                        .frame(width: w, height: (editing == nil ? barTop : openTop) * sy)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard editing != nil else { return }
                            withAnimation(LT.Motion.expand(reduceMotion)) { editing = nil }
                        }
                } else if mode == .faceToFace {
                    switch conversationLayout {
                    case .split:
                        FaceToFaceSplitView(lines: translator.lines, talking: talkingSide, inConversation: inConversation,
                                            near: source, far: target, sx: sx, sy: sy)
                    case .conversation:
                        FaceToFaceConversationView(lines: translator.lines, near: source, far: target)
                            .padding(.top, 116 * sy)
                            .padding(.bottom, (FaceToFaceLayout.pageHeight
                                               - (panelIsOpen ? FaceToFaceLayout.panelTop : (editing == nil ? barTop : openTop))) * sx)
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
                menuButton
                    .position(x: (ArchiveTopBarMetrics.inset + 22) * sx, y: Self.topRowY * sy)
                if mode == .faceToFace {
                    ZStack {
                        if inConversation {
                            conversationClock
                                .transition(.opacity)
                        }
                    }
                    .animation(LT.Motion.letter(reduceMotion), value: inConversation)
                    .position(x: w / 2, y: Self.topRowY * sy)
                    conversationKey
                        .padding(.trailing, ArchiveTopBarMetrics.inset * sx)
                        .frame(width: w, alignment: .trailing)
                        .position(x: w / 2, y: Self.topRowY * sy)
                }
                // 状态胶囊：右边距 16（和菜单键左边距对称），高度和菜单键一样是 44，中心同一行，393 原生尺寸。
                // 高度不随屏幕缩放，所以先算中心再减半高，不同机型上才和菜单键齐平。
                statusCapsule
                    .padding(.top, Self.topRowY * sy - ArchiveTopBarMetrics.key / 2)
                    .padding(.trailing, ArchiveTopBarMetrics.inset * sx)
                    .frame(width: w, height: h, alignment: .topTrailing)
                if let notice = topNotice {
                    noticeCapsule(notice, w: w, h: h, sx: sx, sy: sy)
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
                                  // 对话中也能换语言，从下一句开始用；有人按着话筒时不行。
                                  languagesEnabled: !translator.isActive && heldMic == nil,
                                  enabledLanguages: languages.enabledCodes,
                                  isRecording: translator.isActive || inConversation || keyPreview != nil,
                                  // 录音键管整段对话，边缘的光从开始呼吸到结束，不看有没有人按着话筒（2026-12-25 Ralph 定）。
                                  isBreathing: inConversation || keyPreview != nil,
                                  breathFrozenAt: keyPreview?.frozenAt,
                                  onRecord: toggleRecording,
                                  onArchive: { openArchive(nil) },
                                  onBroadcast: { switchMode(to: .broadcast) },
                                  inConversation: inConversation,
                                  isTalking: talkingSide == .near,
                                  isOtherTalking: talkingSide == .far,
                                  isHeld: heldMic == .near,
                                  onTalk: { pressMic(.near, down: $0) })
                }
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .sensoryFeedback(.impact(weight: .medium), trigger: recordTicks)
        .sensoryFeedback(.impact(weight: .light), trigger: releaseTicks)
        .task { await loadLanguages() }
        #if DEBUG || PREVIEW_BYPASS
        // CI 录屏用：`-LTOpenSettings` 启动 2.5 秒后弹出设置，逐帧看弹出动画（正式包里没有）。
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-LTOpenSettings") else { return }
            try? await Task.sleep(for: .seconds(2.5))
            accountCenter = app.makeAccountCenter()
        }
        #endif
        .onChange(of: conversationInputVisible, initial: true) { _, visible in
            translator.setConversationInputVisible(visible)
        }
        .onDisappear {
            if let heldMic { pressMic(heldMic, down: false) }
            translator.setConversationInputVisible(false)
        }
        // 单句到时长上限或出错时控制器自己停，手指还按着也要清掉。
        .onChange(of: talkingSide) { previous, current in
            if previous == heldMic, current == nil { heldMic = nil }
            if previous != nil, inConversation { releaseTicks += 1 }
        }
        .onChange(of: inConversation) { _, active in
            if !active { heldMic = nil }
        }
        .onReceive(translator.$phase) { phase in
            if case .failed = phase, inConversation, !translator.hasConversation { setConversation(false) }
        }
        // 第一次没取到（例如国区联网授权弹窗还没点）时，回到前台再试；已经取到过就不再联网。
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await loadLanguages() }
            } else if let heldMic {
                pressMic(heldMic, down: false)
            }
        }
        .onChange(of: languages.list) { _, _ in reconcileSelection() }
        .fullScreenCover(isPresented: $showArchive) {
            ArchiveScreen(store: app.history, openSession: archiveSession, initialRoute: archiveRoute,
                          micBusy: translator.isActive || inConversation, onClose: { showArchive = false })
        }
        .sheet(isPresented: $showProjects) {
            ProjectsScreen(store: app.history, initialProject: projectToOpen, onNewTranslation: startInProject,
                           onClose: { showProjects = false })
        }
        .sheet(item: $accountCenter) { model in
            SettingsHomeView(model: model)
        }
        .onReceive(app.history.$saveFailed) { saveFailed = $0 }
        .alert(openedNotice?.title ?? "", isPresented: $showsNotice, presenting: openedNotice) { _ in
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

    /// 右上角：平时是切换视图键；对话中向左伸长成胶囊，整枚是对方话筒，结束后变回来。
    /// 所以对话中不能换视图（2026-12-25 Ralph 定）。
    private var conversationKey: some View {
        let isTalking = talkingSide == .far
        return ZStack(alignment: .trailing) {
            if inConversation {
                ZStack {
                    // 分屏时图标倒过来，朝向对面的人。
                    FigmaIcon.mic(color: LT.Color.icon)
                        .frame(width: 21, height: 21)
                        .rotationEffect(.degrees(conversationLayout == .split ? 180 : 0))
                    if isTalking {
                        // 分屏时从对方看到的正上方开始收短。
                        TalkLight()
                            .rotationEffect(.degrees(conversationLayout == .split ? 180 : 0))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Capsule())
                .modifier(TalkKey(side: .far, isTalking: isTalking, isHeld: heldMic == .far,
                                  press: { pressMic(.far, down: $0) }))
                .transition(.opacity)
            } else {
                conversationLayoutMenu
                    .transition(.opacity)
            }
        }
        .frame(width: inConversation ? FaceToFaceLayout.farMicWidth : ArchiveTopBarMetrics.key,
               height: ArchiveTopBarMetrics.key)
        .background(Capsule().fill(LT.Color.glassTint))
        .overlay { Capsule().strokeBorder(LT.glassEdge, lineWidth: 0.75).allowsHitTesting(false) }
        .modifier(OtherTalking(isActive: talkingSide == .near))
        // 对方那半页的字会排到顶栏后面，垫一层页面底色，字不透上来。
        .background(Capsule().fill(LT.Color.page))
        .modifier(HeldScale(isHeld: heldMic == .far))
        .animation(inConversation ? LT.Motion.stretch(reduceMotion) : LT.Motion.letter(reduceMotion), value: inConversation)
    }

    /// 对话时长，顶栏正中，和菜单键、对方话筒同一行；按整段对话算，不看有没有人在说（2026-12-25 Ralph 定）。
    private var conversationClock: some View {
        TimelineView(.periodic(from: conversationStart, by: 1)) { context in
            let seconds = clockFrozen ? 192 : Int(context.date.timeIntervalSince(conversationStart))
            Text(SessionStatus.format(seconds: seconds))
                .font(LTFont.sora(FaceToFaceLayout.clockSize, .semibold))
                .monospacedDigit()
                .foregroundStyle(LT.Color.archiveSecondary)
                .fixedSize()
                .accessibilityLabel("对话时长")
                .accessibilityValue(SessionStatus.format(seconds: seconds))
                .accessibilityIdentifier("f2f.clock")
        }
        .allowsHitTesting(false)
    }

    private var conversationLayoutMenu: some View {
        Menu {
            Picker("视图", selection: $conversationLayout) {
                ForEach(ConversationLayout.allCases, id: \.self) { layout in
                    Label(layout.rawValue, systemImage: layout.symbol).tag(layout)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: conversationLayout.symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(LT.Color.icon)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .help("切换视图")
        .accessibilityLabel("切换视图")
        .accessibilityValue(conversationLayout.rawValue)
        .accessibilityIdentifier("f2f.layout")
    }

    /// 466:31136 菜单键：44×44（2026-12-16 Ralph 定：原 52 偏大，参照 Claude 改 44，图标 26→20），
    /// 中心 (38, 82)（同日 Ralph 定：边距 16，往上挪到和 Claude App 一样的高度），
    /// 填充 rgba(249,249,247,0.2)，阴影 0 4 14。
    private var menuButton: some View {
        // 订阅方案页 2026-12-06 撤下（Ralph：先别做），代码留在 App/Subscriptions，入口去掉。
        // 打开侧边菜单（80:6848）；设置、退出登录、删除账户从菜单底部的账户行进。
        Button {
            setMenu(!menuOpen)
        } label: {
            FigmaIcon.menu()
                .frame(width: 20, height: 20)
                .scaleEffect(x: 21.33 / 22.0, y: 1, anchor: .center)
                .frame(width: 44, height: 44)
                .background(Circle().fill(LT.Color.glassTint))
                .overlay {
                    // 466:31136 的玻璃边：大约 0.7pt。左上最亮，右下还有一圈淡的反光。
                    // 色标挪到 `LT.glassEdgeStops`（数值没变），状态胶囊也用同一套。
                    Circle().strokeBorder(LT.glassEdge, lineWidth: 0.75)
                }
                .shadow(color: .black.opacity(0.28), radius: 7, y: 4)
                .background(Circle().fill(LT.Color.page))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("菜单")
    }

    /// 截图入口显示固定胶囊；正常流程只在单向播报、会话已经收音时显示，状态跟着控制器走：
    /// 暂停优先，其次录音中，否则翻译中。计时每秒刷新一次。
    @ViewBuilder private var statusCapsule: some View {
        if let capsulePreview {
            StatusCapsule(state: capsulePreview.state, timer: capsulePreview.timer)
        } else if mode == .broadcast, let state = translator.capsuleState {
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

    /// 顶栏提示胶囊的内容：连接中、出错、没存进本机。
    private enum TopNotice: Equatable {
        case connecting
        /// `inConversation`：面对面只是这一句失败，对话还在，再按住话筒就能接着说。
        case failed(FailureNotice, inConversation: Bool)
        case notSaved

        private var isMicrophoneDenied: Bool {
            if case .failed(let failure, _) = self { return failure.title == TranslationController.microphoneDenied }
            return false
        }

        var title: String {
            switch self {
            case .connecting: DialLanguage.prefersEnglish ? "Connecting" : "连接中"
            case .failed(let failure, _): failure.title
            case .notSaved: "部分文字没有保存"
            }
        }

        var icon: NoticeCapsule.Icon? {
            switch self {
            case .connecting: nil
            case .failed(let failure, _):
                if isMicrophoneDenied { .micOff } else if failure.title == AppModel.networkUnavailable { .wifiOff } else { .alert }
            case .notSaved: .alert
            }
        }

        var actionTitle: String? {
            switch self {
            case .connecting: nil
            case .failed(_, let inConversation): isMicrophoneDenied ? "去设置" : (inConversation ? "知道了" : "重试")
            case .notSaved: "知道了"
            }
        }

        /// 点文字后弹窗的正文；nil 就不能点。
        var explanation: String? {
            switch self {
            case .connecting: nil
            case .failed(let failure, _): failure.explanation
            case .notSaved: "本机写入失败，或云端历史已满。翻译不受影响。"
            }
        }
    }

    /// 单向播报收音时这个位置是状态胶囊，「没有保存」等这一段结束再提示（组件说明：同一屏不要同时出现两条）。
    private var topNotice: TopNotice? {
        switch translator.phase {
        case .connecting: return .connecting
        case .failed(let message): return .failed(FailureNotice(message: message), inConversation: inConversation)
        case .idle: return saveFailed ? .notSaved : nil
        case .listening: return saveFailed && mode == .faceToFace ? .notSaved : nil
        }
    }

    /// 提示胶囊和它的位置。
    @ViewBuilder private func noticeCapsule(_ notice: TopNotice, w: CGFloat, h: CGFloat, sx: CGFloat, sy: CGFloat) -> some View {
        let capsule = NoticeCapsule(text: notice.title, icon: notice.icon, actionTitle: notice.actionTitle,
                                    onAction: { act(on: notice) },
                                    onDetails: notice.explanation == nil ? nil : { showDetails(notice) })
        let key = ArchiveTopBarMetrics.key
        let inset = ArchiveTopBarMetrics.inset * sx
        if inConversation {
            // 对话中右上角是对方话筒，顶栏放不下，胶囊放到底栏上面，离底栏 12。
            capsule
                .frame(maxWidth: max(0, w - 2 * inset))
                .position(x: w / 2, y: h - FaceToFaceLayout.barHeight * sx - 12 - key / 2)
        } else {
            // 面对面右上角是切换视图键，胶囊让到它左边，隔 8；离左边菜单键也至少 8。
            let trailing = inset + (mode == .faceToFace ? key + 8 : 0)
            let leading = inset + 22 * sx + key / 2 + 8
            capsule
                .frame(maxWidth: max(0, w - leading - trailing), alignment: .trailing)
                .padding(.top, Self.topRowY * sy - key / 2)
                .padding(.trailing, trailing)
                .frame(width: w, height: h, alignment: .topTrailing)
        }
    }

    private func showDetails(_ notice: TopNotice) {
        openedNotice = notice
        showsNotice = true
    }

    /// 提示胶囊的白色按键。
    private func act(on notice: TopNotice) {
        switch notice {
        case .connecting:
            break
        case .notSaved:
            app.history.saveFailed = false
        case .failed(let failure, let inConversation):
            if failure.title == TranslationController.microphoneDenied {
                // 改了麦克风权限系统会重启 App；没改就回来，胶囊先收掉，再点录音键会重新检查。
                translator.clearFailure()
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } else if inConversation {
                translator.clearFailure()
            } else {
                // 等于重新点录音键。
                toggleRecording()
            }
        }
    }

    // MARK: - 问候语 / 字幕

    /// Literata 34 的墨迹比字框宽，横向收到 233.67/235，并把布局宽度收成墨迹宽度，整行才居中。
    private struct GreetingLine: View {
        var text: String
        var size: CGFloat
        private let factor: CGFloat = 233.67 / 235.0
        @State private var rawWidth: CGFloat = 0

        var body: some View {
            Text(text)
                .font(LTFont.literata(size))
                .foregroundStyle(LT.Color.text)
                .lineLimit(1)
                .fixedSize()
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: GreetingWidthKey.self, value: proxy.size.width)
                    }
                }
                .onPreferenceChange(GreetingWidthKey.self) { rawWidth = $0 }
                .scaleEffect(x: factor, y: 1, anchor: .leading)
                .padding(.trailing, -rawWidth * (1 - factor))
                .accessibilityIdentifier("greeting")
        }
    }

    /// 点阵标志在 393 画板上的墨迹框是 (50, 301, 40.5×35.7)，填色用设计稿的橙色。
    private var greetingMark: some View {
        FigmaIcon.logo
            .accessibilityHidden(true)
    }

    /// 问候语跟时间走，文案保持设计稿的英文。截图把状态栏锁在 9:41，所以固定成 Good morning。
    private var greetingText: String {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-LTGreeting"), index + 1 < args.count {
            return args[index + 1]
        }
        if LaunchScreen.name?.hasPrefix("main") == true { return "Good morning" }
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        case 18..<22: return "Good evening"
        default: return "Night owl mode"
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

    /// 换模式时收起正在改的语言，不带动画。翻译进行中不换。
    private func switchMode(to next: MainMode) {
        guard !translator.isActive, !inConversation, mode != next else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            editing = nil
            mode = next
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
        guard languages.source != .fixed, !translator.isActive, !inConversation else { return }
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

    /// 只接受先按下的手指，避免另一侧的松手事件结束本轮。
    private func pressMic(_ side: TranslationController.Side, down: Bool) {
        if down {
            guard inConversation, scenePhase == .active, heldMic == nil else { return }
            collapsePanel()
            heldMic = side
        } else {
            guard heldMic == side else { return }
            heldMic = nil
        }
        talk(side, down: down)
    }

    private func talk(_ side: TranslationController.Side, down: Bool) {
        guard inConversation else { return }
        if down { recordTicks += 1 }
        translator.setMicrophone(side, pressed: down, source: source.bcp47, target: target.bcp47)
    }

    private func endConversation() {
        translator.stop()
        setConversation(false)
    }

    private func toggleRecording() {
        recordTicks += 1
        // Figma 21:6108：单向播报会话中点底栏录音键 → 已暂停；已暂停再点 → 继续（DECISIONS 2026-11-27）。
        // 结束只走胶囊里的「结束并保存」。面对面没有胶囊，仍是开始 / 结束；连接中仍可取消。
        if mode == .faceToFace {
            // 面对面：录音键准备对话，按住一侧话筒收音，对话中再点就结束整次对话。
            if inConversation {
                endConversation()
            } else {
                conversationStart = .now
                setConversation(true)
                translator.beginConversation(source: source.bcp47, target: target.bcp47)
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

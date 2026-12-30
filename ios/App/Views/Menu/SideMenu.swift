import SwiftUI
import LiveTransCore

/// 侧边菜单（画板「侧边菜单 · 新布局」，2026-12-26 Ralph 选定，2026-12-27 做进 App；入口仍是 80:6848）。
/// 主屏整块右移露出左边的菜单（参照 Claude iOS）。
///
/// 顶上商标在左、搜索键在右；往下是翻译存档、项目，项目文件夹直接列出来、可以折叠；再往下是「最近使用」。
/// 底下浮着头像和「新建翻译」，中间整块可以滑。每一行怎么跟出来、搜索框怎么拉开见 `MenuFlow`、`MenuStage`。
/// 这里的数都是 393 画板的 pt，只再乘「屏幕宽 / 393」。
enum SideMenuLayout {
    /// 主屏右移这么多。
    static let panelWidth: CGFloat = MenuFlow.width
    /// 右移后的主屏圆角、描边（#363635）；上面压 55% 黑，见 `MenuFlow.veil`。
    static let cardRadius: CGFloat = 47.28
    static let cardStroke: CGFloat = 0.74

    static let left: CGFloat = 25.86
    static let right: CGFloat = 16
    /// 每一行的字、时间、圆点离侧栏右边多远，和左边一样：亮起来的底左右都离边 14（2026-12-28 Ralph：「左右两侧的边距感觉有些不和谐」，原来右边只有 4）。
    static let rowRight: CGFloat = left
    /// 行：高 48，图标 20，离字 14.7；项目里的几条高 44，字缩进到 60.57。
    static let row: CGFloat = 48
    static let icon: CGFloat = 20
    static let iconGap: CGFloat = 14.7
    static let kidRow: CGFloat = 44
    static let kidLeft: CGFloat = 60.57
    static let modeIcon: CGFloat = 19.21
    static let kidGap: CGFloat = 11
    /// 项目行右边让给折叠键。
    static let foldRight: CGFloat = 60
    /// 按下去的底：左右比字多出 11.86，上下各收 2。
    static let glowOut: CGFloat = 11.86
    /// 长按浮起来的那一条：伸出侧栏多少，里面左右各留多少，放大多少（照 ChatGPT 量的）。
    static let liftOut: CGFloat = 22
    static let liftLead: CGFloat = 24
    static let liftTail: CGFloat = 18
    static let liftScale: CGFloat = 1.06
    static let glowRadius: CGFloat = 14
    static let nameFade: CGFloat = 22

    static let listTop: CGFloat = 112
    static let listBottom: CGFloat = 104
    static let key: CGFloat = 44
    /// 搜索框拉开后多出来这么长；「新建翻译」全长 115。
    static let searchGrow: CGFloat = 234.26
    static let newGrow: CGFloat = 71
    /// 底下两枚键的中心离屏幕底边。
    static let keysFromBottom: CGFloat = 53
}

/// 正在进行的这一段，排在「最近使用」第一行。
struct MenuOngoing: Equatable {
    let isFaceToFace: Bool
    let language: String
    let sentence: String
    /// 正在录音。橙色只留给录音和商标：只是还没结束，是不呼吸的蓝点（2026-12-28 Ralph 定）。
    let isRecording: Bool
    /// 正录着的那一条已经在存档里了，别列两遍。
    let recordIDs: Set<String>
}

struct SideMenuPanel: View {
    @ObservedObject var history: HistoryStore
    @ObservedObject var account: AccountCenterModel
    let menu: MenuStage
    let ongoing: MenuOngoing?
    let unit: CGFloat
    /// 顶上商标和搜索键的中心，和主屏顶栏同一行。
    let titleY: CGFloat
    /// 从哪一行点开的页面正盖着：那一行一直亮到返回。
    var opened: String?
    var onNewTranslation: () -> Void
    /// 回到正在进行的这一段。
    var onOngoing: () -> Void
    var onArchive: () -> Void
    var onProjects: () -> Void
    var onOpenProject: (String) -> Void
    var onOpenSession: (String) -> Void
    /// 长按项目，选「在此项目新建翻译」。
    var onNewInProject: (HistoryProject) -> Void
    var onAccount: () -> Void

    @State private var errand = MenuErrand()
    @State private var opener = RowOpener()

    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias L = SideMenuLayout

    /// 有记录的项目最多列 5 条；「最近使用」（不在项目里的）最多 30 条。
    private struct Listing {
        var projects: [(project: HistoryProject, sessions: [HistorySessionRecord])] = []
        var recents: [HistorySessionRecord] = []
        /// 最近用过的项目，默认展开。
        var latest: String?
        /// 列表里有哪些、排成什么样。删掉、移走、同步来一条时，靠它让下面的行平滑补上来。
        var order: [String] { projects.flatMap { [$0.project.id] + $0.sessions.map(\.id) } + recents.map(\.id) }
    }

    private var listing: Listing {
        let library = history.library
        let visible = library.recentSessions().filter { ongoing?.recordIDs.contains($0.id) != true }
        let known = Set(library.projects.map(\.id))
        var result = Listing()
        result.projects = library.projects.map { project in
            // 项目里的先后不变，还是按开始时间。
            (project, Array(visible.filter { $0.projectId == project.id }.sorted { $0.createdAt > $1.createdAt }.prefix(5)))
        }
        result.recents = Array(visible.filter { session in session.projectId.map { !known.contains($0) } ?? true }.prefix(30))
        result.latest = visible.first { session in session.projectId.map(known.contains) ?? false }?.projectId
        return result
    }

    private func record(_ session: HistorySessionRecord) -> MenuList.Record {
        MenuList.Record(id: session.id, name: session.title ?? "", language: HistoryFormat.listTitle(untitled(session)),
                        sentence: session.recentSentence ?? "")
    }

    private func untitled(_ session: HistorySessionRecord) -> HistorySessionRecord {
        var session = session
        session.title = nil
        return session
    }

    static let ongoingID = "ongoing"

    private func sift(_ listing: Listing) -> MenuList.Sifted {
        var recents = listing.recents.map(record)
        if let ongoing { recents.insert(.init(id: Self.ongoingID, language: ongoing.language, sentence: ongoing.sentence), at: 0) }
        return MenuList(folders: listing.projects.map { .init(id: $0.project.id, name: $0.project.name, records: $0.sessions.map(record)) },
                        recents: recents).sift(menu.query)
    }

    var body: some View {
        GeometryReader { proxy in
            let u = unit, h = proxy.size.height, edge = EdgeLine(y: titleY + L.key / 2 * u, unit: u)
            ZStack(alignment: .topLeading) {
                LT.Color.page
                // 列表一直到屏幕顶：滑到字标和搜索键后面越来越虚、越来越暗（画板的那层玻璃）。
                list(band: titleY + L.key / 2 * u ... max(titleY + L.key / 2 * u, h - (L.keysFromBottom + L.key / 2) * u))
                    .frame(width: L.panelWidth * u, height: h)
                    .mask { ListFade(unit: u) }
                    .environment(\.edgeLine, edge)
                EdgeShade(line: edge)
                    .frame(width: L.panelWidth * u)
                MenuTitle(menu: menu, y: titleY, unit: u)
                    .position(x: (L.left + 90) * u, y: titleY)
                MenuSearch(menu: menu, unit: u)
                    .frame(width: L.panelWidth * u, height: L.key * u, alignment: .trailing)
                    .position(x: L.panelWidth * u / 2, y: titleY)
                avatar
                    .position(x: (L.right + L.key / 2) * u, y: h - L.keysFromBottom * u)
                MenuNewKey(menu: menu, unit: u) { act { onNewTranslation() } }
                    .frame(width: L.panelWidth * u, height: L.key * u, alignment: .trailing)
                    .position(x: L.panelWidth * u / 2, y: h - L.keysFromBottom * u)
                // 旁白只读菜单时，主屏上那枚「×」读不到，这里补一个看不见的。
                if isVoiceOverOn {
                    Color.clear
                        .frame(width: 24 * u, height: h * 0.4)
                        .accessibilityElement()
                        .accessibilityLabel("关闭菜单")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { menu.close() }
                        .accessibilitySortPriority(-1)
                        .allowsHitTesting(false)
                        .position(x: (L.panelWidth - 12) * u, y: h * 0.5)
                }
            }
            .frame(width: L.panelWidth * u, height: h, alignment: .topLeading)
            .coordinateSpace(.named(EdgeLine.space))
        }
        // 先声明成容器，不然 menu.panel 会盖掉滚动区外子元素自己的标识（menu.account 曾因此找不到）。
        .accessibilityElement(children: .contain)
        // 开着旁白时，菜单打开就只读菜单，不读后面的话筒和字幕；双指来回划（Z 字）关掉。
        .accessibilityAddTraits(isVoiceOverOn ? .isModal : [])
        .accessibilityAction(.escape) { menu.close() }
        .accessibilityIdentifier("menu.panel")
        .modifier(MenuErrandCovers(errand: errand, history: history))
    }

    /// 系统打开「减弱动态效果」时，展开收起、筛选都直接换，只留淡入淡出。
    private func moving(_ animation: Animation) -> Animation? { reduceMotion ? nil : animation }

    /// 拖过页面、半路按住过页面的那一下，松手时不算点。
    /// 能长按的行给 `within`。
    private func act(within limit: Double = .infinity, _ action: @escaping () -> Void) {
        TapGuard.tap(within: limit) { if !menu.ateTouch { action() } }
    }

    // MARK: - 列表

    /// `band`：屏幕上从哪到哪没有被顶上、底下的键盖住。
    private func list(band: ClosedRange<CGFloat>) -> some View {
        let listing = self.listing, sifted = sift(listing)
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: (L.listTop + 4) * unit).id("top")
                    if sifted.isAll {
                        fixedRows.transition(.opacity)
                    }
                    ForEach(listing.projects, id: \.project.id) { item in
                        if sifted.has(folder: item.project.id) {
                            folder(item.project, item.sessions, isLatest: listing.latest == item.project.id, sifted, band: band)
                                .transition(.opacity)
                        }
                    }
                    recents(listing, sifted)
                    if sifted.isAll, ongoing == nil, let note = history.cloudNote {
                        Text(note)
                            .font(LTFont.hanFixed(14.5 * unit))
                            .foregroundStyle(LT.Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, L.left * unit)
                            .padding(.vertical, 12 * unit)
                            .edgeBlurred()
                            .transition(.opacity)
                            .accessibilityIdentifier("menu.cloudNote")
                    }
                    if sifted.isEmpty {
                        Text("没有找到「\(menu.query.trimmingCharacters(in: .whitespacesAndNewlines))」")
                            .font(LTFont.hanFixed(15 * unit, .medium))
                            .foregroundStyle(LT.Color.secondary)
                            .lineLimit(1)
                            .frame(height: L.row * unit)
                            .padding(.horizontal, L.left * unit)
                            .padding(.vertical, 12 * unit)
                            .transition(.opacity)
                            .accessibilityIdentifier("menu.nothing")
                    }
                }
                .frame(width: L.panelWidth * unit, alignment: .leading)
                .padding(.bottom, (L.listBottom + (menu.isSearching ? 250 : 0)) * unit)
                .animation(moving(LT.Motion.shift), value: sifted)
                .animation(moving(LT.Motion.shift), value: listing.order)
                .background { ScrollSense(menu: menu, unit: unit) }
            }
            .coordinateSpace(.named(ScrollSense.space))
            .scrollDisabled(menu.isDragged)
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: menu.query) { _, _ in proxy.scrollTo("top", anchor: .top) }
        }
    }

    private var fixedRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuRow(menu: menu, id: "archive", unit: unit, action: { act(onArchive) }) {
                FigmaIcon.archive()
            } name: {
                text("翻译存档")
            } trailing: { EmptyView() }
                .accessibilityIdentifier("menu.archive")
            MenuRow(menu: menu, id: "projects", unit: unit, action: { act(onProjects) }) {
                FigmaIcon.folder()
            } name: {
                text("项目")
            } trailing: { EmptyView() }
                .accessibilityIdentifier("menu.projects")
            Color.clear.frame(height: 14 * unit)
        }
    }

    /// 一个项目：彩色文件夹 + 名字，点它进项目页；右边的小箭头展开、收起里面最近的几条。
    @ViewBuilder private func folder(_ project: HistoryProject, _ sessions: [HistorySessionRecord], isLatest: Bool,
                                     _ sifted: MenuList.Sifted, band: ClosedRange<CGFloat>) -> some View {
        let isOpen = sifted.isAll ? menu.folds[project.id] ?? isLatest : true
        let kids = isOpen ? sessions.filter { sifted.has(record: $0.id) } : []
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                MenuRow(menu: menu, id: project.id, unit: unit, right: L.foldRight,
                        held: { AnyView(MenuProjectItems(project: project, errand: errand) { onNewInProject(project) }) },
                        asks: errand.asks(project, in: history),
                        opens: RowOpening(opener: opener, isOpened: opened == project.id, band: band,
                                          prepare: { history.prepareProject(project.id) }, drop: { history.projectPrep.clear() }),
                        action: { act(within: TapGuard.hold) {
                            opener.open()
                            onOpenProject(project.id)
                        } }) {
                    MenuFolderIcon(isOpen: !kids.isEmpty, color: project.tint)
                } name: {
                    text(project.name)
                } trailing: { EmptyView() }
                    .accessibilityLabel("项目：\(project.name)")
                    .accessibilityHint("打开项目页")
                    .accessibilityIdentifier("menu.projectHeader")
                if sifted.isAll, !sessions.isEmpty {
                    Button { act { menu.folds[project.id] = !isOpen } } label: {
                        FigmaIcon.chevronRight(color: LT.Color.chevron)
                            .frame(width: 18 * unit, height: 18 * unit)
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                            .animation(moving(LT.Motion.shift), value: isOpen)
                            .frame(width: 44 * unit, height: L.row * unit)
                    }
                    .buttonStyle(FoldPress(unit: unit))
                    .modifier(MenuRise(menu: menu, part: .trailing, unit: unit))
                    .edgeBlurred()
                    .padding(.trailing, 7 * unit)
                    .accessibilityLabel((isOpen ? "收起" : "展开") + project.name)
                    .accessibilityIdentifier("menu.fold")
                }
            }
            ForEach(Array(kids.enumerated()), id: \.element.id) { index, session in
                kid(session)
                    .transition(reduceMotion ? AnyTransition.opacity.animation(LT.Motion.quick)
                        : AnyTransition.modifier(active: KidDrop(share: 0, unit: unit), identity: KidDrop(share: 1, unit: unit))
                        .animation(LT.Motion.shift.delay(sifted.isAll ? 0.035 * Double(index) : 0)))
            }
        }
        .animation(moving(LT.Motion.shift), value: isOpen)
    }

    private func kid(_ session: HistorySessionRecord) -> some View {
        let title = HistoryFormat.listTitle(session)
        return MenuRow(menu: menu, id: session.id, unit: unit, left: L.kidLeft, height: L.kidRow, iconSize: L.modeIcon, gap: L.kidGap,
                       held: { AnyView(MenuRecordItems(history: history, session: session, errand: errand)) },
                       asks: errand.asks(session, in: history),
                       action: { act(within: TapGuard.hold) { onOpenSession(session.id) } }) {
            modeIcon(session.kind)
        } name: {
            text(title, size: 15)
        } trailing: {
            when(session)
        }
        .modifier(RecordVoice(session: session, title: title, when: time(session)))
    }

    @ViewBuilder private func recents(_ listing: Listing, _ sifted: MenuList.Sifted) -> some View {
        if sifted.hasRecents {
            Text("最近使用")
                .font(LTFont.hanFixed(13 * unit, .medium))
                .foregroundStyle(LT.Color.chevron)
                .frame(height: 18 * unit)
                .modifier(MenuRise(menu: menu, part: .row, unit: unit))
                .edgeBlurred()
                .padding(.leading, L.left * unit)
                .padding(.top, 22 * unit)
                .padding(.bottom, 6 * unit)
                .transition(.opacity)
                .accessibilityAddTraits(.isHeader)
        }
        if let ongoing, sifted.has(record: Self.ongoingID) {
            MenuRow(menu: menu, id: Self.ongoingID, unit: unit, isLit: true, action: { act(onOngoing) }) {
                ModeIcon(isFaceToFace: ongoing.isFaceToFace).frame(width: L.modeIcon * unit, height: L.modeIcon * unit)
            } name: {
                line(ongoing.language, ongoing.sentence)
            } trailing: {
                Color.clear.frame(width: 8 * unit, height: 8 * unit)
            }
            // 会呼吸的点是系统画的，着色器画不出来：单独放在外面，自己虚。
            .overlay(alignment: .trailing) {
                OngoingDot(isRecording: ongoing.isRecording, unit: unit)
                    .modifier(MenuRise(menu: menu, part: .trailing, unit: unit))
                    .modifier(MenuRise(menu: menu, part: .row, id: Self.ongoingID, unit: unit))
                    .edgeBlurredWhole()
                    .padding(.trailing, L.rowRight * unit)
                    .allowsHitTesting(false)
            }
            .transition(.opacity)
            .accessibilityLabel(ongoing.language)
            .accessibilityValue(ongoing.isRecording ? "正在录音" : "还没结束")
            .accessibilityIdentifier("menu.ongoing")
        }
        ForEach(listing.recents) { session in
            if sifted.has(record: session.id) {
                let title = HistoryFormat.listTitle(session)
                MenuRow(menu: menu, id: session.id, unit: unit,
                        held: { AnyView(MenuRecordItems(history: history, session: session, errand: errand)) },
                        asks: errand.asks(session, in: history),
                        action: { act(within: TapGuard.hold) { onOpenSession(session.id) } }) {
                    modeIcon(session.kind).frame(width: L.modeIcon * unit, height: L.modeIcon * unit)
                } name: {
                    line(title, session.recentSentence ?? "")
                } trailing: {
                    when(session)
                }
                .transition(.opacity)
                .modifier(RecordVoice(session: session, title: title, when: time(session)))
            }
        }
    }

    // MARK: - 一行里的字

    private func text(_ string: String, size: CGFloat = 16) -> some View {
        Text(string)
            .font(LTFont.hanFixed(size * unit, .medium))
            .foregroundStyle(LT.Color.text)
            .modifier(MenuLine(isRightToLeft: string.startsRightToLeft, unit: unit))
    }

    /// 语言（或者起过的名字）和第一句话。
    private func line(_ title: String, _ sentence: String) -> some View {
        HStack(spacing: 8 * unit) {
            text(title)
            Text(sentence.prefix(60))
                .font(LTFont.hanFixed(14.5 * unit))
                .foregroundStyle(LT.Color.secondary)
                .modifier(MenuLine(isRightToLeft: sentence.startsRightToLeft, unit: unit))
        }
    }

    /// 不知道模式的旧记录不放图标，字还是对齐这一列。
    @ViewBuilder private func modeIcon(_ kind: HistorySessionRecord.Kind) -> some View {
        if kind == .synced { Color.clear } else { ModeIcon(isFaceToFace: kind == .faceToFace) }
    }

    private func time(_ session: HistorySessionRecord) -> String { ArchiveData.recentTime(session.usedAt, now: history.now) }

    private func when(_ session: HistorySessionRecord) -> some View {
        ProjectText.mixed(time(session), size: 12 * unit, han: .medium)
            .foregroundStyle(LT.Color.chevron)
            .lineLimit(1)
            .fixedSize()
    }

    // MARK: - 头像

    private var avatar: some View {
        Button { act(onAccount) } label: {
            Text(initials)
                .font(LTFont.soraFixed(14 * unit, .semibold))
                .foregroundStyle(LT.Color.text)
                .frame(width: L.key * unit, height: L.key * unit)
                .background {
                    MenuGlass()
                    PuffGlow()
                }
                .contentShape(Circle())
        }
        .buttonStyle(PuffStyle(length: L.key * unit))
        .modifier(MenuRise(menu: menu, part: .avatar, unit: unit))
        .accessibilityLabel("设置，\(name)")
        .accessibilityIdentifier("menu.account")
    }

    private var name: String {
        account.overview.value?.username ?? account.user.value?.username ?? "我的"
    }

    /// 头像里的字：拉丁名取前两个字母大写（Jason → JA 不好看，取首字母 + 第二个词首字母，没有第二个词取前两个），中文取第一个字。
    private var initials: String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "_" || $0 == "-" })
        guard let first = words.first?.first else { return "?" }
        if !first.isASCII { return String(first) }
        if words.count > 1, let second = words[1].first { return String([first, second]).uppercased() }
        return String(words[0].prefix(2)).uppercased()
    }
}

// MARK: - 跟着页面走

/// 每一行追着页面出来：离手指按下的地方近的先到（`MenuFlow.row`）。位置现量，列表滑到哪都对。
private struct MenuRise: ViewModifier {
    enum Part {
        case row, text, trailing, avatar
    }

    let menu: MenuStage
    let part: Part
    var id: String?
    let unit: CGFloat

    func body(content: Content) -> some View {
        let flow = menu.flow, origin = menu.origin / unit, isHit = id != nil && menu.hit == id, part = part, unit = unit
        content.visualEffect { view, proxy in
            let y = proxy.frame(in: .global).midY / unit
            let row = flow.row(MenuFlow.distance(y, from: origin), isHit: isHit)
            let shift: CGFloat = part == .text ? row.textShift : part == .trailing ? 0 : row.shift
            let opacity: CGFloat = part == .text ? 1 : part == .trailing ? flow.trailing : row.opacity
            return view
                .scaleEffect(part == .avatar && !flow.isCalm ? max(0, row.scale) : 1)
                .offset(x: shift * unit)
                .opacity(Double(opacity))
        }
    }
}

/// 点了会开一页的行。
private struct RowOpening {
    let opener: RowOpener
    /// 它开的那一页正盖着。
    let isOpened: Bool
    let band: ClosedRange<CGFloat>
    let prepare: () -> Void
    let drop: () -> Void
}

private struct MenuRow<Icon: View, Name: View, Trailing: View>: View {
    let menu: MenuStage
    let id: String
    let unit: CGFloat
    var left: CGFloat = SideMenuLayout.left
    var right: CGFloat = SideMenuLayout.rowRight
    var height: CGFloat = SideMenuLayout.row
    var iconSize: CGFloat = SideMenuLayout.icon
    var gap: CGFloat = SideMenuLayout.iconGap
    /// 正在进行的这一段，底一直亮着。
    var isLit = false
    /// 长按弹出来的几件事；没有就不能长按。
    var held: (() -> AnyView)?
    /// 选了删除以后，指着这一行再问一次。
    var asks: MenuAsk?
    /// 点了会开一页：一碰就亮、就准备。
    var opens: RowOpening?
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let name: () -> Name
    @ViewBuilder let trailing: () -> Trailing

    private typealias L = SideMenuLayout

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                icon()
                    .frame(width: iconSize * unit, height: iconSize * unit)
                    .padding(.trailing, gap * unit)
                name()
                    .modifier(MenuRise(menu: menu, part: .text, id: id, unit: unit))
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .mask {
                        // 太长的往右化开，不用省略号。
                        HStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: L.nameFade * unit)
                        }
                    }
                trailing()
                    .modifier(MenuRise(menu: menu, part: .trailing, unit: unit))
                    .padding(.leading, 8 * unit)
            }
            .modifier(MenuRise(menu: menu, part: .row, id: id, unit: unit))
            .padding(.leading, L.glowOut * unit)
            // 右边有箭头的行，字让开箭头，底还是和别的行一样长（2026-12-28 Ralph：「是不是也是要整个突出」）。
            .padding(.trailing, (L.glowOut + right - L.rowRight) * unit)
            .frame(width: (L.panelWidth - left - L.rowRight + L.glowOut * 2) * unit, height: height * unit)
        }
        .buttonStyle(RowPress(menu: menu, id: id, unit: unit, isLit: isLit, opens: opens))
        .edgeBlurred()
        .modifier(MenuHold(items: held, asks: asks, unit: unit) { lifted })
        .background { if let opens { sense(opens) } }
        .padding(.leading, (left - L.glowOut) * unit)
        .padding(.trailing, (L.rowRight - L.glowOut) * unit)
    }

    /// 按键自己要等列表认定不是在滑才亮；这里只看不抢，手指一碰就知道。右边折叠键那一块不算。
    private func sense(_ opens: RowOpening) -> some View {
        GeometryReader { proxy in
            MenuTouch(onDown: { point, time in
                let size = proxy.size, room = CGRect(x: 0, y: 0, width: size.width - max(0, right - L.rowRight) * unit, height: size.height)
                guard menu.isOpen, !menu.isDragged, !opens.isOpened, room.contains(point),
                      opens.band.contains(proxy.frame(in: .global).minY + point.y) else { return false }
                opens.opener.touch(id, at: point, time: time, prepare: opens.prepare, drop: opens.drop)
                return true
            }, onMove: { point, _ in opens.opener.move(to: point) }, onUp: { opens.opener.lift(isCancelled: $0, at: $1) })
        }
        .accessibilityHidden(true)
    }

    /// 长按浮起来的那一条：比原来那一行靠右 2，右边伸出侧栏 22，图标和字往右让 12、放大一点，字和菜单里的字对齐。
    private var lifted: some View {
        let width = L.panelWidth + L.liftOut - (left - L.glowOut + 2)
        return HStack(spacing: 0) {
            icon()
                .frame(width: iconSize * unit, height: iconSize * unit)
                .padding(.trailing, gap * unit)
            name()
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .mask {
                    HStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: L.nameFade * unit)
                    }
                }
            trailing()
                .padding(.leading, 8 * unit)
        }
        .frame(width: (width - L.liftLead - L.liftTail) / L.liftScale * unit)
        .scaleEffect(L.liftScale, anchor: .leading)
        .frame(width: (width - L.liftLead - L.liftTail) * unit, alignment: .leading)
        .padding(.leading, L.liftLead * unit)
        .padding(.trailing, L.liftTail * unit)
        .frame(height: (height + 2) * unit)
    }
}

/// 一行放不下时往右化开。阿拉伯语的开头在右边，化开会把开头化掉：改成在末尾省略，右边让出化开的那一截。
private struct MenuLine: ViewModifier {
    let isRightToLeft: Bool
    let unit: CGFloat

    @ViewBuilder func body(content: Content) -> some View {
        if isRightToLeft {
            content.lineLimit(1).truncationMode(.tail).padding(.trailing, SideMenuLayout.nameFade * unit)
        } else {
            content.lineLimit(1).fixedSize()
        }
    }
}

private extension String {
    /// 第一个字母是不是从右往左写的文字（阿拉伯、希伯来）。
    var startsRightToLeft: Bool {
        guard let first = unicodeScalars.first(where: \.properties.isAlphabetic)?.value else { return false }
        return (0x0590...0x08FF).contains(first) || (0xFB1D...0xFDFF).contains(first) || (0xFE70...0xFEFF).contains(first)
    }
}

/// 按下去亮一块底；点中了的一直亮到菜单收走。
private struct RowPress: ButtonStyle {
    let menu: MenuStage
    let id: String
    let unit: CGFloat
    let isLit: Bool
    var opens: RowOpening?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                ZStack {
                    if isLit { MenuGlow(menu: menu, unit: unit) }
                    PressGlow(isPressed: configuration.isPressed || menu.hit == id || opens.map { $0.isOpened || $0.opener.lit == id } == true, unit: unit)
                }
                .padding(.vertical, 2 * unit)
            }
            .contentShape(Rectangle())
    }
}

/// 亮得快、暗得慢；轻轻一点也看得到亮一下。
private struct PressGlow: View {
    let isPressed: Bool
    let unit: CGFloat
    @State private var isOn = false

    var body: some View {
        RoundedRectangle(cornerRadius: SideMenuLayout.glowRadius * unit, style: .continuous)
            .fill(LT.Color.text.opacity(0.1))
            .opacity(isOn ? 1 : 0)
            .task(id: isPressed) {
                if isPressed {
                    withAnimation(.easeOut(duration: 0.05)) { isOn = true }
                } else if isOn {
                    try? await Task.sleep(for: .milliseconds(80))
                    withAnimation(LT.Motion.appear) { isOn = false }
                }
            }
    }
}

/// 正在进行的那一行：底从左往右亮出来。
private struct MenuGlow: View {
    let menu: MenuStage
    let unit: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let y = proxy.frame(in: .global).midY / unit
            let row = menu.flow.row(MenuFlow.distance(y, from: menu.origin / unit)), isCalm = menu.flow.isCalm
            RoundedRectangle(cornerRadius: SideMenuLayout.glowRadius * unit, style: .continuous)
                .fill(LT.Color.text.opacity(0.08))
                .opacity(isCalm ? Double(row.opacity) : 1)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: proxy.size.width * (isCalm ? 1 : row.opacity))
                }
        }
    }
}

private struct FoldPress: ButtonStyle {
    let unit: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                Capsule(style: .circular)
                    .fill(LT.Color.text.opacity(configuration.isPressed ? 0.1 : 0))
                    .padding(.vertical, 4 * unit)
                    .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.28), value: configuration.isPressed)
            }
            .contentShape(Rectangle())
    }
}

/// 项目里的一条从文件夹底下落下来，收起时倒着回去。
private struct KidDrop: ViewModifier, Animatable {
    var share: CGFloat
    let unit: CGFloat

    var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    func body(content: Content) -> some View {
        content
            .offset(y: -16 * unit * (1 - share))
            .opacity(Double(share))
            .frame(height: max(0, SideMenuLayout.kidRow * unit * share), alignment: .top)
            .clipped()
    }
}

/// 一条记录怎么读出来：名字，然后是那句话、模式和时间。
private struct RecordVoice: ViewModifier {
    let session: HistorySessionRecord
    let title: String
    let when: String

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(title)
            .accessibilityValue([session.recentSentence, HistoryFormat.mode(session.kind), when].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "，"))
            .accessibilityIdentifier("menu.recent")
    }
}

/// 文件夹：展开时打开，收起时合上。
private struct MenuFolderIcon: View {
    let isOpen: Bool
    let color: Color

    private static let open = [
        "M6 14L7.45 11.1C7.791 10.424 8.483 9.999 9.24 10H20C21.309 9.998 22.267 11.233 21.94 12.5L20.39 18.5C20.162 19.384 19.363 20.002 18.45 20H4C2.895 20 2 19.105 2 18V5C2 3.895 2.895 3 4 3H7.93C8.599 3.003 9.222 3.341 9.59 3.9L10.41 5.1C10.778 5.659 11.401 5.997 12.07 6H18C19.105 6 20 6.895 20 8V10",
    ]

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ProjectFolderIcon(color: color, size: proxy.size.width, designSize: 26)
                    .scaleEffect(y: isOpen ? 0.8 : 1, anchor: .bottomLeading)
                    .opacity(isOpen ? 0 : 1)
                FigmaIcon.Stroke(draws: Self.open, viewBox: CGSize(width: 24, height: 24), stroke: 1.846, color: color)
                    .scaleEffect(y: isOpen ? 1 : 0.8, anchor: .bottomLeading)
                    .opacity(isOpen ? 1 : 0)
            }
        }
        .animation(LT.Motion.appear, value: isOpen)
        .accessibilityHidden(true)
    }
}

/// 正在录音：橙点轻轻呼吸。只是还没结束：一枚不动的蓝点（2026-12-28 Ralph 定）。
private struct OngoingDot: View {
    let isRecording: Bool
    let unit: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 2.4 秒一轮，`value` 收到的是这一刻张开多少：0…1…0。
    private static func loop(_ path: Loop.Path, _ value: (Double) -> Double) -> Loop {
        Loop(path: path, values: Loop.samples(40) { value((1 - cos(2 * Double.pi * $0)) / 2) }, period: 2.4)
    }

    var body: some View {
        ZStack {
            if isRecording {
                LoopDot(color: LT.Color.accent, loops: reduceMotion ? [] : [Self.loop(.opacity) { 0.25 * (1 - $0) }, Self.loop(.scale) { 1 + 1.25 * $0 }])
                    .opacity(reduceMotion ? 0.25 : 1)
                LoopDot(color: LT.Color.accent, loops: reduceMotion ? [] : [Self.loop(.opacity) { 1 - 0.55 * $0 }])
            } else {
                Circle().fill(LT.Color.talk)
            }
        }
        .frame(width: 8 * unit, height: 8 * unit)
        .accessibilityHidden(true)
    }
}

// MARK: - 滑动

/// 列表底下渐隐。
private struct ListFade: View {
    let unit: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Color.black
            // 离底下那排键 24 才开始淡，和字幕同一条。
            LinearGradient(stops: EdgeFade.stops(from: 0, to: 1), startPoint: .top, endPoint: .bottom)
                .frame(height: EdgeFade.height * unit)
            Color.clear.frame(height: 15 * unit)
        }
    }
}

/// 往下看列表时「新建翻译」缩成一个圆，往回滑或者到顶再拉长。
private struct ScrollSense: View {
    static let space = "menu.list"
    let menu: MenuStage
    let unit: CGFloat
    @State private var turn: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let y = -proxy.frame(in: .named(Self.space)).minY / unit
            Color.clear.onChange(of: y) { _, y in
                if y <= 12 {
                    turn = y
                    menu.slim(false)
                } else if menu.isSlim ? y <= turn - 5 : y >= turn + 5 {
                    menu.slim(!menu.isSlim)
                    turn = y
                } else {
                    turn = menu.isSlim ? max(turn, y) : min(turn, y)
                }
            }
        }
    }
}

// MARK: - 商标、搜索、新建

/// LiveTrans 字标（2026-12-27 Ralph 定，前面不再放圆点标）。字从左往右显出来，「i」上的橙点跟着亮开。
private struct MenuTitle: View {
    let menu: MenuStage
    let y: CGFloat
    let unit: CGFloat

    /// 画板量的是 99.05；2026-12-28 Ralph：「再大一点点」「再大一点」。左边线和竖直中心不变。
    private static let width: CGFloat = 124

    var body: some View {
        MenuMoving(menu: menu) { flow in
            let row = flow.row(MenuFlow.distance(y / unit, from: menu.origin / unit)), gone = flow.titleGone
            let edge = row.opacity * 1.3
            WordmarkArt(dot: flow.isCalm ? 1 : MenuFlow.dot(0, out: row.out))
                .frame(width: Self.width * unit)
                // 橙点高出字母，遮罩往上多留一点。
                .padding(.vertical, 4 * unit)
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: max(0, edge - 0.3)), .init(color: .clear, location: max(0.001, edge))],
                                   startPoint: .leading, endPoint: .trailing)
                        .opacity(flow.isCalm ? 0 : 1)
                        .overlay { if flow.isCalm { Color.black } }
                }
                .frame(width: 180 * unit, alignment: .leading)
                .offset(x: (row.shift - 14 * gone) * unit)
                .opacity(Double((flow.isCalm ? row.opacity : 1) * (1 - gone)))
                .transaction { $0.animation = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("LiveTrans")
        .accessibilityAddTraits(.isHeader)
        .allowsHitTesting(false)
    }
}

/// 菜单里浮着的玻璃键的底。
private struct MenuGlass: View {
    var body: some View {
        ZStack {
            Capsule(style: .circular).fill(LT.Color.page).shadow(color: .black.opacity(0.4), radius: 7, y: 4)
            Capsule(style: .circular).fill(LT.Color.glassTint)
            Capsule(style: .circular).strokeBorder(LT.glassEdge, lineWidth: 0.75)
        }
    }
}

/// 搜索键：原地往左拉长成搜索框，边打字边筛；点框里的「×」缩回去。
private struct MenuSearch: View {
    let menu: MenuStage
    let unit: CGFloat
    @FocusState private var isFocused: Bool
    @State private var isPressed = false

    private typealias L = SideMenuLayout

    var body: some View {
        MenuMoving(menu: menu) { flow in
            let length = L.key + L.searchGrow * flow.searchLength, share = flow.searchKey
            ZStack(alignment: .leading) {
                MenuGlass()
                PuffGlow()
                PuffInk { FigmaIcon.search(color: $0) }
                    .frame(width: 20 * unit, height: 20 * unit)
                    .frame(width: L.key * unit, height: L.key * unit)
                if menu.isSearching {
                    field.opacity(Double(flow.searchText))
                } else {
                    Button { if !menu.ateTouch { menu.search(true) } } label: { Color.clear.contentShape(Capsule()) }
                        .buttonStyle(PressReport { isPressed = $0 })
                        .accessibilityLabel("搜索")
                        .accessibilityIdentifier("menu.search")
                }
            }
            .frame(width: length * unit, height: L.key * unit)
            .modifier(Puff(isPressed: isPressed && !menu.isSearching, length: L.key * unit))
            .scaleEffect(flow.isCalm ? 1 : MenuFlow.keyScale(share), anchor: .trailing)
            .opacity(Double(share))
            .padding(.trailing, L.right * unit)
            .offset(x: flow.isCalm ? 0 : flow.edgeShift * unit)
            .transaction { $0.animation = nil }
        }
        .onChange(of: menu.isSearching) { _, isSearching in isFocused = isSearching }
        .onChange(of: menu.isOpen) { _, isOpen in if !isOpen { isFocused = false } }
    }

    private var field: some View {
        HStack(spacing: 0) {
            TextField("", text: Bindable(menu).query,
                      prompt: Text("搜索记录和项目").foregroundStyle(LT.Color.secondary))
                .font(LTFont.hanFixed(16 * unit, .medium))
                .foregroundStyle(LT.Color.text)
                .tint(LT.Color.accent)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($isFocused)
                .accessibilityLabel("搜索记录和项目")
                .accessibilityIdentifier("menu.search.field")
                .padding(.leading, 42 * unit)
            Button { menu.search(false) } label: {
                FigmaIcon.Stroke(draws: ["M4.8 4.8L15.2 15.2", "M4.8 15.2L15.2 4.8"], viewBox: CGSize(width: 20, height: 20), stroke: 2.2, color: LT.Color.icon)
                    .frame(width: 16 * unit, height: 16 * unit)
                    .frame(width: L.key * unit, height: L.key * unit)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("取消搜索")
            .accessibilityIdentifier("menu.search.cancel")
        }
        .clipped()
    }
}

/// 「＋ 新建翻译」：先是一个圆，页面到位后拉长；往下看列表时缩回一个圆。
private struct MenuNewKey: View {
    let menu: MenuStage
    let unit: CGFloat
    let action: () -> Void

    private typealias L = SideMenuLayout

    var body: some View {
        MenuMoving(menu: menu) { flow in
            let share = flow.newKey
            // 收走以后就不在了，不然旁白还读得到一枚看不见的键。
            if share > 0.01 {
                Button(action: action) {
                    HStack(spacing: 6 * unit) {
                        ProjectSheetIcon.plus24(color: LT.Color.onLight)
                            .frame(width: 20 * unit, height: 20 * unit)
                        Text("新建翻译")
                            .font(LTFont.hanFixed(15 * unit, .bold))
                            .foregroundStyle(LT.Color.onLight)
                            .fixedSize()
                            .offset(x: flow.newTextShift * unit)
                            .opacity(Double(flow.newText))
                    }
                    .padding(.leading, 12 * unit)
                    .frame(width: (L.key + L.newGrow * flow.newLength) * unit, height: L.key * unit, alignment: .leading)
                    .background { Capsule(style: .circular).fill(LT.Color.primaryButton) }
                    .clipShape(Capsule(style: .circular))
                    .contentShape(Capsule(style: .circular))
                }
                .buttonStyle(PuffStyle(length: (L.key + L.newGrow * flow.newLength) * unit))
                .shadow(color: .black.opacity(0.4), radius: 7, y: 4)
                .accessibilityLabel("新建翻译")
                .accessibilityIdentifier("menu.new")
                .allowsHitTesting(share > 0.5)
                .scaleEffect(flow.isCalm ? 1 : MenuFlow.keyScale(share))
                .opacity(Double(share))
                .padding(.trailing, L.right * unit)
                .offset(x: flow.isCalm ? 0 : flow.edgeShift * unit)
                .transaction { $0.animation = nil }
            }
        }
    }
}

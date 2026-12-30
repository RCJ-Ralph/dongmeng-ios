import SwiftUI
import os
import LiveTransCore

// 存档（Figma「存档」页 8:146）：月视图 20:1445、年视图 20:6332（ArchiveYearView）、单日详情 21:17104、
// 记录详情 20:3574（录过音的有播放器，见 RecordingPlayerView）。
// 全屏打开。列表键进原来的「历史」列表（改名、删除、清空、分享都在那里），搜索键进搜索页（ArchiveSearchView）。
// 记录的颜色跟所在项目（21:15981）；不在项目里的用中性灰。
// 设计稿是 532 宽，尺寸都乘 `archiveUnit`（屏宽 / 532）。

// MARK: - 数据

/// 存档里的一次翻译：起止时间、语言代码（CHN / USA）、颜色。
struct ArchiveEntry: Identifiable, Equatable {
    let id: String
    let title: String
    /// 列表里写的名字：没起名的写语言。
    let listTitle: String
    let kind: HistorySessionRecord.Kind
    let start: Date
    let end: Date
    let codes: [String]
    let color: Color

    var minutes: Int { max(1, Int((end.timeIntervalSince(start) / 60).rounded())) }

    /// 旁白的附加内容：先说模式，再说时间。
    func spoken(_ detail: String) -> String {
        [HistoryFormat.mode(kind), detail].compactMap { $0 }.joined(separator: "，")
    }
}

/// 存档几页共用的一份记录，按天归好。由 `HistoryStore.archive` 保管，记录变了才重做。
struct ArchiveIndex: Equatable {
    /// 新的在前。
    let entries: [ArchiveEntry]
    /// 每天零点 → 那天的记录，按时间先后。
    private let byDay: [Date: [ArchiveEntry]]
    /// 有记录的日子。
    let days: Set<Date>

    init(_ entries: [ArchiveEntry]) {
        let calendar = ArchiveData.calendar
        self.entries = entries
        byDay = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.start) }
            .mapValues { $0.sorted { $0.start < $1.start } }
        days = Set(byDay.keys)
    }

    func on(_ day: Date) -> [ArchiveEntry] { byDay[ArchiveData.calendar.startOfDay(for: day)] ?? [] }

    static func == (a: ArchiveIndex, b: ArchiveIndex) -> Bool { a.entries == b.entries }
}

enum ArchiveRoute: Hashable {
    case day(Date)
    case record(String)
    /// 年视图（20:6332），从月视图的年份胶囊进。
    case year(Int)
    case list
    /// 搜索页（21:12478 / 21:13456），带一个起始关键词（截图入口用；正常进来是空的）。
    case search(String)
}

enum ArchiveData {
    /// 周一开头，跟设计稿一样。
    static var calendar: Calendar {
        let zone = TimeZone.current
        return shared.withLock { kept in
            if let kept, kept.timeZone == zone { return kept }
            var calendar = Calendar(identifier: .gregorian)
            calendar.firstWeekday = 2
            calendar.timeZone = zone
            kept = calendar
            return calendar
        }
    }

    /// 每画一格都要用好几次，换了时区才重建。
    private static let shared = OSAllocatedUnfairLock<Calendar?>(initialState: nil)

    /// 不在项目里的记录：中性灰，和项目色同样的明度。
    static let unassigned = Color(hex: 0x8E8C85)

    static func entries(_ library: HistoryLibrary) -> [ArchiveEntry] {
        library.visibleSessions().map { entry($0, project: library.project($0.projectId)) }
    }

    static func records(inProject id: String, of library: HistoryLibrary) -> [ArchiveEntry] {
        let project = library.project(id)
        return library.sessions(inProject: id).map { entry($0, project: project) }
    }

    static func entry(_ session: HistorySessionRecord, project: HistoryProject?) -> ArchiveEntry {
        var codes: [String] = []
        for pair in session.languagePairs {
            for id in [pair.source, pair.target] {
                let code = DialLanguage.all.first { $0.id == id }?.code ?? id.uppercased()
                if !codes.contains(code) { codes.append(code) }
            }
        }
        return ArchiveEntry(id: session.id, title: session.displayTitle, listTitle: HistoryFormat.listTitle(session),
                            kind: session.kind, start: session.createdAt, end: session.firstEnd(calendar),
                            codes: codes, color: project?.tint ?? unassigned)
    }

    /// 月历上默认选中哪一天：今天；别的月选最近有记录的一天，整个月都没有就不选。
    static func defaultDay(in month: Date, today: Date, entries: [ArchiveEntry]) -> Date? {
        if calendar.isDate(today, equalTo: month, toGranularity: .month) { return calendar.startOfDay(for: today) }
        return entries.map(\.start).filter { calendar.isDate($0, equalTo: month, toGranularity: .month) }.max()
            .map { calendar.startOfDay(for: $0) }
    }

    static func monthStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    static func time(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func range(_ entry: ArchiveEntry) -> String { "\(time(entry.start)) – \(time(entry.end))" }

    static func weekday(_ date: Date) -> String {
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        return "星期" + names[(calendar.component(.weekday, from: date) - 1) % 7]
    }

    static func monthDay(_ date: Date) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)月\(parts.day ?? 0)日"
    }

    /// 侧边菜单右边的时间：今天写几点，昨天写「昨天」，再早写日期，不是今年的带上年份。
    static func recentTime(_ date: Date, now: Date) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return time(date) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "昨天" }
        let year = calendar.component(.year, from: date)
        return year == calendar.component(.year, from: now) ? monthDay(date) : "\(year)年" + monthDay(date)
    }

    /// 旁白读的一天：「12月5日，星期六，今天」。画面上今天只靠颜色分。
    static func spokenDay(_ date: Date, isToday: Bool) -> String {
        "\(monthDay(date))，\(weekday(date))" + (isToday ? "，今天" : "")
    }

    static func fullDate(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(weekday(date)) \(parts.year ?? 0)年\(parts.month ?? 0)月\(parts.day ?? 0)日"
    }

    static func isWeekend(_ date: Date) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 || weekday == 7
    }
}

private struct ArchiveUnitKey: EnvironmentKey {
    static let defaultValue: CGFloat = 393.0 / 532.0
}

private struct ArchiveKeyCenterKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var archiveUnit: CGFloat {
        get { self[ArchiveUnitKey.self] }
        set { self[ArchiveUnitKey.self] = newValue }
    }

    /// 顶部栏键中心离页面顶多远。nil 是全屏存档（安全区顶下 23pt）；
    /// 项目弹层里没有状态栏，按原稿面板顶下 51（25 + 52 / 2）。
    var archiveKeyCenter: CGFloat? {
        get { self[ArchiveKeyCenterKey.self] }
        set { self[ArchiveKeyCenterKey.self] = newValue }
    }
}

/// 时间轴里最后看的那天。每看一次加一：隔一会儿又看了同一天，也算变了。
struct ViewedDay: Equatable {
    let day: Date
    let count: Int
}

// MARK: - 入口

/// 主界面存档键、侧边菜单「翻译存档」打开的全屏存档。自己带导航栈。
struct ArchiveScreen: View {
    @ObservedObject var store: HistoryStore
    /// 从侧边菜单直接点开的这一条：它就是第一页，返回就回到菜单，不经过月历（2026-12-29 Ralph 提）。
    var openSession: String? = nil
    /// 一进来就推到某一页：侧边菜单「搜索」进搜索页，截图入口进各页。
    var initialRoute: ArchiveRoute? = nil
    /// 正在翻译（麦克风被占用）时，搜索框的语音输入键不能用。
    var micBusy = false
    var onClose: () -> Void

    @State private var path: [ArchiveRoute]
    @State private var door = EdgeDoor()
    /// 月视图正在看的月（月初）。放在这里，年视图点某个月时能直接换过去。
    @State private var shownMonth: Date?
    /// 月历上点选的那一天。没点过、换到别的月，按 `ArchiveData.defaultDay` 选。
    @State private var pickedDay: Date?
    /// 时间轴里最后看的那天，搜索页的月历也跟着选。
    @State private var viewedDay: ViewedDay?
    @Environment(\.scenePhase) private var scenePhase

    /// 直接打开某一页的，一出来就是那一页，不先闪一下月历。
    init(store: HistoryStore, openSession: String? = nil, initialRoute: ArchiveRoute? = nil, micBusy: Bool = false,
         onClose: @escaping () -> Void) {
        self.store = store
        self.openSession = openSession
        self.initialRoute = initialRoute
        self.micBusy = micBusy
        self.onClose = onClose
        _path = State(initialValue: initialRoute.map { [$0] } ?? [])
    }

    var body: some View {
        GeometryReader { geo in
            NavigationStack(path: $path) {
                firstPage
                    .navigationDestination(for: ArchiveRoute.self) { route in
                        switch route {
                        case .day(let day):
                            // 在时间轴里换过日子，回到月历就选中最后看的那天。
                            // 一换就记下，从屏幕左边滑回来也一样。
                            ArchiveDayView(store: store, initialDay: day, onShow: { day in
                                shownMonth = ArchiveData.monthStart(day)
                                pickedDay = day
                                viewedDay = ViewedDay(day: day, count: (viewedDay?.count ?? 0) + 1)
                            }, onBack: { leave(route) }, open: open)
                        case .record(let id):
                            ArchiveRecordView(store: store, sessionId: id, onBack: { leave(route) })
                        case .year(let year):
                            ArchiveYearView(store: store, initialYear: year, onBack: { leave(route) }, open: open) { month in
                                shownMonth = month
                                pickedDay = nil
                                leave(route)
                            }
                        case .list:
                            HistoryView(store: store, onBack: { leave(route) }, open: open) { month in
                                shownMonth = month
                                pickedDay = nil
                                path.removeAll()
                            }
                        case .search(let query):
                            ArchiveSearchView(store: store, initialQuery: query, viewedDay: viewedDay, onClose: { closeSearch(route) }, open: open)
                        }
                    }
            }
            .environment(\.archiveUnit, max(geo.size.width, 320) / 532)
            .environment(\.archiveMicBusy, micBusy)
        }
        #if DEBUG || PREVIEW_BYPASS
        // 放在整个存档上，不放单日页：49768158618 里滑完跳去了记录详情，单日页上的记录跟着没了。
        .overlay(alignment: .topLeading) { PageSwipeTraceElement() }
        #endif
        .background(LT.Color.page.ignoresSafeArea())
        .modifier(EdgeBack(isOn: openSession != nil, door: door, isFirst: { path.isEmpty }, onBack: onClose))
        .preferredColorScheme(.dark)
        .task { await store.sync() }
        // 离开「历史」列表就看不到「撤销」了，等着删的这时真删；从列表点进一条记录看，还留着。
        .onChange(of: path) { old, new in
            if old.contains(.list), !new.contains(.list) { store.commitDeletion() }
        }
        .onDisappear { store.commitDeletion() }
        // 退到后台后 App 可能直接被系统关掉，等着删的先删掉。
        .onChange(of: scenePhase) { _, phase in if phase == .background { store.commitDeletion() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: DispatchQueue.main)) { _ in
            // 月初、零点都是按旧时区算的，回到这个月重新选。
            shownMonth = nil
            pickedDay = nil
            viewedDay = nil
        }
    }

    @ViewBuilder private var firstPage: some View {
        if let openSession {
            ArchiveRecordView(store: store, sessionId: openSession, showsDay: false,
                              onBack: { door.leave { EdgeDoor.still(onClose) } })
        } else {
            ArchiveMonthView(store: store, shownMonth: $shownMonth, pickedDay: $pickedDay, onClose: onClose, open: open)
        }
    }

    /// 连点两下只进一页。
    private func open(_ route: ArchiveRoute) {
        if path.last != route { path.append(route) }
    }

    /// 搜索页的关闭键：从侧边菜单直接进来的（搜索页是第一页）关掉整个存档，回主界面；从存档里进来的退一页。
    private func closeSearch(_ route: ArchiveRoute) {
        if path.count == 1, case .search = initialRoute { onClose() } else { leave(route) }
    }

    /// 只退自己这一页：连点两下返回，第二下来的时候这一页已经不在最上面了，不能把下面那页也退掉。
    private func leave(_ route: ArchiveRoute) {
        if path.last == route { path.removeLast() }
    }
}

// MARK: - 共用部件

extension View {
    /// 存档顶部栏按键的底：glass/tint + 投影（0 4 14 #00000047）+ 玻璃亮边。
    func archiveKeyBackground<S: InsettableShape>(_ shape: S) -> some View {
        background(shape.fill(LT.Color.glassTint).shadow(color: .black.opacity(0.28), radius: 7, x: 0, y: 4))
            .overlay(shape.strokeBorder(LT.glassEdge, lineWidth: 0.75).allowsHitTesting(false))
    }
}

/// 月历上的大标题「12月」：数字 Sora，「月」思源。
struct ArchiveMonthTitle: View {
    let month: Int
    /// 原稿按 Sora 的行高（1.26）量的上边距；思源行高 1.448，基线低 0.19 倍字号，从上边距里扣掉，字还在原处。
    let top: CGFloat
    @Environment(\.archiveUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ProjectText.mixed("\(month)月", size: 34 * u, han: .bold, sora: .semibold)
            .foregroundStyle(LT.Color.text)
            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(month)))
            .animation(LT.Motion.appear, value: month)
            .padding(.top, (top - 0.19 * 34) * u)
    }
}

struct ArchiveCircleKey<Icon: View>: View {
    let label: String
    let id: String
    var action: () -> Void
    @ViewBuilder var icon: Icon
    @Environment(\.archiveUnit) private var u

    var body: some View {
        Button(action: action) {
            icon
                .frame(width: 26 * u, height: 26 * u)
                .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
                .archiveKeyBackground(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(LTPressStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// 顶部栏：左边返回键（可带文字，例如「‹ 10月1日」），右边一组按键。
struct ArchiveTopBar<Trailing: View>: View {
    var backLabel: String? = nil
    var backAccessibility: String
    var backId: String
    var onBack: () -> Void
    @ViewBuilder var trailing: Trailing
    @Environment(\.archiveUnit) private var u
    @Environment(\.archiveKeyCenter) private var keyCenter

    var body: some View {
        HStack(alignment: .center) {
            Button(action: onBack) {
                HStack(spacing: 4 * u) {
                    FigmaIcon.chevronLeft().frame(width: 26 * u, height: 26 * u)
                    if let backLabel {
                        ProjectText.mixed(backLabel, size: 21 * u, han: .medium)
                            .foregroundStyle(LT.Color.archiveSecondary)
                    }
                }
                .padding(.leading, backLabel == nil ? 0 : 14 * u)
                .padding(.trailing, backLabel == nil ? 0 : 20 * u)
                .frame(minWidth: ArchiveTopBarMetrics.key, minHeight: ArchiveTopBarMetrics.key)
                .archiveKeyBackground(Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
            }
            .buttonStyle(LTPressStyle())
            .accessibilityLabel(backAccessibility)
            .accessibilityIdentifier(backId)
            Spacer(minLength: 0)
            HStack(spacing: 14 * u) { trailing }
        }
        .padding(.horizontal, ArchiveTopBarMetrics.inset)
        // 键的中心在安全区顶下 23pt（iPhone 14 Pro 上是 y 82，和主界面菜单键同一行）；
        // 栏的总高不变（原来 11 + 52 + 12，乘 u），下面内容的位置不动。
        .padding(.top, keyCenter.map { $0 - ArchiveTopBarMetrics.key / 2 } ?? ArchiveTopBarMetrics.topPadding)
        .padding(.bottom, keyCenter == nil ? max(75 * u - ArchiveTopBarMetrics.key - ArchiveTopBarMetrics.topPadding, 0) : 0)
    }
}

/// 顶部小键统一 44pt、左右边距 16pt（2026-12-16 Ralph 定：设计稿 52 换算约 38pt 偏小，
/// 参照 Claude App 量出来约 43pt、边距 16pt、中心 y≈82；和主界面菜单键同一套）。
enum ArchiveTopBarMetrics {
    static let key: CGFloat = 44
    static let inset: CGFloat = 16
    /// 键中心在安全区顶下 23pt（14 Pro 安全区顶 59 → 中心 82）。
    static let topPadding: CGFloat = 23 - key / 2
}

extension EdgeLine {
    /// 存档几页：键的下缘。这几页的 `u` 是屏宽 / 532。
    static func archive(_ u: CGFloat, _ center: CGFloat?) -> EdgeLine {
        EdgeLine(y: (center ?? ArchiveTopBarMetrics.topPadding + ArchiveTopBarMetrics.key / 2) + ArchiveTopBarMetrics.key / 2, unit: u * 532 / 393)
    }
}

/// 年份 / 月份胶囊（92×52）。月历上的年份进年视图（20:6332），单日页上的月份回月历。
struct ArchivePeriodCapsule: View {
    let text: String
    var accessibility: String
    var hint: String
    var id: String
    var action: () -> Void
    @Environment(\.archiveUnit) private var u

    var body: some View {
        Button(action: action) {
            ProjectText.mixed(text, size: 22 * u)
                // 带「月」时行高按思源算，基线低 0.095 倍字号，挪回来和只有数字的年份对齐。
                .offset(y: text.hasSuffix("月") ? -0.095 * 22 * u : 0)
                .foregroundStyle(LT.Color.archiveSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 92 * u, height: ArchiveTopBarMetrics.key)
                .archiveKeyBackground(Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(LTPressStyle())
        .accessibilityLabel(Text(verbatim: accessibility))
        .accessibilityHint(hint)
        .accessibilityIdentifier(id)
    }
}

/// 顶部栏右边的「列表」「搜索」两个键：列表进原来的历史列表，搜索进搜索页。
struct ArchiveListKeys: View {
    var open: (ArchiveRoute) -> Void

    var body: some View {
        ArchiveCircleKey(label: "列表", id: "archive.list", action: { open(.list) }) { FigmaIcon.list() }
        ArchiveCircleKey(label: "搜索", id: "archive.search", action: { open(.search("")) }) { FigmaIcon.search() }
    }
}

/// 左下角的「今天」（20:7263）：82×52 胶囊，高度和顶部键一样按 44pt。年视图和月视图共用。
struct ArchiveTodayKey: View {
    let id: String
    var action: () -> Void
    @Environment(\.archiveUnit) private var u

    var body: some View {
        Button(action: action) {
            Text("今天")
                .font(LTFont.hanFixed(22 * u, .medium))
                .foregroundStyle(LT.Color.text)
                .frame(width: 82 * u, height: ArchiveTopBarMetrics.key)
                .archiveKeyBackground(Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(LTPressStyle())
        .padding(.leading, 36 * u)
        .padding(.bottom, 12 * u)
        .accessibilityIdentifier(id)
    }
}

/// 屏幕底部的渐变淡出（形状 / 边缘淡出 32:13861）。
struct ArchiveBottomFade: View {
    @Environment(\.archiveUnit) private var u

    var body: some View {
        LinearGradient(stops: [
            .init(color: LT.Color.page.opacity(0), location: 0),
            .init(color: LT.Color.page.opacity(0.6), location: 0.3),
            .init(color: LT.Color.page.opacity(0.88), location: 0.55),
            .init(color: LT.Color.page, location: 1),
        ], startPoint: .top, endPoint: .bottom)
        .frame(height: 120 * u)
        // 盖到屏幕最底下：只到安全区的话，主屏指示条那 34pt 里的记录不被淡出，上面却是一条实色带（2026-12-16 CI 截图）。
        // 高度写死的一层自己不会往下伸，要先撑满再贴底（2026-12-26 CI 截图）。
        .frame(maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .allowsHitTesting(false)
    }
}

/// 语言标签（CHN、USA）。
struct ArchiveLanguageTag: View {
    let code: String
    @Environment(\.archiveUnit) private var u

    var body: some View {
        Text(code)
            .font(LTFont.soraFixed(13 * u, .semibold))
            .tracking(0.5)
            .foregroundStyle(LT.Color.archiveSecondary)
            .padding(.horizontal, 8 * u)
            .background(Capsule(style: .circular).fill(LT.Color.hairline))
            // 三字母代码旁白会逐个字母念。
            .accessibilityLabel(DialLanguage.all.first { $0.code == code }?.displayName ?? code)
    }
}

// MARK: - 月视图（20:1445）

struct ArchiveMonthView: View {
    @ObservedObject var store: HistoryStore
    @Binding var shownMonth: Date?
    @Binding var pickedDay: Date?
    var onClose: () -> Void
    var open: (ArchiveRoute) -> Void

    /// 换月的动画和拖动，和用量页同一套。
    @State private var turn = StatsPageTurn()
    @State private var dragOffset: CGFloat = 0
    @State private var swipe = SwipeGuard()
    @Environment(\.archiveKeyCenter) private var keyCenter
    @Environment(\.archiveUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var calendar: Calendar { ArchiveData.calendar }
    private static let top = "archive.month.top"

    var body: some View {
        let entries = store.archive
        // 进来是这个月、选中今天（2026-12-26 Ralph 定）。
        let month = shownMonth ?? ArchiveData.monthStart(store.now)
        let year = calendar.component(.year, from: month)
        let day = pickedDay.flatMap { calendar.isDate($0, equalTo: month, toGranularity: .month) ? $0 : nil }
            ?? ArchiveData.defaultDay(in: month, today: store.now, entries: entries.entries)
        let away = !calendar.isDate(store.now, equalTo: month, toGranularity: .month)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ArchiveMonthTitle(month: calendar.component(.month, from: month), top: 56)
                        .padding(.leading, 26 * u)
                        .padding(.bottom, 22 * u)
                        .accessibilityIdentifier("archive.month")
                        // verbatim：本地化字符串里插 Int 会加千位分隔符（读成「2,026年」）。
                        .accessibilityLabel(Text(verbatim: "\(year)年\(calendar.component(.month, from: month))月"))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityAction(named: "上个月") { turnMonth(-1, from: month) }
                        .accessibilityAction(named: "下个月") { turnMonth(1, from: month) }
                        .edgeBlurred()
                    MonthGrid(month: month, today: store.now, selected: day, entries: entries,
                              open: { route in if swipe.allowsTap { TapGuard.tap { open(route) } } }) { day in
                        if swipe.allowsTap { TapGuard.tap { pickedDay = day } }
                    }
                        .equatable()
                        .id(month)
                        .statsSlide(trigger: turn.n, direction: turn.dir, drag: dragOffset)
                        .edgeBlurred()
                        .pageSwipe(offset: swipe.watching($dragOffset)) { turnMonth($0, from: month) }
                    DayRecordList(day: day, entries: entries, note: store.cloudNote, turns: [pickedDay, shownMonth], open: open)
                        .padding(.top, 11 * u)
                        .padding(.bottom, 120 * u)
                }
                .id(Self.top)
            }
            .scrollIndicators(.hidden)
            .overlay(alignment: .bottom) { ArchiveBottomFade() }
            // 翻到别的月才有「今天」（画板 MonthBackToday），不用一个月一个月滑回来。
            .overlay(alignment: .bottomLeading) {
                ZStack {
                    if away {
                        ArchiveTodayKey(id: "archive.month.today") { goToday(from: month, proxy) }
                            .accessibilityHint("回到这个月，选中今天")
                            .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .scale(scale: 0.94)))
                    }
                }
                .animation(LT.Motion.appear, value: away)
            }
        }
        .edgeHeader(.archive(u, keyCenter)) {
            ArchiveTopBar(backAccessibility: "关闭存档", backId: "archive.close", onBack: onClose) {
                ArchiveListKeys(open: open)
                ArchivePeriodCapsule(text: "\(year)", accessibility: "\(year)年", hint: "查看全年", id: "archive.year") {
                    open(.year(year))
                }
            }
        }
        .background(LT.Color.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func turnMonth(_ step: Int, from month: Date) {
        turn.bump(-step)
        shownMonth = calendar.date(byAdding: .month, value: step, to: month)
    }

    /// 回到这个月、选中今天，页面滚回最上面。从以前的月回来，新内容从右边进；从以后的月回来，从左边进。
    private func goToday(from month: Date, _ proxy: ScrollViewProxy) {
        let target = ArchiveData.monthStart(store.now)
        turn.bump(target > month ? -1 : 1)
        shownMonth = target
        pickedDay = nil
        withAnimation(reduceMotion ? nil : LT.Motion.appear) { proxy.scrollTo(Self.top, anchor: .top) }
    }
}

/// 星期行 + 每周一行日期格（76×76），周与周之间分隔线。
/// 点一天是选中，再点一次选中的那天进它的时间轴。
struct MonthGrid: View, Equatable {
    let month: Date
    let today: Date
    let selected: Date?
    let entries: ArchiveIndex
    var open: (ArchiveRoute) -> Void
    var pick: (Date) -> Void
    @Environment(\.archiveUnit) private var u

    /// 左右滑时整块只是挪位置，里面不用重画。
    nonisolated static func == (a: MonthGrid, b: MonthGrid) -> Bool {
        a.month == b.month && ArchiveData.calendar.isDate(a.today, inSameDayAs: b.today) && a.selected == b.selected && a.entries == b.entries
    }

    private var calendar: Calendar { ArchiveData.calendar }

    var body: some View {
        let days = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let leading = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let rows = (leading + days + 6) / 7
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(["一", "二", "三", "四", "五", "六", "日"].enumerated()), id: \.offset) { index, name in
                    Text(name)
                        .font(LTFont.hanFixed(13 * u, .bold))
                        .foregroundStyle(index >= 5 ? LT.Color.chevron : LT.Color.archiveSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 31 * u)
                }
            }
            // 每一天自己会读星期几。
            .accessibilityHidden(true)
            Rectangle().fill(LT.Color.hairline).frame(height: 1)
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let number = row * 7 + column - leading + 1
                        if number >= 1, number <= days,
                           let date = calendar.date(byAdding: .day, value: number - 1, to: month) {
                            let isSelected = selected.map { calendar.isDate($0, inSameDayAs: date) } ?? false
                            DayCell(date: date, number: number, isToday: calendar.isDate(date, inSameDayAs: today),
                                    isSelected: isSelected,
                                    colors: entries.on(date).map(\.color),
                                    action: { if isSelected { open(.day(date)) } else { pick(date) } })
                        } else {
                            Color.clear.frame(maxWidth: .infinity).frame(height: 76 * u)
                        }
                    }
                }
                Rectangle().fill(LT.Color.hairline).frame(height: 1)
            }
        }
    }
}

private struct DayCell: View {
    let date: Date
    let number: Int
    let isToday: Bool
    let isSelected: Bool
    let colors: [Color]
    var action: () -> Void
    @Environment(\.archiveUnit) private var u

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6 * u) {
                Text("\(number)")
                    .font(LTFont.soraFixed(22 * u))
                    // 橙色圆底是选中的一天，和单日页的周条一样；今天没被选中时只把数字变橙。
                    .foregroundStyle(isSelected ? LT.Color.onLight
                                     : (isToday ? LT.Color.accent : (colors.isEmpty ? LT.Color.chevron : LT.Color.text)))
                    .frame(width: 40 * u, height: 40 * u)
                    .background(Circle().fill(LT.Color.accent).opacity(isSelected ? 1 : 0))
                    .animation(LT.Motion.quick, value: isSelected)
                if !colors.isEmpty {
                    // 记录色条：当天每次翻译一段，最多六段。
                    HStack(spacing: 0) {
                        ForEach(Array(colors.prefix(6).enumerated()), id: \.offset) { _, color in
                            color.frame(maxWidth: .infinity)
                        }
                    }
                    .frame(width: 54 * u, height: 5 * u)
                    .clipShape(Capsule(style: .circular))
                }
            }
            .padding(.top, 8 * u)
            .frame(maxWidth: .infinity, alignment: .top)
            .frame(height: 76 * u, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(LTPressStyle())
        .accessibilityIdentifier("archive.date.\(number)")
        .accessibilityLabel(ArchiveData.spokenDay(date, isToday: isToday) + (colors.isEmpty ? "" : "，\(colors.count) 次翻译"))
        .accessibilityHint(isSelected ? "再点一次看这天的时间轴" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 月历下面只列选中那一天的记录，按时间先后；点别的日子就换成那天的（2026-12-26 Ralph 定）。
struct DayRecordList: View {
    /// nil：这个月一条记录都没有，今天也不在这个月，没有哪天可选。
    let day: Date?
    let entries: ArchiveIndex
    /// 云端还没拉下来时，代替「没有记录」。
    var note: String? = nil
    /// 自己选的哪天、翻到的哪个月：这个变了才震。云端同步过来、默认选中的那天跟着变，不震。
    var turns: [Date?] = []
    var open: (ArchiveRoute) -> Void
    @Environment(\.archiveUnit) private var u

    var body: some View {
        let shown = day.map(entries.on) ?? []
        // 叠着放：换日时旧的淡出、新的淡入，不会上下排成两份。
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                if shown.isEmpty {
                    Text(note ?? (day == nil ? "这个月没有翻译记录" : "这天没有记录"))
                        .font(LTFont.han(17 * u))
                        .foregroundStyle(LT.Color.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 26 * u)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40 * u)
                }
                ForEach(shown) { entry in
                    Button { TapGuard.tap { open(.record(entry.id)) } } label: { ArchiveRecordRow(entry: entry) }
                        .buttonStyle(LTPressStyle())
                        .accessibilityLabel(entry.listTitle)
                        .accessibilityValue(entry.spoken("\(ArchiveData.monthDay(entry.start)) \(ArchiveData.time(entry.start))，\(entry.minutes) 分钟"))
                        .accessibilityIdentifier("archive.record")
                        .edgeBlurred()
                }
            }
            .id(day)
            .transition(.opacity)
        }
        .animation(LT.Motion.quick, value: day)
        .feel(.dial, trigger: turns)
    }
}

/// 记录条（画板第 26 条，2026-12-28 换上；原来是 20:1411）：色条、模式图标（画板 MonthKind）、标题、右上角开始时间，
/// 下面时长 | 语言标签，最底一条线。月历下面、历史列表、搜索结果共用。
struct ArchiveRecordRow: View {
    let entry: ArchiveEntry
    /// 搜索结果里，标题下面带出命中的那一句（画板 SearchLine）：多一行 25，行距 4，整条高 29。
    var hit: HistorySearchHit? = nil
    /// 正在录的这一条：时长换成「进行中」。
    var isLive = false
    @Environment(\.archiveUnit) private var u

    var body: some View {
        HStack(alignment: .top, spacing: 13.5 * u) {
            Capsule(style: .circular).fill(entry.color).frame(width: 4.75 * u, height: (hit == nil ? 54 : 83) * u)
            VStack(alignment: .leading, spacing: 4 * u) {
                HStack(spacing: 9 * u) {
                    if entry.kind != .synced {
                        ModeIcon(isFaceToFace: entry.kind == .faceToFace).frame(width: 24 * u, height: 24 * u)
                    }
                    Text(entry.listTitle)
                        .font(LTFont.hanFixed(21 * u, .medium))
                        .tracking(-0.2)
                        .foregroundStyle(LT.Color.text)
                        .lineLimit(1)
                    Spacer(minLength: 8 * u)
                    Text(ArchiveData.time(entry.start))
                        .font(LTFont.soraFixed(21 * u))
                        .foregroundStyle(LT.Color.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .offset(y: 1)
                }
                .frame(height: 30.5 * u)
                if let hit {
                    (Text(verbatim: hit.before) + Text(verbatim: hit.match).foregroundStyle(LT.Color.accent) + Text(verbatim: hit.after))
                        .font(LTFont.hanFixed(17 * u, .medium))
                        .foregroundStyle(LT.Color.archiveSecondary)
                        .lineLimit(1)
                        .frame(height: 25 * u)
                }
                HStack(spacing: 10 * u) {
                    if isLive {
                        Text("进行中").font(LTFont.hanFixed(13 * u, .medium)).foregroundStyle(LT.Color.accent)
                    } else {
                        HStack(spacing: 0) {
                            Text("\(entry.minutes)").font(LTFont.soraFixed(13 * u, .semibold)).tracking(0.5)
                            Text(" 分钟").font(LTFont.hanFixed(13 * u, .medium))
                        }
                        .foregroundStyle(LT.Color.archiveSecondary)
                    }
                    Rectangle().fill(LT.Color.disabled).frame(width: 1.5, height: 13 * u)
                    HStack(spacing: 6 * u) {
                        ForEach(entry.codes.prefix(3), id: \.self) { ArchiveLanguageTag(code: $0) }
                    }
                }
                .frame(height: 24 * u)
            }
            .offset(y: -2.2 * u)
        }
        .padding(.top, 15.4 * u)
        .padding(.horizontal, 27 * u)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: (hit == nil ? 85 : 114) * u, alignment: .top)
        .overlay(alignment: .bottom) { LT.Color.hairline.frame(height: 1).padding(.horizontal, 16.25 * u) }
        .contentShape(Rectangle())
    }
}

// MARK: - 单日详情（21:17104）

struct ArchiveDayView: View {
    @ObservedObject var store: HistoryStore
    let initialDay: Date
    /// 正在看哪天，换一天说一次。
    var onShow: (Date) -> Void
    var onBack: () -> Void
    var open: (ArchiveRoute) -> Void

    @State private var shownDay: Date?
    /// 换日的动画和拖动，和用量页同一套（`statsSlide`：跟手、松手后新内容从一侧滑进来并淡入）。
    @State private var turn = StatsPageTurn()
    /// 周条只在换周时滑。
    @State private var weekTurn = StatsPageTurn()
    @State private var dragOffset: CGFloat = 0
    @Environment(\.archiveUnit) private var u
    private var calendar: Calendar { ArchiveData.calendar }

    var body: some View {
        let day = calendar.startOfDay(for: shownDay ?? initialDay)
        let entries = store.archive.on(day)
        VStack(spacing: 0) {
            ArchiveTopBar(backAccessibility: "返回月历", backId: "archive.day.back", onBack: onBack) {
                ArchiveListKeys(open: open)
                ArchivePeriodCapsule(text: "\(calendar.component(.month, from: day))月",
                                     accessibility: "\(calendar.component(.month, from: day))月", hint: "回到月历",
                                     id: "archive.day.month", action: onBack)
            }
            WeekStrip(day: day, today: store.now, turn: weekTurn) { picked in go(to: picked, from: day) }
            ProjectText.mixed(ArchiveData.fullDate(day), size: 19 * u, han: .medium)
                .tracking(-0.1)
                .foregroundStyle(LT.Color.title)
                .contentTransition(.opacity)
                .animation(LT.Motion.quick, value: day)
                .padding(.top, 15 * u)
                .padding(.bottom, 12 * u)
                .accessibilityAddTraits(.isHeader)
                .accessibilityAction(named: "前一天") { step(-1, from: day) }
                .accessibilityAction(named: "后一天") { step(1, from: day) }
            HStack(spacing: 11.5 * u) {
                Text("全天")
                    .font(LTFont.hanFixed(13 * u, .medium))
                    .foregroundStyle(LT.Color.secondary)
                    .frame(width: 61 * u, alignment: .trailing)
                HStack(spacing: 8 * u) {
                    FigmaIcon.clock(color: LT.Color.accentLight).frame(width: 16 * u, height: 16 * u)
                    Text("共 \(entries.count) 次翻译")
                        .font(LTFont.hanFixed(13 * u, .bold))
                        .foregroundStyle(LT.Color.accentLight)
                        .contentTransition(.opacity)
                        .animation(LT.Motion.quick, value: entries.count)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 12 * u)
                .frame(height: 26 * u)
                .background(Capsule(style: .circular).fill(LT.Color.accent.opacity(0.15)))
            }
            .padding(.trailing, 10.5 * u)
            .padding(.bottom, 10 * u)
            Rectangle().fill(LT.Color.hairline).frame(height: 1)
            // 日程区左右滑换日（2026-12-16 Ralph 要求，参照系统日历）；动效和用量页一样。
            ArchiveDayPage(day: day, entries: entries, open: open, dragOffset: $dragOffset) { step($0, from: day) }
                .id(day)
                .statsSlide(trigger: turn.n, direction: turn.dir, drag: dragOffset)
                .clipped()
                .overlay(alignment: .bottom) { ArchiveBottomFade() }
                .accessibilityIdentifier("archive.day.pages")
        }
        .background(LT.Color.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func step(_ days: Int, from day: Date) {
        if let target = calendar.date(byAdding: .day, value: days, to: day) { go(to: target, from: day) }
    }

    /// 换到另一天：往前（更早）的新内容从左边进来，往后的从右边进来。
    private func go(to target: Date, from day: Date) {
        let target = calendar.startOfDay(for: target)
        guard target != day else { return }
        let direction = target < day ? 1 : -1
        turn.bump(direction)
        if !calendar.isDate(target, equalTo: day, toGranularity: .weekOfYear) { weekTurn.bump(direction) }
        shownDay = target
        onShow(target)
    }
}

/// 单日详情的日程：当天的时间轴，竖向滚动；出现时滚到第一次翻译的前一小时，没有记录时停在 8 时。
private struct ArchiveDayPage: View {
    let day: Date
    let entries: [ArchiveEntry]
    var open: (ArchiveRoute) -> Void
    /// 左右滑换日（2026-12-16 Ralph 要求，参照系统日历）；动效和用量页一样。
    @Binding var dragOffset: CGFloat
    var onTurn: (Int) -> Void
    /// 这次触摸已经认成左右滑：松手时日程块上的按钮也会收到一下点击（SwiftUI 的按钮手势和窗口上的
    /// 横向拖动同时识别，取消触摸也拦不住，CI 49768158618 / 49771627130 滑完都打开了记录），这时不开记录。
    @State private var swiping = false
    /// 只在第一次进来时滚到有记录的钟点，看完一条回来还停在原处。
    @State private var hasShown = false
    @Environment(\.archiveUnit) private var u

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                ArchiveTimeline(day: day, entries: entries, hours: 0...23, width: 532 * u,
                                showsNow: ArchiveData.calendar.isDateInToday(day)) { id in
                    PageSwipeTrace.note(swiping ? "tap blocked" : "tap open")
                    if !swiping { TapGuard.tap { open(.record(id)) } }
                }
                    .padding(.top, 3 * u)
                    .padding(.bottom, 120 * u)
                    .pageSwipe(offset: swipeOffset, onTurn: onTurn)
            }
            .scrollIndicators(.hidden)
            .onAppear {
                guard !hasShown else { return }
                hasShown = true
                let hour = entries.first.map { ArchiveData.calendar.component(.hour, from: $0.start) - 1 } ?? 8
                proxy.scrollTo("hour-\(min(max(hour, 0), 23))", anchor: .top)
            }
        }
    }
}

private extension ArchiveDayPage {
    /// 跟手位移照旧交给外面；动起来就记下「在滑」，松手（位移归 0）后稍等再清掉，
    /// 让同一次松手里迟到的点击也被拦下。
    var swipeOffset: Binding<CGFloat> {
        Binding(get: { dragOffset }, set: { value in
            if value != 0 {
                swiping = true
            } else if swiping {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { swiping = false }
            }
            dragOffset = value
        })
    }
}

/// 周条：一行星期、一行日期（44 圆），选中的那天橙底。左右滑换周。
private struct WeekStrip: View {
    let day: Date
    let today: Date
    var turn: StatsPageTurn
    var pick: (Date) -> Void
    @State private var dragOffset: CGFloat = 0
    /// 刚滑过：松手时手指底下的那一天不算点。
    @State private var swipedAt = Date.distantPast
    @GestureState private var isDragging = false
    @Namespace private var circle
    @Environment(\.archiveUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let calendar = ArchiveData.calendar
        let monday = calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        let week = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
        VStack(spacing: 5 * u) {
            HStack(spacing: 0) {
                ForEach(Array(["一", "二", "三", "四", "五", "六", "日"].enumerated()), id: \.offset) { index, name in
                    Text(name)
                        .font(LTFont.hanFixed(13 * u, .bold))
                        .foregroundStyle(index >= 5 ? LT.Color.chevron : LT.Color.title)
                        .frame(maxWidth: .infinity)
                        .frame(height: 20 * u)
                }
            }
            .accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(week, id: \.self) { date in
                    let selected = calendar.isDate(date, inSameDayAs: day)
                    Button {
                        guard Date().timeIntervalSince(swipedAt) > 0.3 else { return }
                        TapGuard.tap { pick(date) }
                    } label: {
                        Text("\(calendar.component(.day, from: date))")
                            .font(LTFont.soraFixed(22 * u))
                            .foregroundStyle(selected ? LT.Color.onLight
                                             : (ArchiveData.isWeekend(date) ? LT.Color.chevron : LT.Color.title))
                            .frame(width: 44 * u, height: 44 * u)
                            .background {
                                if selected { Circle().fill(LT.Color.accent).matchedGeometryEffect(id: monday, in: circle) }
                            }
                            .frame(maxWidth: .infinity)
                            // 圆只有 32.5pt 高，上下各让出一点，能点的地方够 44。
                            .padding(.vertical, max(0, 22 - 22 * u))
                            .contentShape(Rectangle())
                            .padding(.vertical, -max(0, 22 - 22 * u))
                    }
                    .buttonStyle(LTPressStyle())
                    .accessibilityLabel(ArchiveData.spokenDay(date, isToday: calendar.isDate(date, inSameDayAs: today)))
                    .accessibilityIdentifier("archive.week.\(calendar.component(.day, from: date))")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            // 同一周里换一天，橙圆滑过去。
            .animation(LT.Motion.settle(reduceMotion, 0.3), value: day)
            // 只在换周时滑（同一周里点别的日子，日期行不动）。
            .id(monday)
            .statsSlide(trigger: turn.n, direction: turn.dir, drag: dragOffset)
            Rectangle().fill(LT.Color.hairline).frame(height: 1)
        }
        .padding(.top, 22 * u)
        .padding(.bottom, 14 * u)
        .contentShape(Rectangle())
        .onChange(of: isDragging) { _, isDragging in
            guard !isDragging else { return }
            // 滑到一半被系统打断，等不到松手，日期行自己回来。
            Task {
                try? await Task.sleep(for: .seconds(0.08))
                if !self.isDragging, dragOffset != 0 { dragOffset = 0 }
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 12)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                // 贴着屏幕左边起手的是返回上一页。
                guard value.startLocation.x >= PageSwipeEdge.width, StatsSwipe.isHorizontal(value) else { return }
                dragOffset = StatsSwipe.offset(value.translation.width, blocked: false)
                swipedAt = Date()
            }
            .onEnded { value in
                let moved = dragOffset != 0
                dragOffset = 0
                guard moved, abs(value.translation.width) > 40 else { return }
                if let next = calendar.date(byAdding: .day, value: value.translation.width < 0 ? 7 : -7, to: day) { pick(next) }
            })
    }
}

/// 时间轴（单日详情 34:17853 / 记录详情里的小时间轴）：每小时 64 高，刻度线在时刻文字中线上；
/// 日程块从 x=76 到右边留 22，同时段的分栏，间隔 3。
struct ArchiveTimeline: View {
    let day: Date
    let entries: [ArchiveEntry]
    let hours: ClosedRange<Int>
    let width: CGFloat
    /// 刻度线右端离边多远（532 画板的单位）。
    var ruleInset: CGFloat = 0
    var showsNow = false
    var onOpen: ((String) -> Void)? = nil
    @Environment(\.archiveUnit) private var u

    /// 界面测试用 `-LTNow 23:40`：不管看的是哪天，「现在」线画在那天的这个钟点。
    private var givenNow: Date? {
        #if DEBUG
        let parts = Self.givenTime
        if parts.count == 2 { return ArchiveData.calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day) }
        #endif
        return nil
    }
    #if DEBUG
    private static let givenTime = (UserDefaults.standard.string(forKey: "LTNow") ?? "").split(separator: ":").compactMap { Int($0) }
    #endif

    private var hourHeight: CGFloat { 64 * u }
    /// 最后一条线那一行：日程块再短也有 47 高，伸到线下面的，这一行跟着长，块不掉到外面去。
    private var lastRow: CGFloat {
        let bottom = placed.map { $0.top + $0.height }.max() ?? 0
        // 23 点以后，「现在」那条线也在最后一条刻度下面。
        let now = showsNow || givenNow != nil ? y(givenNow ?? Date()) + 12 * u : 0
        return max(20 * u, max(bottom, now) + 10 * u - CGFloat(hours.count - 1) * hourHeight)
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(hours), id: \.self) { hour in
                HourRow(hour: hour, trailing: ruleInset * u)
                    .frame(height: hour == hours.upperBound ? lastRow : hourHeight, alignment: .top)
                    .id("hour-\(hour)")
            }
        }
        .frame(width: width)
        .overlay(alignment: .topLeading) {
            // 显式左上对齐的 ZStack：overlay 里直接放 ForEach，各块之间是居中对齐的，
            // 小块会被挪到最大那块的中间（上午的块下移约 11pt、并排的分栏右移，2026-12-16 CI 截图）。
            ZStack(alignment: .topLeading) {
                ForEach(placed, id: \.entry.id) { item in
                    let columnWidth = (width - 98 * u - CGFloat(item.columns - 1) * 3 * u) / CGFloat(item.columns)
                    EventBlock(entry: item.entry, onOpen: onOpen)
                        .frame(width: columnWidth, height: item.height)
                        .offset(x: 76 * u + CGFloat(item.column) * (columnWidth + 3 * u), y: item.top + 10 * u)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if showsNow || givenNow != nil {
                TimelineView(.everyMinute) { context in nowLine(givenNow ?? context.date) }
            }
        }
    }

    private struct Placed {
        let entry: ArchiveEntry
        let column: Int
        let columns: Int
        let top: CGFloat
        let height: CGFloat
    }

    /// 一天里的分钟数 → 轴上的 y（相对第一条刻度线）。
    private func y(_ date: Date) -> CGFloat {
        let calendar = ArchiveData.calendar
        let start = calendar.startOfDay(for: day)
        let minutes: Double
        if date <= start {
            minutes = 0
        } else if !calendar.isDate(date, inSameDayAs: start) {
            minutes = 24 * 60
        } else {
            // 按钟点算，不按过了多久：换夏令时那天两者差一小时。
            let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
            minutes = Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) + Double(parts.second ?? 0) / 60
        }
        return CGFloat(minutes / 60 - Double(hours.lowerBound)) * hourHeight
    }

    private var placed: [Placed] {
        let items = entries.map { entry -> (ArchiveEntry, CGFloat, CGFloat) in
            let top = y(entry.start)
            return (entry, top, max(47 * u, y(entry.end) - top - 3.5 * u))
        }.sorted { $0.1 < $1.1 }
        var result: [Placed] = []
        var cluster: [(Int, ArchiveEntry, CGFloat, CGFloat)] = []
        var columnBottoms: [CGFloat] = []
        var clusterBottom = -CGFloat.infinity
        func flush() {
            let count = max(columnBottoms.count, 1)
            for item in cluster {
                result.append(Placed(entry: item.1, column: item.0, columns: count, top: item.2, height: item.3))
            }
            cluster = []
            columnBottoms = []
        }
        for (entry, top, height) in items {
            if top >= clusterBottom { flush() }
            let column = columnBottoms.firstIndex { $0 <= top } ?? columnBottoms.count
            if column == columnBottoms.count { columnBottoms.append(top + height) } else { columnBottoms[column] = top + height }
            cluster.append((column, entry, top, height))
            clusterBottom = max(clusterBottom, top + height)
        }
        flush()
        return result
    }

    @ViewBuilder private func nowLine(_ now: Date) -> some View {
        let lineY = y(now) + 10 * u, isLastHour = hours.upperBound == 23
        // 整天的轴画到 24 点；记录详情里的小时间轴只到最后一条刻度。
        if lineY >= 0, lineY <= CGFloat(hours.count - (isLastHour ? 0 : 1)) * hourHeight + 20 * u {
            ZStack(alignment: .topLeading) {
                Rectangle().fill(LT.Color.accent)
                    .frame(width: width - 68 * u, height: 2)
                    .offset(x: 68 * u, y: lineY - 1)
                Text(ArchiveData.time(now))
                    .font(LTFont.soraFixed(13 * u, .semibold))
                    .tracking(0.5)
                    .foregroundStyle(LT.Color.onLight)
                    .frame(width: 55.5 * u, height: 22 * u)
                    .background(Capsule(style: .circular).fill(LT.Color.accent))
                    .offset(x: 12.5 * u, y: lineY - 11 * u)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// 时刻行（21:16481）：右对齐的「9 时」，后面一条刻度线；12 点写「中午」。
private struct HourRow: View {
    let hour: Int
    /// 刻度线右端离边多远：记录详情的卡片里和日程块右边对齐，整页的一直画到头。
    var trailing: CGFloat = 0
    @Environment(\.archiveUnit) private var u

    var body: some View {
        HStack(spacing: 11.5 * u) {
            Group {
                if hour == 12 {
                    Text("中午").font(LTFont.hanFixed(17 * u))
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 4 * u) {
                        Text("\(hour)").font(LTFont.soraFixed(15 * u, .semibold))
                        Text("时").font(LTFont.hanFixed(13 * u, .medium))
                    }
                }
            }
            .foregroundStyle(LT.Color.chevron)
            .frame(width: 61 * u, height: 20 * u, alignment: .trailing)
            Rectangle().fill(LT.Color.hairline).frame(height: 1).padding(.trailing, trailing)
        }
        .frame(height: 20 * u)
        .accessibilityHidden(true)
    }
}

/// 日程块（形状 / 日程块 25:2674）：项目色 40% 底、4 宽色条、标题和起止时间。
private struct EventBlock: View {
    let entry: ArchiveEntry
    var onOpen: ((String) -> Void)?
    @Environment(\.archiveUnit) private var u

    var body: some View {
        if let onOpen {
            Button { onOpen(entry.id) } label: { block }
                .buttonStyle(LTPressStyle())
                .accessibilityLabel(entry.listTitle)
                .accessibilityValue(entry.spoken(ArchiveData.range(entry)))
                .accessibilityIdentifier("archive.event.\(entry.id)")
        } else {
            block.accessibilityElement(children: .combine).accessibilityIdentifier("record.event")
        }
    }

    private var block: some View {
        ZStack(alignment: .topLeading) {
            entry.color.opacity(0.4)
            entry.color.frame(width: 4 * u).frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 1 * u) {
                HStack(spacing: 7 * u) {
                    if entry.kind != .synced {
                        ModeIcon(isFaceToFace: entry.kind == .faceToFace, color: LT.Color.title, lineWidth: 1.7)
                            .frame(width: 20 * u, height: 20 * u)
                    }
                    Text(entry.listTitle)
                        .font(LTFont.hanFixed(15 * u, .bold))
                        .foregroundStyle(LT.Color.title)
                }
                .frame(height: 20 * u)
                Text(ArchiveData.range(entry))
                    .font(LTFont.soraFixed(13 * u, .semibold))
                    .tracking(0.5)
                    .foregroundStyle(entry.color)
            }
            .lineLimit(1)
            .padding(.leading, 14 * u)
            .padding(.trailing, 6 * u)
            .padding(.top, 7 * u)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6 * u, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 6 * u, style: .continuous))
    }
}

// MARK: - 记录详情（20:3574，文字版）

struct ArchiveRecordView: View {
    @ObservedObject var store: HistoryStore
    let sessionId: String
    /// 返回键上写不写那天的日期。从菜单直接点开的，返回是菜单，只留箭头。
    var showsDay = true
    var onBack: () -> Void

    @State private var renaming = false
    @State private var titleDraft = ""
    @State private var titleError: String?
    @State private var confirmDelete = false
    /// 在这一页点了删除：退场的途中还画着它，不闪出「已删除」。在别处删掉的不算。
    @State private var leaving: HistorySessionRecord?
    @State private var moving = false
    /// 换一段才通知这里：播放时一秒变十次，跟着变的只有播放器那一块。
    @StateObject private var deck = RecordingDeck()
    @Environment(\.archiveKeyCenter) private var keyCenter
    @Environment(\.archiveUnit) private var u
    @Environment(\.archiveMicBusy) private var micBusy
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let transcriptId = "archive.record.transcript"

    var body: some View {
        if let session = store.library.session(sessionId) ?? leaving {
            let project = store.library.project(session.projectId)
            let entry = ArchiveData.entry(session, project: project)
            ScrollViewReader { scroll in
                ScrollView {
                    content(session, entry, project, scroll)
                        .padding(.horizontal, 22 * u)
                        .padding(.bottom, 120 * u)
                }
                .scrollIndicators(.hidden)
            }
            .overlay(alignment: .bottom) { ArchiveBottomFade() }
            .edgeHeader(.archive(u, keyCenter)) {
                ArchiveTopBar(backLabel: showsDay ? ArchiveData.monthDay(entry.start) : nil, backAccessibility: "返回",
                              backId: "archive.record.back", onBack: onBack) {
                    // 确认弹窗挂在「…」上：iOS 26 的气泡指着它挂的地方，挂在整页上会指到页面中间。
                    moreMenu(session)
                        .confirmationDialog("删除“\(entry.title)”？", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("删除会话", role: .destructive) {
                                leaving = session
                                store.delete(sessionId)
                                Feel.deleted()
                                onBack()
                            }
                        } message: {
                            Text(HistoryFormat.deletionNote(session))
                        }
                }
            }
            .background(LT.Color.page.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .alert("编辑标题", isPresented: $renaming) {
                TextField("会话标题", text: $titleDraft)
                Button("保存标题") { saveTitle() }
                Button("取消", role: .cancel) {}
            } message: {
                if let titleError { Text(titleError) }
            }
            .sheet(isPresented: $moving) { MoveToProjectSheet(store: store, sessionId: sessionId) }
            .onAppear { store.prepareAudio(sessionId) }
            // 刚停下的录音还在压，压好了再装进播放器。
            .onChange(of: session.recordings.map(\.fileName).filter { !store.processing.contains($0) }, initial: true) { _, ready in
                guard !deck.playback.isReady, let name = deck.current ?? ready.first else { return }
                deck.show(name, audio: store.audio(name))
            }
            .onDisappear { deck.stop() }
        } else {
            VStack(spacing: 0) {
                ArchiveTopBar(backAccessibility: "返回", backId: "archive.record.back", onBack: onBack) { EmptyView() }
                ContentUnavailableView("这条记录已删除", systemImage: "trash")
            }
            .background(LT.Color.page.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func moreMenu(_ session: HistorySessionRecord) -> some View {
        Menu {
            Button("编辑标题", systemImage: "pencil") {
                titleDraft = session.title ?? ""
                titleError = nil
                renaming = true
            }
            Button("移到项目", systemImage: "folder") { moving = true }
            ShareLink(item: HistoryExport.text(session)) { Label("分享会话", systemImage: "square.and.arrow.up") }
            Button(store.isRecording(sessionId) ? "正在录音，停下后再删" : "删除会话", systemImage: "trash", role: .destructive) {
                Feel.readyToDelete()
                confirmDelete = true
            }
            .disabled(store.isRecording(sessionId))
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 20 * u, weight: .semibold))
                .foregroundStyle(LT.Color.icon)
                .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
                .archiveKeyBackground(Circle())
                .contentShape(Circle())
        }
        .accessibilityLabel("更多")
        .accessibilityIdentifier("archive.more")
    }

    private func content(_ session: HistorySessionRecord, _ entry: ArchiveEntry, _ project: HistoryProject?,
                         _ scroll: ScrollViewProxy) -> some View {
        let calendar = ArchiveData.calendar
        let first = calendar.component(.hour, from: entry.start)
        // 23 点多的、跨过午夜的，画到 24 时这条线。
        let last = calendar.isDate(entry.end, inSameDayAs: entry.start) ? calendar.component(.hour, from: entry.end) : 23
        let takes = session.recordings
        // 隔天接着翻过的：写从哪天到哪天。
        let isLater = entry.end < session.endedAt
        let days = dayTitles(session.turns)
        return VStack(alignment: .leading, spacing: 0) {
            Text(entry.title)
                .font(LTFont.han(34 * u, .bold))
                .foregroundStyle(LT.Color.title)
                // 系统字体开到最大几档时两行放不下几个字，这一页要看得全。
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .edgeBlurred()
                .padding(.top, 24 * u)
                .accessibilityAddTraits(.isHeader)
            ProjectText.mixed(isLater ? "\(ArchiveData.monthDay(entry.start)) 至 \(RecordingTakesView.day(session.endedAt, now: store.now))"
                                : "\(ArchiveData.monthDay(entry.start)) \(ArchiveData.weekday(entry.start)) · \(ArchiveData.range(entry))",
                              size: 17 * u, scales: true)
                .foregroundStyle(LT.Color.secondary)
                .edgeBlurred()
                .padding(.top, 4.6 * u)
            if let project {
                // 项目标签（21:8964）：文件夹 + 项目名，胶囊底。
                HStack(spacing: 6 * u) {
                    ProjectFolderIcon(color: project.tint, size: 16 * u)
                    ProjectText.mixed(project.name, size: 13 * u, han: .medium, scales: true)
                        .foregroundStyle(LT.Color.archiveSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10 * u)
                .frame(minHeight: 29 * u)
                .background(Capsule(style: .circular).fill(LT.Color.pressed))
                .edgeBlurred()
                .padding(.top, 10 * u)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("项目：\(project.name)")
                .accessibilityIdentifier("archive.record.project")
            }
            HStack(spacing: 6 * u) {
                ForEach(entry.codes, id: \.self) { ArchiveLanguageTag(code: $0) }
                ProjectText.mixed("\(session.turns.count) 条记录", size: 13 * u, han: .medium, scales: true)
                    .foregroundStyle(LT.Color.secondary)
            }
            .edgeBlurred()
            .padding(.top, 12 * u)

            if takes.count > 1 { heading("录音").padding(.top, 32 * u) }
            if let first = takes.first {
                let name = deck.current ?? first.fileName
                RecordingPlayerView(playback: deck.playback, recordedSeconds: takes.first { $0.fileName == name }?.seconds ?? session.joined?.seconds ?? 0,
                                    audio: store.audio(name),
                                    title: entry.title, isEnabled: !micBusy,
                                    onTranscript: session.turns.isEmpty ? nil : {
                                        withAnimation(reduceMotion ? nil : .default) { scroll.scrollTo(Self.transcriptId, anchor: .top) }
                                    })
                    .edgeBlurred()
                    .padding(.top, (takes.count > 1 ? 20 : 40) * u)
            }
            if takes.count > 1 {
                RecordingTakesView(store: store, deck: deck, session: session, isEnabled: !micBusy)
                    .edgeBlurred()
                    .padding(.top, 24 * u)
            }

            ArchiveTimeline(day: calendar.startOfDay(for: entry.start), entries: [entry],
                            hours: max(first - 1, 0)...min(last + 1, 24), width: 488 * u, ruleInset: 22)
                .padding(.vertical, 18 * u)
                .background(RoundedRectangle(cornerRadius: CardRadius.archive(u), style: .continuous).fill(LT.Color.card))
                .edgeBlurred()
                .padding(.top, (takes.isEmpty ? 28 : 35) * u)

            if !session.turns.isEmpty {
                heading("翻译记录")
                    .padding(.top, 32 * u)
                    .padding(.bottom, 4 * u)
                    .id(Self.transcriptId)
            }
            // 几百句的对话，看到哪儿画到哪儿。
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(session.turns) { turn in
                    if let day = days[turn.id] { dayLine(day) }
                    VStack(alignment: .leading, spacing: 6 * u) {
                        ProjectText.mixed("\(ArchiveData.time(turn.completedAt)) · \(HistoryFormat.language(turn.sourceLanguage)) → \(HistoryFormat.language(turn.targetLanguage))",
                                          size: 13 * u, han: .medium, scales: true)
                            .foregroundStyle(LT.Color.secondary)
                            .accessibilityLabel("\(ArchiveData.time(turn.completedAt))，\(HistoryFormat.spokenPair(turn))")
                        Text(turn.sourceText)
                            .font(LTFont.han(17 * u))
                            .foregroundStyle(LT.Color.archiveSecondary)
                            .textSelection(.enabled)
                            .spoken(turn.sourceText, in: turn.sourceLanguage)
                        Text(turn.translatedText)
                            .font(LTFont.han(19 * u, .medium))
                            .foregroundStyle(LT.Color.text)
                            .textSelection(.enabled)
                            .spoken(turn.translatedText, in: turn.targetLanguage)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 14 * u)
                    .overlay(alignment: .bottom) { Rectangle().fill(LT.Color.hairline).frame(height: 1) }
                    .edgeBlurred()
                }
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(LTFont.han(19 * u, .medium))
            .foregroundStyle(LT.Color.title)
            .edgeBlurred()
            .accessibilityAddTraits(.isHeader)
    }

    /// 每天第一句上面写哪天：「12月28日」「今天 15:20」。
    private func dayTitles(_ turns: [HistoryTurnRecord]) -> [String: String] {
        let calendar = ArchiveData.calendar
        var titles: [String: String] = [:]
        var last: Date?
        for turn in turns where last.map({ !calendar.isDate($0, inSameDayAs: turn.completedAt) }) ?? true {
            last = turn.completedAt
            let isToday = calendar.isDate(turn.completedAt, inSameDayAs: store.now)
            titles[turn.id] = isToday ? RecordingTakesView.when(turn.completedAt, now: store.now) : ArchiveData.monthDay(turn.completedAt)
        }
        return titles
    }

    private func dayLine(_ text: String) -> some View {
        let p = u * 532 / 393
        let line = Rectangle().fill(Color(hex: 0x363635)).frame(height: 1)
        return HStack(spacing: 10 * p) {
            line
            ProjectText.mixed(text, size: 12.5 * p, scales: true).foregroundStyle(LT.Color.secondary).fixedSize()
            line
        }
        .padding(.top, 26 * p)
        .padding(.bottom, 4 * p)
        .edgeBlurred()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("archive.record.day")
    }

    private func saveTitle() {
        if let error = HistoryLibrary.titleError(titleDraft) {
            titleError = error
            DispatchQueue.main.async { renaming = true }
            return
        }
        store.rename(sessionId, to: titleDraft)
        Feel.saved()
    }
}

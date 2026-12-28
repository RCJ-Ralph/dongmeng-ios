import SwiftUI
import LiveTransCore

// 存档 · 月视图（Figma 20:1445）。一个月接一个月上下滚，停在整月；标题跟着换（2026-12-28 Ralph 定，参照苹果日历）。
// 停下来的样子和画板一样：大标题、星期行、日期格，下面是选中那天的记录，记录自己滚。

/// 月份编成一个数：年 × 12 + 月 − 1。
enum MonthKey {
    static func of(_ date: Date) -> Int {
        let parts = ArchiveData.calendar.dateComponents([.year, .month], from: date)
        return (parts.year ?? 0) * 12 + (parts.month ?? 1) - 1
    }

    static func start(_ key: Int) -> Date {
        ArchiveData.calendar.date(from: DateComponents(year: key / 12, month: key % 12 + 1, day: 1)) ?? Date()
    }

    /// 这个月占几行。
    static func rows(_ key: Int) -> Int { MonthTape.rows(key) }
}

/// 滚到了哪个月。只记着，不触发重画。
private final class Reel {
    var at: MonthReel
    /// 打开时先滚到位，在这之前量到的不算。
    var isPlaced = false
    /// 眼前露出来的是哪个月，到没到位都记。
    var seen: Int?
    /// 被年历或别的页盖着：没停稳的惯性不再带着标题走。
    var isHidden = false
    /// 正自己滚去的月份：系统半路上重新算停在哪时，只认这个月，不按速度多滑一个月。手指一按就作废。
    var goal: Int?
    /// 第几次自己滚。
    var turn = 0
    init(_ key: Int) { at = MonthReel(key) }
}

struct ArchiveMonthView: View {
    @ObservedObject var store: HistoryStore
    @Binding var shownMonth: Date?
    @Binding var pickedDay: Date?
    /// 年历正盖在上面：换月直接跳过去，不演。
    let isCovered: Bool
    /// 单日页、记录、列表这些推在上面：换月也直接跳过去。
    let isAway: Bool
    var onClose: () -> Void
    var open: (ArchiveRoute) -> Void

    /// 前后各一百年，每个月从哪里开始都算好。
    @State private var tape: MonthTape
    /// 滚到了哪个月：只画它前后几个月。
    @State private var here: Int
    @State private var reel: Reel
    /// 旁边的月画了几层。刚打开只画眼前这个月，进场走完再一层一层补，不让打开那一下卡住。
    @State private var reach = 0
    @State private var swipe = SwipeGuard()
    @State private var recordSwipe = SwipeGuard()
    @Environment(\.archiveKeyCenter) private var keyCenter
    @Environment(\.archiveUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let listTop = "archive.month.list"
    /// 滚动的目标：标题那个月的顶边。
    private static let mark = "archive.month.mark"

    init(store: HistoryStore, shownMonth: Binding<Date?>, pickedDay: Binding<Date?>, isCovered: Bool, isAway: Bool,
         onClose: @escaping () -> Void, open: @escaping (ArchiveRoute) -> Void) {
        self.store = store
        _shownMonth = shownMonth
        _pickedDay = pickedDay
        self.isCovered = isCovered
        self.isAway = isAway
        self.onClose = onClose
        self.open = open
        let key = MonthKey.of(shownMonth.wrappedValue ?? store.now)
        _tape = State(initialValue: MonthTape(first: MonthKey.of(store.now) - 1200, count: 2401))
        _here = State(initialValue: key)
        _reel = State(initialValue: Reel(key))
    }

    private var calendar: Calendar { ArchiveData.calendar }
    /// 一周一行：76 + 分隔线。
    private var rowHeight: CGFloat { 76 * u + 1 }
    /// 每个月后面写下个月「N月」的那一截。
    private var gap: CGFloat { 52 * u }

    var body: some View {
        let entries = store.archive
        // 进来是这个月、选中今天（2026-12-26 Ralph 定）。
        let month = shownMonth ?? ArchiveData.monthStart(store.now)
        let key = MonthKey.of(month), year = key / 12, number = key % 12 + 1
        let day = pickedDay.flatMap { calendar.isDate($0, equalTo: month, toGranularity: .month) ? $0 : nil }
            ?? ArchiveData.defaultDay(in: month, today: store.now, entries: entries.entries)
        VStack(alignment: .leading, spacing: 0) {
            ArchiveMonthTitle(month: number, top: 56)
                .padding(.leading, 26 * u)
                .padding(.bottom, 22 * u)
                .accessibilityIdentifier("archive.month")
                // verbatim：本地化字符串里插 Int 会加千位分隔符（读成「2,026年」）。
                .accessibilityLabel(Text(verbatim: "\(year)年\(number)月"))
                .accessibilityAddTraits(.isHeader)
                .accessibilityAction(named: "上个月") { go(to: key - 1) }
                .accessibilityAction(named: "下个月") { go(to: key + 1) }
            WeekdayRow()
            months(key, selected: day, entries: entries)
                // 滚动区自己一直是六行高，露出几行由外面裁：它的高度一变，系统会在半路上重新算停在哪，多滑过一个月。
                // 多出来的那截在记录底下，点不到。
                .frame(height: 6 * rowHeight)
                .frame(height: CGFloat(MonthKey.rows(key)) * rowHeight, alignment: .top)
                .clipped()
                // 左右滑照旧也换月。只认露出来的日期格：挂在里面那条长长的月份上，会一直盖到下面的记录。
                .pageSwipe(isOn: !isCovered, offset: swipe.watching(.constant(0))) { step in go(to: MonthKey.of(shownMonth ?? store.now) + step) }
                .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: MonthKey.rows(key))
            records(day, entries: entries)
        }
        .modifier(ZoomPart(kind: .month))
        .overlay(alignment: .bottom) { ArchiveBottomFade().modifier(ZoomPart(kind: .monthKeys)) }
        // 翻到别的月才有「今天」（画板 MonthBackToday），不用一个月一个月滑回来。
        .overlay(alignment: .bottomLeading) { todayKey(isAway: key != MonthKey.of(store.now)).modifier(ZoomPart(kind: .monthKeys)) }
        .edgeHeader(.archive(u, keyCenter)) {
            ArchiveTopBar(backAccessibility: "关闭存档", backId: "archive.close", onBack: onClose) {
                ArchiveListKeys(open: open)
                ArchivePeriodCapsule(text: "\(year)", accessibility: "\(year)年", hint: "查看全年", id: "archive.year") {
                    open(.year(year))
                }
            }
            .modifier(ZoomPart(kind: .monthKeys))
        }
    }

    // MARK: - 一个月接一个月

    private func months(_ current: Int, selected: Date?, entries: ArchiveIndex) -> some View {
        let tape = tape, row = rowHeight, gap = gap
        return ScrollViewReader { scroll in
            ScrollView {
                MonthColumn(height: tape.height(row: row, gap: gap)) {
                    // 要滚去哪都滚到这枚看不见的标记。不能直接滚到某一页：前后几页会增减，系统按第几页记目标，增减之后就指到隔壁月去了。
                    Color.clear
                        .frame(height: 1)
                        .id(Self.mark)
                        .layoutValue(key: MonthColumn.Top.self, value: tape.top(current, row: row, gap: gap))
                        .accessibilityHidden(true)
                    ForEach(tape.shown(here: here, going: current, reach: reach), id: \.self) { key in
                        page(key, isCurrent: key == current, selected: selected, entries: entries)
                            .layoutValue(key: MonthColumn.Top.self, value: tape.top(key, row: row, gap: gap))
                            // 别的月被裁掉了，旁白也不读；换月用标题上的操作。
                            .accessibilityHidden(key != current)
                    }
                }
                // 露出来的第三行是哪个月，就算滚到了哪个月。
                .onGeometryChange(for: Int.self) { proxy in
                    tape.month(at: 2 * row - proxy.frame(in: .scrollView).minY, row: row, gap: gap)
                } action: { arrive($0) }
            }
            .scrollTargetBehavior(MonthRest(tape: tape, row: row, gap: gap, reel: reel))
            .scrollIndicators(.hidden)
            // 从别的页回来也对一次：盖着的时候换过月，那时滚没滚不一定。
            .onAppear { place(scroll) }
            .modifier(MonthIdle(onTouch: { reel.goal = nil; reel.isPlaced = true }) { y in align(y, scroll) })
            // 跟着算出来的月份，不跟 `shownMonth`：一直开着过了月底，它前后都是空的，标题却已经换了月。
            .onChange(of: current) { _, _ in follow(scroll) }
            .onChange(of: isCovered || isAway) { _, isHidden in
                reel.isHidden = isHidden
                // 还在滑的马上停住，停在标题写的那个月。
                scroll.scrollTo(Self.mark, anchor: .top)
            }
            .task {
                while reach < 3 {
                    try? await Task.sleep(for: .milliseconds(reach == 0 ? 400 : 60))
                    guard !Task.isCancelled else { return }
                    if reach < 3 { reach += 1 }
                }
            }
        }
    }

    /// 日期格，后面跟着下个月的「N月」：停下来时它正好在外面，滚的时候分得清哪里换了月。
    private func page(_ key: Int, isCurrent: Bool, selected: Date?, entries: ArchiveIndex) -> some View {
        let next = MonthKey.start(key + 1)
        let column = (calendar.component(.weekday, from: next) - calendar.firstWeekday + 7) % 7
        return VStack(alignment: .leading, spacing: 0) {
            MonthGrid(month: MonthKey.start(key), today: store.now, selected: isCurrent ? selected : nil, entries: entries,
                      showsWeekdays: false, tag: isCurrent ? "" : "\(key / 12)-\(key % 12 + 1).",
                      open: { if swipe.allowsTap { open($0) } }) { if swipe.allowsTap { pick($0) } }
                .equatable()
            ProjectText.mixed("\((key + 1) % 12 + 1)月", size: 22 * u, han: .bold, sora: .semibold)
                .foregroundStyle(LT.Color.text)
                .lineLimit(1)
                .fixedSize()
                .frame(width: 76 * u)
                .padding(.leading, CGFloat(column) * 76 * u)
                .frame(height: gap, alignment: .bottom)
                .accessibilityHidden(true)
        }
        .frame(height: CGFloat(MonthKey.rows(key)) * rowHeight + gap, alignment: .top)
    }

    private func pick(_ day: Date) {
        pickedDay = day
        let month = ArchiveData.monthStart(day)
        if month != (shownMonth ?? ArchiveData.monthStart(store.now)) { shownMonth = month }
    }

    /// 手指滚到了这个月：标题、下面的记录跟着换。
    private func arrive(_ key: Int) {
        reel.seen = key
        guard reel.isPlaced else { return }
        if here != key {
            here = key
            reach = 3
            PageSwipeTrace.note("month \(key / 12)-\(key % 12 + 1)")
        }
        if reel.at.arrive(key, at: Date(), isHidden: reel.isHidden) { shownMonth = MonthKey.start(key) }
    }

    private func go(to key: Int) { shownMonth = MonthKey.start(key) }

    /// 刚打开、刚回来：直接停在标题写的那个月。滚完看一眼真到了没有，没到再滚，不让标题和格子对不上。
    private func place(_ scroll: ScrollViewProxy, tries: Int = 20) {
        let key = MonthKey.of(shownMonth ?? store.now)
        reel.isPlaced = false
        scroll.scrollTo(Self.mark, anchor: .top)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard !reel.isPlaced else { return }
            if reel.seen == key || tries == 0 { reel.isPlaced = true; return }
            PageSwipeTrace.note("late \(reel.seen.map(String.init) ?? "-")")
            place(scroll, tries: tries - 1)
        }
    }

    /// 别处换了月（今天、左右滑、年历里点的、时间轴里翻过去的）：滚过去。近的滚，远的、看不见的时候直接到。
    private func follow(_ scroll: ScrollViewProxy) {
        let key = MonthKey.of(shownMonth ?? store.now)
        guard key != reel.at.key else { return }
        let isNear = abs(key - reel.at.key) <= 6, isHidden = isCovered || isAway
        reel.at.jump(to: key, at: Date())
        reel.goal = key
        reel.turn += 1
        let turn = reel.turn
        // 半路上又被手指拖走的：路上经过的月份没算，到点按真正停的那个月再对一次。
        DispatchQueue.main.asyncAfter(deadline: .now() + MonthReel.jump + 0.05) {
            guard !reel.isHidden, reel.turn == turn else { return }
            if let real = reel.at.settle(at: Date()) {
                if reel.goal == key {
                    // 手指没再碰过，却没停在要去的月：标题不改，把格子送过去。
                    PageSwipeTrace.note("missed")
                    reel.at.jump(to: key, at: Date())
                    scroll.scrollTo(Self.mark, anchor: .top)
                } else {
                    shownMonth = MonthKey.start(real)
                }
            }
            // iOS 17 不告诉手指什么时候按下，到点就作废。
            if #unavailable(iOS 18.0) { reel.goal = nil }
        }
        if isHidden || !isNear || reduceMotion {
            if !isHidden { PageFade.cross() }
            scroll.scrollTo(Self.mark, anchor: .top)
        } else {
            withAnimation(.smooth(duration: 0.45)) { scroll.scrollTo(Self.mark, anchor: .top) }
        }
    }

    /// 滑着的时候手指按一下就松开，系统不会再算停在哪，可能停在两个月中间：补着滚到整月。
    private func align(_ y: CGFloat, _ scroll: ScrollViewProxy) {
        guard reel.isPlaced, !reel.isHidden else { return }
        let key = tape.month(at: y + 2 * rowHeight, row: rowHeight, gap: gap)
        guard abs(tape.top(key, row: rowHeight, gap: gap) - y) > 1 else { return }
        PageSwipeTrace.note("align")
        // 标题还没跟过来：换标题，格子跟着它滚。
        guard key == MonthKey.of(shownMonth ?? store.now) else { return go(to: key) }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { scroll.scrollTo(Self.mark, anchor: .top) }
    }

    // MARK: - 下面

    private func records(_ day: Date?, entries: ArchiveIndex) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                DayRecordList(day: day, entries: entries, note: store.cloudNote, turns: [pickedDay, shownMonth]) { route in
                    if recordSwipe.allowsTap { open(route) }
                }
                    .padding(.top, 11 * u)
                    .padding(.bottom, 120 * u)
                    .id(Self.listTop)
            }
            .scrollIndicators(.hidden)
            .onChange(of: day) { _, _ in proxy.scrollTo(Self.listTop, anchor: .top) }
        }
        // 记录上横着滑，松手还在同一行里，按钮会当成点了一下：认出是滑就不打开，也不翻月。
        .pageSwipe(isOn: !isCovered, offset: recordSwipe.watching(.constant(0))) { _ in }
        .modifier(ZoomPart(kind: .records))
    }

    private func todayKey(isAway: Bool) -> some View {
        ZStack {
            if isAway {
                ArchiveTodayKey(id: "archive.month.today") {
                    pickedDay = nil
                    shownMonth = ArchiveData.monthStart(store.now)
                }
                .accessibilityHint("回到这个月，选中今天")
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .animation(LT.Motion.appear, value: isAway)
    }
}

/// 几个月放在长条里各自的位置上；没画出来的月也占着地方。
private struct MonthColumn: Layout {
    struct Top: LayoutValueKey { static let defaultValue: CGFloat = 0 }

    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for page in subviews {
            page.place(at: CGPoint(x: bounds.minX, y: bounds.minY + page[Top.self]), anchor: .topLeading,
                       proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

/// 停下来了：告诉外面停在哪。自己滚过去停的不算。
private struct MonthIdle: ViewModifier {
    let onTouch: () -> Void
    let onIdle: (CGFloat) -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { old, phase, context in
                PageSwipeTrace.note("\(phase)")
                if phase == .tracking || phase == .interacting { onTouch() }
                if phase == .idle, old != .animating { onIdle(context.geometry.contentOffset.y + context.geometry.contentInsets.top) }
            }
        } else {
            content
        }
    }
}

/// 松手停在整月。
private struct MonthRest: ScrollTargetBehavior {
    let tape: MonthTape
    let row: CGFloat
    let gap: CGFloat
    let reel: Reel

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let asked = target.rect.minY
        target.rect.origin.y = reel.goal.map { tape.top($0, row: row, gap: gap) } ?? tape.rest(near: asked, row: row, gap: gap)
        #if DEBUG
        let key = tape.month(at: asked, row: row, gap: gap), from = tape.month(at: context.originalTarget.rect.minY, row: row, gap: gap)
        let text = "rest(\(key % 12 + 1)+\(Int(asked - tape.top(key, row: row, gap: gap))) from \(from % 12 + 1) v\(Int(context.velocity.dy)) goal \(reel.goal.map { "\($0 % 12 + 1)" } ?? "-"))"
        DispatchQueue.main.async { PageSwipeTrace.note(text) }
        #endif
    }
}

/// 星期行：31 高，下面一条线。
struct WeekdayRow: View {
    @Environment(\.archiveUnit) private var u

    var body: some View {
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
            Rectangle().fill(LT.Color.hairline).frame(height: 1)
        }
        // 每一天自己会读星期几。
        .accessibilityHidden(true)
    }
}

// MARK: - 年历和月历互相放大、缩小

/// 年历里点的那个月放大成整屏月历，旁边的月往外推、虚掉；返回时倒着缩回那一格（2026-12-28 Ralph 定，参照苹果日历）。
struct ArchiveZoom: Equatable {
    static let space = "archive.zoom"
    /// 迷你日期一格 21，月历一格 76。
    static let scale: CGFloat = 76 / 21
    static let motion = Animation.smooth(duration: 0.46)

    /// 0 是年历，1 是月历。
    var progress: CGFloat = 1
    /// 放大时原地不动的那一点。
    var center: CGPoint = .zero

    /// `days`：那一格迷你日期的左上角；`grid`：月历日期格的左上角。两边的数字正好叠上。
    static func center(days: CGPoint, grid: CGPoint, unit u: CGFloat) -> CGPoint {
        // 数字的中心：迷你的离格子顶 10.5，月历的 28。
        let end = CGPoint(x: grid.x, y: grid.y + (28 - 10.5 * scale) * u)
        return CGPoint(x: (days.x * scale - end.x) / (scale - 1), y: (days.y * scale - end.y) / (scale - 1))
    }
}

private struct ArchiveZoomKey: EnvironmentKey { static let defaultValue = ArchiveZoom() }

extension EnvironmentValues {
    var archiveZoom: ArchiveZoom {
        get { self[ArchiveZoomKey.self] }
        set { self[ArchiveZoomKey.self] = newValue }
    }
}

/// 放大缩小时，这一块怎么变。
struct ZoomPart: ViewModifier {
    enum Kind { case year, yearKeys, month, monthKeys, records }

    let kind: Kind
    @Environment(\.archiveZoom) private var zoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.modifier(Moving(kind: kind, progress: zoom.progress, center: zoom.center, isCalm: reduceMotion))
    }

    private struct Moving: ViewModifier, Animatable {
        let kind: Kind
        var progress: CGFloat
        let center: CGPoint
        let isCalm: Bool

        var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        private static func ramp(_ value: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
            let x = max(0, min(1, (value - from) / (to - from)))
            return x * x * (3 - 2 * x)
        }

        func body(content: Content) -> some View {
            let p = max(0, min(1, progress)), opacity: Double
            var scale: CGFloat = 1, blur: CGFloat = 0
            switch kind {
            case .year:
                opacity = Double(1 - Self.ramp(p, 0.3, 0.75))
                if !isCalm { (scale, blur) = (pow(ArchiveZoom.scale, p), 5 * Self.ramp(p, 0.2, 0.8)) }
            case .yearKeys: opacity = Double(1 - Self.ramp(p, 0, 0.45))
            case .month:
                opacity = Double(Self.ramp(p, 0.25, 0.7))
                if !isCalm { scale = pow(ArchiveZoom.scale, p - 1) }
            case .monthKeys: opacity = Double(Self.ramp(p, 0.55, 1))
            case .records: opacity = Double(Self.ramp(p, 0.5, 1))
            }
            let center = center
            return content.visualEffect { [scale, blur, opacity] view, proxy in
                let frame = proxy.frame(in: .named(ArchiveZoom.space))
                let anchor = UnitPoint(x: (center.x - frame.minX) / max(1, frame.width), y: (center.y - frame.minY) / max(1, frame.height))
                return view.scaleEffect(scale, anchor: anchor).blur(radius: blur).opacity(opacity)
            }
        }
    }
}

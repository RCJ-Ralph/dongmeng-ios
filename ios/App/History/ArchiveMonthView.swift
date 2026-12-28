import SwiftUI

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
    static func rows(_ key: Int) -> Int {
        let calendar = ArchiveData.calendar, month = start(key)
        let days = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        return ((calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7 + days + 6) / 7
    }
}

struct ArchiveMonthView: View {
    @ObservedObject var store: HistoryStore
    @Binding var shownMonth: Date?
    @Binding var pickedDay: Date?
    /// 年历正盖在上面：换月直接跳过去，不演。
    let isCovered: Bool
    var onClose: () -> Void
    var open: (ArchiveRoute) -> Void

    /// 最上面是哪个月，滚动位置由它定。
    @State private var top: Int?
    @State private var reel: Reel
    @State private var swipe = SwipeGuard()
    @Environment(\.archiveKeyCenter) private var keyCenter
    @Environment(\.archiveUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 滚到了哪个月。只记着，不触发重画。
    private final class Reel {
        var at: MonthReel
        init(_ key: Int) { at = MonthReel(key) }
    }

    private static let listTop = "archive.month.list"

    init(store: HistoryStore, shownMonth: Binding<Date?>, pickedDay: Binding<Date?>, isCovered: Bool,
         onClose: @escaping () -> Void, open: @escaping (ArchiveRoute) -> Void) {
        self.store = store
        _shownMonth = shownMonth
        _pickedDay = pickedDay
        self.isCovered = isCovered
        self.onClose = onClose
        self.open = open
        let key = MonthKey.of(shownMonth.wrappedValue ?? store.now)
        _top = State(initialValue: key)
        _reel = State(initialValue: Reel(key))
    }

    private var calendar: Calendar { ArchiveData.calendar }
    /// 一周一行：76 + 分隔线。
    private var rowHeight: CGFloat { 76 * u + 1 }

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
                .frame(height: CGFloat(MonthKey.rows(key)) * rowHeight)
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
        .onChange(of: shownMonth) { _, _ in follow() }
    }

    // MARK: - 一个月接一个月

    private func months(_ current: Int, selected: Date?, entries: ArchiveIndex) -> some View {
        let now = MonthKey.of(store.now), probe = 2 * rowHeight
        return ScrollView {
            // 前后各一百年，用到才画。
            LazyVStack(spacing: 0) {
                ForEach((now - 1200)...(now + 1200), id: \.self) { key in
                    page(key, isCurrent: key == current, selected: selected, entries: entries)
                        .onGeometryChange(for: Bool.self) { proxy in
                            let frame = proxy.frame(in: .scrollView)
                            return frame.minY <= probe && frame.maxY > probe
                        } action: { isHere in
                            if isHere { arrive(key) }
                        }
                }
            }
            .scrollTargetLayout()
        }
        .scrollPosition(id: $top, anchor: .top)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .scrollIndicators(.hidden)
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
                .frame(height: 52 * u, alignment: .bottom)
                .accessibilityHidden(true)
        }
        .frame(height: CGFloat(MonthKey.rows(key)) * rowHeight + 52 * u, alignment: .top)
    }

    private func pick(_ day: Date) {
        pickedDay = day
        let month = ArchiveData.monthStart(day)
        if month != (shownMonth ?? ArchiveData.monthStart(store.now)) { shownMonth = month }
    }

    /// 手指滚到了这个月：标题、下面的记录跟着换。
    private func arrive(_ key: Int) {
        if reel.at.arrive(key, at: Date()) { shownMonth = MonthKey.start(key) }
    }

    private func go(to key: Int) { shownMonth = MonthKey.start(key) }

    /// 别处换了月（今天、左右滑、年历里点的、时间轴里翻过去的）：滚过去。近的滚，远的、看不见的时候直接到。
    private func follow() {
        let key = MonthKey.of(shownMonth ?? store.now)
        guard key != reel.at.key else { return }
        let isNear = abs(key - reel.at.key) <= 6
        reel.at.jump(to: key, at: Date())
        // 半路上又被手指拖走的：路上经过的月份没算，到点按真正停的那个月再对一次。
        DispatchQueue.main.asyncAfter(deadline: .now() + MonthReel.jump + 0.05) {
            if let real = reel.at.settle(at: Date()) { shownMonth = MonthKey.start(real) }
        }
        if isCovered || !isNear || reduceMotion {
            if !isCovered { PageFade.cross() }
            top = key
        } else {
            withAnimation(.smooth(duration: 0.45)) { top = key }
        }
    }

    // MARK: - 下面

    private func records(_ day: Date?, entries: ArchiveIndex) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                DayRecordList(day: day, entries: entries, note: store.cloudNote, turns: [pickedDay, shownMonth], open: open)
                    .padding(.top, 11 * u)
                    .padding(.bottom, 120 * u)
                    .id(Self.listTop)
            }
            .scrollIndicators(.hidden)
            .onChange(of: day) { _, _ in proxy.scrollTo(Self.listTop, anchor: .top) }
        }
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

import SwiftUI
import LiveTransCore

/// 用量统计（画布「C · 详细统计 · 周 / 日」，照屏幕使用时间）：顶部「周 | 日」，下面一行日期和左右箭头；
/// 「翻译用量」卡片里是一周柱状图（按语言对分色），「日」里再加这一天 24 小时的时段图；下面是常用语言列表，点一行进语言对详情。
struct UsageStatsPage: View {
    enum Mode: Hashable { case week, day }

    @ObservedObject var store: UsageStatsStore
    @State private var mode: Mode
    @State private var monday: Date
    @State private var selected: Date
    @State private var weekTurn = StatsPageTurn()
    @State private var hourTurn = StatsPageTurn()
    @State private var drag: (target: DragTarget, offset: CGFloat)?
    @State private var weekChartFrame: CGRect = .zero
    @State private var swipedAt = Date.distantPast
    @State private var last = LastShown<Scope>()
    @State private var isFaint = false
    /// 24 小时图最后真正显示过的那一天。
    @State private var lastDay = LastShown<Date>()
    @Environment(\.creditRate) private var rate
    @Environment(\.scenePhase) private var scenePhase

    enum DragTarget { case week, hour }

    /// 过了零点自己换过去的地方：到这里不震，手没碰过。
    @State private var followed = ""

    private static func place(_ mode: Mode, _ day: Date, _ monday: Date) -> String {
        "\(mode)-\(day.timeIntervalSince1970)-\(monday.timeIntervalSince1970)"
    }

    init(store: UsageStatsStore, mode: Mode = .week) {
        self.store = store
        _mode = State(initialValue: mode)
        _monday = State(initialValue: store.monday(of: store.today))
        _selected = State(initialValue: store.today)
    }

    private var calendar: Calendar { store.calendar }
    private var isDay: Bool { mode == .day }
    private var weekStart: Date { isDay ? store.monday(of: selected) : monday }
    private var week: UsageSlice? { store.weeks[weekStart]?.value }

    /// 正在看的范围。
    private struct Scope: Equatable {
        var isDay: Bool
        var weekStart: Date
        var selected: Date
    }

    private struct Moment: Equatable {
        var scope: Scope
        var state: LastShown<Scope>.State
    }

    private var moment: Moment {
        let state: LastShown<Scope>.State
        switch store.weeks[weekStart] {
        case .loaded: state = .ready
        case .failed: state = .failed
        default: state = .waiting
        }
        return Moment(scope: Scope(isDay: isDay, weekStart: weekStart, selected: selected), state: state)
    }

    private struct DayMoment: Equatable {
        /// nil：在看「周」。
        var day: Date?
        var state: LastShown<Date>.State
    }

    private var dayMoment: DayMoment {
        let state: LastShown<Date>.State
        switch store.dayHours[selected] {
        case .loaded: state = .ready
        case .failed: state = .failed
        default: state = .waiting
        }
        return DayMoment(day: isDay ? selected : nil, state: state)
    }

    var body: some View {
        // 画布「统计翻到没看过的一周」：还没取到就留着上一份，等久了变淡，到了只换数字。
        let moment = self.moment
        let figures = last.source(for: moment.scope, moment.state).flatMap(self.figures)
        let isStale = moment.state == .waiting && figures != nil
        StatsPage(title: "用量统计", hasPinnedRow: true) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                modePicker
                Section {
                    StatsHeader(title: "翻译用量", top: 20)
                    durationCard(figures, isLoading: moment.state == .waiting)
                    languages(figures?.rows ?? [], isStale: isStale)
                } header: {
                    dateRow
                }
            }
        }
        // 换周 / 换天 / 切周日时轻轻震一下（选择反馈）。
        .onChange(of: Self.place(mode, selected, monday)) { _, now in if now != followed { Hand.tick(.dial) } }
        .task(id: [weekStart, store.now]) { await store.loadWeek(weekStart) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { _ = store.renewIfOutdated() }
        }
        // 开着的时候过了零点、落地换了时区。
        .onReceive(PhoneZone.changes) { _ in _ = store.renewIfOutdated() }
        // 谁先发现换了日子都一样，这里跟到新的今天。
        .onChange(of: store.now) {
            let today = store.today, thisMonday = store.monday(of: today)
            followed = Self.place(mode, today, thisMonday)
            selected = today
            monday = thisMonday
        }
        .retriesWhenBack(store.weeks[weekStart]?.isFailed == true) { await store.loadWeek(weekStart) }
        .retriesWhenBack(isDay && store.dayHours[selected]?.isFailed == true) { await store.loadDay(selected) }
        .onChange(of: moment, initial: true) { last.see(moment.scope, moment.state) }
        .onChange(of: dayMoment, initial: true) { _, now in
            // 看「周」的时候没有 24 小时图，再进来不留更早那天的。
            if let day = now.day { lastDay.see(day, now.state) } else { lastDay = LastShown() }
        }
        .task(id: isStale) {
            if isStale {
                guard (try? await Task.sleep(for: .seconds(StatsMotion.faintAfter))) != nil, !Task.isCancelled else { return }
                withAnimation(LT.Motion.appear) { isFaint = true }
            } else if isFaint {
                withAnimation(LT.Motion.quick) { isFaint = false }
            }
        }
        .task(id: isDay ? [selected, store.now] : []) {
            if isDay { await store.loadDay(selected) }
        }
    }

    // MARK: - 范围

    private var modePicker: some View {
        ModePicker(mode: Binding(get: { mode }, set: { switchMode($0) }))
    }

    private func switchMode(_ next: Mode) {
        guard next != mode else { return }
        if next == .day {
            selected = min(store.today, store.day(monday, 6))
            hourTurn.bump(0)
        } else {
            monday = store.monday(of: selected)
        }
        mode = next
    }

    private var navTitle: String {
        if isDay {
            if selected == store.today { return "今天，" + StatsFormat.md(selected, calendar) }
            if selected == store.day(store.today, -1) { return "昨天，" + StatsFormat.md(selected, calendar) }
            return StatsFormat.ymd(selected, calendar, now: store.now) + " " + StatsFormat.weekdays[store.weekday(selected)]
        }
        let thisMonday = store.monday(of: store.today)
        if monday == thisMonday { return "本周" }
        if monday == store.day(thisMonday, -7) { return "上周" }
        let sunday = store.day(monday, 6)
        let sameYear = calendar.component(.year, from: monday) == calendar.component(.year, from: sunday)
        return StatsFormat.ymd(monday, calendar, now: store.now) + " – "
            + (sameYear ? StatsFormat.md(sunday, calendar) : StatsFormat.ymd(sunday, calendar, now: store.now))
    }

    private var noPrev: Bool { isDay ? store.day(selected, -1) < store.oldest : store.day(monday, -1) < store.oldest }
    private var noNext: Bool { isDay ? selected >= store.today : monday >= store.monday(of: store.today) }

    private func page(_ direction: Int) {
        if direction > 0 ? noPrev : noNext { return }
        if isDay {
            moveDay(store.day(selected, -direction), direction)
        } else {
            monday = store.day(monday, -7 * direction)
            weekTurn.bump(direction)
        }
        swipedAt = Date()
    }

    /// 「日」里换一天：时段图滑一下；跨了周，周图也换。
    private func moveDay(_ day: Date, _ direction: Int) {
        let changesWeek = store.monday(of: day) != store.monday(of: selected)
        selected = day
        hourTurn.bump(direction)
        if changesWeek { weekTurn.bump(direction) }
    }

    /// 「日」里滑周图：按周翻，停在同一个星期几，最远到今天。
    private func pageWeek(_ direction: Int) {
        let start = store.monday(of: selected)
        if direction > 0 ? store.day(start, -1) < store.oldest : store.day(start, 7) > store.today { return }
        let target = store.day(selected, -7 * direction)
        moveDay(min(store.today, max(store.oldest, target)), direction)
        swipedAt = Date()
    }

    private var dateRow: some View {
        DateRow(title: navTitle, prevLabel: isDay ? "前一天" : "上一周", nextLabel: isDay ? "后一天" : "下一周",
                canPrev: !noPrev, canNext: !noNext, prev: { page(1) }, next: { page(-1) })
    }

    // MARK: - 语言分色

    private struct Ranked {
        var pair: LangPair?
        var credits: Int
        var color: Color
    }

    /// 卡片和「常用语言」上的数字：取过的一周才有。
    private struct Figures {
        /// 日均，或者选中那天的用量。
        var credits: Int
        var average: Int
        /// 柱状图顶端刻度。
        var top: Int
        var change: (text: String, up: Bool)?
        var rows: [Ranked]
    }

    private func figures(_ scope: Scope) -> Figures? {
        guard let week = store.weeks[scope.weekStart]?.value else { return nil }
        let credits = week.days.map(rate.rounded)
        let total = credits.reduce(0, +)
        let elapsed = store.elapsed(scope.weekStart)
        let average = Int((Double(total) / Double(elapsed)).rounded())
        let index = store.weekday(scope.selected)
        return Figures(credits: scope.isDay ? (index < credits.count ? credits[index] : 0) : average, average: average,
                       top: Credits.weekTop(credits.max() ?? 0),
                       change: compare(week, scope, weekTotal: total, elapsed: elapsed), rows: ranked(week, scope))
    }

    /// 这个范围里的语言对（含「未记录」），按用量排；最多三个上色，连「未记录」超过 3 项时只给前两名上色。
    private func ranked(_ week: UsageSlice, _ scope: Scope) -> [Ranked] {
        // 周：这周已经过去的几天；日：选中的那天。下标对着 week.days。
        let index = store.weekday(scope.selected)
        let indices = scope.isDay ? (index < week.days.count ? [index] : []) : Array(week.days.indices)
        var rows = week.pairs.map { pair in
            Ranked(pair: pair.pair, credits: rate.rounded(indices.reduce(0) { $0 + pair.days[$1] }), color: StatsColor.other)
        }
        .filter { $0.credits > 0 }
        .sorted { $0.credits > $1.credits }
        let unknown = rate.rounded(indices.reduce(0) { $0 + week.unknown(day: $1) })
        let groups = rows.count + (unknown > 0 ? 1 : 0)
        let colored = groups > 3 ? 2 : 3
        for index in rows.indices where index < colored { rows[index].color = StatsColor.rank[index] }
        if unknown > 0 { rows.append(Ranked(pair: nil, credits: unknown, color: StatsColor.other)) }
        return rows
    }

    private func colorOf(_ pair: LangPair?, in rows: [Ranked]) -> Color {
        rows.first { $0.pair == pair }?.color ?? StatsColor.other
    }

    /// 某天按语言对叠起来的几段：最多的在最下面。
    private func segments(day index: Int, rows allRows: [Ranked]) -> [StatsSegment] {
        guard let week, index < week.days.count else { return [] }
        let order = week.pairs.map(\.pair).sorted { a, b in
            (allRows.firstIndex { $0.pair == a } ?? 99) < (allRows.firstIndex { $0.pair == b } ?? 99)
        }
        var parts = order.compactMap { pair -> StatsSegment? in
            guard let entry = week.pairs.first(where: { $0.pair == pair }) else { return nil }
            return StatsSegment(color: colorOf(pair, in: allRows), credits: rate.exact(entry.days[index]))
        }
        parts.append(StatsSegment(color: StatsColor.other, credits: rate.exact(week.unknown(day: index))))
        return parts
    }

    // MARK: - 翻译用量

    private func durationCard(_ figures: Figures?, isLoading: Bool) -> some View {
        let days = (0..<7).map { store.day(weekStart, $0) }
        let credits = days.indices.map { index -> Int in
            guard let week, index < week.days.count else { return 0 }
            return rate.rounded(week.days[index])
        }
        // 刻度先留旧的，柱子和平均线没取到就不画。
        let top = figures?.top ?? Credits.weekTop(0)
        let average = week == nil ? 0 : figures?.average ?? 0
        // 等过才到的一周：柱子从底下长出来；已经取过的跟着整块滑进来。
        let isLate = last.waited?.weekStart == weekStart
        // 周：每天按这周的排名分色；日：只有选中的那天按当天的排名分色，其他天灰色。
        let rows = figures?.rows ?? []
        let selectedIndex = store.weekday(selected)
        let bars: [[StatsSegment]] = days.indices.map { index in
            if days[index] > store.today || credits[index] == 0 { return [] }
            if isDay && index != selectedIndex { return [StatsSegment(color: StatsColor.gray, credits: Double(credits[index]))] }
            return segments(day: index, rows: rows)
        }
        let hasFailed = if case .failed = store.weeks[weekStart] { true } else { false }
        let labels = days.indices.map { index -> String in
            let day = days[index]
            let text = StatsFormat.md(day, calendar) + " " + StatsFormat.weekdays[index]
            if day > store.today { return text }
            if hasFailed { return text + "，没有取到" }
            return text + "，" + (isLoading ? "正在加载" : credits[index] > 0 ? Credits.text(credits[index]) : "没有使用")
        }
        return StatsCard(bottom: 13) {
            if isDay {
                StatsHeadline(label: navTitle, credits: figures?.credits, isLoading: isLoading, isFaint: isFaint)
            } else {
                StatsHeadline(label: "日均", credits: figures?.credits, isLoading: isLoading, isFaint: isFaint) {
                    HStack(spacing: 0) {
                        if let change = figures?.change {
                            CompareBadge(text: change.text, up: change.up).transition(.opacity)
                        }
                    }
                    .modifier(FadesWhenLate(isShown: figures?.change != nil, isLate: isLate))
                }
            }
            StatsGap(height: 12)
            StatsWeekChart(days: bars, future: days.map { $0 > store.today }, top: top, average: average,
                           averageColor: isDay ? LT.Color.value : StatsColor.green, highlight: isDay ? selectedIndex : nil,
                           labels: labels, growKey: "\(weekStart.timeIntervalSince1970)-\(week != nil)-\(weekTurn.n)",
                           grow: weekTurn.dir == 0 || isLate) { index in
                guard Date().timeIntervalSince(swipedAt) > 0.3 else { return }
                // 柱子变灰 / 日期变白带 0.24 秒过渡（画布 transition 220–240ms）。
                withAnimation(LT.Motion.appear) {
                    if !isDay { mode = .day }
                    if selected != days[index] || hourTurn.n == 0 { hourTurn.bump(0) }
                    selected = days[index]
                }
            }
            .statsSlide(trigger: weekTurn.n, direction: weekTurn.dir, drag: drag?.target == .week ? drag!.offset : 0)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("stats.weekChart")
            .background(GeometryReader { proxy in
                Color.clear.onAppear { weekChartFrame = proxy.frame(in: .named("statsCard")) }
            })
            if isDay {
                StatsGap(height: 32)
                hourChart(rows: week == nil ? [] : rows)
            }
            VStack(spacing: 0) {
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        StatsGap(height: 12)
                        Legend(rows: legendRows(rows))
                    }
                    .opacity(isFaint ? StatsMotion.faint : 1)
                    .accessibilityHidden(isLoading)
                    .transition(.opacity)
                }
            }
            .modifier(FadesWhenLate(isShown: !rows.isEmpty, isLate: isLate))
        }
        .coordinateSpace(.named("statsCard"))
        // 卡片在 StatsPage 的竖向 ScrollView 里，SwiftUI 的 DragGesture 会被滚动取消，用 UIKit 横向拖动（PageSwipe.swift）。
        .horizontalPan(onChanged: swipeChanged, onEnded: swipeEnded)
    }

    private func compare(_ week: UsageSlice, _ scope: Scope, weekTotal: Int, elapsed: Int) -> (text: String, up: Bool)? {
        guard !scope.isDay, weekTotal > 0, let previous = week.previousSeconds,
              store.day(scope.weekStart, -7) >= store.oldest else { return nil }
        let previousAverage = Double(rate.rounded(previous)) / 7
        guard previousAverage > 0 else { return nil }
        let pct = Int(((Double(weekTotal) / Double(elapsed) - previousAverage) / previousAverage * 100).rounded())
        guard abs(pct) >= 1 else { return nil }
        let lead = scope.weekStart == store.monday(of: store.today) ? "比上周" : "比前一周"
        return (lead + (pct > 0 ? "多 " : "少 ") + "\(abs(pct))%", pct > 0)
    }

    private func hourChart(rows: [Ranked]) -> some View {
        let load = store.dayHours[selected]
        let slice = load?.value
        let hasFailed = if case .failed = load { true } else { false }
        let hours: [[StatsSegment]] = (0..<24).map { hour in
            guard let slice else { return [] }
            let order = rows.compactMap(\.pair)
            var parts = order.compactMap { pair -> StatsSegment? in
                guard let entry = slice.pairs.first(where: { $0.pair == pair }) else { return nil }
                return StatsSegment(color: colorOf(pair, in: rows), credits: rate.exact(entry.hours[hour]))
            }
            // 当天排名以外的语言对（理论上没有）和「未记录」都算灰色。
            let known = slice.pairs.filter { entry in order.contains(entry.pair) }.reduce(0) { $0 + $1.hours[hour] }
            parts.append(StatsSegment(color: StatsColor.other, credits: rate.exact(max(0, slice.hours[hour] - known))))
            return parts
        }
        // 换天（2026-12-28 Ralph 定）：和翻周一样，新的那天没到就留着旧刻度，取不到不留。
        let top = hourTop(lastDay.source(for: selected, dayMoment.state))
        return StatsHourChart(hours: hours, top: top, axis: [StatsFormat.axis(top), StatsFormat.axis(top / 2), "0"],
                              barWidth: 8, inset: 2, growKey: "\(selected.timeIntervalSince1970)-\(slice != nil)-\(hourTurn.n)",
                              grow: hourTurn.dir == 0 || lastDay.waited == selected)
            .statsSlide(trigger: hourTurn.n, direction: hourTurn.dir, drag: drag?.target == .hour ? drag!.offset : 0)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("这一天各钟点的翻译用量")
            .accessibilityValue(slice == nil ? (hasFailed ? "没有取到" : "正在加载")
                                : StatsFormat.spokenHours(hours.map { Int($0.reduce(0) { $0 + $1.credits }.rounded()) }))
            .accessibilityIdentifier("stats.hourChart")
            #if DEBUG
            .overlay {
                // 界面测试读刻度用；平时没有。
                if PreviewWait.seconds("LTDayWait") > 0 {
                    Color.clear.allowsHitTesting(false).accessibilityElement()
                        .accessibilityLabel(StatsFormat.axis(top)).accessibilityIdentifier("stats.hourTop")
                }
            }
            #endif
    }

    /// 24 小时图顶端刻度：按 10 进，最少 10。
    private func hourTop(_ day: Date?) -> Int {
        guard let day, let slice = store.dayHours[day]?.value else { return 10 }
        let peak = slice.hours.indices.map { hour in max(slice.hours[hour], slice.pairs.reduce(0) { $0 + $1.hours[hour] }) }.max() ?? 0
        return Credits.hourTop(rate.exact(peak))
    }

    /// 图例三列：超过 3 项时前两名 + 「其他」（其余合计，灰色，标 +N）。
    private func legendRows(_ rows: [Ranked]) -> [Legend.Item] {
        func item(_ row: Ranked) -> Legend.Item {
            let kind: Legend.Kind
            if let pair = row.pair { kind = .pair(pair) } else { kind = .unknown }
            return Legend.Item(kind: kind, credits: row.credits, color: row.color)
        }
        guard rows.count > 3 else { return rows.map(item) }
        let rest = rows.dropFirst(2)
        let other = Legend.Item(kind: .other(rest.count), credits: rest.reduce(0) { $0 + $1.credits }, color: StatsColor.other)
        return rows.prefix(2).map(item) + [other]
    }

    /// 起点是卡片自己的坐标（和 statsCard 坐标系一样），用来分辨拖的是周图还是小时图。
    private func swipeChanged(start: CGPoint, dx: CGFloat) {
        let target: DragTarget = isDay && !weekChartFrame.contains(start) ? .hour : .week
        let monday = store.monday(of: selected)
        let blocked: Bool
        if target == .week && isDay {
            blocked = dx > 0 ? store.day(monday, -1) < store.oldest : store.day(monday, 7) > store.today
        } else {
            blocked = dx > 0 ? noPrev : noNext
        }
        drag = (target, StatsSwipe.offset(dx, blocked: blocked))
    }

    private func swipeEnded(dx: CGFloat) {
        let target = drag?.target
        drag = nil
        guard let target, abs(dx) > 40 else { return }
        let direction = dx > 0 ? 1 : -1
        if isDay && target == .week { pageWeek(direction) } else { page(direction) }
    }

    // MARK: - 常用语言

    /// 留着上一份的时候点不动：点进去是哪一周说不清。
    private func languages(_ rows: [Ranked], isStale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !rows.isEmpty {
                languageCard(rows, isStale: isStale).transition(.opacity)
            }
        }
        .modifier(FadesWhenLate(isShown: !rows.isEmpty, isLate: last.waited?.weekStart == weekStart))
    }

    private func languageCard(_ rows: [Ranked], isStale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            StatsHeader(title: "常用语言")
                .accessibilityValue(isStale ? "正在加载" : "")
            let top = max(1, rows.map(\.credits).max() ?? 1)
            StatsCard(top: 4, horizontal: 0, bottom: 4) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    let line = LanguageRow(pair: row.pair, credits: row.credits, top: top, divider: index < rows.count - 1)
                    if let pair = row.pair {
                        NavigationLink {
                            UsageLangDetailPage(store: store, pair: pair, mode: isDay ? .day : .week, monday: weekStart, day: selected)
                        } label: { line }
                        .buttonStyle(StatsPressStyle())
                        .disabled(isStale)
                        .accessibilityIdentifier("stats.lang.\(pair.source)-\(pair.target)")
                    } else {
                        line
                    }
                }
            }
            .opacity(isFaint ? StatsMotion.faint : 1)
            .accessibilityHidden(isStale)
        }
    }
}

// MARK: - 部件

/// 等过才到的一周里没有这一块：淡掉，不硬切。已经取过的一周照旧马上换。
private struct FadesWhenLate: ViewModifier {
    var isShown: Bool
    var isLate: Bool

    func body(content: Content) -> some View {
        content.transaction(value: isShown) { if isLate { $0.animation = LT.Motion.quick } }
    }
}

/// 「周 | 日」分段：灰色胶囊里一块浅灰的滑块，切换时滑块滑过去（同系统分段控件）。
private struct ModePicker: View {
    @Binding var mode: UsageStatsPage.Mode
    @Environment(\.settingsUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            item(.week, "周")
            item(.day, "日")
        }
        .padding(3 * u)
        .background(Capsule().fill(StatsColor.segment))
        .padding(.horizontal, 34 * u)
        .padding(.top, 16 * u)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("统计范围")
    }

    private func item(_ value: UsageStatsPage.Mode, _ label: String) -> some View {
        let on = mode == value
        return Button { withAnimation(reduceMotion ? LT.Motion.quick : StatsMotion.settle) { mode = value } } label: {
            Text(label)
                .font(LTFont.hanFixed(15 * u, on ? .bold : .regular))
                .foregroundStyle(LT.Color.text)
                .frame(maxWidth: .infinity)
                .frame(height: 28 * u)
                .background {
                    if on {
                        Capsule().fill(StatsColor.segmentOn)
                            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                            .matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
                // 画出来只有 28 高，上下各多点得到一截，凑够 44。
                .contentShape(Rectangle().scale(x: 1, y: 44 / 28))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(value == .week ? "stats.mode.week" : "stats.mode.day")
    }
}

/// 日期那一行：滚上去后钉在导航栏下面（分组的表头）。
private struct DateRow: View {
    var title: String
    var prevLabel: String
    var nextLabel: String
    var canPrev: Bool
    var canNext: Bool
    var prev: () -> Void
    var next: () -> Void
    @Environment(\.settingsUnit) private var u

    var body: some View {
        HStack(spacing: 0) {
            StatsArrow(back: true, enabled: canPrev, label: prevLabel, action: prev)
                .padding(.leading, -10 * u)
            Spacer(minLength: 4 * u)
            Text(title)
                .font(LTFont.hanFixed(17 * u, .bold))
                .foregroundStyle(LT.Color.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("stats.navTitle")
            Spacer(minLength: 4 * u)
            StatsArrow(back: false, enabled: canNext, label: nextLabel, action: next)
                .padding(.trailing, -10 * u)
        }
        .padding(.horizontal, 38 * u)
        .frame(height: 44 * u)
        .padding(.top, 10 * u)
        .background(LT.Color.page)
    }
}

private struct CompareBadge: View {
    var text: String
    var up: Bool
    @Environment(\.settingsUnit) private var u

    var body: some View {
        HStack(spacing: 5 * u) {
            ZStack {
                Circle().fill(LT.Color.value)
                Image(systemName: "arrow.down")
                    .font(.system(size: 9.5 * u, weight: .heavy))
                    .foregroundStyle(LT.Color.card)
            }
            .frame(width: 17 * u, height: 17 * u)
            .rotationEffect(.degrees(up ? 180 : 0))
            // 图标是「向下」转过来的，旁白只念后面的字：「多」「少」已经说了。
            .accessibilityHidden(true)
            Text(text)
                .font(LTFont.hanFixed(17 * u))
                .foregroundStyle(LT.Color.value)
                .lineLimit(1)
        }
        .fixedSize()
    }
}

/// 卡片底部的图例：三列都靠左，国旗 + 该颜色的用量。
private struct Legend: View {
    enum Kind {
        case pair(LangPair)
        case unknown
        case other(Int)
    }

    struct Item {
        var kind: Kind
        var credits: Int
        var color: Color
    }

    var rows: [Item]
    @Environment(\.settingsUnit) private var u

    var body: some View {
        HStack(alignment: .top, spacing: 14 * u) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 4 * u) {
                    mark(item.kind)
                    Text(Credits.text(item.credits))
                        .font(LTFont.hanFixed(17 * u))
                        .foregroundStyle(item.color)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(height: 22 * u)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(name(item.kind) + "，" + Credits.text(item.credits))
            }
            ForEach(rows.count..<3, id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
            }
        }
    }

    @ViewBuilder private func mark(_ kind: Kind) -> some View {
        switch kind {
        case .pair(let pair):
            StatsFlagPair(pair: pair, size: 22)
        case .unknown:
            StatsUnknownMark(size: 22)
        case .other(let count):
            Text("+\(count)")
                .font(LTFont.soraFixed(12 * u, .semibold))
                .foregroundStyle(StatsColor.otherText)
                .padding(.horizontal, 6 * u)
                .frame(minWidth: 22 * u, minHeight: 22 * u)
                .background(Capsule().fill(StatsColor.gray))
        }
    }

    private func name(_ kind: Kind) -> String {
        switch kind {
        case .pair(let pair): return pair.title
        case .unknown: return "未记录"
        case .other(let count): return "其他 \(count) 项"
        }
    }
}

/// 常用语言的一行：两个叠着的国旗、名称、灰色细条 + 用量、箭头。
private struct LanguageRow: View {
    var pair: LangPair?
    var credits: Int
    var top: Int
    var divider: Bool
    @Environment(\.settingsUnit) private var u

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if let pair {
                    StatsFlagPair(pair: pair, size: 24)
                } else {
                    StatsUnknownMark(size: 24).padding(.leading, 7 * u)
                }
            }
            .frame(width: 38 * u, height: 24 * u, alignment: .leading)
            .padding(.trailing, 10 * u)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(pair?.title ?? "未记录")
                        .font(LTFont.hanFixed(17 * u))
                        .foregroundStyle(pair == nil ? LT.Color.value : LT.Color.text)
                        .lineLimit(1)
                        .frame(height: 22 * u)
                    HStack(spacing: 8 * u) {
                        Capsule().fill(StatsColor.gray)
                            .frame(width: max(5, (150 * CGFloat(credits) / CGFloat(max(top, 1))).rounded()) * u, height: 5 * u)
                        Text(Credits.text(credits))
                            .font(LTFont.hanFixed(15 * u))
                            .foregroundStyle(LT.Color.value)
                            .lineLimit(1)
                    }
                    .frame(height: 20 * u)
                }
                Spacer(minLength: 8 * u)
                if pair != nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13 * u, weight: .semibold))
                        .foregroundStyle(StatsColor.chevron)
                        .accessibilityHidden(true)
                }
            }
            .frame(height: 56 * u)
            .overlay(alignment: .bottom) {
                if divider { LT.Color.divider.frame(height: 0.5) }
            }
            .padding(.trailing, 18 * u)
        }
        .padding(.leading, 18 * u)
        .frame(height: 56 * u)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

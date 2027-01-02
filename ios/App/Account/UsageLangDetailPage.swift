import SwiftUI
import LiveTransCore

/// 语言对详情（画布「C · 语言对详情 · 周 / 日」，同屏幕使用时间里点单个 App）。
/// 周：这个语言对一周的柱状图、日均、使用天数、翻译次数；「时段」写最常用的一小时，一条 24 小时的平滑曲线，
/// 下面按天列出每次会话的起止（最多 6 个）；点柱子只看那一天。
/// 日：那天的用量 + 24 小时柱状图，日均（那一周的）、翻译次数，下面只列那天的会话。
struct UsageLangDetailPage: View {
    @ObservedObject var store: UsageStatsStore
    let pair: LangPair
    let mode: UsageStatsPage.Mode
    @State private var monday: Date
    @State private var selected: Date?
    @State private var at: Date
    @State private var turn = StatsPageTurn()
    @State private var curveN = 0
    @State private var dragOffset: CGFloat = 0
    @State private var swipedAt = Date.distantPast
    /// 换时区自己换过去的地方：到这里不震，手没碰过。
    @State private var followed = ""
    @Environment(\.creditRate) private var rate

    private static let limit = 6

    init(store: UsageStatsStore, pair: LangPair, mode: UsageStatsPage.Mode, monday: Date, day: Date) {
        self.store = store
        self.pair = pair
        self.mode = mode
        _monday = State(initialValue: monday)
        _at = State(initialValue: day)
    }

    private var calendar: Calendar { store.calendar }
    private var isDay: Bool { mode == .day }
    private var weekStart: Date { isDay ? store.monday(of: at) : monday }
    private var days: [Date] { (0..<7).map { store.day(weekStart, $0) } }

    /// 这周每天这个语言对的用量；还没取到是 nil。
    private var perDay: [Int]? {
        guard let slice = store.weeks[weekStart]?.value else { return nil }
        let entry = slice.pairs.first { $0.pair == pair }
        return (0..<7).map { index in
            guard let entry, index < entry.days.count else { return 0 }
            return rate.rounded(entry.days[index])
        }
    }

    private var weekSessions: [UsageSessionItem]? { store.weekSessions(weekStart, pair) }

    /// 当前范围里的会话，新的在前。
    private var scoped: [UsageSessionItem] {
        let all = weekSessions ?? []
        if isDay { return all.filter { calendar.isDate($0.start, inSameDayAs: at) } }
        if let selected { return all.filter { calendar.isDate($0.start, inSameDayAs: selected) } }
        return all
    }

    var body: some View {
        StatsPage(title: pair.title) {
            VStack(alignment: .leading, spacing: 0) {
                StatsHeader(title: "翻译用量", top: 26)
                durationCard
                if !isDay || !scoped.isEmpty {
                    StatsHeader(title: "时段")
                    slotsCard
                }
                StatsHeader(title: "语言")
                StatsCard(top: 0) {
                    languageRow("源语言", pair.source, divider: true)
                    languageRow("目标语言", pair.target, divider: false)
                }
            }
        }
        .onChange(of: Self.place(monday, at, selected)) { _, now in if now != followed { Hand.tick(.dial) } }
        .onReceive(PhoneZone.changes) { _ in _ = store.renewIfOutdated() }
        .onChange(of: calendar.timeZone) { old, _ in stay(from: old) }
        .task(id: [weekStart, store.now]) {
            await store.loadWeek(weekStart)
            await store.loadSessions(week: weekStart, pair: pair)
        }
        .retriesWhenBack(store.weeks[weekStart]?.isFailed == true || store.sessions[UsageStatsStore.sessionsKey(weekStart, pair)]?.isFailed == true) {
            await store.loadWeek(weekStart)
            await store.loadSessions(week: weekStart, pair: pair)
        }
    }

    /// 换了时区，还看原来那一天、那一周；往西飞，那天还没到的话看今天。
    private func stay(from old: TimeZone) {
        let day = min(calendar.sameDay(as: at, in: old), store.today)
        let week = min(store.monday(of: calendar.sameDay(as: monday, in: old)), store.monday(of: store.today))
        let picked = selected.map { calendar.sameDay(as: $0, in: old) }.flatMap { $0 <= store.today ? $0 : nil }
        followed = Self.place(week, day, picked)
        at = day
        monday = week
        selected = picked
    }

    private static func place(_ monday: Date, _ day: Date, _ picked: Date?) -> String {
        "\(monday.timeIntervalSince1970)-\(day.timeIntervalSince1970)-\(picked?.timeIntervalSince1970 ?? 0)"
    }

    // MARK: - 名字

    private func dayName(_ day: Date) -> String {
        if day == store.today { return "今天" }
        if day == store.day(store.today, -1) { return "昨天" }
        return StatsFormat.md(day, calendar) + " " + StatsFormat.weekdays[store.weekday(day)]
    }

    private var weekName: String {
        let thisMonday = store.monday(of: store.today)
        if monday == thisMonday { return "本周" }
        if monday == store.day(thisMonday, -7) { return "上周" }
        return StatsFormat.ymd(monday, calendar, now: store.now) + " – " + StatsFormat.md(store.day(monday, 6), calendar)
    }

    // MARK: - 翻页

    private var noPrev: Bool { isDay ? store.day(at, -1) < store.oldest : store.day(monday, -1) < store.oldest }
    private var noNext: Bool { isDay ? at >= store.today : monday >= store.monday(of: store.today) }

    private func page(_ direction: Int) {
        if direction > 0 ? noPrev : noNext { return }
        if isDay {
            at = store.day(at, -direction)
        } else {
            monday = store.day(monday, -7 * direction)
            selected = nil
            curveN += 1
        }
        turn.bump(direction)
        swipedAt = Date()
    }

    // MARK: - 翻译用量

    private var durationCard: some View {
        let credits = perDay
        let elapsed = store.elapsed(weekStart)
        let values = credits ?? Array(repeating: 0, count: 7)
        let past = days.indices.filter { days[$0] <= store.today }
        let weekTotal = past.reduce(0) { $0 + values[$1] }
        let average = Int((Double(weekTotal) / Double(elapsed)).rounded())
        let activeDays = past.filter { values[$0] > 0 }.count
        let label = isDay ? dayName(at) : selected.map(dayName) ?? weekName + "合计"
        let shown: Int? = credits.map { values -> Int in
            if isDay { return values[store.weekday(at)] }
            if let selected { return values[store.weekday(selected)] }
            return weekTotal
        }
        let count = weekSessions.map { _ in scoped.count }
        var rows: [(String, String)] = [("日均", credits == nil ? "—" : Credits.text(average))]
        if !isDay && selected == nil { rows.append(("使用天数", credits == nil ? "—" : "\(activeDays) 天")) }
        rows.append(("翻译次数", count.map { "\($0) 次" } ?? "—"))
        return StatsCard {
            StatsHeadline(label: label, credits: shown)
                .accessibilityAction(named: isDay ? "前一天" : "上一周") { page(1) }
                .accessibilityAction(named: isDay ? "后一天" : "下一周") { page(-1) }
            StatsGap(height: 12)
            Group {
                if isDay { dayChart } else { weekChart(values: values, average: average, loaded: credits != nil) }
            }
            .statsSlide(trigger: turn.n, direction: turn.dir, drag: dragOffset)
            StatsGap(height: 14)
            LT.Color.divider.frame(height: 0.5)
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                StatsValueRow(label: row.0, value: row.1, divider: index < rows.count - 1)
            }
        }
        // 卡片在竖向 ScrollView 里，SwiftUI 的 DragGesture 会被滚动取消，用 UIKit 横向拖动（PageSwipe.swift）。
        .horizontalPan(
            onChanged: { _, dx in dragOffset = StatsSwipe.offset(dx, blocked: dx > 0 ? noPrev : noNext) },
            onEnded: { dx in
                dragOffset = 0
                guard abs(dx) > 40 else { return }
                page(dx > 0 ? 1 : -1)
            })
    }

    private func weekChart(values: [Int], average: Int, loaded: Bool) -> some View {
        let top = Credits.weekTop(values.max() ?? 0)
        let bars: [[StatsSegment]] = days.indices.map { index in
            guard days[index] <= store.today, values[index] > 0 else { return [] }
            let on = selected == nil || selected == days[index]
            return [StatsSegment(color: on ? StatsColor.blue : StatsColor.gray, credits: Double(values[index]))]
        }
        let labels = days.indices.map { index -> String in
            let day = days[index]
            return StatsFormat.md(day, calendar) + " " + StatsFormat.weekdays[index] + "，"
                + (day > store.today ? "还没到" : loaded ? Credits.text(values[index]) : Self.missing(store.weeks[weekStart]))
        }
        return StatsWeekChart(days: bars, future: days.map { $0 > store.today }, top: top, average: average,
                              averageColor: selected == nil ? StatsColor.green : LT.Color.value,
                              highlight: nil, labels: labels,
                              growKey: "\(monday.timeIntervalSince1970)-\(loaded)-\(turn.n)",
                              grow: turn.dir == 0) { index in
            guard Date().timeIntervalSince(swipedAt) > 0.3 else { return }
            withAnimation(LT.Motion.appear) { selected = selected == days[index] ? nil : days[index] }
            curveN += 1
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lang.weekChart")
    }

    /// 那一天 24 小时：会话跨钟点时按分钟拆到各个钟点。
    private var dayChart: some View {
        // 每个钟点翻译了多少秒。
        var perHour = Array(repeating: 0, count: 24)
        for session in scoped {
            let start = calendar.component(.hour, from: session.start) * 60 + calendar.component(.minute, from: session.start)
            let length = max(1, Int((Double(session.seconds) / 60).rounded()))
            // 说过了零点的都算在 23 点：那几分钟是第二天的，不能画回这一天的 0 点。
            for minute in start..<(start + length) { perHour[min(23, minute / 60)] += 60 }
        }
        let credits = perHour.map(rate.rounded)
        let top = Credits.languageHourTop(credits.max() ?? 0)
        return StatsHourChart(hours: credits.map { [StatsSegment(color: StatsColor.blue, credits: Double($0))] }, top: top,
                              axis: [StatsFormat.axis(top), StatsFormat.axis(top / 2), "0"], barWidth: 7, inset: (280 / 24 - 7) / 2,
                              growKey: "\(at.timeIntervalSince1970)-\(weekSessions != nil)-\(turn.n)",
                              grow: turn.dir == 0)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(dayName(at) + "每个钟点用" + pair.title + "翻译的用量")
            .accessibilityValue(weekSessions != nil ? StatsFormat.spokenHours(credits)
                                : Self.missing(store.sessions[UsageStatsStore.sessionsKey(weekStart, pair)]))
            .accessibilityIdentifier("lang.dayChart")
    }

    /// 数字还没到时旁白怎么说，不能念成「没有使用」。
    private static func missing<Value: Equatable>(_ load: AccountCenterModel.Load<Value>?) -> String {
        if case .failed = load { return "没有取到" }
        return "正在加载"
    }

    // MARK: - 时段

    private var slotsCard: some View {
        let sessions = scoped
        let shown = Array(sessions.prefix(Self.limit))
        let groups = Dictionary(grouping: shown) { calendar.startOfDay(for: $0.start) }
            .sorted { $0.key > $1.key }
        return StatsCard(top: isDay ? 4 : 19, bottom: 8) {
            if !isDay {
                SlotCurve(sessions: sessions, calendar: calendar, label: peakLabel(sessions), key: curveN,
                          loaded: weekSessions != nil)
                StatsGap(height: 8)
            }
            ForEach(Array(groups.enumerated()), id: \.offset) { groupIndex, group in
                if !isDay {
                    Text(dayName(group.key))
                        .modifier(GroupTitle(top: groupIndex == 0 ? 12 : 14))
                }
                let rows = group.value.sorted { $0.start > $1.start }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, session in
                    SessionRow(range: StatsFormat.hm(session.start, calendar) + " – " + StatsFormat.hm(session.end, calendar),
                               time: Credits.text(rate.rounded(session.seconds)), divider: index < rows.count - 1)
                }
            }
            if sessions.count > Self.limit {
                MoreRow(text: "还有 \(sessions.count - Self.limit) 个会话")
            }
        }
    }

    private func peakLabel(_ sessions: [UsageSessionItem]) -> String {
        if let selected { return dayName(selected) + "最常用" }
        return "最常用"
    }

    private func languageRow(_ label: String, _ code: String, divider: Bool) -> some View {
        LanguageInfoRow(label: label, code: code, divider: divider)
    }
}

// MARK: - 部件

/// 「时段」：最常用的一小时（大字）+ 24 小时平滑曲线（贝塞尔），高峰处标点。线先画出来，面积长起来，最后高峰点弹一下。
private struct SlotCurve: View {
    var sessions: [UsageSessionItem]
    var calendar: Calendar
    var label: String
    var key: Int
    var loaded: Bool
    @Environment(\.settingsUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn: CGFloat = 0
    @State private var risen: CGFloat = 0
    @State private var popped: CGFloat = 0

    private let width: CGFloat = 321
    private let height: CGFloat = 72
    private let buckets = 96

    /// 一天每 15 分钟的会话数，做高斯平滑（σ 3.2 格，前后各 8 格，首尾相接）。
    private var smooth: [Double] {
        var raw = Array(repeating: 0.0, count: buckets)
        for session in sessions {
            let start = calendar.component(.hour, from: session.start) * 60 + calendar.component(.minute, from: session.start)
            // 不到半分钟的也算 1 分钟，和「日」的柱状图一样。
            let end = start + max(1, Int((Double(session.seconds) / 60).rounded()))
            var q = start / 15
            while q < Int((Double(end) / 15).rounded(.up)) {
                raw[q % buckets] += 1
                q += 1
            }
        }
        return (0..<buckets).map { i in
            var value = 0.0, weight = 0.0
            for k in -8...8 {
                let g = exp(-Double(k * k) / (2 * 3.2 * 3.2))
                value += raw[(i + k + buckets) % buckets] * g
                weight += g
            }
            return value / weight
        }
    }

    var body: some View {
        let values = smooth
        let peak = values.max() ?? 0
        let closed: [Double] = values + [values.first ?? 0]
        let points: [CGPoint] = closed.enumerated().map { (index: Int, value: Double) -> CGPoint in
            let rise: CGFloat = peak > 0 ? CGFloat(value / peak) * (height - 6) : 0
            return CGPoint(x: CGFloat(index) / CGFloat(buckets) * width, y: height - rise)
        }
        let peakIndex = values.firstIndex(of: peak) ?? 0
        let hasPeak = !sessions.isEmpty
        let peakStart = ((Int(((Double(peakIndex * 15 + 7 - 30)) / 30).rounded()) * 30) % 1440 + 1440) % 1440
        let hm = { (minutes: Int) in String(format: "%02d:%02d", (minutes / 60) % 24, minutes % 60) }
        let peakText = hm(peakStart) + " – " + hm((peakStart + 60) % 1440)
        VStack(alignment: .leading, spacing: 0) {
            if hasPeak {
                Text(label)
                    .font(LTFont.hanFixed(17 * u))
                    .foregroundStyle(LT.Color.secondary)
                    .frame(height: 22 * u)
                Text(peakText)
                    .font(LTFont.soraFixed(34 * u, .semibold))
                    .tracking(-0.3 * u)
                    .monospacedDigit()
                    .foregroundStyle(LT.Color.text)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(height: 41 * u)
                    .padding(.top, 2 * u)
                    .accessibilityLabel(label + " " + peakText)
            }
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    let s = u
                    func p(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * s, y: point.y * s) }
                    var grid = Path()
                    for hour in [6, 12, 18] {
                        let x = CGFloat(hour) / 24 * width
                        grid.move(to: p(CGPoint(x: x, y: 0)))
                        grid.addLine(to: p(CGPoint(x: x, y: height)))
                    }
                    context.stroke(grid, with: .color(StatsColor.dash), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    var base = Path()
                    base.move(to: p(CGPoint(x: 0, y: height)))
                    base.addLine(to: p(CGPoint(x: width, y: height)))
                    context.stroke(base, with: .color(StatsColor.dash), lineWidth: 1)
                }
                .frame(width: width * u, height: height * u)
                curve(points).area(width: width, height: height, unit: u)
                    .fill(LinearGradient(colors: [StatsColor.green.opacity(0.45), StatsColor.green.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: width * u, height: height * u)
                    .scaleEffect(x: 1, y: hasPeak ? risen : 1, anchor: .bottom)
                curve(points)
                    .trim(from: 0, to: drawn)
                    .stroke(hasPeak ? StatsColor.green : StatsColor.dash,
                            style: StrokeStyle(lineWidth: 2 * u, lineCap: .round, lineJoin: .round))
                    .frame(width: width * u, height: height * u)
                if hasPeak {
                    Circle()
                        .fill(StatsColor.green)
                        .overlay(Circle().strokeBorder(LT.Color.card, lineWidth: 2 * u))
                        .frame(width: 10 * u, height: 10 * u)
                        .scaleEffect(popped)
                        .position(x: points[peakIndex].x * u, y: points[peakIndex].y * u)
                        .frame(width: width * u, height: height * u, alignment: .topLeading)
                }
                ForEach([0, 6, 12, 18, 24], id: \.self) { hour in
                    Text("\(hour)时")
                        .font(LTFont.hanFixed(13 * u))
                        .foregroundStyle(LT.Color.secondary)
                        .fixedSize()
                        .frame(height: 18 * u)
                        .alignmentGuide(.leading) { d in
                            let x = CGFloat(hour) / 24 * width * u
                            return hour == 0 ? 0 : hour == 24 ? d.width - x : d.width / 2 - x
                        }
                        .offset(y: 80 * u)
                }
            }
            .frame(width: width * u, height: 98 * u, alignment: .topLeading)
            .padding(.top, 14 * u)
            .accessibilityHidden(true)
        }
        .onAppear(perform: play)
        .onChange(of: key) { play() }
        .onChange(of: loaded) { play() }
    }

    private func curve(_ points: [CGPoint]) -> SmoothCurve { SmoothCurve(points: points, unit: u, height: height) }

    private func play() {
        if reduceMotion {
            drawn = 1; risen = 1; popped = 1
            return
        }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { drawn = 0; risen = 0; popped = 0 }
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.7)) { drawn = 1 }
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.6).delay(0.1)) { risen = 1 }
            withAnimation(LT.Motion.shift.delay(0.56)) { popped = 1 }
        }
    }
}

/// Catmull-Rom 转三次贝塞尔：每段的控制点取相邻两点连线方向的 1/6，控制点不低于底线。
private struct SmoothCurve: Shape {
    var points: [CGPoint]
    var unit: CGFloat
    var height: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        func p(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * unit, y: min(height, point.y) * unit) }
        path.move(to: p(first))
        for i in 0..<(points.count - 1) {
            let p0 = points[max(0, i - 1)], p1 = points[i], p2 = points[i + 1], p3 = points[min(points.count - 1, i + 2)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p(p2), control1: p(c1), control2: p(c2))
        }
        return path
    }

    /// 曲线下面的面积（闭合到底线）。
    func area(width: CGFloat, height: CGFloat, unit: CGFloat) -> Path {
        var path = self.path(in: .zero)
        path.addLine(to: CGPoint(x: width * unit, y: height * unit))
        path.addLine(to: CGPoint(x: 0, y: height * unit))
        path.closeSubpath()
        return path
    }
}

private struct GroupTitle: ViewModifier {
    var top: CGFloat
    @Environment(\.settingsUnit) private var u

    func body(content: Content) -> some View {
        content
            .font(LTFont.hanFixed(15 * u, .bold))
            .foregroundStyle(LT.Color.secondary)
            .frame(height: 20 * u)
            .padding(.top, top * u)
            .padding(.bottom, 4 * u)
    }
}

/// 一次会话：时钟图标 + 起止（等宽数字），右边用量。行高 44。
private struct SessionRow: View {
    var range: String
    var time: String
    var divider: Bool
    @Environment(\.settingsUnit) private var u

    var body: some View {
        HStack(spacing: 8 * u) {
            ClockIcon().frame(width: 16 * u, height: 16 * u)
            Text(range)
                .font(LTFont.hanFixed(17 * u))
                .monospacedDigit()
                .foregroundStyle(LT.Color.text)
            Spacer(minLength: 8 * u)
            Text(time)
                .font(LTFont.hanFixed(17 * u))
                .foregroundStyle(LT.Color.secondary)
        }
        .frame(height: 44 * u)
        .overlay(alignment: .bottom) {
            if divider { LT.Color.divider.frame(height: 0.5) }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ClockIcon: View {
    var body: some View {
        Canvas { context, size in
            let s = size.width / 16
            let style = StrokeStyle(lineWidth: 1.4 * s, lineCap: .round, lineJoin: .round)
            context.stroke(Path(ellipseIn: CGRect(x: 1.4 * s, y: 1.4 * s, width: 13.2 * s, height: 13.2 * s)),
                           with: .color(LT.Color.secondary), style: style)
            var hands = Path()
            hands.move(to: CGPoint(x: 8 * s, y: 4.4 * s))
            hands.addLine(to: CGPoint(x: 8 * s, y: 8 * s))
            hands.addLine(to: CGPoint(x: 10.6 * s, y: 9.6 * s))
            context.stroke(hands, with: .color(LT.Color.secondary), style: style)
        }
        .accessibilityHidden(true)
    }
}

private struct MoreRow: View {
    var text: String
    @Environment(\.settingsUnit) private var u

    var body: some View {
        Text(text)
            .font(LTFont.hanFixed(15 * u))
            .foregroundStyle(LT.Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 44 * u, alignment: .leading)
            .overlay(alignment: .top) { LT.Color.divider.frame(height: 0.5) }
    }
}

/// 「语言」卡片的一行：左标题，右边国旗 + 语言名。
private struct LanguageInfoRow: View {
    var label: String
    var code: String
    var divider: Bool
    @Environment(\.settingsUnit) private var u

    var body: some View {
        HStack(spacing: 8 * u) {
            Text(label).font(LTFont.hanFixed(17 * u)).foregroundStyle(LT.Color.text)
            Spacer(minLength: 8 * u)
            StatsFlag(code: code, size: 22 * u).accessibilityHidden(true)
            Text(LangPair.name(code)).font(LTFont.hanFixed(17 * u)).foregroundStyle(LT.Color.secondary)
        }
        .frame(height: 52 * u)
        .overlay(alignment: .bottom) {
            if divider { LT.Color.divider.frame(height: 0.5) }
        }
        .accessibilityElement(children: .combine)
    }
}

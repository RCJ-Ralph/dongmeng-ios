import SwiftUI

// 存档 · 年视图（Figma 20:6332）：月历上的年份胶囊进来。
// 顶部栏同月历（返回、列表、搜索）；一年接一年上下滚，和苹果日历一样（2026-12-28 Ralph 定）。
// 每一年：橙色大字年份 + 分隔线；12 个月三列四行，
// 每个月是「N月」+ 迷你日期（21 一格，周一开头）：有记录的白字，没有的暗字，今天是橙色圆底。
// 点某个月回月历并换到那个月（原型 40:17810）；左右滑也换年；左下「今天」回到今年。
// 尺寸按 532 原稿乘 archiveUnit。

struct ArchiveYearView: View {
    @ObservedObject var store: HistoryStore
    let initialYear: Int
    /// 每一年的顶边这会儿在屏幕哪里。
    var onBack: ([Int: CGFloat]) -> Void
    var open: (ArchiveRoute) -> Void
    /// 点了某个月：月初，和它那块迷你日期左上角这会儿在屏幕哪里（从屏幕最顶上量）。
    var onPick: (Date, CGPoint) -> Void

    /// 要滚去哪一年：看不见的标记放在它的顶边。
    @State private var goal: Int
    private static let mark = "archive.year.mark"
    /// 屏幕中间偏上是哪一年：「今天」键按它决定是滚回今年，还是进这个月。
    @State private var shownYear: Int
    @State private var swipe = SwipeGuard()
    @State private var paper = Paper()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.archiveKeyCenter) private var keyCenter
    @Environment(\.archiveUnit) private var u

    init(store: HistoryStore, initialYear: Int, onBack: @escaping ([Int: CGFloat]) -> Void, open: @escaping (ArchiveRoute) -> Void,
         onPick: @escaping (Date, CGPoint) -> Void) {
        self.store = store
        self.initialYear = initialYear
        self.onBack = onBack
        self.open = open
        self.onPick = onPick
        _goal = State(initialValue: initialYear)
        _shownYear = State(initialValue: initialYear)
    }

    /// 露出来的每一年顶边在屏幕哪里，点某个月时算它在哪。只记着，不触发重画。
    private final class Paper { var tops: [Int: CGFloat] = [:] }

    private var calendar: Calendar { ArchiveData.calendar }

    /// 画哪几年：眼前的、上下各一年，还有要去的那年。
    private var drawn: [Int] {
        let first = initialYear - 100, here = min(max(shownYear, first), first + 200)
        return Array(Set([max(first, here - 1), here, min(first + 200, here + 1), goal])).sorted()
    }

    private func pick(_ month: Date) {
        let days = YearPage.days(calendar.component(.month, from: month), u)
        onPick(month, CGPoint(x: days.x, y: (paper.tops[calendar.component(.year, from: month)] ?? 0) + days.y))
    }

    var body: some View {
        let recordDays = store.archive.days, today = store.now
        // 前后各一百年，用到才画。
        let first = initialYear - 100, height = YearPage.height(u)
        ScrollViewReader { scroll in
            ScrollView {
                // 每一年一样高，位置直接算：点下某个月时系统会把估的位置再对一遍，整页往下挪一个顶栏，放大就叠不上（52336704379）。
                MonthColumn(height: 201 * height) {
                    Color.clear
                        .frame(height: 1)
                        .id(Self.mark)
                        .layoutValue(key: MonthColumn.Top.self, value: CGFloat(goal - first) * height)
                        .accessibilityHidden(true)
                    ForEach(drawn, id: \.self) { year in
                        YearPage(year: year, today: today, recordDays: recordDays) { if swipe.allowsTap { pick($0) } }
                            .equatable()
                            .frame(height: height, alignment: .top)
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { [paper] in paper.tops[year] = $0 }
                            .onDisappear { [paper] in paper.tops[year] = nil }
                            .layoutValue(key: MonthColumn.Top.self, value: CGFloat(year - first) * height)
                    }
                }
                .pageSwipe(offset: swipe.watching(.constant(0))) { step in go(to: shownYear + step, scroll) }
                // 每一年一样高，滚到哪一年直接算得出来；只有换了一年才通知。
                .onGeometryChange(for: Int.self) { proxy in
                    first + Int(((300 - proxy.frame(in: .scrollView).minY) / height).rounded(.down))
                } action: { shownYear = $0 }
            }
            .onAppear { scroll.scrollTo(Self.mark, anchor: .top) }
            .onChange(of: goal) { _, _ in roll(scroll) }
            .scrollIndicators(.hidden)
            .modifier(ZoomPart(kind: .year))
            .overlay(alignment: .bottom) { ArchiveBottomFade().modifier(ZoomPart(kind: .yearKeys)) }
            .overlay(alignment: .bottomLeading) { todayButton(scroll).modifier(ZoomPart(kind: .yearKeys)) }
        }
        .edgeHeader(.archive(u, keyCenter)) {
            ArchiveTopBar(backAccessibility: "返回月历", backId: "archive.year.back", onBack: { onBack(paper.tops) }) {
                ArchiveListKeys(open: open)
            }
            .modifier(ZoomPart(kind: .yearKeys))
        }
        // 从屏幕左边划也回月历，和别的页面一样。
        .overlay(alignment: .leading) {
            Color.clear.frame(width: 16).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 10).onEnded { if $0.translation.width > 50 { onBack(paper.tops) } })
                .accessibilityHidden(true)
        }
    }

    /// 「今天」（20:7263）：82×52 胶囊，高度和顶部键一样按 44pt。不在今年时滚到今年，已经在今年就回到这个月的月历。
    private func todayButton(_ scroll: ScrollViewProxy) -> some View {
        ArchiveTodayKey(id: "archive.year.today") {
            let today = store.now
            let thisYear = calendar.component(.year, from: today)
            if shownYear == thisYear {
                pick(ArchiveData.monthStart(today))
            } else {
                go(to: thisYear, scroll)
            }
        }
    }

    private func go(to year: Int, _ scroll: ScrollViewProxy) {
        // 标记先挪到那一年再滚；本来就在那一年（滚开以后点「今天」），直接滚回去。
        let year = min(max(year, initialYear - 100), initialYear + 100)
        if goal == year { roll(scroll) } else { goal = year }
    }

    private func roll(_ scroll: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { scroll.scrollTo(Self.mark, anchor: .top) }
    }
}

/// 一整年：年份、分隔线、12 个月。每年一样高。
struct YearPage: View, Equatable {
    let year: Int
    let today: Date
    let recordDays: Set<Date>
    var onPick: (Date) -> Void
    @Environment(\.archiveUnit) private var u

    /// 滚动时只是挪位置，三百多个日期不用重画。
    nonisolated static func == (a: YearPage, b: YearPage) -> Bool {
        a.year == b.year && ArchiveData.calendar.isDate(a.today, inSameDayAs: b.today) && a.recordDays == b.recordDays
    }

    /// 某个月那块迷你日期（不含「N月」）在这一页里的位置，放大缩小时从这里长出来。
    static func days(_ month: Int, _ u: CGFloat) -> CGPoint {
        CGPoint(x: (26 + CGFloat((month - 1) % 3) * 167) * u, y: (29 + 55 + 17 + 29 + CGFloat((month - 1) / 3) * 198 + 22 * 1.2 + 7) * u + 1)
    }

    /// 年份 29 + 55，分隔线 17 + 1pt，月份上面 29，四行各 198，到下一年再留 40。
    static func height(_ u: CGFloat) -> CGFloat { 962 * u + 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.edgeBlurred()
            // 12 个月：三列（147 宽，间隔 20），每季度一行（行距 198）。
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<4, id: \.self) { quarter in
                    HStack(alignment: .top, spacing: 20 * u) {
                        ForEach(1...3, id: \.self) { column in
                            MiniMonth(year: year, month: quarter * 3 + column, today: today, recordDays: recordDays, onPick: onPick)
                        }
                    }
                    .frame(height: 198 * u, alignment: .top)
                }
            }
            .padding(.leading, 26 * u)
            .frame(maxWidth: .infinity, alignment: .leading)
            .edgeBlurred()
            .padding(.top, 29 * u)
        }
    }

    /// 年份标题（20:6374）：Sora SemiBold 48 橙色，下面一条分隔线。
    private var header: some View {
        VStack(alignment: .leading, spacing: 17 * u) {
            // verbatim：插 Int 会加千位分隔符（2,026）。
            Text(verbatim: "\(year)")
                .font(LTFont.soraFixed(48 * u, .semibold))
                .foregroundStyle(LT.Color.accent)
                .frame(height: 55 * u, alignment: .leading)
                .padding(.leading, 4 * u)
                .accessibilityLabel(Text(verbatim: "\(year)年"))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("archive.year.title.\(year)")
            LT.Color.hairline.frame(height: 1)
        }
        .padding(.horizontal, 22 * u)
        .padding(.top, 29 * u)
    }
}

/// 一个月（20:6380）：标题「N月」（Sora 数字 + 思源黑体「月」，22），下面迷你日期，周与周之间 1。
private struct MiniMonth: View {
    let year: Int
    let month: Int
    let today: Date
    let recordDays: Set<Date>
    var onPick: (Date) -> Void
    @Environment(\.archiveUnit) private var u

    private var calendar: Calendar { ArchiveData.calendar }

    var body: some View {
        let start = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        // 周一开头：这个月 1 号前面空几格。
        let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let isCurrent = calendar.isDate(start, equalTo: today, toGranularity: .month)
        let todayNumber = isCurrent ? calendar.component(.day, from: today) : nil
        let recorded = Set((1...count).filter { day in
            calendar.date(byAdding: .day, value: day - 1, to: start).map { recordDays.contains($0) } ?? false
        })

        Button { onPick(start) } label: {
            VStack(alignment: .leading, spacing: 7 * u) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: "\(month)").font(LTFont.soraFixed(22 * u, .semibold))
                    Text("月").font(LTFont.hanFixed(22 * u, .bold))
                }
                .tracking(-0.2 * u)
                .foregroundStyle(isCurrent ? LT.Color.accent : LT.Color.title)
                .frame(height: 22 * 1.2 * u)
                .padding(.leading, 3 * u)
                days(count: count, lead: lead, today: todayNumber, recorded: recorded)
            }
            .frame(width: 147 * u, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(LTPressStyle())
        // 不加 accessibilityElement(children: .ignore)：那会把按钮包成普通元素，丢掉按钮身份（CI 49740023045 找不到 archive.year.month.12）。
        .accessibilityLabel(Text(verbatim: "\(year)年\(month)月，" + (recorded.isEmpty ? "没有记录" : "\(recorded.count) 天有记录")))
        .accessibilityHint("打开这个月的月历")
        .accessibilityIdentifier("archive.year.month.\(year).\(month)")
    }

    /// 迷你日期（20:6325 / 20:6327）：21 一格，周与周之间 1，Sora SemiBold 13，字距 0.5。
    /// 一个月画成一块，不是三十个字各占一个视图：上下滚时一年接一年地冒出来，省着点。
    private func days(count: Int, lead: Int, today: Int?, recorded: Set<Int>) -> some View {
        let cell = 21 * u, line = 22 * u, weeks = (lead + count + 6) / 7
        return Canvas { context, _ in
            for day in 1...count {
                let slot = lead + day - 1
                let box = CGRect(x: CGFloat(slot % 7) * cell, y: CGFloat(slot / 7) * line, width: cell, height: cell)
                if day == today { context.fill(Path(ellipseIn: box), with: .color(LT.Color.accent)) }
                context.draw(Text(verbatim: "\(day)")
                    .font(LTFont.soraFixed(13 * u, .semibold))
                    .tracking(0.5 * u)
                    .foregroundStyle(day == today ? LT.Color.onLight : recorded.contains(day) ? LT.Color.title : LT.Color.muted),
                    at: CGPoint(x: box.midX, y: box.midY))
            }
        }
        .frame(width: 7 * cell, height: CGFloat(weeks) * line - u)
    }
}

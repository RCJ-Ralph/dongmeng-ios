import SwiftUI

// 存档 · 年视图（Figma 20:6332）：月历上的年份胶囊进来。
// 顶部栏同月历（返回、列表、搜索）；橙色大字年份 + 分隔线；12 个月三列四行，
// 每个月是「N月」+ 迷你日期（21 一格，周一开头）：有记录的白字，没有的暗字，今天是橙色圆底。
// 点某个月回月历并换到那个月（原型 40:17810）；左右滑换年；左下「今天」回到今年。
// 尺寸按 532 原稿乘 archiveUnit。

struct ArchiveYearView: View {
    @ObservedObject var store: HistoryStore
    let initialYear: Int
    var onBack: () -> Void
    var open: (ArchiveRoute) -> Void
    /// 点了某个月（传月初）。
    var onPick: (Date) -> Void

    @State private var shownYear: Int?
    @State private var turn = StatsPageTurn()
    @State private var dragOffset: CGFloat = 0
    @State private var swipe = SwipeGuard()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.archiveKeyCenter) private var keyCenter
    @Environment(\.archiveUnit) private var u

    private var calendar: Calendar { ArchiveData.calendar }

    var body: some View {
        let year = shownYear ?? initialYear
        let recordDays = store.archive.days
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(year).edgeBlurred()
                YearGrid(year: year, today: store.now, recordDays: recordDays) { month in
                    if swipe.allowsTap { TapGuard.tap { onPick(month) } }
                }
                    .equatable()
                    .id(year)
                    .statsSlide(trigger: turn.n, direction: turn.dir, drag: dragOffset)
                    .edgeBlurred()
                    .padding(.top, 29 * u)
                    .padding(.bottom, 120 * u)
            }
            .pageSwipe(offset: swipe.watching($dragOffset)) { step in go(to: year + step, from: year) }
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) { ArchiveBottomFade() }
        .overlay(alignment: .bottomLeading) { todayButton(year) }
        .edgeHeader(.archive(u, keyCenter)) {
            ArchiveTopBar(backAccessibility: "返回月历", backId: "archive.year.back", onBack: onBack) {
                ArchiveListKeys(open: open)
            }
        }
        .background(LT.Color.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    /// 年份标题（20:6374）：Sora SemiBold 48 橙色，下面一条分隔线。
    private func header(_ year: Int) -> some View {
        VStack(alignment: .leading, spacing: 17 * u) {
            // verbatim：插 Int 会加千位分隔符（2,026）。
            Text(verbatim: "\(year)")
                .font(LTFont.soraFixed(48 * u, .semibold))
                .foregroundStyle(LT.Color.accent)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(year)))
                .animation(LT.Motion.appear, value: year)
                .frame(height: 55 * u, alignment: .leading)
                .padding(.leading, 4 * u)
                .accessibilityLabel(Text(verbatim: "\(year)年"))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("archive.year.title")
                .accessibilityAction(named: "上一年") { go(to: year - 1, from: year) }
                .accessibilityAction(named: "下一年") { go(to: year + 1, from: year) }
            LT.Color.hairline.frame(height: 1)
        }
        .padding(.horizontal, 22 * u)
        .padding(.top, 29 * u)
    }

    /// 「今天」（20:7263）：82×52 胶囊，高度和顶部键一样按 44pt。不在今年时换到今年，已经在今年就回到这个月的月历。
    private func todayButton(_ year: Int) -> some View {
        ArchiveTodayKey(id: "archive.year.today") {
            let today = store.now
            let thisYear = calendar.component(.year, from: today)
            if year == thisYear {
                onPick(ArchiveData.monthStart(today))
            } else {
                go(to: thisYear, from: year)
            }
        }
    }

    private func go(to year: Int, from current: Int) {
        guard year != current else { return }
        turn.bump(year > current ? -1 : 1)
        shownYear = year
    }
}

/// 12 个月：三列（147 宽，间隔 20），每季度一行（行距 198）。
private struct YearGrid: View, Equatable {
    let year: Int
    let today: Date
    let recordDays: Set<Date>
    var onPick: (Date) -> Void
    @Environment(\.archiveUnit) private var u

    /// 左右滑时整块只是挪位置，三百多个日期不用重画。
    nonisolated static func == (a: YearGrid, b: YearGrid) -> Bool {
        a.year == b.year && ArchiveData.calendar.isDate(a.today, inSameDayAs: b.today) && a.recordDays == b.recordDays
    }

    var body: some View {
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
        let today = calendar.startOfDay(for: self.today)
        let isCurrent = calendar.isDate(start, equalTo: today, toGranularity: .month)
        let days: [Int?] = Array(repeating: nil, count: lead) + (1...count).map { Optional($0) }
        let weeks = stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
        let recorded = (1...count).filter { day in
            calendar.date(byAdding: .day, value: day - 1, to: start).map { recordDays.contains($0) } ?? false
        }.count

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
                VStack(alignment: .leading, spacing: 1 * u) {
                    ForEach(weeks.indices, id: \.self) { index in
                        HStack(spacing: 0) {
                            ForEach(weeks[index].indices, id: \.self) { slot in
                                cell(weeks[index][slot], start: start, today: today)
                            }
                        }
                    }
                }
            }
            .frame(width: 147 * u, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(LTPressStyle())
        // 不加 accessibilityElement(children: .ignore)：那会把按钮包成普通元素，丢掉按钮身份（CI 49740023045 找不到 archive.year.month.12）。
        .accessibilityLabel(Text(verbatim: recorded == 0 ? "\(month)月，没有记录" : "\(month)月，\(recorded) 天有记录"))
        .accessibilityHint("打开这个月的月历")
        .accessibilityIdentifier("archive.year.month.\(month)")
    }

    /// 迷你日期（20:6325 / 20:6327）：21 一格，Sora SemiBold 13，字距 0.5。
    @ViewBuilder private func cell(_ day: Int?, start: Date, today: Date) -> some View {
        if let day, let date = calendar.date(byAdding: .day, value: day - 1, to: start) {
            let isToday = date == today
            Text(verbatim: "\(day)")
                .font(LTFont.soraFixed(13 * u, .semibold))
                .tracking(0.5 * u)
                .foregroundStyle(isToday ? LT.Color.onLight : recordDays.contains(date) ? LT.Color.title : LT.Color.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 21 * u, height: 21 * u)
                .background(Circle().fill(isToday ? LT.Color.accent : .clear))
        } else {
            Color.clear.frame(width: 21 * u, height: 21 * u)
        }
    }
}

import SwiftUI
import LiveTransCore

/// 用量页「累计」卡：GitHub 式周格热力图（Ralph 2026-12-16 在画布上选了 A 版）。
/// 一列一周（周一在上），最右一列是本周；一格一天，按当天翻译分钟数分 5 档颜色。
/// 只给人看，不能点、不能选；今天那一格描一圈白（2026-12-27 Ralph 定，点格子冒日期气泡拿掉）。
/// 数据来自 `/account/usage` 的会话列表，在 App 里按本地日期汇总（后端没有按天汇总的接口）。
struct UsageHeatmap: View {
    static let weeks = 22

    /// nil 是还没取到：格子、月份、星期、今天那圈照画，时长写「—」。
    var items: [AccountUsageItem]?
    var now: Date
    @Environment(\.settingsUnit) private var u

    // 设计稿尺寸（393 宽）：格子 11、间距 3、星期列宽 12 + 6。
    private let cell: CGFloat = 11
    private let gap: CGFloat = 3

    /// 窗口第一天：本周一往前推 `weeks - 1` 周。
    static func windowStart(now: Date, calendar: Calendar = .heatmap) -> Date {
        let today = calendar.startOfDay(for: now)
        let fromMonday = (calendar.component(.weekday, from: today) + 5) % 7
        return calendar.date(byAdding: .day, value: -fromMonday - (weeks - 1) * 7, to: today)!
    }

    private var calendar: Calendar { .heatmap }

    private var start: Date { Self.windowStart(now: now) }

    /// 每天的秒数，键是本地零点。
    private var seconds: [Date: Int] {
        var result: [Date: Int] = [:]
        for item in items ?? [] where item.startedAt >= start {
            result[calendar.startOfDay(for: item.startedAt), default: 0] += max(item.durationSeconds, 0)
        }
        return result
    }

    private func day(_ column: Int, _ row: Int) -> Date {
        calendar.date(byAdding: .day, value: column * 7 + row, to: start)!
    }

    var body: some View {
        let perDay = seconds
        let today = calendar.startOfDay(for: now)
        let total = perDay.values.reduce(0, +)
        let activeDays = perDay.values.filter { $0 > 0 }.count
        let isLoaded = items != nil

        VStack(alignment: .leading, spacing: 0) {
            // 画布 C 版用量页：灰色小标题「近 22 周」在上，下面是和统计页一样的大号时长。
            VStack(alignment: .leading, spacing: 2 * u) {
                Text("近 \(Self.weeks) 周")
                    .font(LTFont.hanFixed(17 * u))
                    .foregroundStyle(LT.Color.secondary)
                    .frame(height: 22 * u)
                ZStack(alignment: .leading) {
                    Text("—")
                        .font(LTFont.soraFixed(34 * u, .semibold))
                        .foregroundStyle(LT.Color.text)
                        .opacity(isLoaded ? 0 : 1)
                        .animation(.easeOut(duration: 0.1), value: isLoaded)
                    totalText(total)
                        .opacity(isLoaded ? 1 : 0)
                        .animation(.easeOut(duration: 0.3).delay(0.08), value: isLoaded)
                }
                .frame(height: 41 * u)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("近 \(Self.weeks) 周，" + (isLoaded ? AccountFormat.total(total) : "正在加载"))
            .accessibilityIdentifier("account.usageSummary")

            HStack(alignment: .top, spacing: 6 * u) {
                weekdayLabels
                VStack(alignment: .leading, spacing: 6 * u) {
                    monthLabels
                    grid(perDay: perDay, today: today)
                        .animation(.easeOut(duration: 0.3), value: isLoaded)
                }
            }
            .padding(.top, 14 * u)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("近 \(Self.weeks) 周用量")
            .accessibilityValue(isLoaded ? "\(activeDays) 天有使用，共 \(AccountFormat.total(total))" + recentDays(perDay) : "正在加载")
            .accessibilityIdentifier("account.heatmap")

            HStack(spacing: 3 * u) {
                Spacer()
                Text("少").padding(.trailing, 4 * u)
                ForEach(0..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3.5 * u, style: .continuous).fill(Self.colors[level])
                        .frame(width: cell * u, height: cell * u)
                }
                Text("多").padding(.leading, 4 * u)
            }
            .font(LTFont.hanFixed(13 * u))
            .foregroundStyle(LT.Color.secondary)
            .padding(.top, 12 * u)
            .accessibilityHidden(true)
        }
    }

    // MARK: - 部件

    /// 「36小时 55分钟」：数字 Sora 34，单位 34（同统计页）；不到一小时只写分钟。
    private func totalText(_ total: Int) -> some View {
        let minutes = total / 60
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            if minutes >= 60 {
                number(minutes / 60)
                unit("小时").padding(.trailing, 6 * u)
            }
            number(minutes % 60)
            unit("分钟")
        }
        .foregroundStyle(LT.Color.text)
        .fixedSize()
    }

    private func number(_ value: Int) -> some View {
        Text("\(value)")
            .font(LTFont.soraFixed(34 * u, .semibold))
            .tracking(-0.3 * u)
    }

    private func unit(_ text: String) -> some View {
        Text(text)
            .font(LTFont.hanFixed(34 * u))
    }

    private var weekdayLabels: some View {
        VStack(alignment: .leading, spacing: gap * u) {
            ForEach(0..<7, id: \.self) { row in
                Text(row % 2 == 0 && row < 6 ? ["一", "三", "五"][row / 2] : "")
                    .frame(height: cell * u)
            }
        }
        .font(LTFont.hanFixed(11 * u))
        .foregroundStyle(LT.Color.secondary)
        .frame(width: 12 * u, alignment: .leading)
        .padding(.top, 20 * u)
    }

    /// 某列的周一换了月份就标「M月」；和上一个标签至少隔 3 列，免得挤在一起。
    private var monthLabels: some View {
        var labels: [MonthLabel] = []
        var lastMonth = -1
        for column in 0..<Self.weeks {
            let month = calendar.component(.month, from: day(column, 0))
            if month != lastMonth {
                if column > 0 || calendar.component(.day, from: day(0, 0)) <= 7,
                   labels.last.map({ column - $0.column >= 3 }) ?? true {
                    labels.append(MonthLabel(column: column, text: "\(month)月"))
                }
                lastMonth = month
            }
        }
        return ZStack(alignment: .topLeading) {
            ForEach(labels) { label in
                Text(label.text)
                    .fixedSize()
                    .offset(x: CGFloat(label.column) * (cell + gap) * u)
            }
        }
        .font(LTFont.hanFixed(12 * u))
        .foregroundStyle(LT.Color.secondary)
        .frame(width: gridWidth, height: 14 * u, alignment: .topLeading)
    }

    private struct MonthLabel: Identifiable {
        var column: Int
        var text: String
        var id: Int { column }
    }

    private var gridWidth: CGFloat {
        (CGFloat(Self.weeks) * cell + CGFloat(Self.weeks - 1) * gap) * u
    }

    private func grid(perDay: [Date: Int], today: Date) -> some View {
        HStack(alignment: .top, spacing: gap * u) {
            ForEach(0..<Self.weeks, id: \.self) { column in
                VStack(spacing: gap * u) {
                    ForEach(0..<7, id: \.self) { row in
                        cellView(day(column, row), perDay: perDay, today: today)
                    }
                }
            }
        }
    }

    private func cellView(_ date: Date, perDay: [Date: Int], today: Date) -> some View {
        let future = date > today
        let level = Self.level(perDay[date] ?? 0)
        return RoundedRectangle(cornerRadius: 3.5 * u, style: .continuous)
            .fill(future ? Color.clear : Self.colors[level])
            .overlay {
                if date == today {
                    RoundedRectangle(cornerRadius: 3.5 * u, style: .continuous).strokeBorder(LT.Color.text.opacity(0.55), lineWidth: 1 * u)
                }
            }
            .frame(width: cell * u, height: cell * u)
    }

    /// 旁白点不到一格一格的，把最近用过的五天读出来。
    private func recentDays(_ perDay: [Date: Int]) -> String {
        let days = perDay.filter { $0.value > 0 }.sorted { $0.key > $1.key }.prefix(5)
        guard !days.isEmpty else { return "" }
        return "。最近：" + days.map { day, seconds in
            "\(calendar.component(.month, from: day))月\(calendar.component(.day, from: day))日 \(AccountFormat.duration(seconds))"
        }.joined(separator: "，")
    }

    // MARK: - 颜色

    /// 0 没用；1 不到 10 分；2 不到 30 分；3 不到 1 小时；4 一小时以上。
    static func level(_ seconds: Int) -> Int {
        let minutes = seconds / 60
        if seconds <= 0 { return 0 }
        if minutes < 10 { return 1 }
        if minutes < 30 { return 2 }
        if minutes < 60 { return 3 }
        return 4
    }

    static let empty = Color(hex: 0x2A2A29)

    /// 卡片底色 #20201F 和强调色 #F9804F 按 0.3 / 0.52 / 0.76 / 1 混合。
    static let colors: [Color] = [empty, Color(hex: 0x613D2D), Color(hex: 0x915238), Color(hex: 0xC56943), LT.Color.accent]
}

extension Calendar {
    /// 热力图按本地日期、周一开头。
    static var heatmap: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.firstWeekday = 2
        return calendar
    }
}

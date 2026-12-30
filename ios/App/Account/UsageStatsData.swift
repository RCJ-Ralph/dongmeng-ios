import Foundation
import LiveTransCore

// 用量统计（画布 C 版：「用量统计」周 / 日、「语言对详情」周 / 日）的数据。
// 线上走 /account/usage/stats 和 /account/usage/sessions；预览和截图用和画布同一个种子生成的示例数据，
// 所以截图里的数字和画布一致，可以逐屏对照。

/// 一个语言对。没记录语言的旧会话不算语言对，归「未记录」。
struct LangPair: Hashable, Sendable {
    var source: String
    var target: String

    /// 「中文 → 英语」。App 不认识的代码原样显示。
    var title: String { "\(Self.name(source)) → \(Self.name(target))" }

    static func name(_ code: String) -> String {
        DialLanguage.all.first { $0.id == code }?.name ?? code
    }
}

/// 连续几天的汇总：每天的秒数、每个钟点的秒数（按会话开始的钟点），以及按语言对拆开的同样两组数。
struct UsageSlice: Equatable, Sendable {
    struct Pair: Equatable, Sendable {
        var pair: LangPair
        var seconds: Int
        var sessions: Int
        /// 和外层 days 一一对应。
        var days: [Int]
        var hours: [Int]
    }

    /// 第一天的本地零点。
    var from: Date
    var days: [Int]
    var hours: [Int]
    /// 按时长从多到少。
    var pairs: [Pair]
    /// 紧挨在前面的对比窗口（请求时带了才有）。
    var previousSeconds: Int?
    var previousDays: Int?

    var total: Int { days.reduce(0, +) }
    var unknownSeconds: Int { max(0, total - pairs.reduce(0) { $0 + $1.seconds }) }
    func unknown(day index: Int) -> Int { max(0, days[index] - pairs.reduce(0) { $0 + $1.days[index] }) }
    func unknown(hour index: Int) -> Int { max(0, hours[index] - pairs.reduce(0) { $0 + $1.hours[index] }) }
}

/// 语言对详情里的一次会话。起止按开始时间 + 计费秒数算，和时长对得上。
struct UsageSessionItem: Equatable, Sendable, Identifiable {
    var id: String
    var start: Date
    var seconds: Int
    var end: Date { start.addingTimeInterval(Double(seconds)) }
}

protocol UsageStatsSource: Sendable {
    /// 截至 end（本地日期）往前 days 天；previousDays 另要一段紧挨在前面的对比窗口。
    func slice(end: Date, days: Int, previousDays: Int?, calendar: Calendar) async throws -> UsageSlice
    /// from…to（两头都含）里这个语言对的会话，新的在前。
    func sessions(from: Date, to: Date, pair: LangPair, calendar: Calendar) async throws -> [UsageSessionItem]
}

struct LiveUsageStatsSource: UsageStatsSource {
    let api: CloudAPIClient

    func slice(end: Date, days: Int, previousDays: Int?, calendar: Calendar) async throws -> UsageSlice {
        let stats = try await api.accountUsageStats(days: days, timeZone: calendar.timeZone, end: end, previousDays: previousDays)
        let count = stats.days.count
        func fit(_ values: [Int]?, _ size: Int) -> [Int] {
            let values = values ?? []
            return values.count == size ? values : Array(values.prefix(size)) + Array(repeating: 0, count: max(0, size - values.count))
        }
        let from = calendar.date(byAdding: .day, value: -(count - 1), to: calendar.startOfDay(for: end)) ?? end
        return UsageSlice(
            from: from,
            days: stats.days.map(\.seconds),
            hours: fit(stats.hours, 24),
            pairs: stats.languages.map {
                .init(pair: LangPair(source: $0.sourceLanguage, target: $0.targetLanguage), seconds: $0.seconds, sessions: $0.sessions,
                      days: fit($0.days, count), hours: fit($0.hours, 24))
            },
            previousSeconds: stats.previous?.seconds,
            previousDays: stats.previous.map { _ in previousDays ?? 0 })
    }

    func sessions(from: Date, to: Date, pair: LangPair, calendar: Calendar) async throws -> [UsageSessionItem] {
        let result = try await api.accountUsageSessions(from: from, to: to, timeZone: calendar.timeZone,
                                                        pair: (pair.source, pair.target), limit: 500)
        return result.sessions.map { UsageSessionItem(id: $0.sessionId, start: $0.startedAt, seconds: max(0, $0.audioSeconds)) }
    }
}

#if DEBUG
/// 界面测试用：示例数据晚几秒才到，或者到点了取不到。
/// `-LTStatsWait 10`：上一周 10 秒、再上一周 5 秒，后翻的先到。`-LTDayWait 10`：12 月 13、12 日 10 秒，更早的 5 秒。`-LTUsageWait 6`：用量页的会话列表。加 `-LTWaitFails YES` 就取不到。
enum PreviewWait {
    static func seconds(_ key: String) -> Double { UserDefaults.standard.double(forKey: key) }

    static func hold(_ seconds: Double) async throws {
        guard seconds > 0 else { return }
        try await Task.sleep(for: .seconds(seconds))
        if UserDefaults.standard.bool(forKey: "LTWaitFails") { throw URLError(.timedOut) }
    }
}
#endif

/// 画布的示例数据，逐项照 `StatsWeek.dc.html`、`LangDetail.dc.html` 的生成器：同一个线性同余种子、同样的取数顺序。
/// 今天是 2026-12-16，往前 371 天；12 月 1 日以前的会话没有语言（「未记录」）。
struct PreviewUsageStatsSource: UsageStatsSource {
    struct Session: Sendable {
        var start: Date
        var minutes: Int
        var pair: LangPair?
    }

    static let pairs = [LangPair(source: "zh", target: "en"), LangPair(source: "zh", target: "fr"),
                        LangPair(source: "en", target: "zh"), LangPair(source: "zh", target: "ja")]

    /// 示例数据的「现在」：2026-12-16 本地 23:00，今天的会话都已经结束。
    static func now(calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 23)) ?? Date()
    }

    static func sessions(calendar: Calendar) -> [Session] {
        var seed: UInt64 = 20_261_216
        func rand() -> Double {
            seed = (seed * 1_664_525 + 1_013_904_223) % 4_294_967_296
            return Double(seed) / 4_294_967_296
        }
        func round(_ value: Double) -> Int { Int((value + 0.5).rounded(.down)) }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let today = calendar.startOfDay(for: now(calendar: calendar))
        let langSince = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        var result: [Session] = []
        for back in stride(from: 370, through: 0, by: -1) {
            let day = calendar.date(byAdding: .day, value: -back, to: today)!
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let epochDay = Int(utc.date(from: parts)!.timeIntervalSince1970 / 86_400)
            let on = rand() < 0.45
            let minutes = on ? round(3 + pow(rand(), 2) * 95) : 0
            let count = on ? 1 + Int(rand() * 3) : 0
            for k in 0..<count {
                let peak = [10, 15, 21][Int(rand() * 3)]
                let x = rand()
                let hour = max(0, min(23, round(Double(peak) + (rand() - 0.5) * 5)))
                let pair: LangPair? = day < langSince ? nil : pairs[x < 0.5 ? 0 : x < 0.72 ? 1 : x < 0.9 ? 2 : 3]
                let offset = hour * 60 + (epochDay * 7 + k * 23) % 48
                result.append(Session(start: calendar.date(byAdding: .minute, value: offset, to: day)!,
                                      minutes: round(Double(minutes) / Double(count)), pair: pair))
            }
        }
        return result
    }

    let all: [Session]

    init(calendar: Calendar) {
        all = Self.sessions(calendar: calendar)
    }

    func slice(end: Date, days: Int, previousDays: Int?, calendar: Calendar) async throws -> UsageSlice {
        let last = calendar.startOfDay(for: end)
        let from = calendar.date(byAdding: .day, value: -(days - 1), to: last)!
        let after = calendar.date(byAdding: .day, value: 1, to: last)!
        #if DEBUG
        if previousDays != nil {
            let back = calendar.dateComponents([.day], from: last, to: Self.now(calendar: calendar)).day ?? 0
            if back > 0 { try await PreviewWait.hold(PreviewWait.seconds("LTStatsWait") / (back > 7 ? 2 : 1)) }
        } else if days == 1 {
            let back = calendar.dateComponents([.day], from: last, to: Self.now(calendar: calendar)).day ?? 0
            if back > 2 { try await PreviewWait.hold(PreviewWait.seconds("LTDayWait") / (back > 4 ? 2 : 1)) }
        }
        #endif
        var slice = UsageSlice(from: from, days: Array(repeating: 0, count: days), hours: Array(repeating: 0, count: 24), pairs: [])
        var pairs: [LangPair: UsageSlice.Pair] = [:]
        for session in all where session.start >= from && session.start < after {
            let index = calendar.dateComponents([.day], from: from, to: calendar.startOfDay(for: session.start)).day ?? 0
            let hour = calendar.component(.hour, from: session.start)
            let seconds = session.minutes * 60
            slice.days[index] += seconds
            slice.hours[hour] += seconds
            if let pair = session.pair {
                var entry = pairs[pair] ?? .init(pair: pair, seconds: 0, sessions: 0, days: Array(repeating: 0, count: days), hours: Array(repeating: 0, count: 24))
                entry.seconds += seconds
                entry.sessions += 1
                entry.days[index] += seconds
                entry.hours[hour] += seconds
                pairs[pair] = entry
            }
        }
        slice.pairs = pairs.values.sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : $0.pair.title < $1.pair.title }
        if let previousDays {
            let previousFrom = calendar.date(byAdding: .day, value: -previousDays, to: from)!
            slice.previousSeconds = all.filter { $0.start >= previousFrom && $0.start < from }.reduce(0) { $0 + $1.minutes * 60 }
            slice.previousDays = previousDays
        }
        return slice
    }

    func sessions(from: Date, to: Date, pair: LangPair, calendar: Calendar) async throws -> [UsageSessionItem] {
        let start = calendar.startOfDay(for: from)
        let after = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: to))!
        return all.enumerated()
            .filter { $0.element.pair == pair && $0.element.start >= start && $0.element.start < after }
            .map { UsageSessionItem(id: "p\($0.offset)", start: $0.element.start, seconds: $0.element.minutes * 60) }
            .sorted { $0.start > $1.start }
    }

    /// 用量页热力图用的会话列表（同一份示例数据）。
    func usageItems() -> [AccountUsageItem] {
        all.enumerated().map { index, session in
            AccountUsageItem(sessionId: "p\(index)", startedAt: session.start,
                             endedAt: session.start.addingTimeInterval(Double(session.minutes * 60)),
                             durationSeconds: session.minutes * 60,
                             sourceLanguage: session.pair?.source, targetLanguage: session.pair?.target)
        }
    }
}

/// 统计页和语言对详情共用的缓存：按周（周一）取一次汇总，「日」再按天取一次钟点；语言对的会话按周取。
@MainActor
final class UsageStatsStore: ObservableObject {
    typealias Load<Value: Equatable> = AccountCenterModel.Load<Value>

    /// 后端一次最多 371 天：最远翻到今天往前 370 天那一周。
    static let span = 371

    private(set) var calendar: Calendar
    /// 没指定日历就跟着手机的时区走；预览和测试给了的一直用给的。
    private let followsSystem: Bool
    private(set) var now: Date
    /// 重取时加一：之前发出去还没回来的不要了。
    private var epoch = 0
    private let source: UsageStatsSource

    @Published private(set) var weeks: [Date: Load<UsageSlice>] = [:]
    @Published private(set) var dayHours: [Date: Load<UsageSlice>] = [:]
    @Published private(set) var sessions: [String: Load<[UsageSessionItem]>] = [:]

    init(source: UsageStatsSource, calendar: Calendar? = nil, now: Date) {
        self.source = source
        self.calendar = calendar ?? Calendar.heatmap
        followsSystem = calendar == nil
        self.now = now
    }

    /// 过了零点，或者换了时区：手上的都不是按今天算的了。
    func isOutdated(now: Date) -> Bool {
        let current = followsSystem ? Calendar.heatmap : calendar
        return current.timeZone != calendar.timeZone || current.startOfDay(for: now) != today
    }

    /// 统计页开着过了一夜，回来时按今天重取。预览那份的「今天」是定死的，不算。
    func renewIfOutdated() -> Bool {
        guard followsSystem, isOutdated(now: Date()) else { return false }
        reset(now: Date())
        return true
    }

    /// 第一次进用量页、下拉刷新：按现在的时间重取，刚翻的、过了零点的都算进来。
    func reset(now: Date) {
        epoch += 1
        if followsSystem { calendar = Calendar.heatmap }
        self.now = now
        weeks = [:]
        dayHours = [:]
        sessions = [:]
    }

    var today: Date { calendar.startOfDay(for: now) }
    var oldest: Date { day(today, -(Self.span - 1)) }

    func day(_ date: Date, _ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: date)!
    }

    func monday(of date: Date) -> Date {
        let start = calendar.startOfDay(for: date)
        return day(start, -((calendar.component(.weekday, from: start) + 5) % 7))
    }

    func weekday(_ date: Date) -> Int { (calendar.component(.weekday, from: date) + 5) % 7 }

    /// 这一周里已经过去（含今天）的天数。
    func elapsed(_ monday: Date) -> Int {
        let days = calendar.dateComponents([.day], from: monday, to: today).day ?? 0
        return max(1, min(7, days + 1))
    }

    func loadWeek(_ monday: Date) async {
        if case .loaded = weeks[monday] { return }
        if case .loading = weeks[monday] { return }
        weeks[monday] = .loading
        let days = elapsed(monday)
        let end = day(monday, days - 1)
        let epoch = self.epoch
        let result = await capture { [source, calendar] in
            try await source.slice(end: end, days: days, previousDays: 7, calendar: calendar)
        }
        if epoch == self.epoch { weeks[monday] = result }
    }

    func loadDay(_ date: Date) async {
        if case .loaded = dayHours[date] { return }
        if case .loading = dayHours[date] { return }
        dayHours[date] = .loading
        let epoch = self.epoch
        let result = await capture { [source, calendar] in
            try await source.slice(end: date, days: 1, previousDays: nil, calendar: calendar)
        }
        if epoch == self.epoch { dayHours[date] = result }
    }

    static func sessionsKey(_ monday: Date, _ pair: LangPair) -> String {
        "\(Int(monday.timeIntervalSince1970))|\(pair.source)|\(pair.target)"
    }

    func loadSessions(week monday: Date, pair: LangPair) async {
        let key = Self.sessionsKey(monday, pair)
        if case .loaded = sessions[key] { return }
        if case .loading = sessions[key] { return }
        sessions[key] = .loading
        let last = day(monday, elapsed(monday) - 1)
        let epoch = self.epoch
        let result = await capture { [source, calendar] in
            try await source.sessions(from: monday, to: last, pair: pair, calendar: calendar)
        }
        if epoch == self.epoch { sessions[key] = result }
    }

    func weekSessions(_ monday: Date, _ pair: LangPair) -> [UsageSessionItem]? {
        sessions[Self.sessionsKey(monday, pair)]?.value
    }

    /// 放在自己的任务里取：翻走不打断，翻回来还用得上。真被取消了返回 nil，当作没取过。
    private func capture<Value: Equatable & Sendable>(_ work: @escaping @Sendable () async throws -> Value) async -> Load<Value>? {
        let task = Task { try await work() }
        do { return .loaded(try await task.value) } catch {
            if AccountCenterModel.isCancelled(error) { return nil }
            return .failed(AppModel.describe(error))
        }
    }
}

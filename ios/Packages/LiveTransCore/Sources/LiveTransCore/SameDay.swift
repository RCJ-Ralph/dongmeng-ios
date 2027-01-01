import Foundation

extension Calendar {
    /// 换了时区，正在看的还是同一天：`date` 在 `old` 里是几月几日，就回这里那一天的开头（2026-12-31 在上海，到了纽约还是 12-31）。
    /// 直接拿旧的零点用，往西飞会变成前一天。
    public func sameDay(as date: Date, in old: TimeZone) -> Date {
        var before = Calendar(identifier: .gregorian)
        before.timeZone = old
        var noon = before.dateComponents([.era, .year, .month, .day], from: date)
        // 有的地方夏令时从零点开始，那天没有零点；中午一定有。
        noon.hour = 12
        var here = Calendar(identifier: .gregorian)
        here.timeZone = timeZone
        return startOfDay(for: here.date(from: noon) ?? date)
    }
}

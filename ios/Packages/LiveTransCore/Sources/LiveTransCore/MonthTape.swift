import Foundation

/// 一个月接一个月排成的长条：每个月占几行、从哪里开始，全部算出来，不靠估。月份编成一个数（年 × 12 + 月 − 1），一周从星期一开始。
public struct MonthTape: Sendable {
    public let first: Int
    public let count: Int
    /// 到第 n 个月为止，前面一共几行。
    private let rowsBefore: [Int]

    public init(first: Int, count: Int) {
        self.first = first
        self.count = max(1, count)
        var total = 0, list = [0]
        list.reserveCapacity(self.count + 1)
        for key in first..<(first + self.count) {
            total += Self.rows(key)
            list.append(total)
        }
        rowsBefore = list
    }

    /// 这个月占几行。
    public static func rows(_ key: Int) -> Int {
        let start = dayNumber(key), days = dayNumber(key + 1) - start
        // 1970-01-01 是星期四：离星期一 3 天。
        let column = ((start + 3) % 7 + 7) % 7
        return (column + days + 6) / 7
    }

    /// 这个月 1 号离 1970-01-01 多少天（公历）。
    private static func dayNumber(_ key: Int) -> Int {
        // 从三月起算，闰日落在一年的最后。
        let shifted = key - 2, year = Int((Double(shifted) / 12).rounded(.down)), month = shifted - year * 12
        func floored(_ a: Int, _ b: Int) -> Int { Int((Double(a) / Double(b)).rounded(.down)) }
        let days = 365 * year + floored(year, 4) - floored(year, 100) + floored(year, 400)
        return days + (153 * month + 2) / 5 - 719_468
    }

    private func index(_ key: Int) -> Int { min(max(key - first, 0), count - 1) }

    /// 这个月从哪里开始。`row` 一行多高，`gap` 每个月后面多留多少。
    public func top(_ key: Int, row: CGFloat, gap: CGFloat) -> CGFloat {
        let at = index(key)
        return CGFloat(rowsBefore[at]) * row + CGFloat(at) * gap
    }

    /// 整条多高。
    public func height(row: CGFloat, gap: CGFloat) -> CGFloat { CGFloat(rowsBefore[count]) * row + CGFloat(count) * gap }

    /// 这个高度落在哪个月里。
    public func month(at y: CGFloat, row: CGFloat, gap: CGFloat) -> Int {
        var low = 0, high = count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if CGFloat(rowsBefore[middle]) * row + CGFloat(middle) * gap <= y { low = middle } else { high = middle - 1 }
        }
        return first + low
    }

    /// 松手后停在离得最近的那个月的开头。
    public func rest(near y: CGFloat, row: CGFloat, gap: CGFloat) -> CGFloat {
        let key = month(at: y, row: row, gap: gap)
        let here = top(key, row: row, gap: gap), next = top(key + 1, row: row, gap: gap)
        return next - y < y - here ? next : here
    }

    /// 要画出来的月份：眼前的、要去的，离得近时中间的也画，滚过去的路上不空。
    /// `reach`：旁边的月画几层。0 是只画眼前的（刚打开时），3 是全画。
    public func shown(here: Int, going: Int, reach: Int = 3) -> [Int] {
        let last = first + count - 1
        func around(_ from: Int, _ to: Int) -> [Int] { Array(max(first, min(from, last) - min(reach, 2))...min(last, max(to, first) + min(reach, 3))) }
        if abs(here - going) <= 8 { return around(min(here, going), max(here, going)) }
        return Array(Set(around(here, here) + around(going, going))).sorted()
    }
}

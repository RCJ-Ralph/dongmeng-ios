import Foundation

/// 月历滚到了哪个月，标题跟不跟着换。月份编成一个数（年 × 12 + 月 − 1）。
public struct MonthReel {
    /// 自己滚过去要这么久，这段时间里经过的月份不算。
    public static let jump: TimeInterval = 0.55

    /// 标题写的月份。
    public private(set) var key: Int
    /// 眼前真正停着的月份，算不算都记。
    private var here: Int
    private var jumpEnds = Date.distantPast

    public init(_ key: Int) {
        self.key = key
        here = key
    }

    /// 滚到了这个月；标题要跟着换时返回 true。`isHidden`：年历或别的页盖着，只记下停在哪，标题不跟。
    public mutating func arrive(_ month: Int, at now: Date, isHidden: Bool = false) -> Bool {
        here = month
        return isHidden ? false : take(now)
    }

    /// 别处换了月，开始自己滚过去。
    public mutating func jump(to month: Int, at now: Date) {
        key = month
        jumpEnds = now.addingTimeInterval(Self.jump)
    }

    /// 自己滚的时间过了：停的不是要去的那个月（半路被手指拖走了），返回真正停的。
    public mutating func settle(at now: Date) -> Int? { take(now) ? here : nil }

    private mutating func take(_ now: Date) -> Bool {
        // 第一次排版时可能先从最前面那个月排起，差得太远的不算。
        guard here != key, abs(here - key) <= 12, now > jumpEnds else { return false }
        key = here
        return true
    }
}

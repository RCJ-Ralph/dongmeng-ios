/// 按住商标键进出专注，过线那一下该不该震（2026-12-29 Ralph 定，规则和 28 号的不一样了）。
///
/// 手指一按下键就震过一下，所以长出缩放键、松手都不再震。
/// 慢慢推：推的时候手里有阻力，过线震一下，就是说「现在松手就换」。
/// 一下快推：没有阻力，过线也不震，只有按下那一下。
public struct PushFeel: Equatable, Sendable {
    /// 按下以后这么久还没松手，不算一下快推。
    public static let quickTime = 0.45

    private var isQuick = false

    /// 手指每次按下都从头来。
    public init() {}

    /// 缩放键长出来。`isQuick`：手指直接推上去带出来的。
    public mutating func grow(isQuick: Bool) { self.isQuick = isQuick }

    /// 推到位，或者从位上退回来。`time`：按下以后过了多久。返回要不要震。
    public func push(_ isInPlace: Bool, after time: Double) -> Bool { isInPlace && isSlow(time) }

    /// 离那条线还差多少时，手里该多紧；nil 是没有阻力。`moved`：手指从按下的地方往上走了多少；`need`：从那里到线有多远。
    public func pull(moved: Double, need: Double, after time: Double) -> Double? {
        guard isSlow(time), moved > 2 else { return nil }
        return min(1, moved / max(8, need))
    }

    private func isSlow(_ time: Double) -> Bool { !isQuick || time > Self.quickTime }
}

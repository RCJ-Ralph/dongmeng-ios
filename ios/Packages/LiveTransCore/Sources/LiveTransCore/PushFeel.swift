/// 按住商标键进出专注，哪一下该震（2026-12-28 Ralph 定）。
///
/// 慢慢推：长出缩放键一下，推到位一下，推到位就是说「现在松手就换」，松手不再震。
/// 一下快推：一路不震，松手进出专注时震一下。点缩放键：也是进出时一下。
public struct PushFeel: Equatable, Sendable {
    /// 按下以后这么久还没松手，不算一下快推。
    public static let quickTime = 0.45

    private var isQuick = false
    /// 手指还在位上，而且到位那一下震过了。
    private var isFelt = false

    /// 手指每次按下都从头来。
    public init() {}

    /// 缩放键长出来。返回要不要震，下面几个都是。
    public mutating func grow(isQuick: Bool) -> Bool {
        self.isQuick = isQuick
        return !isQuick
    }

    /// 推到位，或者从位上退回来。`time`：按下以后过了多久。
    public mutating func push(_ isInPlace: Bool, after time: Double) -> Bool {
        isFelt = isInPlace && (!isQuick || time > Self.quickTime)
        return isFelt
    }

    /// 进出专注。
    public mutating func turn() -> Bool {
        defer { isFelt = false }
        return !isFelt
    }
}

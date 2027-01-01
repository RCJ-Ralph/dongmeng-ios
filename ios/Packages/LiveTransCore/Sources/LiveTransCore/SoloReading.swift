import Foundation

/// 单向翻译往回看时的深浅（2026-12-31 Ralph：「字体放大始终留给最新那一句 / 然后剩下的字号不变，变亮就行了」）。
/// `distance`：离正在看的那句几句远，带小数，跟着滑动连续变。
public enum SoloTone {
    /// 一句的字有多白：正在看的是 1，隔一句就是 0。
    public static func weight(_ distance: Double) -> Double { max(0, 1 - abs(distance)) }

    /// 整句多淡：离一句 0.66，再远每句少 0.025，最淡 0.52。
    public static func opacity(_ distance: Double) -> Double {
        let distance = abs(distance)
        return 1 - 0.34 * min(1, distance) - min(0.14, max(0, distance - 1) * 0.025)
    }
}

/// 回到最新一句的圆键什么时候出来。看的是离最新一句的底边多远，不数第几句，所以很长的一句也对。
public struct SoloArrow: Equatable, Sendable {
    /// 离开这么远才出来，回到这么近才收走；中间一段照旧，停在边上时不会一闪一闪。
    public static let far = 110.0
    public static let near = 60.0

    public private(set) var isOut = false

    public init() {}

    /// `away`：离最新一句多远，画布上的。`isAllowed`：一屏放不下，转盘也没开。变了才返回 true。
    @discardableResult
    public mutating func move(to away: Double, isAllowed: Bool) -> Bool {
        let next = isAllowed && away > (isOut ? Self.near : Self.far)
        guard next != isOut else { return false }
        isOut = next
        return true
    }
}

/// 停在旧的地方不管了：还在翻译，这么久没碰屏幕，又来了新句子，就自己回到最新一句。
public struct SoloHoming: Equatable, Sendable {
    public static let wait: TimeInterval = 8

    private var touched: TimeInterval = 0
    private var isDown = false

    public init() {}

    /// 手指碰到屏幕、离开屏幕，都从头计时。
    public mutating func touch(_ isDown: Bool, at time: TimeInterval) {
        self.isDown = isDown
        touched = time
    }

    /// 几点回去；nil 是不回。`isBusy`：菜单、转盘、小键开着。
    public func due(isListening: Bool, hasUnseen: Bool, isBusy: Bool, wait: TimeInterval = SoloHoming.wait) -> TimeInterval? {
        isListening && hasUnseen && !isBusy && !isDown ? touched + wait : nil
    }
}

/// 右边的刻度怎么出来：字停稳了，从橙色那格往两头，一格一格从右边伸出来。
public enum SoloRail {
    /// 字停稳以后等多久。
    public static let wait: TimeInterval = 0.24
    /// 一格伸出来多久。
    public static let length: TimeInterval = 0.52

    /// 离橙色那格 `distance` 格远的，晚多久开始。
    public static func delay(_ distance: Double) -> TimeInterval { 0.058 * pow(min(14, abs(distance)), 0.82) }
}

/// 手指滑着字幕、底栏收下去或者升上来时，哪一刻震（震动清单 2026-12-31，Ralph：「可以」）。
/// 走到一半那一刻震一下；松手时真的换了边、还没震过，补一下；在一半附近来回晃，不连着震。
public struct SlideFeel: Equatable, Sendable {
    /// 震过以后，要往回退过这么多才算又换了方向。
    public static let back = 0.15

    private var isDown: Bool
    private var hasPlayed = false

    /// `isDown`：手指按下时底栏收着没有。
    public init(isDown: Bool) { self.isDown = isDown }

    /// 底栏被推到了几分，1 是收完。
    public mutating func move(to share: Double) -> HandFeel? {
        let edge = hasPlayed ? Self.back : 0
        let next = isDown ? share > 0.5 - edge : share >= 0.5 + edge
        return turn(next)
    }

    /// 松手，底栏最后收着还是放着。被系统打断的不问。
    public mutating func end(isDown: Bool) -> HandFeel? { turn(isDown) }

    private mutating func turn(_ next: Bool) -> HandFeel? {
        guard next != isDown else { return nil }
        isDown = next
        hasPlayed = true
        return next ? .barDown : .barUp
    }
}

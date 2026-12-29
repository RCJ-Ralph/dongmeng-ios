import Foundation

/// 状态胶囊的圆和白键，这一下算不算点。都按手指自己的时刻算，不看处理到它时是几点：
/// 手机忙一下、松手处理晚了，快快点一下照样算（2026-12-29，和 `KeyTap` 同一个道理）。
/// 时间都是开机以来的秒数，和触摸事件的一样。
public struct NoticeTouch: Equatable, Sendable {
    /// 自己冒出来的，头这么久点不动：免得正要点别的，它忽然出来被点到（2026-12-27）。
    public static let shy = 1.0

    private var down = -Double.infinity
    private var up = -Double.infinity
    /// 处理到松手时是几点。
    private var seen = -Double.infinity
    private var born = -Double.infinity
    /// 手指还在屏幕上，或者松手还没轮到处理。
    public private(set) var isDown = false

    public init() {}

    public mutating func press(at time: Double) {
        down = time
        isDown = true
    }

    public mutating func release(at time: Double, seen now: Double) {
        up = time
        seen = now
        isDown = false
    }

    /// 胶囊自己冒出来了。
    public mutating func appear(at now: Double) { born = now }

    public func isTap(now: Double) -> Bool {
        // 键盘、开关控制这些没有手指，不看按了多久。
        guard isDown || now - seen < 0.1 else { return now - born >= Self.shy }
        let end = isDown ? now : up
        return end - born >= Self.shy && end - down <= KeyTap.limit
    }
}

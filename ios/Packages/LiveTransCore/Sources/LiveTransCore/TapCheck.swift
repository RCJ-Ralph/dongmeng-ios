import Foundation

/// 列表、日历、卡叠里，系统说「点了一下」以后再核对一遍：真的是点，还是长按、是滑。
/// 手机卡住时，按下、滑动、松手会并成一次送到，长按、滚动、翻页都来不及认，按键照样被叫到
/// （整轮 52775633971：按住一条记录 1 秒，菜单没弹，记录被打开了）。都按手指自己的时刻和走过的路算，和 `NoticeTouch` 同一个道理。
/// 时间都是开机以来的秒数，和触摸事件的一样。
public struct TapCheck: Equatable, Sendable {
    /// 挪过这么远是滑，不是点。系统的滚动也是从这里开始。
    public static let slop = 10.0
    /// 能长按的行，按到这么久是长按。
    public static let hold = 0.5
    /// 处理完松手这么久以内叫到的按键，都还是这根手指的。
    static let echo = 0.5

    private var down = -Double.infinity
    private var up = -Double.infinity
    /// 处理到松手时是几点。
    private var seen = -Double.infinity
    /// 离按下的地方最远到过多远。
    private var way = 0.0
    /// 手指还在屏幕上，或者松手还没轮到处理。
    public private(set) var isDown = false

    public init() {}

    public mutating func press(at time: Double) {
        down = time
        way = 0
        isDown = true
    }

    public mutating func move(to distance: Double) { way = max(way, distance) }

    public mutating func release(at time: Double, seen now: Double) {
        up = time
        seen = now
        isDown = false
    }

    /// `limit`：按到这么久就不算点，不能长按的地方不限。
    public func isTap(now: Double, within limit: Double = .infinity) -> Bool {
        // 旁白、键盘、开关控制没有手指。
        guard isDown || now - seen < Self.echo else { return true }
        return way <= Self.slop && (isDown ? now : up) - down < limit
    }
}

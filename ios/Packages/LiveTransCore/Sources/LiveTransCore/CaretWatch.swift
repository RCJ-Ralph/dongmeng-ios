import Foundation

/// 登录页的光标刚给了一格，主线程就卡住好几秒：系统当键盘的连接断了，自己把光标收走
/// （53260974278：拿到后卡 7 秒，12 次里这样的 3 次全掉，都在卡完 0.3 秒左右）。
/// 这里只管判断这一次收走该不该拦下来：光标刚拿到、主线程刚刚真的卡过、手指没有碰别处。一次拿到最多拦一次。
/// 时间都是开机以来的秒数，和触摸事件的一样。
public struct CaretWatch: Equatable, Sendable {
    /// 拿到以后隔这么久看一眼准不准时，一共看几眼。看完就停，不是一直跑的计时。
    public static let step = 0.2
    public static let looks = 5
    /// 晚了这么久才算卡住。
    public static let stuck = 1.0
    /// 缓过来以后这么久以内收走的，才算是卡出来的。
    public static let near = 2.0
    /// 系统收一次可能连着叫几下，这么久以内都算同一次。
    public static let same = 0.5

    private var got: Double?
    private var due = 0.0
    private var left = 0
    /// 卡完、缓过来的时刻。
    private var freed: Double?
    private var kept: Double?

    public init() {}

    /// 光标到了。
    public mutating func take(at now: Double) {
        self = CaretWatch()
        got = now
        due = now + Self.step
        left = Self.looks
    }

    /// 看一眼。回 true：隔 `step` 再看下一眼。
    public mutating func look(at now: Double) -> Bool {
        guard got != nil, left > 0 else { return false }
        left -= 1
        guard now - due <= Self.stuck else {
            freed = now
            left = 0
            return false
        }
        due = now + Self.step
        return left > 0
    }

    /// 切走 App、离开这一页、我们自己收的：不再管。
    public mutating func leave() { self = CaretWatch() }

    /// 有人要收光标，又不是我们自己收的。回 true：拦下来。`touched`：手指最近一次碰到这一格以外是什么时候。
    public mutating func keeps(at now: Double, touched: Double?) -> Bool {
        guard let got else { return false }
        if let touched, touched > got { return false }
        if let kept { return now - kept <= Self.same }
        let isStuck: Bool = if let freed { now - freed <= Self.near } else { left > 0 && now - due > Self.stuck }
        guard isStuck else { return false }
        kept = now
        return true
    }
}

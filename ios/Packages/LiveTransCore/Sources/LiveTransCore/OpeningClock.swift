/// 开场这一帧该往前走多少秒。
/// 屏幕那边每帧最多报 0.05 秒，这样偶尔卡一下不会一下跳到头；可手机一直慢、一秒只画得出几帧时，3.4 秒的开场会拖到二三十秒，
/// 人一直进不了主页。这里记着比真的时间落后了多少：落后不到 1.5 秒照原来那样走，再多的补上。
/// 一秒 20 帧以上的手机上，走法和原来一模一样。
public struct OpeningClock: Sendable {
    /// 最多落后这么多。
    static let slack = 1.5
    /// 一帧最多按这么久算：卡住 7 秒、切走再回来，都只当这么久。
    static let longest = 0.5

    private var last: Double?
    private(set) var behind = 0.0

    public init() {}

    /// `dt` 是屏幕那边报的，`now` 是这一刻。回这一帧该走多少。
    public mutating func step(_ dt: Double, at now: Double) -> Double {
        defer { last = now }
        guard let last else { return dt }
        behind = max(0, behind + min(Self.longest, now - last) - dt)
        guard behind > Self.slack else { return dt }
        let extra = behind - Self.slack
        behind = Self.slack
        return dt + extra
    }
}

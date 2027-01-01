import Foundation

/// 面对面的底栏什么时候自己收、什么时候自己回来（画板「滑一滑就专注」，2026-12-31 Ralph：「都照画板」）。
///
/// 只记「为什么收着」和「几点该收」，时刻由外面给。手指推着走的那一段在 `SlideFocus`。
public struct BarRest: Equatable, Sendable {
    /// 为什么收着：往回翻旧的，还是在说话。
    public enum Reason: Equatable, Sendable { case reading, talking }

    /// 我开口这么久以后自己收；不到就松手，什么都没说，不收。
    public static let soon: TimeInterval = 0.2
    /// 说着话把它叫出来，这么久没碰再收。
    public static let again: TimeInterval = 4

    public private(set) var reason: Reason?
    /// 几点该自己收；nil 是不会自己收。
    public private(set) var due: TimeInterval?
    private var isTalking = false
    private var isTouched = false
    /// 等的是刚开口那 0.2 秒，不是后来那 4 秒。
    private var isOpening = false

    public init() {}

    /// 我这边开始说。短频快两枚键都算；讨论里对方按他那枚不算，不用来叫。
    /// `isSpoken`：开着旁白，不自己收，免得手指下的东西没了。
    public mutating func talkBegan(at time: TimeInterval, isSpoken: Bool = false) {
        isTalking = !isSpoken
        due = isTalking ? time + Self.soon : nil
        isOpening = isTalking
    }

    /// 说完了：原来怎样就怎样，不来回跳。
    public mutating func talkEnded() {
        isTalking = false
        isOpening = false
        due = nil
    }

    /// 底栏收下去了。已经因为说话收着的，往回翻不改原因。
    public mutating func lowered(by reason: Reason) {
        if self.reason == nil { self.reason = reason }
        isOpening = false
        due = nil
    }

    /// 底栏出来了。还在说话，过一会儿没碰就再收。
    public mutating func raised(at time: TimeInterval) {
        reason = nil
        isOpening = false
        due = isTalking && !isTouched ? time + Self.again : nil
    }

    /// 手指按在字上、按在底栏上：按着不收，抬起来从头计时。
    public mutating func touched(_ isDown: Bool, at time: TimeInterval) {
        guard isTouched != isDown else { return }
        isTouched = isDown
        // 刚开口那 0.2 秒里手指本来就按着话筒，照样收。
        guard isTalking, reason == nil, !isOpening else { return }
        due = isDown ? nil : time + Self.again
    }

    /// 到点了，该收了。只回一次 true。
    public mutating func isDue(at time: TimeInterval) -> Bool {
        guard let due, time >= due else { return false }
        self.due = nil
        isOpening = false
        reason = .talking
        return true
    }

    /// 翻回最新一句了，底栏要不要自己回来：只有因为往回翻才收的，而且没在说话。
    public var returnsAtLatest: Bool { reason == .reading && !isTalking }
}

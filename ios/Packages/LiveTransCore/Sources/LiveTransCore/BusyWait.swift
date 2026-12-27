import Foundation

/// 用的人太多：声音留着，隔几秒再试，别催得太紧，也别和别人同时来。从第一次碰上算起，等够 20 秒还不行才提示。
public struct BusyWait: Sendable {
    public static let limit: TimeInterval = 20
    private var since: Date?

    public init() {}

    /// 隔几秒再试；nil 是等得太久，不试了。
    public mutating func next(at now: Date, delay: TimeInterval = .random(in: 3...5)) -> TimeInterval? {
        let start = since ?? now
        since = start
        return now.timeIntervalSince(start) + delay <= Self.limit ? delay : nil
    }
}

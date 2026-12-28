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

/// 一句话还没翻出来就断了，声音都还在：隔多久换一条连接从头再翻。nil 是不试了，照常提示。
public struct TurnRetry: Sendable {
    public enum Cause: Sendable {
        /// 线断了、上游断了、授权不认：马上再试一次就够。
        case dropped
        /// 用的人太多。
        case busy
        /// 服务说它正在重启。
        case startingUp
        /// 连不上门：多半是旧的已经关了、新的还没起来。
        case unreachable
    }

    private var wait = BusyWait()
    private var hasDropped = false
    private var hasWaited = false

    public init() {}

    /// 服务端报了这个错，留着声音再试该算哪一种；nil 是再试也一样（没配好、被拒绝、参数不对），直接提示。
    public static func cause(code: String, message: String = "") -> Cause? {
        if AgentProtocol.isBusy(code: code) { return .busy }
        if AgentProtocol.isStartingUp(code: code) { return .startingUp }
        return code == AgentProtocol.invalidAuthorization || AgentProtocol.isUpstreamDrop(code: code, message: message) ? .dropped : nil
    }

    /// 申请会话没成，过几秒会不会好：正在重启、连不上门、线刚断。额度用完、要重新登录、没有网的不算，马上提示。
    public static func isComingBack(_ error: Error) -> Bool {
        if let error = error as? CloudAPIError { return (502...504).contains(error.statusCode) }
        guard let code = (error as? URLError)?.code else { return false }
        return [.badServerResponse, .cannotConnectToHost, .networkConnectionLost].contains(code)
    }

    /// 等人少、等服务起来合在一起最多 20 秒，不占用断线的那一次。
    public mutating func next(_ cause: Cause, at now: Date, delay: TimeInterval = .random(in: 3...5)) -> TimeInterval? {
        guard cause != .dropped else {
            guard !hasDropped else { return nil }
            hasDropped = true
            return 0.4
        }
        // 第一次早一点试：可能只是闪了一下。
        let first: TimeInterval? = hasWaited ? nil : cause == .startingUp ? 2 : cause == .unreachable ? 0.4 : nil
        hasWaited = true
        return wait.next(at: now, delay: first ?? delay)
    }
}

/// 开过的话筒停了又没开成（刚挂电话、刚插拔耳机）：过一会儿再试，都不行再决定。
public struct ReopenPlan: Sendable {
    public enum Step: Equatable, Sendable {
        case retry(after: TimeInterval)
        /// 先留着这一段，等回到主屏、或者占着的那个结束。
        case wait
        case fail
    }

    private var delays: [TimeInterval] = [0.5, 1, 2]

    public init() {}

    public mutating func next(isTaken: Bool, inBackground: Bool) -> Step {
        guard delays.isEmpty else { return .retry(after: delays.removeFirst()) }
        return isTaken || inBackground ? .wait : .fail
    }
}

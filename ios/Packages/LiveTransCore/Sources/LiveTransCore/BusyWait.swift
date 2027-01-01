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

/// 单向翻译断线以后隔多久接一次、接到什么时候为止。头 20 秒催得紧；没在录音，20 秒接不上就算失败。
/// 正在录音就不停：一直接下去，间隔慢慢拉开；停了录音，再给 20 秒（2026-12-30 Ralph 定）。
public struct RelinkPace: Sendable {
    public static let limit: TimeInterval = 20
    static let longest: TimeInterval = 15
    private let start: Date
    private var deadline: Date
    private var delay: TimeInterval = 0.15

    public init(at now: Date) {
        start = now
        deadline = now + Self.limit
    }

    /// 下一次隔几秒。`isStuck`：上一次等了 8 秒没动静，已经等过了，头 20 秒里马上重来。
    public mutating func next(at now: Date, isStuck: Bool = false) -> TimeInterval {
        if isLate(at: now) {
            delay = min(Self.longest, max(2, delay) * 2)
        } else {
            delay = isStuck ? 0.2 : min(2, delay * 2)
        }
        return delay
    }

    public func isLate(at now: Date) -> Bool { now >= start + Self.limit }

    /// 不接了，照常提示。
    public mutating func isOver(at now: Date, isRecording: Bool) -> Bool {
        if isRecording, isLate(at: now) { deadline = now + Self.limit }
        return now >= deadline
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
    /// 这一句、或者它接着的前一段连上过：网是有的，后来说没有网多半是正在换网络。
    private var hasLinked = false
    /// 现在这条连接是通的。
    private var isLinked = false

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

    /// 这一句的连接通了。
    public mutating func linked() {
        hasLinked = true
        isLinked = true
    }

    /// 同一个人接着说，换一条连接：新的那一段从这里接着算。
    public func carriedOn() -> TurnRetry {
        var next = TurnRetry()
        next.hasLinked = hasLinked
        return next
    }

    /// 连接断了、没连上，该算哪一种；nil 是不试了，照常提示。
    /// 说到一半从 Wi-Fi 换到蜂窝：旧的断了，新的要过一两秒才接得上，这时系统会说没有网、找不到服务器。
    /// 连上过的就接着等，和连不上门一样最多 20 秒；从头就没有网的照旧马上提示。
    public func cause(of error: Error) -> Cause? {
        if let error = error as? AgentProtocolError { return Self.cause(code: error.description) ?? .dropped }
        let lost = hasLinked && !isLinked ? Cause.unreachable : .dropped
        guard let code = (error as? URLError)?.code else { return lost }
        switch code {
        case .timedOut, .dataNotAllowed: return nil
        case .badServerResponse, .cannotConnectToHost: return .unreachable
        case .notConnectedToInternet: return hasLinked ? lost : nil
        default: return lost
        }
    }

    /// 申请会话没成，这一句要不要接着等。
    public func comesBack(_ error: Error) -> Bool {
        if Self.isComingBack(error) { return true }
        guard hasLinked, let code = (error as? URLError)?.code else { return false }
        return [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed].contains(code)
    }

    /// 等人少、等服务起来合在一起最多 20 秒，不占用断线的那一次。
    public mutating func next(_ cause: Cause, at now: Date, delay: TimeInterval = .random(in: 3...5)) -> TimeInterval? {
        isLinked = false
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

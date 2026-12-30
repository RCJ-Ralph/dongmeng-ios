import Foundation

/// 面对面的两种用法：讨论（对方按自己那枚话筒）和短频快（话筒都在我手里，一人一句）。规则见 2026-12-29 的 spec.md。
public enum DuoTalk {
    /// 打开 App 时是哪一种。还没定，先保持讨论；以后要改只改这一处。
    public static let opensInDuo = false
    /// 设置里的「左手」开关存在这里，只存在这台手机，没选过是关着。
    public static let leftKey = "lt.duo.left"
    /// 松手以后多听这么久再收，话尾不被切掉。
    public static let tail: TimeInterval = 0.3
    /// 切过来时有一方锁着：正在说的这句最多再听这么久。
    public static let lastWords: TimeInterval = 3
    /// 停顿这么久，这一句就算说完了，不用等满。
    public static let pause: TimeInterval = 0.6
    /// 「翻正」只认轻点，按住超过这么久不算。
    public static let tapLimit: TimeInterval = 0.4
}

/// 按住我的话筒左右滑，换谁说。距离都是屏幕上的点，往对方那枚话筒的方向为正。
public struct DuoSlide: Equatable, Sendable {
    /// 滑过去这么远换对方说；从对方那边滑回来这么远换我说。
    public static let out: Double = 44
    public static let back: Double = 40

    /// 现在是对方在说。
    public private(set) var isFar = false
    /// 圈该在哪：0 在我的话筒上，1 在对方的话筒上。
    public private(set) var share: Double = 0
    /// 圈正跟着手指；刚换过去时不跟，让它自己吸过去。
    public private(set) var isTracking = true
    /// 在这一边走到过的最远处，界线从这里量：滑过头再往回，也是退 40 就换。
    private var edge: Double = 0

    public init() {}

    /// `reach`：两枚话筒圆心离多远。返回 true：刚好过了界线，换另一边说。
    public mutating func move(_ distance: Double, reach: Double) -> Bool {
        guard distance.isFinite, reach > 0 else { return false }
        if isFar {
            edge = max(edge, distance)
            if edge - distance > Self.back {
                isFar = false
                edge = distance
                share = 0
                isTracking = false
                return true
            }
            share = 1 - (edge - distance) / reach
            if edge - distance > 1 { isTracking = true }
        } else {
            edge = min(edge, distance)
            if distance - edge >= Self.out {
                isFar = true
                edge = distance
                share = 1
                isTracking = false
                return true
            }
            share = min(1, max(0, distance - edge) / reach)
            if distance - edge > 1 { isTracking = true }
        }
        return false
    }
}

/// 换用法，和换的那一刻正撞上有人在说话。
public struct DuoSwitch: Equatable, Sendable {
    /// 现在话筒由谁占着。
    public enum Talk: Equatable, Sendable {
        case nobody
        /// 手指按着，或者锁住了。
        case near(isLocked: Bool), far(isLocked: Bool)
    }

    /// 换到短频快以后，还在等上一句。
    public enum Leaving: Equatable, Sendable {
        /// 对方手指还按着：等对方松手。
        case hold
        /// 有一方锁着：听完正在说的这句就收锁。
        case lock(isNear: Bool)
    }

    /// 接下来要做什么。
    public enum Step: Equatable, Sendable {
        case none
        /// 换过去了。
        case turned
        /// 换过去了，锁着的那一方听完这句就收。
        case turnedAndEnds
    }

    /// 按了我的话筒会怎样。
    public enum Press: Equatable, Sendable {
        case talk
        /// 对方还没说完：圈顿一下，不开口。
        case refused
        /// 先把锁着的那句收掉，再开口。
        case takeOver
    }

    public private(set) var isDuo: Bool
    /// 我手指按着时点的：先记下，松手才换。
    public private(set) var wanted: Bool?
    public private(set) var leaving: Leaving?

    public init(isDuo: Bool = DuoTalk.opensInDuo) { self.isDuo = isDuo }

    /// 点了切换键。
    public mutating func ask(_ next: Bool, while talk: Talk) -> Step {
        guard next != isDuo else {
            wanted = nil
            return .none
        }
        // 短频快里有人在说，手指就一定按着，都等松手；只有上一句还没收完时除外。
        if isDuo, leaving == nil, talk != .nobody {
            wanted = next
            return .none
        }
        wanted = nil
        guard next else {
            // 对方还没说完又切回讨论：对方接着说，锁还在。
            isDuo = false
            leaving = nil
            return .turned
        }
        switch talk {
        case .near(isLocked: false):
            wanted = true
            return .none
        case .far(isLocked: false):
            leaving = .hold
        case .near(isLocked: true):
            leaving = .lock(isNear: true)
        case .far(isLocked: true):
            leaving = .lock(isNear: false)
        case .nobody:
            break
        }
        isDuo = true
        if case .lock = leaving { return .turnedAndEnds }
        return .turned
    }

    /// 没有人在说了。返回该换到哪一种，nil 是不用换。
    public mutating func fellQuiet() -> Bool? {
        leaving = nil
        defer { wanted = nil }
        guard let wanted, wanted != isDuo else { return nil }
        isDuo = wanted
        return wanted
    }

    public func pressed() -> Press {
        switch leaving {
        case nil: .talk
        case .hold: .refused
        case .lock: .takeOver
        }
    }
}

/// 换到短频快时锁着的那一句什么时候收：没人说就马上收；停顿了就收；最多再听 3 秒。
public struct DuoLastWords: Sendable {
    private var passed: TimeInterval = 0

    public init() {}

    /// `quiet`：已经安静了多久。
    public mutating func feed(_ seconds: TimeInterval, quiet: TimeInterval) -> Bool {
        passed += max(0, seconds)
        return quiet >= DuoTalk.pause || passed >= DuoTalk.lastWords
    }
}

/// 锁着时换到短频快，等着收锁。切回讨论就取消；再换过来从头数，前一次定的时间不算。
public struct DuoLockEnd: Sendable {
    private var words: DuoLastWords?
    private var count = 0

    public init() {}

    public var isOn: Bool { words != nil }

    /// 开始等。返回这一次的号码，到点时拿它来问 `isDue`。
    public mutating func begin() -> Int {
        words = DuoLastWords()
        count += 1
        return count
    }

    public mutating func cancel() { words = nil }

    /// 返回 true：该收了。
    public mutating func feed(_ seconds: TimeInterval, quiet: TimeInterval) -> Bool {
        words?.feed(seconds, quiet: quiet) == true
    }

    /// 到点了还没收，这一次还算不算数。
    public func isDue(_ ticket: Int) -> Bool { isOn && ticket == count }
}

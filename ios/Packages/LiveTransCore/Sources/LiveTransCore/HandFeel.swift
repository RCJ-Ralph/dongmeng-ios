import Foundation

/// 整套新手感一起调轻重，只改 `now` 这一个数。Ralph 2026-12-29 真机摸过「试震」：「全部改成重」。
/// 只乘力度，锐度和时间不变；到 1 封顶。退回系统震动的那条路不乘。
public enum HandLevel {
    /// 中档是 1，重档是 1.3，和「试震」里的一样。
    public static let now = 1.3

    static func lift(_ strength: Double) -> Double { min(1, strength * now) }
}

/// 手里的感觉，每种有名字（2026-12-29 Ralph：「这块全听你的」）。数字都在这里，和试震那个小 App 是同一份。
public enum HandFeel: String, CaseIterable, Sendable {
    /// 圆键：专注、菜单、叉、＋、模式键、点语言名展开、提示胶囊的小圆。手指一碰到就震。
    case key
    /// 按下话筒、单向开始收音、开始录音。
    case talk
    /// 松开话筒、单向停下、停止录音。
    case up
    /// 滑到头扣上：前后两小下。
    case lock
    /// 按住中线，像被吸住。
    case line
    /// 中线拉到头。
    case taut
    /// 中线经过正中、连点两下回到正中：都比吸住轻。
    case middle, home
    /// 小格：转盘、刻度条、选日期、换位置；`letter` 是换字母那一格，重一点。
    case dial, letter
    /// 对调语言：一脆一闷。
    case swap
    /// 推过进出专注的那条线。
    case push
    /// 锁住的话筒太久没人说话，自己结束。
    case fade
    /// 现在用不了：没有麦克风权限，红的、黄的提示冒出来。
    case no
    /// 登录这一路（2026-12-30 Jason 定）：成功、橙点碰到话筒、没登录成。落下的最重，成功的最轻。
    case signedIn, land, refused
    /// 单向滑字幕，底栏收下去、升上来（2026-12-31 Ralph：「可以」）：一样重，收的闷一点，升的脆一点。
    case barDown, barUp
    /// 下面几种不在方案的 12 种里，照原来的震：存好了、删掉了、拿起一张卡、左滑过了删除线。
    case saved, deleted, lifted, past

    /// 登录着打开，橙点落下只要这么重。
    public static let softLanding = 0.75
    /// 不是账户、密码不对的（没网、超时、服务忙、点得太频繁）只要这么重。
    public static let softRefusal = 0.6

    /// 一小段震动。时间是毫秒，力度、锐度 0…1。
    public enum Piece: Equatable, Sendable {
        /// 短促一下：什么时候、多重、多脆。
        case tap(Double, Double, Double)
        /// 连续震：什么时候、多长、开头多重、结尾多重、多脆。
        case hum(Double, Double, Double, Double, Double)
    }

    /// 真正放出去的：方案页的中档乘上 `HandLevel.now`。空的就是一直用系统震动。
    public var pieces: [Piece] {
        middle.map { piece in
            switch piece {
            case let .tap(at, strength, sharp): .tap(at, HandLevel.lift(strength), sharp)
            case let .hum(at, length, from, to, sharp): .hum(at, length, HandLevel.lift(from), HandLevel.lift(to), sharp)
            }
        }
    }

    /// 方案页的中档，原数。
    var middle: [Piece] {
        switch self {
        case .key: [.tap(0, 0.45, 0.6)]
        case .talk: [.tap(0, 0.8, 0.25), .hum(12, 45, 0.3, 0, 0.1)]
        case .up: [.tap(0, 0.4, 0.8)]
        case .lock: [.tap(0, 0.5, 0.5), .tap(45, 0.9, 0.75)]
        case .line: [.hum(0, 65, 0.07, 0.45, 0.12), .tap(73, 0.8, 0.5)]
        case .taut: [.tap(0, 0.5, 0.4)]
        case .middle: [.tap(0, 0.45, 0.6)]
        case .home: [.tap(0, 0.5, 0.5)]
        case .dial: [.tap(0, 0.35, 0.7)]
        case .letter: [.tap(0, 0.65, 0.5)]
        case .swap: [.tap(0, 0.5, 0.85), .tap(75, 0.5, 0.25)]
        case .push: [.tap(0, 0.9, 0.3)]
        case .fade: [.hum(0, 260, 0.45, 0, 0.1)]
        case .no: [.tap(0, 0.65, 0.08), .tap(110, 0.65, 0.08)]
        case .signedIn: [.tap(0, 0.35, 0.85)]
        case .land: [.tap(0, 0.65, 0.35), .hum(12, 140, 0.28, 0, 0.1)]
        case .refused: [.tap(0, 0.55, 0.08)]
        case .barDown: [.tap(0, 0.35, 0.3)]
        case .barUp: [.tap(0, 0.35, 0.7)]
        case .saved, .deleted, .lifted, .past: []
        }
    }

    /// 系统震动：手机放不了上面那些、引擎还没醒的时候顶上，不会一下都没有。和 2026-12-28 加大一档以后的力度一样。
    public enum Plain: Equatable, Sendable {
        case soft(Double), medium(Double), heavy(Double), rigid(Double)
        case success, warning
    }

    public var plain: Plain {
        switch self {
        case .key, .up, .swap, .push, .fade, .past: .medium(0.9)
        case .talk, .deleted, .lifted: .heavy(1)
        case .lock: .rigid(1)
        case .line: .medium(0.8)
        case .taut, .dial, .barUp: .rigid(0.6)
        case .barDown: .soft(0.8)
        case .letter: .rigid(0.8)
        case .middle, .home: .rigid(0.5)
        case .no: .warning
        // 系统的「成功」「警告」都是两下，这三种只许一下；轻重次序和上面一样。
        case .signedIn: .medium(0.7)
        case .refused: .heavy(0.85)
        case .land: .heavy(1)
        case .saved: .success
        }
    }

    /// 强度曲线会压到同一份里所有的震动上，所以每段连续震各做一份，短促的放在一份里，一起放。
    public var parts: [[Piece]] {
        var taps = [Piece](), all = [[Piece]]()
        for piece in pieces {
            if case .tap = piece { taps.append(piece) } else { all.append([piece]) }
        }
        return taps.isEmpty ? all : all + [taps]
    }
}

/// 拖着的时候一直震，越来越紧。都给 0…1 的力度，1 是到头。
public enum HandPull: String, CaseIterable, Sendable {
    /// 往锁那边滑。
    case lock
    /// 往上推，进出专注。
    case push
    /// 中线拉过了头。
    case taut

    /// `share`：走到哪了，0 刚开始，1 到头。
    public func strength(_ share: Double) -> Double {
        let share = share.isFinite ? min(1, max(0, share)) : 0
        let middle = switch self {
        case .lock: 0.35 * share * share
        case .push: 0.08 + 0.37 * share
        case .taut: 0.08 + 0.42 * share
        }
        return HandLevel.lift(middle)
    }

    public var sharpness: Double {
        switch self {
        case .lock: 0.2
        case .push: 0.15
        case .taut: 0.05
        }
    }

    /// 改力度，每秒最多 60 次。
    public static let gap = 1.0 / 60
}

/// 小格震得多快、多重：转得越快越轻，连成一串细密的；每秒最多 25 下，挤不下的跳过，不排队，停手就没有了。
public struct HandPace: Equatable, Sendable {
    /// 两下至少隔这么久。比 1/25 多一点点，任何一秒里都不超过 25 下。
    public static let gap = 0.041
    /// 停这么久再动，算重新开始，第一格照原来的重量。
    static let rest = 0.25

    private var last: Double?
    /// 上一次过格，包括跳过没震的。
    private var passed: Double?

    public init() {}

    /// 过了一格。`time`：秒。返回该多重（乘在原来的力度上），nil 是这一格不震。
    public mutating func pass(at time: Double) -> Double? {
        let since = passed.map { max(0.001, time - $0) } ?? .infinity
        passed = time
        if let last, time >= last, time - last < Self.gap { return nil }
        last = time
        guard since < Self.rest else { return 1 }
        // 方案页的算法：一毫秒走百分之几，一格是 4%。
        return min(1, max(0.35, 1 - 4 / (since * 1000) * 1.6))
    }
}

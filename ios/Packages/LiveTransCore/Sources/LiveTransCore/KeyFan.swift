import CoreGraphics
import Foundation

/// 面对面的商标键分裂出小键、收回去，和进出专注界面的整套动作（画板「专注界面」，2026-12-27 做进 App）。
///
/// 每个量一根弹簧，都从当下的位置和速度接着走，半路改主意也不跳。数值和画板逐帧一样。
public struct KeyFan: Equatable, Sendable {
    /// 小键，按分裂出来的先后。
    public enum Petal: Int, CaseIterable, Sendable {
        /// 缩放键：进出专注。
        case zoom
        case menu
        /// 录音键，只在专注时有：平时面板上已经有一个。
        case record
    }

    /// 现在要去哪。
    public struct Goal: Equatable, Sendable {
        public var isOpen: Bool
        /// 按住商标键长出来的：只有缩放键，还连着一小段。
        public var isHolding: Bool
        /// 已经推到缩放键上：断开。
        public var isPushed: Bool
        /// 手指停在哪个小键上。
        public var held: Petal?
        public var isFocused: Bool
        /// 胶囊还连着商标键：等它融回去再分裂。
        public var waits: Bool
        /// 侧边菜单开着、正被拖开时，商标收成「×」多少；0 是菜单关着。
        public var menuFold: CGFloat
        /// 侧边菜单正开着、正被拖着：小键赶紧收回去。
        public var isHurried: Bool
        /// 平时也有第三枚：换面对面的用法（讨论、短频快）。专注时那个位置是录音键。
        public var hasSwitch: Bool
        /// 正上方那一枚有没有：讨论里没有，短频快那里是录音键（2026-12-31 起进出专注不再靠它）。
        public var hasTop: Bool
        /// 手指正推着字幕，把底栏带到了几分；没在推是 nil。
        public var pushed: CGFloat?
        /// 单向：没有中线、没有商标键，录音键和话筒就跟在底栏后面，晚半拍（单向滑动专注，2026-12-31）。
        public var trails: Bool

        public init(isOpen: Bool = false, isHolding: Bool = false, isPushed: Bool = false, held: Petal? = nil,
                    isFocused: Bool = false, waits: Bool = false, menuFold: CGFloat = 0, isHurried: Bool = false,
                    hasSwitch: Bool = false, hasTop: Bool = true, pushed: CGFloat? = nil, trails: Bool = false) {
            self.isOpen = isOpen
            self.isHolding = isHolding
            self.isPushed = isPushed
            self.held = held
            self.isFocused = isFocused
            self.waits = waits
            self.menuFold = menuFold
            self.isHurried = isHurried
            self.hasSwitch = hasSwitch
            self.hasTop = hasTop
            self.pushed = pushed
            self.trails = trails
        }

        fileprivate var fold: CGFloat { isOpen && !isHolding ? 1 : menuFold }

        fileprivate var count: Int { isHolding ? 1 : isFocused || hasSwitch ? 3 : 2 }

        /// `focus` 停下来在哪。
        fileprivate var focusRest: CGFloat { trails ? pushed ?? (isFocused ? 1 : 0) : isFocused ? 1 : 0 }
    }

    private struct Spring: Equatable, Sendable {
        var value: CGFloat = 0
        var velocity: CGFloat = 0

        mutating func pull(to target: CGFloat, response: CGFloat, damping: CGFloat, _ h: CGFloat) {
            let w = 2 * CGFloat.pi / response
            velocity += (-w * w * (value - target) - 2 * damping * w * velocity) * h
            value += velocity * h
        }

        func isStill(at target: CGFloat, within near: CGFloat = 0.002, speed: CGFloat = 0.02) -> Bool {
            abs(value - target) < near && abs(velocity) < speed
        }
    }

    private var outs = [Spring](repeating: Spring(), count: 3)
    private var presses = [Spring](repeating: Spring(), count: 3)
    private var foldSpring = Spring()
    private var linkSpring = Spring()
    private var swellSpring = Spring()
    private var focusSpring = Spring()
    private var trailSpring = Spring()
    private var sinkSpring = Spring()
    /// 底栏被手指带离了 `focus`，要自己走回去；平时两个一直一样。
    private var isSinkFree = false
    private var wasPushed = false
    private var age: CGFloat = 0
    private var wasOpen = false
    /// 这一次出来几个小键；收回途中不变。
    public private(set) var count = 2
    /// 这一次有没有正上方那一枚；收回途中不变。
    public private(set) var hasTop = true
    /// 还有小键没收干净。
    public private(set) var isOut = false
    /// 减弱动态效果时淡入多少，平时一直是 1。
    public private(set) var fade: CGFloat = 1

    /// 这个小键出来多少，到位是 1，会冲过一点再回来。
    public func out(_ petal: Petal) -> CGFloat { outs[petal.rawValue].value }
    /// 按下多少。
    public func press(_ petal: Petal) -> CGFloat { presses[petal.rawValue].value }
    /// 商标点阵收成「×」多少。
    public var fold: CGFloat { foldSpring.value }
    /// 按住时还连着的那一截有多结实，蓝边也跟着它。
    public var link: CGFloat { linkSpring.value }
    /// 商标键鼓起来多少。
    public var swell: CGFloat { swellSpring.value }
    /// 0 平时，1 专注。
    public var focus: CGFloat { focusSpring.value }
    /// 底栏沉下去多少。平时就是 `focus`；手指推着字幕时先跟手指走，松手再由弹簧走完。
    public var sink: CGFloat { sinkSpring.value }
    /// 尾巴追到哪了。
    public var trail: CGFloat { trailSpring.value }
    /// 商标键转得多快，两笔的末端慢半拍。
    public var spin: CGFloat { 135 * foldSpring.velocity - 180 * focusSpring.velocity }

    /// 小键后面压暗多少，我方字幕也跟着它变淡。
    public var shade: CGFloat {
        guard isOut else { return 0 }
        let furthest = outs.prefix(count).map(\.value).max() ?? 0
        return furthest > 0.002 ? max(0, min(1, furthest)) * fade : 0
    }

    /// 第 `i` 个位置这一次有没有键。
    private func has(_ i: Int) -> Bool { i < count && (i > 0 || hasTop) }

    public init() {}

    /// 直接停在 `goal`。
    public init(settled goal: Goal) { settle(goal) }

    /// 界面停稳了、小键也收干净了，胶囊才能出来。
    public func isClear(for goal: Goal) -> Bool {
        !isOut && !goal.isOpen && abs(focus - (goal.isFocused ? 1 : 0)) < 0.04
    }

    // MARK: - 一帧一帧走

    /// 走 `dt` 秒。还在动返回 true。
    public mutating func step(_ dt: Double, to goal: Goal, isCalm: Bool = false) -> Bool {
        let time = CGFloat(dt)
        let waits = goal.waits && goal.isOpen && outs[goal.hasTop ? 0 : 1].value < 0.01
        if goal.isOpen {
            isOut = true
            hasTop = goal.hasTop
            if goal.isOpen != wasOpen {
                count = goal.count
                age = 0
            } else {
                if goal.count != count {
                    count = goal.count
                    age = 0
                }
                age = waits ? 0 : age + time
            }
        } else {
            age = wasOpen ? 0 : age + time
        }
        wasOpen = goal.isOpen

        let focusTo: CGFloat = goal.isFocused ? 1 : 0
        let isLinked = goal.isOpen && goal.isHolding && !goal.isPushed
        let foldTo = goal.fold
        if isCalm {
            fade = max(0, min(1, (isFading ? fade : 0) + (goal.isOpen ? 1 : -1) * time / 0.18))
            isFading = true
            for i in 0..<3 { outs[i] = Spring(value: fade > 0 && has(i) ? 1 : 0) }
            foldSpring = Spring(value: foldTo)
            linkSpring = Spring(value: isLinked ? 1 : 0)
            focusSpring = Spring(value: goal.focusRest)
            trailSpring = focusSpring
            sinkSpring = Spring(value: goal.pushed ?? focusTo)
            swellSpring = Spring()
        } else {
            fade = 1
            isFading = false
            // 单向是底栏先走，别的追着它。
            if goal.trails { moveSink(time, goal, focusTo: focusTo) }
            move(time, goal, waits: waits, isLinked: isLinked, foldTo: foldTo, focusTo: goal.trails ? sinkSpring.value : focusTo)
            if !goal.trails { moveSink(time, goal, focusTo: focusTo) }
        }
        var rest = time
        while rest > 0 {
            let h = min(rest, 0.004)
            for i in 0..<3 {
                presses[i].pull(to: goal.held?.rawValue == i ? 1 : 0, response: 0.22, damping: 0.75, h)
            }
            rest -= 0.004
        }

        let isStill = !waits && isAtRest(goal, isCalm: isCalm, foldTo: foldTo, focusTo: focusTo)
        if isStill { settle(goal, isCalm: isCalm) }
        if !goal.isOpen, outs.allSatisfy({ $0.value < 0.03 }) { isOut = false }
        return !isStill
    }

    /// 减弱动态效果：`fade` 从 0 走起，不是从平时的 1。
    private var isFading = false

    private mutating func move(_ time: CGFloat, _ goal: Goal, waits: Bool, isLinked: Bool, foldTo: CGFloat, focusTo: CGFloat) {
        let before = outs.map(\.value)
        let isOpen = goal.isOpen
        let outResponse: CGFloat = isOpen ? 0.56 : goal.isHurried ? 0.25 : 0.42, outDamping: CGFloat = isOpen ? 0.72 : 1
        let linkTo: CGFloat = isLinked ? 1 : 0, linkResponse: CGFloat = isLinked ? 0.3 : 0.24
        // 按住时轻轻地一伸一缩，告诉人往上推。
        let linkedOut: CGFloat = 0.86 + 0.035 * sin(age * 4)
        var targets = [CGFloat](repeating: 0, count: 3)
        for i in 0..<count where has(i) {
            // 一个接一个出来，收回时倒过来。
            let late: CGFloat = isOpen ? CGFloat(i) * 0.06 : CGFloat(count - 1 - i) * (goal.isHurried ? 0.018 : 0.045)
            let isDue = age > late
            if isOpen {
                targets[i] = waits || !isDue ? 0 : (isLinked ? linkedOut : 1)
            } else {
                targets[i] = isDue ? 0 : 1
            }
        }
        // 菜单开着时「×」紧跟着页面，不弹。
        let isFollowing = goal.isHurried || goal.menuFold > 0.01
        let foldResponse: CGFloat = isFollowing ? 0.2 : 0.5, foldDamping: CGFloat = isFollowing ? 1 : 0.78
        var rest = time
        while rest > 0 {
            let h = min(rest, 0.004)
            for i in 0..<3 { outs[i].pull(to: targets[i], response: outResponse, damping: outDamping, h) }
            foldSpring.pull(to: foldTo, response: foldResponse, damping: foldDamping, h)
            linkSpring.pull(to: linkTo, response: linkResponse, damping: 1, h)
            swellSpring.pull(to: 0, response: 0.36, damping: 0.5, h)
            focusSpring.pull(to: focusTo, response: goal.trails ? 0.3 : 0.56, damping: goal.trails ? 0.8 : 1, h)
            trailSpring.pull(to: focusSpring.value, response: 0.11, damping: 1, h)
            rest -= 0.004
        }
        for i in 0..<3 {
            // 断开的那一下缩一缩，融回来的那一下鼓一鼓。
            if isOpen, before[i] < 0.87, outs[i].value >= 0.87 { swellSpring.velocity -= 0.5 }
            if !isOpen, before[i] > 0.14, outs[i].value <= 0.14 { swellSpring.velocity += 0.75 }
            if outs[i].value < 0 { outs[i] = Spring(value: 0, velocity: max(0, outs[i].velocity)) }
        }
    }

    /// 手指推着：紧跟着手指，只抹掉一点点抖。松手：带着手指的快慢走完，不冲过头。
    private mutating func moveSink(_ time: CGFloat, _ goal: Goal, focusTo: CGFloat) {
        if let pushed = goal.pushed {
            let before = sinkSpring.value
            var next = before + (pushed - before) * (1 - exp(-time / 0.038))
            if abs(next - pushed) < 0.0005 { next = pushed }
            sinkSpring = Spring(value: next, velocity: (sinkSpring.velocity + (next - before) / max(time, 0.001)) / 2)
            isSinkFree = true
        } else if isSinkFree || goal.trails {
            if wasPushed {
                let most = 12.5 * abs(focusTo - sinkSpring.value)
                sinkSpring.velocity = max(-most, min(most, sinkSpring.velocity))
            }
            var rest = time
            while rest > 0 {
                sinkSpring.pull(to: focusTo, response: goal.trails ? 0.5 : 0.46, damping: 1, min(rest, 0.004))
                rest -= 0.004
            }
        } else {
            sinkSpring = focusSpring
        }
        wasPushed = goal.pushed != nil
    }

    private func isAtRest(_ goal: Goal, isCalm: Bool, foldTo: CGFloat, focusTo: CGFloat) -> Bool {
        guard !(goal.isOpen && goal.isHolding), linkSpring.value < 0.004 else { return false }
        for i in 0..<3 where abs(presses[i].value - (goal.held?.rawValue == i ? 1 : 0)) >= 0.01 { return false }
        if isCalm { return fade == (goal.isOpen ? 1 : 0) }
        for i in 0..<3 where !outs[i].isStill(at: goal.isOpen && has(i) ? 1 : 0) { return false }
        if let pushed = goal.pushed {
            guard sinkSpring.value == pushed else { return false }
        } else if !sinkSpring.isStill(at: focusTo, within: 0.0008, speed: 0.01) {
            return false
        }
        return abs(trailSpring.value - goal.focusRest) < 0.002 && foldSpring.isStill(at: foldTo) && swellSpring.isStill(at: 0, within: 0.001)
            && focusSpring.isStill(at: goal.focusRest, within: 0.0008, speed: 0.01)
    }

    private mutating func settle(_ goal: Goal, isCalm: Bool = false) {
        if goal.isOpen {
            count = goal.count
            hasTop = goal.hasTop
        }
        for i in 0..<3 {
            outs[i] = Spring(value: goal.isOpen && has(i) ? 1 : 0)
            presses[i] = Spring(value: goal.held?.rawValue == i ? 1 : 0)
        }
        foldSpring = Spring(value: goal.fold)
        linkSpring = Spring(value: goal.isOpen && goal.isHolding && !goal.isPushed ? 1 : 0)
        swellSpring = Spring()
        focusSpring = Spring(value: goal.focusRest)
        trailSpring = focusSpring
        sinkSpring = Spring(value: goal.pushed ?? (goal.isFocused ? 1 : 0))
        isSinkFree = goal.pushed != nil
        wasPushed = isSinkFree
        isOut = goal.isOpen
        wasOpen = goal.isOpen
        fade = isCalm && !goal.isOpen ? 0 : 1
        isFading = isCalm
    }
}

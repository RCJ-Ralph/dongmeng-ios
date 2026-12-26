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

        public init(isOpen: Bool = false, isHolding: Bool = false, isPushed: Bool = false, held: Petal? = nil,
                    isFocused: Bool = false, waits: Bool = false, menuFold: CGFloat = 0, isHurried: Bool = false) {
            self.isOpen = isOpen
            self.isHolding = isHolding
            self.isPushed = isPushed
            self.held = held
            self.isFocused = isFocused
            self.waits = waits
            self.menuFold = menuFold
            self.isHurried = isHurried
        }

        fileprivate var fold: CGFloat { isOpen && !isHolding ? 1 : menuFold }

        fileprivate var count: Int { isHolding ? 1 : isFocused ? 3 : 2 }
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
    private var age: CGFloat = 0
    private var wasOpen = false
    /// 这一次出来几个小键；收回途中不变。
    public private(set) var count = 2
    /// 还有小键没收干净。
    public private(set) var isOut = false
    /// 减弱动态效果时淡入多少，平时一直是 1。
    public private(set) var fade: CGFloat = 1
    /// 手指正拖着面板。
    public private(set) var isDragging = false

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

    public init() {}

    /// 直接停在 `goal`。
    public init(settled goal: Goal) { settle(goal) }

    /// 界面停稳了、小键也收干净了，胶囊才能出来。
    public func isClear(for goal: Goal) -> Bool {
        !isDragging && !isOut && !goal.isOpen && abs(focus - (goal.isFocused ? 1 : 0)) < 0.04
    }

    // MARK: - 手指拖着面板

    /// 面板往下划了 `share`，0 是原位，1 是完全沉下去。两头都有一点拉不动的感觉。
    public mutating func drag(to share: CGFloat) {
        isDragging = true
        let soft: CGFloat = 0.18
        focusSpring.value = share < 0 ? share * soft : share > 1 ? 1 + (share - 1) * soft : share
        focusSpring.velocity = 0
    }

    /// 松手。`velocity`：每秒走几个整程。返回该不该进专注。
    public mutating func drop(velocity: CGFloat) -> Bool {
        guard isDragging else { return focus > 0.5 }
        isDragging = false
        focusSpring.velocity = max(-6, min(6, velocity))
        return focusSpring.value + focusSpring.velocity * 0.16 > 0.5
    }

    // MARK: - 一帧一帧走

    /// 走 `dt` 秒。还在动返回 true。
    public mutating func step(_ dt: Double, to goal: Goal, isCalm: Bool = false) -> Bool {
        let time = CGFloat(dt)
        let waits = goal.waits && goal.isOpen && outs[0].value < 0.01
        if goal.isOpen {
            isOut = true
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
        if isCalm, !isDragging {
            fade = max(0, min(1, (isFading ? fade : 0) + (goal.isOpen ? 1 : -1) * time / 0.18))
            isFading = true
            for i in 0..<3 { outs[i] = Spring(value: fade > 0 && i < count ? 1 : 0) }
            foldSpring = Spring(value: foldTo)
            linkSpring = Spring(value: isLinked ? 1 : 0)
            focusSpring = Spring(value: focusTo)
            trailSpring = focusSpring
            swellSpring = Spring()
        } else {
            fade = 1
            isFading = false
            move(time, goal, waits: waits, isLinked: isLinked, foldTo: foldTo, focusTo: focusTo)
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
        for i in 0..<count {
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
            if !isDragging { focusSpring.pull(to: focusTo, response: 0.56, damping: 1, h) }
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

    private func isAtRest(_ goal: Goal, isCalm: Bool, foldTo: CGFloat, focusTo: CGFloat) -> Bool {
        guard !isDragging, !(goal.isOpen && goal.isHolding), linkSpring.value < 0.004 else { return false }
        for i in 0..<3 where abs(presses[i].value - (goal.held?.rawValue == i ? 1 : 0)) >= 0.01 { return false }
        if isCalm { return fade == (goal.isOpen ? 1 : 0) }
        for i in 0..<3 where !outs[i].isStill(at: goal.isOpen && i < count ? 1 : 0) { return false }
        return abs(trailSpring.value - focusTo) < 0.002 && foldSpring.isStill(at: foldTo) && swellSpring.isStill(at: 0, within: 0.001)
            && focusSpring.isStill(at: focusTo, within: 0.0008, speed: 0.01)
    }

    private mutating func settle(_ goal: Goal, isCalm: Bool = false) {
        if goal.isOpen { count = goal.count }
        for i in 0..<3 {
            outs[i] = Spring(value: goal.isOpen && i < count ? 1 : 0)
            presses[i] = Spring(value: goal.held?.rawValue == i ? 1 : 0)
        }
        foldSpring = Spring(value: goal.fold)
        linkSpring = Spring(value: goal.isOpen && goal.isHolding && !goal.isPushed ? 1 : 0)
        swellSpring = Spring()
        focusSpring = Spring(value: goal.isFocused ? 1 : 0)
        trailSpring = focusSpring
        isOut = goal.isOpen
        wasOpen = goal.isOpen
        fade = isCalm && !goal.isOpen ? 0 : 1
        isFading = isCalm
    }
}

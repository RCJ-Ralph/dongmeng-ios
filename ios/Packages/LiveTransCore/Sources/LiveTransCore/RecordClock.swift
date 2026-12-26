import CoreGraphics
import Foundation

/// 录音时间放在底下（画板「专注界面」，2026-12-27 做进 App）。
///
/// 平时在面板里、两种语言正中间，转盘展开时挪到底部正中；专注时装进键里，键拉长到和话筒一样大：
/// 单向是录音键，面对面是商标键（胶囊展开、小键开着时先让位，小键开着时改由录音小键拉长）。
public struct RecordClock: Equatable, Sendable {
    public struct Goal: Equatable, Sendable {
        public var isRecording: Bool
        /// 面对面专注时，商标键现在该不该装着时间。单向不看这个，录着就装着。
        public var isCarried: Bool
        /// 录满 100 分钟，多一位数。
        public var isWide: Bool
        public var isFace: Bool

        public init(isRecording: Bool = false, isCarried: Bool = false, isWide: Bool = false, isFace: Bool = false) {
            self.isRecording = isRecording
            self.isCarried = isCarried
            self.isWide = isWide
            self.isFace = isFace
        }

        /// 时间占多宽：键从 44 长到 96，满 100 分钟是 105。
        public var width: CGFloat { isWide ? 61 : 52 }
        /// 停稳以后商标键拉长多少。
        public var pill: CGFloat { isFace && isRecording && isCarried ? width : 0 }
    }

    /// 多一位数的那一刻。
    public static let wideSeconds = 6000

    private struct Spring: Equatable, Sendable {
        var value: CGFloat
        var velocity: CGFloat = 0

        mutating func pull(to target: CGFloat, response: CGFloat, damping: CGFloat, _ h: CGFloat) {
            let w = 2 * CGFloat.pi / response
            velocity += (-w * w * (value - target) - 2 * damping * w * velocity) * h
            value += velocity * h
        }

        func isStill(at target: CGFloat, within near: CGFloat = 0.002) -> Bool {
            abs(value - target) < near && abs(velocity) < 0.02
        }
    }

    private var shownSpring: Spring
    private var carrySpring: Spring
    private var widthSpring: Spring

    /// 录音开着的程度。
    public var shown: CGFloat { shownSpring.value }
    /// 键拉长装时间的程度。
    public var carry: CGFloat { carrySpring.value }
    public var width: CGFloat { widthSpring.value }

    /// 直接停在 `goal`。
    public init(settled goal: Goal = Goal()) {
        shownSpring = Spring(value: goal.isRecording ? 1 : 0)
        carrySpring = Spring(value: Self.carried(goal))
        widthSpring = Spring(value: goal.width)
    }

    private static func carried(_ goal: Goal) -> CGFloat { goal.isRecording && (goal.isCarried || !goal.isFace) ? 1 : 0 }

    /// 走 `dt` 秒。还在动返回 true。减弱动态效果时 0.2 秒匀速，不回弹。
    public mutating func step(_ dt: Double, to goal: Goal, isCalm: Bool = false) -> Bool {
        let showTo: CGFloat = goal.isRecording ? 1 : 0, carryTo = Self.carried(goal)
        if isCalm {
            func near(_ value: CGFloat, _ target: CGFloat) -> CGFloat {
                let most = CGFloat(dt / 0.2), left = target - value
                return abs(left) <= most ? target : value + (left > 0 ? most : -most)
            }
            shownSpring = Spring(value: near(shown, showTo))
            carrySpring = Spring(value: near(carry, carryTo))
            widthSpring = Spring(value: goal.width)
            return shown != showTo || carry != carryTo
        }
        // 单向的键跟着录音一起长、一起收，只有一条弹簧。
        let carryResponse: CGFloat = goal.isFace && carryTo == 0 ? 0.32 : 0.46
        var rest = CGFloat(dt)
        while rest > 0 {
            let h = min(rest, 0.004)
            shownSpring.pull(to: showTo, response: 0.46, damping: 1, h)
            carrySpring.pull(to: carryTo, response: carryResponse, damping: carryTo > 0 ? 0.82 : 1, h)
            if carry < 0 { carrySpring = Spring(value: 0, velocity: max(0, carrySpring.velocity)) }
            widthSpring.pull(to: goal.width, response: 0.46, damping: 1, h)
            rest -= 0.004
        }
        let isStill = shownSpring.isStill(at: showTo) && carrySpring.isStill(at: carryTo) && widthSpring.isStill(at: goal.width, within: 0.02)
        if isStill { self = RecordClock(settled: goal) }
        return !isStill
    }

    // MARK: - 画多少

    /// 面板里的时间，393 画板的中线：收成一条时在语言代码中间，转盘展开时在底部正中。
    public static func panelY(dial: CGFloat) -> CGFloat { dial > 0.45 ? 799 : 735.5 }

    /// 面板里的时间看得清多少。面板升起来的途中就开始浮现，挪位置时先淡完再出来。
    public func panelOpacity(focus: CGFloat, dial: CGFloat) -> CGFloat {
        let place = dial > 0.45 ? clamp((dial - 0.7) / 0.28) : clamp(1 - dial / 0.28)
        return clamp((shown - 0.2) / 0.6) * smooth((0.5 - clamp(focus)) / 0.36) * place
    }

    /// 单向：录音键拉长多少，和里面的时间看得清多少。
    public func recordKey(focus: CGFloat) -> (stretch: CGFloat, opacity: CGFloat) {
        let z = clamp(focus)
        return (max(0, width * z * carry), smooth((carry * z - 0.42) / 0.5))
    }

    /// 面对面：商标键拉长多少。
    public func pill(focus: CGFloat) -> CGFloat { width * carry * smooth((clamp(focus) - 0.55) / 0.4) }

    /// 面对面：商标键里的时间、外面那圈橙边看得清多少。`merge`、`out`：胶囊还压在上面时先让开；`fan`：小键出来了多少。
    public func brandKey(focus: CGFloat, merge: CGFloat, out: CGFloat, hasNotice: Bool, fan: CGFloat) -> (time: CGFloat, rim: CGFloat) {
        let share = pill(focus: focus) / width
        let spare = hasNotice && focus > 0.5 ? clamp(1 - 3 * merge * clamp((out - 0.06) / 0.5)) : 1
        let free = clamp(1 - 1.8 * max(0, fan))
        return (smooth((share - 0.3) / 0.6) * spare * free, smooth((share - 0.45) / 0.5) * spare * free)
    }
}

private func clamp(_ value: CGFloat) -> CGFloat { max(0, min(1, value)) }

private func smooth(_ value: CGFloat) -> CGFloat {
    let x = clamp(value)
    return x * x * (3 - 2 * x)
}

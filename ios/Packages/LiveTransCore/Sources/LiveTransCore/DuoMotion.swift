import CoreGraphics
import Foundation

/// 短频快里会动的那几样，一帧一帧走过去。半路反悔，从当下的位置接着走。
public struct DuoMotion: Equatable, Sendable {
    public struct Goal: Equatable, Sendable {
        /// 底栏是短频快的样子。
        public var isSpread: Bool
        /// 左上角收成了圆键。
        public var isRound: Bool
        public var isFlipped: Bool
        public var isLeft: Bool
        /// 圈在哪：0 我的话筒，1 对方的话筒。
        public var side: Double
        /// 圈跟着手指走，不是自己吸过去。
        public var isTracking: Bool
        /// 圈有多蓝。
        public var heat: Double

        public init(isSpread: Bool = false, isRound: Bool = false, isFlipped: Bool = false, isLeft: Bool = false,
                    side: Double = 0, isTracking: Bool = false, heat: Double = 0) {
            self.isSpread = isSpread
            self.isRound = isRound
            self.isFlipped = isFlipped
            self.isLeft = isLeft
            self.side = side
            self.isTracking = isTracking
            self.heat = heat
        }
    }

    private struct Spring: Equatable, Sendable {
        var value: Double
        var velocity: Double = 0

        mutating func pull(to target: Double, _ response: Double, _ damping: Double, _ h: Double) {
            let w = 2 * Double.pi / response
            velocity += (-w * w * (value - target) - 2 * damping * w * velocity) * h
            value += velocity * h
        }

        mutating func rest(at target: Double) -> Bool {
            guard abs(value - target) < 0.001, abs(velocity) < 0.01 else { return false }
            self = Spring(value: target)
            return true
        }
    }

    private var spreadSpring: Spring
    private var roundSpring: Spring
    private var flipSpring: Spring
    private var handSpring: Spring
    private var sideSpring: Spring
    public private(set) var heat: Double

    /// 底栏右边那条底槽铺开多少。
    public var spread: Double { spreadSpring.value }
    /// 左上角：0 是长胶囊（对方的话筒），1 是圆键（翻正）。
    public var round: Double { roundSpring.value }
    /// 「翻正」的箭头转了多少，1 是半圈。
    public var flip: Double { flipSpring.value }
    /// 左右手对调走了多少，1 是左手。
    public var hand: Double { handSpring.value }
    public var side: Double { sideSpring.value }

    public init(settled goal: Goal = .init()) {
        spreadSpring = Spring(value: goal.isSpread ? 1 : 0)
        roundSpring = Spring(value: goal.isRound ? 1 : 0)
        flipSpring = Spring(value: goal.isFlipped ? 1 : 0)
        handSpring = Spring(value: goal.isLeft ? 1 : 0)
        sideSpring = Spring(value: goal.side)
        heat = goal.heat
    }

    /// 圈被推了一下，自己弹回来。`speed` 往对方那边为正。
    public mutating func nudge(_ speed: Double) { sideSpring.velocity = speed }

    /// 直接按对方那枚：往那边探一下；对方还没说完我又按：往我这边顿一下。
    public static let peek = 4.2
    public static let refuse = -9.0

    /// 走一帧。返回 false 是都停稳了。
    public mutating func step(_ seconds: Double, to goal: Goal, isCalm: Bool = false) -> Bool {
        // 圈跟着手指是手指在动，减弱动态效果时也跟。
        if isCalm {
            let isDone = self == DuoMotion(settled: goal)
            self = DuoMotion(settled: goal)
            return !isDone
        }
        let time = min(0.05, max(0, seconds)), count = max(1, Int((time / 0.002).rounded(.up))), h = time / Double(count)
        let spread: Double = goal.isSpread ? 1 : 0, round: Double = goal.isRound ? 1 : 0
        let flip: Double = goal.isFlipped ? 1 : 0, hand: Double = goal.isLeft ? 1 : 0
        for _ in 0..<count {
            spreadSpring.pull(to: spread, 0.42, 1, h)
            roundSpring.pull(to: round, 0.54, 0.74, h)
            flipSpring.pull(to: flip, 0.46, 0.72, h)
            handSpring.pull(to: hand, goal.isSpread ? 0.46 : 0.3, 1, h)
            if goal.isTracking { sideSpring.pull(to: goal.side, 0.09, 1, h) } else { sideSpring.pull(to: goal.side, 0.32, 0.86, h) }
        }
        heat += (goal.heat - heat) * (1 - exp(-time / 0.045))
        let isHeatDone = abs(heat - goal.heat) < 0.004
        if isHeatDone { heat = goal.heat }
        let rests = [spreadSpring.rest(at: spread), roundSpring.rest(at: round), flipSpring.rest(at: flip),
                     handSpring.rest(at: hand), sideSpring.rest(at: goal.side), isHeatDone]
        return rests.contains(false)
    }
}

/// 短频快的底栏这一帧怎么画，393 宽画板坐标。左边一条底槽（单向、面对面）往外让，右边铺开一条（对方的话筒、我的话筒）；左手时整个对调。
public struct DuoBarPose: Equatable, Sendable {
    /// 两枚话筒圆心离多远；和左边那条底槽里两枚键的距离一样。
    public static let gap: CGFloat = 105.9
    static let nearX: CGFloat = 343.51
    static let slotShift: CGFloat = 94.5

    /// 我的、对方的话筒圆心。
    public let near: CGFloat
    public let far: CGFloat
    /// 圈的圆心。
    public let ring: CGFloat
    /// 右边底槽铺开多少，0 到 1；转盘展开时收回去。
    public let spread: CGFloat
    public let slotOpacity: Double
    /// 对方那枚（底圆和图标）。
    public let farOpacity: Double
    /// 话筒底圆的半径。
    public let radius: CGFloat
    public let ringOpacity: Double
    public let heat: Double
    /// 圈在谁那边，谁的图标就亮。
    public let nearLit: Double
    public let farLit: Double
    /// 左边那条底槽连同两枚模式键往左挪多少（左手时往右，是正的）。
    public let slotOffset: CGFloat
    /// 录音键往右挪多少、还看得见多少。它收进标志键里了。
    public let recordOffset: CGFloat
    public let recordOpacity: Double
    /// 角上那两个深色圆（按键的底）还看得见多少：短频快时录音键那边的收掉，左手时换成另一边。
    public let leftNotch: Double
    public let rightNotch: Double

    /// `dial`：转盘展开多少。
    public init(_ motion: DuoMotion, dial: CGFloat = 0) {
        let m = clamp(motion.spread), hand = CGFloat(motion.hand)
        let closed = clamp(1 - 2.2 * Double(dial))
        let k = smooth((motion.spread - 0.12) / 0.88) * closed
        let toward = 1 - 2 * hand
        near = Self.nearX - 294 * hand
        spread = CGFloat(k)
        far = near - Self.gap * CGFloat(k) * toward
        ring = near - Self.gap * CGFloat(k) * CGFloat(min(1.06, max(-0.06, motion.side))) * toward
        slotOpacity = clamp(2 * k)
        farOpacity = clamp(2.4 * k - 1.4)
        radius = 32.5 - 3 * CGFloat(clamp(1.6 * k))
        ringOpacity = max(clamp(2 * k), motion.heat * closed)
        heat = clamp(motion.heat)
        farLit = clamp(motion.side)
        nearLit = 1 - farLit
        slotOffset = -Self.slotShift * CGFloat(m * closed) * toward
        recordOffset = (188.1 - 82.2 * hand) * CGFloat(m)
        let shown = clamp(1 - m / 0.5), turned = clamp(motion.hand)
        recordOpacity = shown
        leftNotch = max(shown, turned)
        rightNotch = 1 - (1 - shown) * turned
    }
}

private func clamp(_ value: Double) -> Double { max(0, min(1, value)) }
private func smooth(_ value: Double) -> Double { let x = clamp(value); return x * x * (3 - 2 * x) }

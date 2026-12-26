import CoreGraphics
import Foundation

/// 锁从话筒里分裂出来、拉断、锁上、融回去的整套动作（画板「锁定说话 · 锁从话筒里分裂出来」，2026-12-26 Ralph 定）。
///
/// 每个量一根弹簧，都从当下的位置和速度接着走，中途改主意也不跳。数值和画板逐帧一样。
public struct LockMotion: Equatable, Sendable {
    /// 现在要去哪。锁收回的路上只看 `isOut` 和 `isLit`，其余保持当时的样子。
    public struct Goal: Equatable, Sendable {
        public var isOut: Bool
        public var isShut: Bool
        /// 往锁那边滑了多少，0 到 1。
        public var push: CGFloat
        /// 这一方正在说，蓝边亮着。
        public var isLit: Bool

        public init(isOut: Bool = false, isShut: Bool = false, push: CGFloat = 0, isLit: Bool = false) {
            self.isOut = isOut
            self.isShut = isShut
            self.push = push
            self.isLit = isLit
        }
    }

    private struct Spring: Equatable, Sendable {
        var value: CGFloat = 0
        var velocity: CGFloat = 0

        /// 走 `dt` 秒。停稳了返回 false。
        mutating func step(_ dt: Double, to target: CGFloat, response: Double, damping: Double) -> Bool {
            let w = CGFloat(2 * Double.pi / response), z = CGFloat(damping)
            var rest = dt
            while rest > 0 {
                let h = CGFloat(min(rest, 0.004))
                velocity += (-w * w * (value - target) - 2 * z * w * velocity) * h
                value += velocity * h
                rest -= 0.004
            }
            guard abs(value - target) < 0.002, abs(velocity) < 0.02 else { return true }
            value = target
            velocity = 0
            return false
        }
    }

    private var outSpring = Spring()
    private var shutSpring = Spring()
    private var pushSpring = Spring()
    private var bowSpring = Spring()
    private var cutSpring = Spring()
    private var swellSpring = Spring()
    private var litSpring = Spring()
    private var hasSnapped = false

    /// 减弱动态效果：不分裂、不鼓，锁在原位淡入淡出。
    public private(set) var isCalm = false
    /// 正在收回。
    public private(set) var isBack = false
    /// 收回前是锁上的。
    public private(set) var wasShut = false
    /// 收回那一刻蓝边有多亮。
    private var litAtBack: CGFloat = 0

    /// 锁出来多少。
    public var out: CGFloat { outSpring.value }
    /// 锁上多少。
    public var shut: CGFloat { shutSpring.value }
    /// 跟着手滑了多少。
    public var push: CGFloat { pushSpring.value }
    /// 锁扣：0 掀开，0.8 转回锁身上方，1 扣下去。
    public var bow: CGFloat { bowSpring.value }
    /// 0 连着，1 刚断，2 尖角收完。
    public var cut: CGFloat { cutSpring.value }
    /// 话筒鼓起来多少。
    public var swell: CGFloat { swellSpring.value }
    /// 蓝边多亮。
    public var lit: CGFloat { litSpring.value }

    /// 锁露出来了，话筒和锁由同一团来画。
    public var isShown: Bool { out > 0.004 }

    public init() {}

    /// 直接停在 `goal`，截图用。
    public init(settled goal: Goal) {
        outSpring.value = goal.isOut ? 1 : 0
        shutSpring.value = goal.isShut ? 1 : 0
        pushSpring.value = goal.isShut ? 1 : goal.push
        bowSpring.value = goal.isShut ? 1 : 0.8 * goal.push
        cutSpring.value = goal.isShut ? 2 : 0.5 * goal.push
        litSpring.value = goal.isLit ? 1 : 0
        wasShut = goal.isShut
        hasSnapped = goal.isShut
        goalShut = shut
        goalPush = push
        goalBow = bow
    }

    /// 走 `dt` 秒。还在动返回 true。
    public mutating func step(_ dt: Double, to goal: Goal, isCalm calm: Bool = false) -> Bool {
        isCalm = calm
        let push = min(1, max(0, goal.push))
        // 收回时：锁上的先弹开锁扣，两边伸出尖角碰上；没锁上的保持当时的样子。
        var shutTo = shutSpring.value, pushTo = pushSpring.value, bowTo = bowSpring.value, cutTo: CGFloat = 0
        if goal.isOut {
            isBack = false
            wasShut = goal.isShut
            shutTo = goal.isShut ? 1 : 0
            pushTo = goal.isShut ? 1 : push
            bowTo = goal.isShut ? 1 : 0.8 * push
            cutTo = goal.isShut ? 2 : 0.5 * push
        } else if out != 0 || outSpring.velocity != 0 {
            if !isBack {
                isBack = true
                litAtBack = lit
                shutEnd = goalShut
                pushEnd = goalPush
                bowEnd = wasShut ? 0 : goalBow
            }
            shutTo = shutEnd
            pushTo = pushEnd
            bowTo = bowEnd
        }
        goalShut = shutTo
        goalPush = pushTo
        goalBow = bowTo

        // 拉断那一下话筒轻轻回弹。
        if goal.isOut, goal.isShut, cut > 1, !hasSnapped {
            hasSnapped = true
            if !calm { swellSpring.velocity = 0.45 }
        }
        if !goal.isShut || !goal.isOut { hasSnapped = false }

        // 断开的先碰上，接上以后才往回吸。
        let waits = !goal.isOut && !calm && out > 0.9 && cut > 0.7
        let before = out
        func run(_ spring: inout Spring, _ target: CGFloat, _ response: Double, _ damping: Double) -> Bool {
            spring.step(dt, to: target, response: calm ? 0.2 : response, damping: calm ? 1 : damping)
        }
        var moves = run(&swellSpring, 0, 0.36, 0.5)
        moves = run(&outSpring, goal.isOut || waits ? 1 : 0, goal.isOut ? 0.48 : 0.44, goal.isOut ? 0.78 : 1) || moves || waits
        moves = run(&shutSpring, shutTo, 0.36, 0.7) || moves
        moves = run(&pushSpring, pushTo, 0.12, 1) || moves
        moves = run(&bowSpring, bowTo, wasShut && goal.isOut ? 0.26 : 0.16, wasShut && goal.isOut ? 0.6 : 1) || moves
        moves = run(&cutSpring, cutTo, goal.isOut ? 0.36 : 0.2, goal.isOut ? 0.86 : 1) || moves
        moves = run(&litSpring, goal.isLit ? 1 : 0, goal.isLit ? 0.24 : 0.15, 1) || moves
        // 整滴进去的那一下，话筒轻轻鼓一下。
        if !goal.isOut, !calm, before > 0.14, out <= 0.14 {
            swellSpring.velocity = 0.9
            moves = true
        }
        if !goal.isOut, out == 0, outSpring.velocity == 0 { rest() }
        return moves
    }

    private var goalShut: CGFloat = 0
    private var goalPush: CGFloat = 0
    private var goalBow: CGFloat = 0
    private var shutEnd: CGFloat = 0
    private var pushEnd: CGFloat = 0
    private var bowEnd: CGFloat = 0

    /// 藏好以后复位，下次出来是没锁的样子。
    private mutating func rest() {
        shutSpring = Spring()
        pushSpring = Spring()
        bowSpring = Spring()
        cutSpring = Spring()
        goalShut = 0
        goalPush = 0
        goalBow = 0
        isBack = false
        wasShut = false
    }

    /// 蓝边沿着整团走多亮。没锁上就松手的，跟到融完；锁上的，断开那一段很快退掉。
    fileprivate func edge(gone: CGFloat) -> CGFloat {
        guard isBack else { return clamp(lit) }
        return wasShut ? clamp(lit) * gone : litAtBack * clamp(out / 0.7)
    }
}

/// 这一帧怎么画。单位是 393 画板 pt，原点是话筒靠锁那一端的圆心，x 朝锁。
public struct LockPose: Equatable, Sendable {
    /// 一侧话筒的尺寸。
    public struct Mic: Equatable, Sendable {
        /// 圆角，也是锁的半径。
        public let radius: CGFloat
        /// 整枚多宽。
        public let width: CGFloat
        /// 锁停在离话筒中心多远。
        public let home: CGFloat
        /// 连着时脖子半高。
        public let neck: CGFloat

        public init(radius: CGFloat, width: CGFloat, home: CGFloat, neck: CGFloat) {
            self.radius = radius
            self.width = width
            self.home = home
            self.neck = neck
        }

        /// 话筒中心到靠锁那一端圆心。
        public var lead: CGFloat { width / 2 - radius }
    }

    public let goo: LockGoo
    /// 锁的圆心离话筒中心多远。
    public let travel: CGFloat
    /// 连着时一整团；断开后话筒和锁各一团，锁这一团的不透明度。
    public let lockOpacity: CGFloat
    /// 白色多亮，从 `whiteFrom`（透明）漫到 `whiteTo`（全白）。
    public let white: CGFloat
    public let whiteFrom: CGFloat
    public let whiteTo: CGFloat
    /// 断开以后，白色和蓝边不再画在话筒 / 锁那一团上。
    public let isSplit: Bool
    /// 整团的蓝边；`lockEdge` 是断开后锁那一圈再乘多少。
    public let edge: CGFloat
    public let lockEdge: CGFloat
    /// 断开、尖角也收完了：蓝边交回话筒自己那一圈，收短也由它来画。
    public let isSettled: Bool
    /// 锁那一团的玻璃亮边。
    public let rim: CGFloat
    /// 锁后面垫的底色。
    public let halo: CGFloat
    public let iconOpacity: CGFloat
    public let iconScale: CGFloat
    /// 图标从浅灰变成深色多少。
    public let iconDark: CGFloat
    /// 锁扣：-1 掀开在锁身外面，1 在锁身上方。
    public let bowTurn: CGFloat
    /// 锁扣抬起多少，0 是扣下去。24 见方。
    public let bowLift: CGFloat

    public init(_ motion: LockMotion, mic: Mic) {
        let calm = motion.isCalm, r = mic.radius, out = motion.out, shut = motion.shut
        let travel = calm ? mic.home : mic.home * out + 6 * clamp(motion.push) * (1 - shut)
        self.travel = travel
        let bump = calm ? 1 : 1 + 0.3 * shut * (1 - shut)
        let d = max(0, travel - mic.lead), home = mic.home - mic.lead
        // 离得近就融在一起，离得远才可能断开。
        let cut = calm ? 2 : max(0, min(2, motion.cut, 2 * clamp((d - 2 * r) / (home - 2 * r))))
        // 进出途中这一团小一点，像水珠。
        let u = clamp(d / home), bell = 28.9 * u * u * u * (1 - u) * (1 - u)
        goo = LockGoo(micRadius: r, lockRadius: r * bump * (1 - 0.2 * bell), distance: d,
                      length: mic.width - 2 * r, cut: cut, neck: mic.neck)
        let gone = clamp(cut - 1)
        // 收回时，白色跟着这一滴还剩多少在外面，一起被吸进话筒。
        let fade = clamp((u - 0.08) / 0.74)
        let q = clamp(shut) * (motion.isBack ? fade * fade * (3 - 2 * fade) : clamp((out - 0.1) / 0.6))
        let dim = 0.22 * clamp(motion.push) * (motion.isBack ? fade * fade : 1)
        let middle = d / 2, solid = d - 0.55 * r
        let to = solid + (middle - 1 - solid) * gone
        let from = middle - 30 * gone
        whiteTo = to
        whiteFrom = motion.isBack ? min(from, to - 1.5 * r * (1 - gone)) : from
        let faded = calm ? clamp(2 * out - 1) : 1
        lockOpacity = faded
        white = calm ? q * faded : (dim + (1 - dim) * q) * clamp(out * 1.5)
        isSplit = cut >= 1
        isSettled = cut >= 1.98
        edge = motion.edge(gone: gone)
        lockEdge = motion.isBack && motion.wasShut ? 0 : 1 - gone
        rim = (1 - q) * faded
        halo = calm ? faded : clamp(out * 2.5)
        let icon = motion.isBack ? clamp((out - 0.55) / 0.4) : clamp((out - 0.3) / 0.45)
        iconOpacity = calm ? faded : icon
        iconScale = (calm ? 1 : 0.6 + 0.4 * icon) * bump
        iconDark = clamp(shut) * (motion.isBack ? clamp((out - 0.4) / 0.55) : 1)
        bowTurn = -cos(.pi * clamp(motion.bow / 0.8))
        bowLift = 2.6 * (1 - max(0, min(1.12, (motion.bow - 0.8) / 0.2)))
    }
}

private func clamp(_ value: CGFloat) -> CGFloat { max(0, min(1, value)) }

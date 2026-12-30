import CoreGraphics
import Foundation

/// 状态胶囊从菜单键里分裂出来、拉开、换一种、收成圆、融回去的整套动作
/// （画板「状态胶囊 · 从菜单键分裂出来」，2026-12-26 Ralph 定）。
///
/// 每个量一根弹簧，都从当下的位置和速度接着走，中途改主意也不跳。数值和画板逐帧一样。
public struct NoticeMotion: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        /// 从菜单键里分裂出来（面对面）。
        case split
        /// 单向翻译：从右上角缩放键的左边分裂出来，成了圆再往左拉长；收回时先缩成圆，再融回去（2026-12-27 做进 App）。
        case beside
        /// 减弱动态效果：只淡入淡出。
        case calm
    }

    /// 现在要去哪。
    public struct Goal: Equatable, Sendable {
        /// 要说的那一种；nil 就是收回去。
        public var notice: CapsuleNotice?
        /// 拉开，还是只留一个圆。
        public var isOpen: Bool
        /// 手指按着。
        public var isHeld: Bool
        /// 拉开以后全长多少。
        public var length: CGFloat
        /// 专注界面：商标键自己拉长变成胶囊，收成圆时再分成两个。
        public var isFocused: Bool
        /// 侧边菜单正打开：收得多快，1 是平时，越小越快。
        public var haste: Double
        /// 连着耳机时，排在耳机小圆左边、收成圆的那条提醒。
        public var side: CapsuleNotice?

        public init(notice: CapsuleNotice? = nil, isOpen: Bool = false, isHeld: Bool = false, length: CGFloat = NoticeRow.height,
                    isFocused: Bool = false, haste: Double = 1, side: CapsuleNotice? = nil) {
            self.notice = notice
            self.isOpen = isOpen
            self.isHeld = isHeld
            self.length = length
            self.isFocused = isFocused
            self.haste = haste
            self.side = side
        }
    }

    private struct Spring: Equatable, Sendable {
        var value: CGFloat = 0
        var velocity: CGFloat = 0

        mutating func pull(_ dt: Double, to target: CGFloat, response: Double, damping: Double) {
            let w = CGFloat(2 * Double.pi / response), z = CGFloat(damping)
            var rest = dt
            while rest > 0 {
                let h = CGFloat(min(rest, 0.004))
                velocity += (-w * w * (value - target) - 2 * z * w * velocity) * h
                value += velocity * h
                rest -= 0.004
            }
        }

        mutating func floor() {
            guard value < 0 else { return }
            value = 0
            velocity = max(0, velocity)
        }

        func isStill(at target: CGFloat) -> Bool { abs(value - target) < 0.002 && abs(velocity) < 0.02 }
    }

    /// 正画着的那一种；收回的途中还是旧的，收进去了才换。
    public private(set) var notice: CapsuleNotice?
    public private(set) var style: Style = .split
    /// 正往外走，不是在收回、也不是在给下一种让位。
    public private(set) var isComing = false
    private var outSpring = Spring()
    private var cutSpring = Spring()
    private var openSpring = Spring()
    private var lengthSpring = Spring(value: NoticeRow.height)
    private var pressSpring = Spring()
    private var swellSpring = Spring()
    private var fadeSpring = Spring()
    private var mergeSpring = Spring()
    private var sideSpring = Spring()
    private var pinchSpring = Spring()
    private var knobSpring = Spring()
    private var tipSpring = Spring()
    /// 手指正推着白键，弹簧先不管。
    private var isGrabbed = false
    /// 排在耳机小圆左边的那条提醒。
    public private(set) var side: CapsuleNotice?
    /// 一整条提醒正从中间拉细、分成提醒圆和耳机圆，或者倒着合回来（2026-12-30 Ralph 定）。
    /// 这时 `notice` 是右端的耳机，`side` 是左端的提醒，`length`、`open` 说的是整条提醒。
    public private(set) var isPinched = false
    /// 正往回合。
    private var isMerging = false
    /// 半路要去别的地方：先把脖子放粗，或者把尖角收完，再交出去。
    private var isLeaving = false
    private var isFocused = false
    private var haste: Double = 1
    /// 换字时旧字淡掉、新字淡入多少。
    public private(set) var ink: CGFloat = 1
    /// 拉长、收短得快时，字在边缘化开得宽一点，不是一个字一个字地冒。
    public private(set) var softness: CGFloat = 0
    private var lastLength = NoticeRow.height
    private var hasSnapped = false

    /// 从菜单键里挤出来多少。
    public var out: CGFloat { outSpring.value }
    /// 旁边的东西该让出多少。减弱动态效果时 `out` 一直是 1，没有消息就不用让；淡出的途中还让着，淡完才收回。
    public var room: CGFloat { notice == nil ? 0 : max(0, out) }
    /// 0 连着，1 刚断，2 尖角收完。
    public var cut: CGFloat { cutSpring.value }
    /// 0 是圆，1 全拉开。
    public var open: CGFloat { openSpring.value }
    public var length: CGFloat { lengthSpring.value }
    public var press: CGFloat { pressSpring.value }
    /// 两个圆心离多远。
    static let travel = NoticeRow.height + NoticeRow.gap
    /// 提醒圆从耳机小圆里出来多少，1 是停稳的位置。
    public var sideOut: CGFloat { sideSpring.value }
    /// 中间拉细了多少：到 0.7 断开，到 1 两个尖角都收完。
    public var pinch: CGFloat { pinchSpring.value }
    /// 旁边的东西要为提醒圆多让几个身位。
    public var sideRoom: CGFloat { max(0, isPinched ? pinch : sideOut) }
    /// 现在点到的算哪一种：合回去的路上已经算那条提醒。
    public var facing: CapsuleNotice? { isPinched && isMerging ? side : notice }
    /// 耳机那团的白键：0 在左边「一人一只」，1 在右边「只有我戴」。
    public var knob: CGFloat { knobSpring.value }
    public var knobSpeed: CGFloat { knobSpring.velocity }
    /// 两格换成一句提示多少。
    public var tip: CGFloat { clamp(tipSpring.value) }
    /// 菜单键鼓起来多少。
    public var swell: CGFloat { swellSpring.value }
    /// 专注时，商标键变成胶囊多少：1 是整个变成了胶囊，0 是分成商标键和圆两个。
    public var merge: CGFloat { isFocused ? mergeSpring.value : 0 }
    /// 专注时商标键的图标让出来多少：胶囊长出来它就缩小淡掉，圆走开了再浮出来。
    public var gone: CGFloat {
        guard notice != nil, isFocused else { return 0 }
        if style == .calm { return opacity * merge }
        return merge * clamp((out - 0.15) / 0.45)
    }
    /// 这一刻一共多长。
    private var reach: CGFloat { NoticeRow.height + (length - NoticeRow.height) * open }
    /// 减弱动态效果时淡入了多少。
    public var opacity: CGFloat { style == .calm ? clamp(fadeSpring.value) : 1 }
    /// 和旁边那枚键融在一起时，两个圆中间那一截有多粗，和两个圆因此收细多少。
    fileprivate var waist: (neck: CGFloat, slim: CGFloat) {
        let u = clamp((1 - merge) * out), neck = KeyFanPose.neck(u), travel = NoticeRow.height + NoticeRow.gap
        return (neck, neck / 4 * max(0, 1 - travel * u / 40))
    }
    /// 单向：缩放键和胶囊连着时，白底跟着收细成多大、朝胶囊那边化开多少。
    public var zoomKey: (scale: CGFloat, softness: CGFloat) {
        guard style == .beside, isJoined else { return (1, 0) }
        return (1 - waist.slim / (NoticeRow.height / 2), min(1, 1.6 * sin(CGFloat.pi * clamp(out))))
    }

    public init() {}

    /// 直接停在 `goal`。
    public init(settled goal: Goal, style: Style = .split) {
        self.style = style
        settle(goal)
    }

    /// 手指推着白键：1:1 跟手。
    public mutating func grab(_ place: CGFloat, speed: CGFloat) {
        isGrabbed = true
        knobSpring = Spring(value: place, velocity: speed)
    }

    /// 松手，接着手指的速度走。没按着时也能用：轻推一下，让人看出能滑。
    public mutating func release(speed: CGFloat) {
        isGrabbed = false
        knobSpring.velocity = speed
    }

    /// 走 `dt` 秒。还在动返回 true。
    public mutating func step(_ dt: Double, to goal: Goal, style: Style = .split) -> Bool {
        guard style == self.style else {
            self.style = style
            settle(goal)
            return false
        }
        isFocused = goal.isFocused
        haste = goal.haste
        if notice == nil {
            guard let first = goal.notice else {
                settle(goal)
                return false
            }
            restart(first, goal)
        }
        let before = reach
        if pinches(goal) {
            stepPinch(dt, goal)
            pressSpring.pull(dt, to: goal.isHeld ? 1 : 0, response: 0.22, damping: 0.75)
            ink = min(1, ink + CGFloat(dt / 0.18))
            soften(from: before, dt)
            return true
        }
        // 只是数字变了，直接换；换了一种，旧的先收回去。
        if let next = goal.notice, next.text == notice?.text { notice = next }
        var isNext = goal.notice != nil && goal.notice?.text != notice?.text
        if isNext, style == .split, out < 0.05, let next = goal.notice {
            restart(next, goal)
            isNext = false
        }
        // 收着的时候看不出多长，再拉开就从该有的长度开始。
        if notice?.headphones != nil, !isNext, open < 0.003, goal.notice != nil { lengthSpring = Spring(value: goal.length) }
        // 耳机那团和提醒之间：不收回去，同一团直接换字、变长短（2026-12-30 Ralph 定）。
        let swaps = isNext && style == .split && (notice?.headphones != nil || goal.notice?.headphones != nil)
        if goal.notice != nil, !isNext || swaps { lastLength = goal.length }
        isComing = goal.notice != nil && (!isNext || swaps)
        stepSide(dt, goal)

        switch style {
        case .split:
            // 提醒圆先融回来，再拉开。
            stepSplit(dt, opens: goal.isOpen && sideOut < 0.55)
            ink = swaps ? max(0, ink - CGFloat(dt / 0.12)) : min(1, ink + CGFloat(dt / 0.18))
        case .beside: stepBeside(dt, goal)
        case .calm: stepCalm(dt, goal)
        }
        pressSpring.pull(dt, to: goal.isHeld ? 1 : 0, response: 0.22, damping: 0.75)
        if notice?.headphones != nil { stepKnob(dt, goal) }

        let isTucked = style == .split && !swaps ? out <= 0.3 : ink <= 0
        if isNext, isTucked, let next = goal.notice {
            notice = next
            lastLength = goal.length
            if style == .split, !swaps || open < 0.003 { lengthSpring = Spring(value: goal.length) }
            if !swaps {
                mergeSpring = Spring(value: goal.isOpen ? 1 : 0)
            }
            settleKnob(goal)
            isNext = false
        }
        outSpring.floor()
        openSpring.floor()
        soften(from: before, dt)

        let isShown = goal.notice != nil
        let stands: CGFloat = isShown ? 1 : 0, opens: CGFloat = isShown && goal.isOpen ? 1 : 0
        let isStill = !isNext && ink == 1 && (style == .calm || openSpring.isStill(at: opens)) && swellSpring.isStill(at: 0)
            && lengthSpring.isStill(at: lastLength) && pressSpring.isStill(at: goal.isHeld ? 1 : 0)
            && (style != .split || !isShown || mergeSpring.isStill(at: goal.isOpen ? 1 : 0))
            && (style == .calm || outSpring.isStill(at: stands)) && (style != .split || cutSpring.isStill(at: 2 * stands))
            && (style != .calm || fadeSpring.isStill(at: stands))
            && sideSpring.isStill(at: Self.sideStands(goal)) && isKnobStill(goal)
        if isStill { settle(goal) }
        return !isStill
    }

    /// 出来：挤出一截，还连着就开始拉长，中间越拉越细，断开时接着走。
    /// 收回倒过来：边缩边碰上，接着就吸回去，全进去时菜单键轻轻鼓一下。
    private mutating func stepSplit(_ dt: Double, opens: Bool) {
        let before = out
        let isMerged = isFocused && mergeSpring.value > 0.3
        let openTo: CGFloat = isComing && opens ? (isMerged ? ramp(out, 0.02, 0.3) : ramp(out, 0.25, 0.95)) : 0
        let outTo = isComing ? 1 : ramp(open, 0.02, 0.42)
        let cutTo = isComing ? 2 * ramp(out, 0.7, 0.95) : 2 * ramp(open, 0.3, 0.6)
        if isComing, parting > 1, !hasSnapped {
            hasSnapped = true
            if !isFocused { swellSpring.velocity = 0.28 }
        }
        if !isComing { hasSnapped = false }
        // 收回比出来快（2026-12-27 再快三分之一）。
        var rest = dt
        while rest > 0 {
            let h = min(rest, 0.004)
            openSpring.pull(h, to: openTo, response: (openTo > 0 ? 0.56 : 0.31) * haste, damping: openTo > 0 ? 0.88 : 1)
            // 收成圆时先缩短，再分成商标键和圆。
            if isComing {
                mergeSpring.pull(h, to: opens ? 1 : ramp(open, 0.12, 0.5), response: opens ? 0.42 : 0.44, damping: opens ? 1 : 0.86)
            }
            rest -= 0.004
        }
        outSpring.pull(dt, to: outTo, response: (isComing ? 0.6 : 0.34) * haste, damping: isComing ? 0.86 : 1)
        cutSpring.pull(dt, to: cutTo, response: (isComing ? 0.52 : 0.22) * haste, damping: 1)
        swellSpring.pull(dt, to: 0, response: 0.36 * haste, damping: 0.5)
        lengthSpring.pull(dt, to: lastLength, response: 0.46, damping: 1)
        if !isComing, !isFocused, before > 0.14, out <= 0.14 { swellSpring.velocity = 0.6 }
    }

    /// 单向：圆先从缩放键里出来，成形了再往左拉长；换一种时不收回去，长短跟着变，字换掉。
    private mutating func stepBeside(_ dt: Double, _ goal: Goal) {
        let isShown = goal.notice != nil
        cutSpring = Spring()
        swellSpring = Spring()
        mergeSpring = Spring()
        let openTo: CGFloat = isShown && goal.isOpen && out > 0.6 && sideOut < 0.55 ? 1 : 0
        let outTo: CGFloat = isShown || open > 0.03 ? 1 : 0
        openSpring.pull(dt, to: openTo, response: (openTo > 0 ? 0.46 : 0.4) * haste, damping: openTo > 0 ? 0.8 : 0.95)
        outSpring.pull(dt, to: outTo, response: 0.34 * haste, damping: outTo > 0 ? 0.82 : 1)
        lengthSpring.pull(dt, to: lastLength, response: 0.42, damping: 0.9)
        changeInk(dt, isShown: isShown)
    }

    /// 减弱动态效果：一直是断开的样子，只淡入淡出。
    private mutating func stepCalm(_ dt: Double, _ goal: Goal) {
        let isShown = goal.notice != nil
        outSpring = Spring(value: 1)
        cutSpring = Spring(value: 2)
        swellSpring = Spring()
        mergeSpring = Spring(value: goal.isOpen ? 1 : 0)
        fadeSpring.pull(dt, to: isShown ? 1 : 0, response: 0.2, damping: 1)
        // 淡出的途中不变形。
        if isShown {
            openSpring = Spring(value: goal.isOpen ? 1 : 0)
            lengthSpring = Spring(value: lastLength)
        }
        changeInk(dt, isShown: isShown)
    }

    /// 换一种：旧字先淡掉，换好了新字再浮出来。
    private mutating func changeInk(_ dt: Double, isShown: Bool) {
        if isShown, !isComing {
            ink = max(0, ink - CGFloat(dt / 0.1))
        } else {
            ink = min(1, ink + CGFloat(dt / 0.18))
        }
    }

    /// 画板每秒 60 帧，这里按走得多快折算，120 帧时一样。
    private mutating func soften(from before: CGFloat, _ dt: Double) {
        let frames = CGFloat(dt * 60)
        softness = max(min(46, abs(reach - before) / frames * 2.6), softness * pow(0.8, frames))
    }

    // MARK: - 连着耳机时旁边的提醒圆（2026-12-30 Ralph 看过小样定的）

    private static func sideStands(_ goal: Goal) -> CGFloat { goal.notice != nil && goal.side != nil ? 1 : 0 }

    /// 提醒圆从耳机小圆左边分裂出来，或者融回去。
    private mutating func stepSide(_ dt: Double, _ goal: Goal) {
        let stands = Self.sideStands(goal)
        if let next = goal.side { side = next }
        let isOut = stands > 0 && (style == .calm || open < 0.5 && out > 0.3)
        sideSpring.pull(dt, to: isOut ? 1 : 0, response: style == .calm ? 0.2 : (isOut ? 0.5 : 0.3) * haste, damping: isOut && style != .calm ? 0.86 : 1)
        sideSpring.floor()
        if stands == 0, sideSpring.value < 0.004 { side = nil }
    }

    /// 整条提醒正要收成圆，旁边还有耳机小圆。
    private func parts(_ goal: Goal, from text: String?) -> Bool {
        goal.notice?.headphones != nil && !goal.isOpen && text != nil && goal.side?.text == text
    }

    /// 点了提醒圆，要合回一整条。
    private func merges(_ goal: Goal, _ text: String?) -> Bool { goal.isOpen && text != nil && goal.notice?.text == text }

    /// 这一帧由拉细断开那套来走。半路要去别的地方，从当前的样子交出去。
    private mutating func pinches(_ goal: Goal) -> Bool {
        let canPinch = style != .calm && !goal.isFocused
        if isPinched {
            guard canPinch else {
                leavePinch(goal)
                return false
            }
            if parts(goal, from: side?.text) {
                (isMerging, isLeaving) = (false, false)
            } else if merges(goal, side?.text) {
                (isMerging, isLeaving) = (true, false)
            } else {
                isLeaving = true
            }
            return true
        }
        guard canPinch, !isJoined else { return false }
        if parts(goal, from: notice?.text), open > 0.5, sideOut < 0.02 {
            side = goal.side
            notice = goal.notice
            settleKnob(goal)
            pinchSpring = Spring()
            isMerging = false
            isLeaving = false
        } else if notice?.headphones != nil, merges(goal, side?.text), sideOut > 0.9, open < 0.03 {
            lengthSpring = Spring(value: goal.length)
            openSpring = Spring(value: Self.travel * sideOut / max(1, goal.length - NoticeRow.height))
            pinchSpring = Spring(value: 1)
            isMerging = true
        } else {
            return false
        }
        sideSpring = Spring()
        isPinched = true
        isComing = true
        return true
    }

    private mutating func stepPinch(_ dt: Double, _ goal: Goal) {
        guard !isLeaving else {
            pinchSpring.pull(dt, to: pinch < 0.7 ? 0 : 1, response: 0.16, damping: 1)
            pinchSpring.value = clamp(pinchSpring.value)
            // 长短滑一小段停住。
            openSpring.velocity *= CGFloat(exp(-dt / 0.05))
            openSpring.value += openSpring.velocity * CGFloat(dt)
            if pinch < 0.01 || pinch > 0.99 { leavePinch(goal) }
            return
        }
        if isMerging { side = goal.notice } else { (notice, side) = (goal.notice, goal.side) }
        if isMerging { lengthSpring.pull(dt, to: goal.length, response: 0.46, damping: 1) }
        lastLength = length
        let long = max(1, length - NoticeRow.height), apart = Self.travel / long
        var rest = dt
        while rest > 0 {
            let h = min(rest, 0.004)
            if isMerging {
                pinchSpring.pull(h, to: 0, response: 0.3, damping: 1)
                // 先连上，再往左拉长。
                openSpring.pull(h, to: pinch < 0.6 ? 1 : apart, response: 0.5, damping: 0.88)
            } else {
                pinchSpring.pull(h, to: open * long < Self.thins ? 1 : 0, response: 0.34, damping: 1)
                openSpring.pull(h, to: apart, response: 0.42, damping: 0.95)
            }
            pinchSpring.value = clamp(pinchSpring.value)
            rest -= 0.004
        }
        if isMerging, pinch < 0.004, abs(open - 1) < 0.003, abs(openSpring.velocity) < 0.03 {
            leavePinch(goal)
        } else if !isMerging, pinch > 0.995, abs(open - apart) < 0.003, abs(openSpring.velocity) < 0.05 {
            leavePinch(goal)
        }
    }

    /// 两端圆心离到这么近，中间开始拉细。
    private static let thins: CGFloat = 104

    /// 断开了的，接着按两个圆走；还连着的，接着按一整条走。
    private mutating func leavePinch(_ goal: Goal) {
        if pinch > 0.5 {
            sideSpring = Spring(value: open * (length - NoticeRow.height) / Self.travel)
            openSpring = Spring()
            if goal.notice != nil { lengthSpring = Spring(value: goal.length) }
        } else {
            notice = side
            side = nil
        }
        pinchSpring = Spring()
        isPinched = false
        isMerging = false
        isLeaving = false
    }

    // MARK: - 白键

    private mutating func stepKnob(_ dt: Double, _ goal: Goal) {
        guard let face = goal.notice?.headphones else { return }
        if !isGrabbed { knobSpring.pull(dt, to: face.knob, response: 0.3223, damping: 0.795) }
        if face.layout == .solo {
            tipSpring = Spring(value: 1)
        } else if goal.isOpen {
            // 收成圆的路上保持当时的样子。
            tipSpring.pull(dt, to: face.isTip ? 1 : 0, response: face.isTip ? 0.5 : 0.4, damping: 1)
        }
    }

    private func isKnobStill(_ goal: Goal) -> Bool {
        guard let face = goal.notice?.headphones else { return true }
        return !isGrabbed && knobSpring.isStill(at: face.knob) && (!goal.isOpen || tipSpring.isStill(at: face.isTip ? 1 : 0))
    }

    private mutating func settleKnob(_ goal: Goal) {
        isGrabbed = false
        // 换成提醒了：白键没有了，不留着上次停在哪。
        guard let face = goal.notice?.headphones else { return (knobSpring, tipSpring) = (Spring(), Spring()) }
        knobSpring = Spring(value: face.knob)
        tipSpring = Spring(value: face.isTip ? 1 : 0)
    }

    private mutating func restart(_ next: CapsuleNotice, _ goal: Goal) {
        settleKnob(goal)
        side = nil
        sideSpring = Spring()
        notice = next
        lastLength = goal.length
        lengthSpring = Spring(value: goal.length)
        mergeSpring = Spring(value: goal.isOpen ? 1 : 0)
        openSpring = Spring()
        ink = 1
    }

    private mutating func settle(_ goal: Goal) {
        let isShown = goal.notice != nil
        notice = goal.notice
        isComing = isShown
        if isShown { lastLength = goal.length }
        // 减弱动态效果时一直是断开的样子。
        let isApart = isShown || style == .calm
        outSpring = Spring(value: isApart ? 1 : 0)
        cutSpring = Spring(value: isApart ? 2 : 0)
        openSpring = Spring(value: isShown && goal.isOpen ? 1 : 0)
        lengthSpring = Spring(value: lastLength)
        pressSpring = Spring(value: goal.isHeld ? 1 : 0)
        swellSpring = Spring()
        fadeSpring = Spring(value: isShown ? 1 : 0)
        mergeSpring = Spring(value: goal.isOpen ? 1 : 0)
        side = isShown ? goal.side : nil
        sideSpring = Spring(value: Self.sideStands(goal))
        pinchSpring = Spring()
        isPinched = false
        isMerging = false
        isLeaving = false
        settleKnob(goal)
        isFocused = goal.isFocused
        haste = goal.haste
        softness = 0
        ink = 1
        hasSnapped = isShown
    }

    /// 真正断开多少：碰着就连着，拉到位才断。
    public var parting: CGFloat {
        guard style == .split else { return style == .calm ? 2 : 0 }
        let travel = NoticeRow.height + NoticeRow.gap
        return max(0, min(2, cut, 2 * clamp((travel * out - NoticeRow.height) / NoticeRow.gap)))
    }

    /// 和菜单键还是一团，菜单键的底由这一团来画。
    public var isJoined: Bool {
        guard notice != nil, style != .calm else { return false }
        if style == .beside { return out <= 0.998 }
        return isFocused ? !(merge < 0.002 && out > 0.998) : parting < 1.98
    }
}

/// 这一帧怎么画。位置都是屏幕上的点。
public struct NoticePose: Equatable, Sendable {
    /// 渐变从哪到哪。
    public struct Line: Equatable, Sendable {
        public var from: CGPoint
        public var to: CGPoint

        fileprivate static func mix(_ a: Line, _ b: Line, _ x: CGFloat) -> Line {
            func at(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: p.x + (q.x - p.x) * x, y: p.y + (q.y - p.y) * x) }
            return Line(from: at(a.from, b.from), to: at(a.to, b.to))
        }
    }

    /// 一团：轮廓、描边走的那一圈、底和亮边的渐变。
    public struct Blob: Equatable, Sendable {
        public var outline: [CGPoint]
        public var rim: [CGPoint]
        public var fill: Line
        public var shine: Line
    }

    /// 胶囊沿线从哪到哪。
    public let start: CGFloat
    public let end: CGFloat
    /// 图标长出来多少。
    public let icon: CGFloat
    /// 菜单键那一团，连着时包括胶囊；已经分开就是 nil，两边各画各的。
    public let menu: Blob?
    /// 断开后、尖角还没收完的胶囊。
    public let drop: Blob?
    /// 专注时商标键和胶囊、单向时缩放键和胶囊的整团：外轮廓、描边走的那一圈。空的就是已经分开，各画各的。
    public let merged: [[CGPoint]]
    public let mergedRim: [[CGPoint]]
    /// 菜单键的底从自己的样子变成整团的样子多少。
    public let blend: CGFloat
    /// 尖角收了多少。
    public let healed: CGFloat

    /// `pill`：专注时商标键装着录音时间、拉长了多少。
    public init(_ motion: NoticeMotion, row: NoticeRow, pill: CGFloat = 0) {
        self = motion.style == .beside ? NoticePose(beside: motion, row: row)
            : row.isFocused ? NoticePose(focused: motion, row: row, pill: pill) : NoticePose(split: motion, row: row)
    }

    /// 平时：从菜单键左边分裂出来。
    private init(split motion: NoticeMotion, row: NoticeRow) {
        merged = []
        mergedRim = []
        let height = NoticeRow.height, radius = height / 2, travel = height + NoticeRow.gap
        let out = motion.out, open = motion.open
        end = row.end + travel * (1 - out)
        start = end - max(height, height + (motion.length - height) * open)
        guard motion.isJoined else {
            icon = 1
            menu = nil
            drop = nil
            blend = 0
            healed = 1
            return
        }
        icon = clamp(motion.isComing ? (out - 0.3) / 0.45 : (out - 0.55) / 0.4)
        let cut = motion.parting, m = clamp(cut - 1), w = clamp(out / 0.3) * (1 - m)
        healed = m
        blend = w
        let d = max(0, travel * out), tail = max(0, (motion.length - height) * open)
        // 出来途中这一团小一点，像水珠。
        let u = clamp(d / travel), bell = 28.9 * u * u * u * (1 - u) * (1 - u)
        let goo = LockGoo(micRadius: radius, lockRadius: radius * (1 - 0.2 * bell), distance: d, length: 0,
                          cut: cut, neck: 9, tail: tail)
        let swell = max(-0.02, motion.swell)
        let key = row.spot(row.key)
        let turn = key.degrees * .pi / 180, ca = cos(turn), sa = sin(turn)
        /// 菜单键那一头保持正圆，越往胶囊越顺着弧弯。
        func put(_ p: CGPoint) -> CGPoint {
            let near = clamp(p.x / 26), z = near * near * (3 - 2 * near), grown = 1 + swell * (1 - z)
            let round = CGPoint(x: key.point.x + (-p.x * ca - p.y * sa) * grown, y: key.point.y + (-p.x * sa + p.y * ca) * grown)
            guard z > 0, row.curvature > 1e-6 else { return round }
            let bent = row.spot(row.key - p.x, out: -p.y).point
            return CGPoint(x: round.x + (bent.x - round.x) * z, y: round.y + (bent.y - round.y) * z)
        }
        let outlines = goo.points().map { $0.map(put) }, rims = goo.points(inset: 0.375).map { $0.map(put) }

        // 高光从菜单键自己的样子过渡到整团，断开后又各归各的。
        let left = row.spot(row.key - d - tail - radius).point, right = row.spot(row.key - d + radius).point
        let top = min(left.y, right.y, row.apex.y) - radius, bottom = max(left.y, right.y) + radius
        let at = key.point
        func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> Line {
            Line(from: CGPoint(x: x0, y: y0), to: CGPoint(x: x1, y: y1))
        }
        let whole = line(left.x, min(top, at.y - radius), at.x + radius, at.y + radius)
        let own = line(at.x - 26.6, at.y - 10.7, at.x + 26.6, at.y + 10.7)
        let ownFill = line(0, at.y - radius, 0, at.y + radius), wholeFill = line(0, whole.from.y, 0, whole.to.y)
        menu = Blob(outline: outlines.first ?? [], rim: rims.first ?? [],
                    fill: .mix(ownFill, wholeFill, w), shine: .mix(own, whole, w))
        drop = outlines.count < 2 ? nil
            : Blob(outline: outlines[1], rim: rims.count < 2 ? [] : rims[1],
                   fill: .mix(wholeFill, line(0, top, 0, bottom), m), shine: .mix(whole, line(left.x, top, right.x, bottom), m))
    }

    /// 单向：从缩放键左边分裂出来，右端随着往外走，左端拉长。
    private init(beside motion: NoticeMotion, row: NoticeRow) {
        let height = NoticeRow.height, radius = height / 2
        let long = max(height, height + (motion.length - height) * motion.open)
        end = row.end + (height + NoticeRow.gap) * (1 - motion.out)
        start = end - long
        menu = nil
        drop = nil
        blend = 0
        healed = 1
        guard motion.isJoined else {
            icon = 1
            merged = []
            mergedRim = []
            return
        }
        icon = clamp((motion.out - 0.6) / 0.4)
        let (neck, slim) = motion.waist, y = row.apex.y, middle = row.apex.x
        let field = GooField([
            .init(center: CGPoint(x: middle + row.key, y: y), radius: radius - slim),
            .init(center: CGPoint(x: middle + end - radius, y: y), radius: radius - slim, tail: long - height, blend: neck),
        ])
        merged = field.outlines()
        mergedRim = field.outlines(inset: 0.375)
    }

    /// 专注：商标键自己往右拉长变成胶囊；收成圆时先缩短，再分成商标键和圆。
    private init(focused motion: NoticeMotion, row: NoticeRow, pill: CGFloat) {
        let height = NoticeRow.height, radius = height / 2, travel = height + NoticeRow.gap
        let m = motion.merge, out = motion.out
        let long = max(height + pill * m, height + (motion.length - height) * motion.open)
        start = row.key - radius + (1 - m) * (travel * out + pill)
        end = start + long
        menu = nil
        drop = nil
        blend = 0
        healed = 1
        guard motion.isJoined else {
            icon = 1
            merged = []
            mergedRim = []
            return
        }
        icon = clamp(motion.isComing ? (out - 0.3) / 0.45 : (out - 0.55) / 0.4)
        let (neck, thin) = motion.waist, slim = radius - thin
        let y = row.apex.y, middle = row.apex.x
        let field = GooField([
            .init(center: CGPoint(x: middle + row.key + pill, y: y), radius: slim, tail: pill),
            .init(center: CGPoint(x: middle + end - radius, y: y), radius: slim, tail: long - height, blend: neck),
        ])
        merged = field.outlines()
        mergedRim = field.outlines(inset: 0.375)
    }
}

/// 连着耳机时的两个圆：左边是收起来的提醒，右边是耳机那团。从一整条拉细断开、从小圆里分裂出来，都在这里画
/// （2026-12-30 Ralph 看过小样定的）。脖子和尖角用 `LockGoo`，和商标键那边是同一套。
public struct NoticePair: Equatable, Sendable {
    /// 一团，或者断开以后的两团：先是右边的耳机，再是左边的提醒。`isLone` 时只有提醒圆。
    public let blobs: [NoticePose.Blob]
    /// 右边那团还由商标键、缩放键连着的那一团来画，这里只管提醒圆。
    public let isLone: Bool
    /// 提醒圆的圆心在线上哪里。
    public let center: CGFloat
    /// 减弱动态效果时提醒圆淡入了多少。
    public let opacity: CGFloat
    /// 提醒的图标浮出来多少：从一整条断开的路上一直在。
    public let icon: CGFloat
    /// 耳机图标浮出来多少：快断开时才出现。
    public let earIcon: CGFloat
    /// 断开以后尖角收了多少。
    public let healed: CGFloat

    public init?(_ motion: NoticeMotion, row: NoticeRow) {
        guard motion.side != nil, motion.isPinched || motion.sideOut > 0.01 else { return nil }
        let height = NoticeRow.height, radius = height / 2, travel = NoticeMotion.travel
        let right = row.end + travel * (1 - motion.out) - radius
        let tail = max(0, (motion.length - height) * motion.open)
        let goo: LockGoo, origin: CGFloat, cut: CGFloat
        if motion.isPinched {
            let g = motion.pinch
            cut = g < 0.7 ? 0 : 1 + min(1, (g - 0.7) / 0.3)
            goo = LockGoo(micRadius: radius, lockRadius: radius, distance: tail, length: 0, cut: cut, neck: 9,
                          waist: g < 0.7 ? 21.9 * (1 - ramp(g, 0, 0.7)) : 0)
            origin = right
            center = right - tail
            opacity = 1
            icon = 1
            earIcon = ramp(g, 0.45, 1)
            isLone = false
        } else {
            let isCalm = motion.style == .calm, out = isCalm ? 1 : motion.sideOut, d = travel * out
            isLone = isCalm || motion.isJoined
            cut = isLone ? 2 : 2 * clamp((d - height) / NoticeRow.gap)
            goo = LockGoo(micRadius: radius, lockRadius: radius, distance: d, length: tail, cut: cut, neck: 9)
            origin = right - tail
            center = origin - d
            opacity = isCalm ? clamp(motion.sideOut) * motion.opacity : 1
            icon = isCalm ? 1 : clamp((out - 0.35) / 0.45)
            earIcon = 1
        }
        healed = clamp(cut - 1)
        func put(_ p: CGPoint) -> CGPoint { row.spot(origin - p.x, out: -p.y).point }
        /// 从左端到右端这一段的底和亮边，和单独一枚胶囊的一样。
        func lines(_ a: CGFloat, _ b: CGFloat) -> (fill: NoticePose.Line, shine: NoticePose.Line) {
            let left = row.spot(a).point, right = row.spot(b).point
            let top = min(left.y, right.y, row.apex.y) - radius, bottom = max(left.y, right.y) + radius
            return (.init(from: CGPoint(x: 0, y: top), to: CGPoint(x: 0, y: bottom)),
                    .init(from: CGPoint(x: left.x, y: top), to: CGPoint(x: right.x, y: bottom)))
        }
        let ends: [(CGFloat, CGFloat)] = [((motion.isPinched ? right : origin) - radius, right + radius), (center - radius, center + radius)]
        if isLone {
            let circle = (0...56).map { step -> (CGFloat, CGFloat) in
                let angle = CGFloat(step) / 56 * 2 * .pi
                return (cos(angle), sin(angle))
            }
            let own = lines(ends[1].0, ends[1].1), middle = center
            func ring(_ r: CGFloat) -> [CGPoint] { circle.map { row.spot(middle + r * $0.0, out: r * $0.1).point } }
            blobs = [.init(outline: ring(radius), rim: ring(radius - 0.375), fill: own.fill, shine: own.shine)]
            return
        }
        let outlines = goo.points().map { $0.map(put) }, rims = goo.points(inset: 0.375).map { $0.map(put) }
        let whole = lines(center - radius, right + radius), healed = clamp(cut - 1)
        blobs = outlines.enumerated().map { index, outline in
            let own = lines(ends[index].0, ends[index].1), rim = index < rims.count ? rims[index] : []
            guard outlines.count > 1 else { return .init(outline: outline, rim: rim, fill: whole.fill, shine: whole.shine) }
            return .init(outline: outline, rim: rim, fill: .mix(whole.fill, own.fill, healed), shine: .mix(whole.shine, own.shine, healed))
        }
    }
}

private func clamp(_ value: CGFloat) -> CGFloat { max(0, min(1, value)) }

private func ramp(_ value: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
    let x = clamp((value - a) / (b - a))
    return x * x * (3 - 2 * x)
}

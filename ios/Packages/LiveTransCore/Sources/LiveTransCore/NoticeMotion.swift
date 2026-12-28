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

        public init(notice: CapsuleNotice? = nil, isOpen: Bool = false, isHeld: Bool = false, length: CGFloat = NoticeRow.height,
                    isFocused: Bool = false, haste: Double = 1) {
            self.notice = notice
            self.isOpen = isOpen
            self.isHeld = isHeld
            self.length = length
            self.isFocused = isFocused
            self.haste = haste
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
        // 只是数字变了，直接换；换了一种，旧的先收回去。
        if let next = goal.notice, next.text == notice?.text { notice = next }
        var isNext = goal.notice != nil && goal.notice?.text != notice?.text
        if isNext, style == .split, out < 0.05, let next = goal.notice {
            restart(next, goal)
            isNext = false
        }
        if goal.notice != nil, !isNext { lastLength = goal.length }
        isComing = goal.notice != nil && !isNext

        switch style {
        case .split: stepSplit(dt, opens: goal.isOpen)
        case .beside: stepBeside(dt, goal)
        case .calm: stepCalm(dt, goal)
        }
        pressSpring.pull(dt, to: goal.isHeld ? 1 : 0, response: 0.22, damping: 0.75)

        let isTucked = style == .split ? out <= 0.3 : ink <= 0
        if isNext, isTucked, let next = goal.notice {
            notice = next
            lastLength = goal.length
            if style == .split { lengthSpring = Spring(value: goal.length) }
            mergeSpring = Spring(value: goal.isOpen ? 1 : 0)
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
        let openTo: CGFloat = isShown && goal.isOpen && out > 0.6 ? 1 : 0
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

    private mutating func restart(_ next: CapsuleNotice, _ goal: Goal) {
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

private func clamp(_ value: CGFloat) -> CGFloat { max(0, min(1, value)) }

private func ramp(_ value: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
    let x = clamp((value - a) / (b - a))
    return x * x * (3 - 2 * x)
}

import CoreGraphics
import Foundation

/// 单向翻译右上角那一行：状态提醒在右，耳机小圆在左（2026-12-31 Ralph：「提醒在右，耳机在左」
/// 「当耳机的那个圆圈出现的时候，从提醒那边分裂出来」「耳机圆圈消失的时候，再合并回去」
/// 「当提醒的圆扩展为胶囊的时候，会把耳机的圆往左推」；画板「单向滑动专注」1C）。
///
/// 右端一直贴着屏幕边。只有一个时，它在原地由小变大，成形了再往左拉长；收的时候先缩成圆，再原地变小消失。
/// 面对面那一套在 `NoticeMotion`，这里不碰。
public struct SoloNoticeMotion: Equatable, Sendable {
    public enum Part: Equatable, Sendable { case notice, ear }

    /// 现在要去哪。
    public struct Goal: Equatable, Sendable {
        /// 要说的那一种提醒；nil 就是收回去。
        public var notice: CapsuleNotice?
        public var isOpen: Bool
        /// 提醒拉开以后全长多少。
        public var length: CGFloat
        /// 连着的耳机；nil 就是没连。
        public var ear: CapsuleNotice?
        public var isEarOpen: Bool
        public var earLength: CGFloat
        /// 提醒拉开以后，旁边还放得下耳机小圆。放不下时耳机先合进去，收回再分出来。
        public var fits: Bool
        /// 手指按着哪一个。
        public var held: Part?
        /// 侧边菜单正打开：收得多快，1 是平时，越小越快。
        public var haste: Double

        public init(notice: CapsuleNotice? = nil, isOpen: Bool = false, length: CGFloat = NoticeRow.height,
                    ear: CapsuleNotice? = nil, isEarOpen: Bool = false, earLength: CGFloat = NoticeRow.height,
                    fits: Bool = true, held: Part? = nil, haste: Double = 1) {
            self.notice = notice
            self.isOpen = isOpen
            self.length = length
            self.ear = ear
            self.isEarOpen = isEarOpen
            self.earLength = earLength
            self.fits = fits
            self.held = held
            self.haste = haste
        }

        /// 真正要画出来的耳机。
        var shownEar: CapsuleNotice? { notice != nil && isOpen && !fits ? nil : ear }

        /// 停稳以后各占哪一段。`right`：最右边在哪。
        public func places(right: CGFloat) -> (notice: ClosedRange<CGFloat>?, ear: ClosedRange<CGFloat>?) {
            let height = NoticeRow.height
            let first = notice.map { _ in right - (isOpen ? length : height) ... right }
            let end = first.map { $0.lowerBound - NoticeRow.gap } ?? right
            return (first, shownEar.map { _ in end - (isEarOpen ? earLength : height) ... end })
        }
    }

    /// 两个圆心离多远。
    public static let travel = NoticeRow.height + NoticeRow.gap
    /// 提醒拉长时先吃掉空隙，离到这么近才开始推；收回时最多落下这么远。
    public static let nearest: CGFloat = 40, farthest: CGFloat = 74

    /// 提醒全长这么多，一共有 `most` 可用时，旁边还放不放得下耳机小圆。
    public static func fits(_ length: CGFloat, in most: CGFloat) -> Bool { length + travel <= most + 0.01 }

    public private(set) var notice: CapsuleNotice?
    public private(set) var ear: CapsuleNotice?
    /// 两个都在：连着，或者已经分开。
    public private(set) var isPair = false
    /// 先在那儿的那一个，图标一直亮着；另一个从它身上分出来。
    public private(set) var lead = Part.notice
    /// 换一种提醒时，旧字淡掉、新字浮出来多少。
    public private(set) var ink: CGFloat = 1
    /// 拉长、收短得快时，字在边缘化开得宽一点。
    public private(set) var softness: CGFloat = 0
    /// 手指刚才按的是哪一个。
    public private(set) var pressed = Part.notice
    public private(set) var isCalm = false

    private var outSpring = NoticeMotion.Spring()
    private var openSpring = NoticeMotion.Spring()
    private var lengthSpring = NoticeMotion.Spring(value: NoticeRow.height)
    private var earOpenSpring = NoticeMotion.Spring()
    private var earLength = NoticeRow.height
    private var apartSpring = NoticeMotion.Spring()
    private var leadSpring = NoticeMotion.Spring()
    private var pressSpring = NoticeMotion.Spring()
    private var noticeFade = NoticeMotion.Spring()
    private var earFade = NoticeMotion.Spring()
    private var lastLength = NoticeRow.height
    private var haste: Double = 1
    /// 分开过了：提醒可以拉长、去推耳机。
    private var isSpread = false

    /// 只有一个时，它长出来多少。
    public var out: CGFloat { max(0, outSpring.value) }
    /// 提醒拉开多少：0 是圆，1 是全长。
    public var open: CGFloat { openSpring.value }
    public var length: CGFloat { lengthSpring.value }
    public var earOpen: CGFloat { earOpenSpring.value }
    public var earFull: CGFloat { earLength }
    /// 两个圆心此刻离多远。
    public var apart: CGFloat { isPair ? max(0, apartSpring.value) : 0 }
    public var press: CGFloat { pressSpring.value }
    /// 比圆长出多少。
    public var tail: CGFloat { max(0, (length - NoticeRow.height) * open) }
    public var earTail: CGFloat { max(0, (earLength - NoticeRow.height) * earOpen) }
    /// 耳机算先来的那个几分；换人时不跳。
    var leadMix: CGFloat { clamp(leadSpring.value) }
    /// 减弱动态效果时各淡入了多少。
    var noticeOpacity: CGFloat { isCalm ? clamp(noticeFade.value) : 1 }
    var earOpacity: CGFloat { isCalm ? clamp(earFade.value) : 1 }
    public var isEmpty: Bool { notice == nil && ear == nil }

    public init() {}

    /// 直接停在 `goal`。
    public init(settled goal: Goal, isCalm: Bool = false) {
        self.isCalm = isCalm
        settle(goal)
    }

    /// 走 `dt` 秒。还在动返回 true。
    public mutating func step(_ dt: Double, to goal: Goal, isCalm: Bool = false) -> Bool {
        guard isCalm == self.isCalm else {
            self.isCalm = isCalm
            settle(goal)
            return false
        }
        haste = goal.haste
        if let held = goal.held { pressed = held }
        if isEmpty, !isCalm {
            guard goal.notice != nil || goal.shownEar != nil else {
                settle(goal)
                return false
            }
            begin(goal)
        }
        let before = tail + earTail
        pressSpring.pull(dt, to: goal.held == nil ? 0 : 1, response: 0.22, damping: 0.75)
        let moves = isCalm ? stepCalm(dt, goal) : isPair ? stepPair(dt, goal) : stepLone(dt, goal)
        // 画板每秒 60 帧，这里按走得多快折算，120 帧时一样。
        let frames = CGFloat(dt * 60)
        softness = max(min(46, abs(tail + earTail - before) / frames * 2.6), softness * pow(0.8, frames))
        guard moves || !pressSpring.isStill(at: goal.held == nil ? 0 : 1) else {
            settle(goal)
            return false
        }
        return true
    }

    // MARK: - 只有一个

    private mutating func begin(_ goal: Goal) {
        lead = goal.notice != nil ? .notice : .ear
        leadSpring = .init(value: lead == .ear ? 1 : 0)
        outSpring = .init()
        openSpring = .init()
        earOpenSpring = .init()
        ink = 1
        isPair = false
        isSpread = false
        take(lead, goal)
    }

    /// 换上要画的那一个。
    private mutating func take(_ part: Part, _ goal: Goal) {
        if part == .notice {
            notice = goal.notice
            lastLength = goal.length
            lengthSpring = .init(value: goal.length)
        } else {
            ear = goal.shownEar
            earLength = goal.earLength
        }
    }

    private mutating func stepLone(_ dt: Double, _ goal: Goal) -> Bool {
        let isNotice = lead == .notice
        let stays = isNotice ? goal.notice != nil : goal.shownEar != nil
        let waits = isNotice ? goal.shownEar != nil : goal.notice != nil
        // 另一个来了：从它身上分出来。正在收回的等缩成圆再分，不从半长的胶囊上甩出去。
        let isFolding = isNotice ? !goal.isOpen && open > 0.14 : !goal.isEarOpen && earOpen > 0.14
        if stays, waits, out > 0.9, !isFolding {
            outSpring = .init(value: 1)
            apartSpring = .init()
            leadSpring = .init(value: isNotice ? 0 : 1)
            isPair = true
            isSpread = false
            if isNotice { earOpenSpring = .init() } else { openSpring = .init() }
            take(isNotice ? .ear : .notice, goal)
            return stepPair(dt, goal)
        }
        refresh(goal)
        // 原来那个不要了、另一个要来：先缩成圆，同一个圆里换图标。
        let swaps = !stays && waits
        let isNext = isNotice && isNextNotice(goal)
        let now = isNotice ? open : earOpen
        let wants = isNotice ? goal.isOpen : goal.isEarOpen
        let openTo: CGFloat = stays && wants ? ramp(out, 0.72, 0.97) : 0
        let outTo: CGFloat = stays || waits ? 1 : ramp(now, 0.015, 0.14)
        turnInk(dt, goes: isNext || swaps && now < 0.14)
        if isNext, ink <= 0 { changeNotice(goal) }
        if swaps, ink <= 0 {
            let width = isNotice ? tail : earTail
            lead = isNotice ? .ear : .notice
            leadSpring = .init(value: isNotice ? 1 : 0)
            take(lead, goal)
            if isNotice {
                notice = nil
                earOpenSpring = .init(value: width / max(1, earLength - NoticeRow.height))
                openSpring = .init()
            } else {
                ear = nil
                openSpring = .init(value: width / max(1, length - NoticeRow.height))
                earOpenSpring = .init()
            }
            return true
        }
        let response = (openTo > 0 ? 0.56 : 0.31) * haste, damping = openTo > 0 ? 0.88 : 1
        if isNotice {
            openSpring.pull(dt, to: openTo, response: response, damping: damping)
        } else {
            earOpenSpring.pull(dt, to: openTo, response: response, damping: damping)
        }
        outSpring.pull(dt, to: outTo, response: (stays || waits ? 0.5 : 0.3) * haste, damping: stays || waits ? 0.86 : 1)
        lengthSpring.pull(dt, to: lastLength, response: 0.42, damping: 0.9)
        floor()
        let end: CGFloat = stays && wants ? 1 : 0
        let outEnd: CGFloat = stays ? 1 : 0
        let spring = isNotice ? openSpring : earOpenSpring
        if waits || isNext || ink < 1 { return true }
        return !spring.isStill(at: end) || !outSpring.isStill(at: outEnd) || !lengthSpring.isStill(at: lastLength)
    }

    // MARK: - 两个都在

    private mutating func stepPair(_ dt: Double, _ goal: Goal) -> Bool {
        refresh(goal)
        let keepsNotice = goal.notice != nil, keepsEar = goal.shownEar != nil
        /// 要合回去的那一个；两个都不要了，就先合回先来的那个，再一起收。
        let leaves: Part? = keepsNotice && keepsEar ? nil : keepsNotice ? .ear : keepsEar ? .notice : lead == .ear ? .notice : .ear
        if let leaves { lead = leaves == .ear ? .notice : .ear }
        let isNext = isNextNotice(goal)
        turnInk(dt, goes: isNext)
        if isNext, ink <= 0 { changeNotice(goal) }

        let canOpen = leaves == .ear ? apart < 16 || open > 0.3 : isSpread || open > 0.02
        let openTo: CGFloat = keepsNotice && goal.isOpen && canOpen ? 1 : 0
        let canEarOpen = isSpread || lead == .ear || earOpen > 0.02
        let earTo: CGFloat = keepsEar && goal.isEarOpen && canEarOpen ? 1 : 0
        let before = tail
        openSpring.pull(dt, to: openTo, response: (openTo > 0 ? 0.56 : 0.46) * haste, damping: openTo > 0 ? 0.88 : 1)
        earOpenSpring.pull(dt, to: earTo, response: (earTo > 0 ? 0.56 : 0.31) * haste, damping: earTo > 0 ? 0.88 : 1)
        lengthSpring.pull(dt, to: lastLength, response: 0.42, damping: 0.9)
        floor()

        // 要走的那个先缩成圆，再合回去。
        let isRound = leaves == .notice ? open < 0.14 : earOpen < 0.14
        let apartTo: CGFloat = leaves == nil || !isRound ? Self.travel : 0
        // 提醒往左长，先吃掉空隙，再把耳机推走；收回时耳机落在后面一点，跟着回来。
        let shift = tail - before
        if apartTo > 0 {
            apartSpring.value -= shift
            if shift > 0, isSpread, apartSpring.value < Self.nearest {
                apartSpring.value = Self.nearest
                apartSpring.velocity = max(0, apartSpring.velocity)
            }
            if apartSpring.value > Self.farthest {
                apartSpring.value = Self.farthest
                apartSpring.velocity = min(0, apartSpring.velocity)
            }
        }
        apartSpring.pull(dt, to: apartTo, response: (apartTo > 0 ? 0.5 : 0.3) * haste, damping: apartTo > 0 ? 0.86 : 1)
        apartSpring.floor()
        leadSpring.pull(dt, to: lead == .ear ? 1 : 0, response: 0.16, damping: 1)
        isSpread = leaves == nil && (isSpread || apart >= 50)

        if let leaves, apartTo == 0, apart < 0.6, (leaves == .notice ? tail : earTail) < 0.5 {
            isPair = false
            isSpread = false
            if leaves == .notice {
                notice = nil
                openSpring = .init()
            } else {
                ear = nil
                earOpenSpring = .init()
            }
            ink = 1
            return true
        }
        if leaves != nil || isNext || ink < 1 { return true }
        let end: CGFloat = goal.isOpen ? 1 : 0, earEnd: CGFloat = goal.isEarOpen ? 1 : 0
        guard openSpring.isStill(at: end), earOpenSpring.isStill(at: earEnd), lengthSpring.isStill(at: lastLength) else { return true }
        return abs(apartSpring.value - Self.travel) > 0.05 || abs(apartSpring.velocity) > 0.5
    }

    // MARK: - 减弱动态效果

    /// 只淡入淡出：要走的先淡完，别的才换位置。
    private mutating func stepCalm(_ dt: Double, _ goal: Goal) -> Bool {
        let dropsNotice = notice != nil && goal.notice == nil, dropsEar = ear != nil && goal.shownEar == nil
        if dropsNotice || dropsEar {
            if dropsNotice {
                noticeFade.pull(dt, to: 0, response: 0.2, damping: 1)
                if noticeFade.value < 0.01 { notice = nil }
            }
            if dropsEar {
                earFade.pull(dt, to: 0, response: 0.2, damping: 1)
                if earFade.value < 0.01 { ear = nil }
            }
            return true
        }
        let isNext = isNextNotice(goal)
        turnInk(dt, goes: isNext)
        if isNext, ink > 0 { return true }
        let oldNotice = notice == nil ? NoticeMotion.Spring() : noticeFade
        let oldEar = ear == nil ? NoticeMotion.Spring() : earFade
        let shade = ink
        settle(goal)
        noticeFade = oldNotice
        earFade = oldEar
        ink = shade
        let noticeTo: CGFloat = notice == nil ? 0 : 1, earTo: CGFloat = ear == nil ? 0 : 1
        noticeFade.pull(dt, to: noticeTo, response: 0.2, damping: 1)
        earFade.pull(dt, to: earTo, response: 0.2, damping: 1)
        return ink < 1 || !noticeFade.isStill(at: noticeTo) || !earFade.isStill(at: earTo)
    }

    // MARK: -

    /// 还是那一种，只是数字变了，或者耳机换了样子。
    private mutating func refresh(_ goal: Goal) {
        if let next = goal.notice, next.text == notice?.text {
            notice = next
            lastLength = goal.length
        }
        if let next = goal.shownEar, ear != nil {
            ear = next
            earLength = goal.earLength
        }
    }

    private func isNextNotice(_ goal: Goal) -> Bool { notice != nil && goal.notice != nil && goal.notice?.text != notice?.text }

    private mutating func changeNotice(_ goal: Goal) {
        notice = goal.notice
        lastLength = goal.length
    }

    private mutating func turnInk(_ dt: Double, goes: Bool) {
        ink = goes ? max(0, ink - CGFloat(dt / 0.1)) : min(1, ink + CGFloat(dt / 0.18))
    }

    private mutating func floor() {
        openSpring.floor()
        earOpenSpring.floor()
        outSpring.floor()
    }

    private mutating func settle(_ goal: Goal) {
        notice = goal.notice
        ear = goal.shownEar
        isPair = notice != nil && ear != nil
        if !isPair { lead = ear != nil ? .ear : .notice }
        if notice != nil { lastLength = goal.length }
        earLength = goal.earLength
        outSpring = .init(value: isEmpty ? 0 : 1)
        openSpring = .init(value: notice != nil && goal.isOpen ? 1 : 0)
        lengthSpring = .init(value: lastLength)
        earOpenSpring = .init(value: ear != nil && goal.isEarOpen ? 1 : 0)
        apartSpring = .init(value: isPair ? Self.travel : 0)
        leadSpring = .init(value: lead == .ear ? 1 : 0)
        pressSpring = .init(value: goal.held == nil ? 0 : 1)
        noticeFade = .init(value: notice == nil ? 0 : 1)
        earFade = .init(value: ear == nil ? 0 : 1)
        isSpread = isPair
        haste = goal.haste
        ink = 1
        softness = 0
    }
}

/// 这一帧怎么画。位置都是屏幕上的点。
public struct SoloNoticePose: Equatable, Sendable {
    /// 提醒、耳机各从哪到哪；没有的是 nil。
    public let notice: ClosedRange<CGFloat>?
    public let ear: ClosedRange<CGFloat>?
    /// 图标浮出来多少：先来的那个一直亮，另一个离开一截才亮。
    public let noticeIcon: CGFloat
    public let earIcon: CGFloat
    /// 一团，或者断开以后的两团：先是右边的提醒，再是左边的耳机。
    public let blobs: [NoticePose.Blob]
    public let opacities: [CGFloat]
    /// 断开以后尖角收了多少。
    public let healed: CGFloat
    /// 原地由小变大：以 `anchor` 为中心放大到多少、多淡。
    public let scale: CGFloat
    public let opacity: CGFloat
    public let anchor: CGPoint

    /// `right`：最右边在哪；`y`：这一行的中线。
    public init(_ motion: SoloNoticeMotion, right: CGFloat, y: CGFloat) {
        let height = NoticeRow.height, radius = height / 2, middle = right - radius
        anchor = CGPoint(x: middle, y: y)
        func line(_ range: ClosedRange<CGFloat>) -> (fill: NoticePose.Line, shine: NoticePose.Line) {
            (.init(from: CGPoint(x: 0, y: y - radius), to: CGPoint(x: 0, y: y + radius)),
             .init(from: CGPoint(x: range.lowerBound, y: y - radius), to: CGPoint(x: range.upperBound, y: y + radius)))
        }
        guard motion.isPair else {
            let isNotice = motion.notice != nil
            let range = right - height - (isNotice ? motion.tail : motion.earTail) ... right
            notice = isNotice ? range : nil
            ear = motion.ear != nil ? range : nil
            noticeIcon = 1
            earIcon = 1
            healed = 1
            scale = motion.isCalm ? 1 : 0.4 + 0.6 * motion.out
            opacity = motion.isCalm ? 1 : clamp((motion.out - 0.04) * 2.4)
            opacities = [isNotice ? motion.noticeOpacity : motion.earOpacity]
            let own = line(range), tail = range.upperBound - range.lowerBound - height
            // 圆心重合就是一根药丸。
            let pill = LockGoo(micRadius: radius, lockRadius: radius, distance: 0, length: tail, cut: 0, neck: 9)
            func put(_ p: CGPoint) -> CGPoint { CGPoint(x: middle - tail - p.x, y: y + p.y) }
            blobs = motion.isEmpty ? [] : [.init(outline: pill.points().first?.map(put) ?? [], rim: pill.points(inset: 0.375).first?.map(put) ?? [],
                                                 fill: own.fill, shine: own.shine)]
            return
        }
        scale = 1
        opacity = 1
        opacities = [motion.noticeOpacity, motion.earOpacity]
        let d = motion.apart, tail = motion.tail, earTail = motion.earTail
        // 右边那团的左头、左边那团的右头。
        let first = middle - tail, second = first - d
        let noticeRange = first - radius ... right, earRange = second - earTail - radius ... second + radius
        notice = noticeRange
        ear = earRange
        let out = ramp(d, 16, 38), mix = motion.leadMix
        noticeIcon = 1 + (out - 1) * mix
        earIcon = out + (1 - out) * mix
        let cut = 2 * clamp((d - height) / NoticeRow.gap), mended = clamp(cut - 1)
        healed = mended
        // 几乎重合时就是一根药丸，两头各留着还没收完的那一点。
        let isOne = d < 1, origin = isOne ? second - earTail : first
        let goo = isOne
            ? LockGoo(micRadius: radius, lockRadius: radius, distance: 0, length: tail + d + earTail, cut: 0, neck: 9)
            : LockGoo(micRadius: radius, lockRadius: radius, distance: d, length: tail, cut: cut, neck: 9, tail: earTail)
        func put(_ p: CGPoint) -> CGPoint { CGPoint(x: origin - p.x, y: y + p.y) }
        let outlines = goo.points().map { $0.map(put) }, rims = goo.points(inset: 0.375).map { $0.map(put) }
        let whole = line(earRange.lowerBound ... right), own = [line(noticeRange), line(earRange)]
        blobs = outlines.enumerated().map { index, outline in
            let rim = index < rims.count ? rims[index] : []
            guard outlines.count > 1 else { return .init(outline: outline, rim: rim, fill: whole.fill, shine: whole.shine) }
            return .init(outline: outline, rim: rim, fill: own[index].fill, shine: .mix(whole.shine, own[index].shine, mended))
        }
    }
}

private func clamp(_ value: CGFloat) -> CGFloat { max(0, min(1, value)) }

private func ramp(_ value: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
    let x = clamp((value - a) / (b - a))
    return x * x * (3 - 2 * x)
}

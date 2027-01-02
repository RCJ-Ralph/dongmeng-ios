import CoreGraphics
import Foundation

/// 耳机那团现在画成什么样。
public struct HeadphoneFace: Equatable, Sendable {
    public enum Layout: Equatable, Sendable {
        /// 第一次问：两边都有字。
        case full
        /// 以后：没选中的只留图标。
        case short
        /// 单声道的分不了左右，只有「只有我戴」。
        case single
        /// 单向翻译：两只都给我，只说一声「通过耳机播放」，没有可选的。
        case solo
    }

    public var use: HeadphoneUse
    public var layout: Layout
    /// 两格换成一句提示：选了「一人一只」，或者单向翻译。
    public var isTip: Bool
    /// 哪只正在出声：那一边变橙。
    public var isLeftLit: Bool
    public var isRightLit: Bool
    /// 展开以后几秒没人碰就往下走。
    public var dwell: Double
    /// 左右对调了：提示里说的是左耳那只。
    public var isSwapped: Bool

    public init(use: HeadphoneUse, layout: Layout = .short, isTip: Bool = false, sounding: [SpeechPlace] = [], dwell: Double = 4,
                isSwapped: Bool = false) {
        self.use = layout == .single || layout == .solo ? .onlyMe : use
        self.layout = layout
        self.isTip = isTip || layout == .solo
        isLeftLit = sounding.contains { $0 == .bothEars || $0 == .leftEar }
        isRightLit = sounding.contains { $0 == .bothEars || $0 == .rightEar }
        self.dwell = dwell
        self.isSwapped = isSwapped
    }

    /// 能不能滑、能不能换。
    public var canChoose: Bool { !isTip && (layout == .full || layout == .short) }
    /// 白键该停在哪：左边「一人一只」是 0，右边「只有我戴」是 1。
    public var knob: CGFloat { use == .onlyMe ? 1 : 0 }
}

extension CapsuleNotice {
    public static func headphones(_ face: HeadphoneFace) -> CapsuleNotice {
        CapsuleNotice(text: "耳机", icon: .headphones(face), tone: .neutral)
    }

    public var headphones: HeadphoneFace? {
        if case .headphones(let face) = icon { return face }
        return nil
    }
}

/// 连着耳机时，胶囊那一行里耳机这团和状态提醒怎么排（2026-12-30 Ralph 看过小样定的）。
///
/// 一次只展开一个：红的、黄的来了，耳机那团直接换字；灰的等耳机这个收起再说，绿的跳过。手指按在胶囊上时都不换。
/// 提醒收成圆以后排在耳机小圆的左边。单向反过来：提醒在右，耳机在左，两个可以都在。
public struct HeadphoneCapsule: Equatable, Sendable {
    /// 在哪种翻译里。
    public enum Scene: Equatable, Sendable {
        /// 面对面。单声道耳机不问，只留小圆。
        case face(canSplit: Bool)
        case solo
    }

    private enum Phase: Equatable { case round, ask, chosen, tip }

    /// 耳机连着时在哪种翻译里；没连是 nil。
    public private(set) var scene: Scene?
    private var phase = Phase.round
    /// 连上时前面有别的：等它说完再出来。
    private var isPending = false
    /// 提醒正盖着耳机这团。
    private var isCovered = false
    /// 灰的在等耳机收起；绿的不等，这一次不说了。
    private var isWaiting = false
    private var skipsSaved = false
    /// 问过一次了，选没选都算：以后只出来 4 秒，没选中的只留图标。
    public private(set) var hasAsked: Bool
    /// 这一次展开时还没问过。收成圆以前样子不变。
    private var isFirst = false
    /// 选完要不要提示右耳给对方。
    private var tells = false
    /// 每次展开都减一，停留时间从头算；提醒的编号是正的，不会撞上。
    private var turn = -1

    /// 没问过停多久，问过的停多久。
    public static let firstDwell = 7.0, dwell = 4.0
    /// 选完让人看一眼再收；「右耳那只给对方」、「通过耳机播放」停多久。
    public static let chosenDwell = 0.64, tipDwell = 2.5, soloDwell = 2.4
    /// 前面那条说完，隔一下再出来。
    public static let pause = 0.38
    /// 第一次出来以后多久白键自己轻轻动一下、多快：让人看出能滑。
    public static let nudgeDelay = 1.1
    public static let nudgeSpeed: CGFloat = -3.6

    public init(hasAsked: Bool = false) { self.hasAsked = hasAsked }

    public var isOn: Bool { scene != nil }
    /// 正展开着。
    public var isOpen: Bool { isOn && !isCovered && phase != .round }
    /// 第一次问，还没人碰过：可以轻推一下。
    public var isFirstAsk: Bool { isOpen && phase == .ask && isFirst }

    /// 连上了，或者换到另一种翻译。`asks`：要弹出来；一分钟内断开又连回来的不弹，只留小圆。
    public mutating func connect(_ scene: Scene, asks: Bool, front: NoticeQueue.Front?, isBusy: Bool) {
        self.scene = scene
        phase = .round
        isPending = false
        isWaiting = false
        skipsSaved = false
        isCovered = front.map { !$0.isCircle } ?? false
        guard asks, scene != .face(canSplit: false) else { return }
        if isCovered || isBusy || front?.notice.tone == .danger { isPending = true } else { ask() }
    }

    /// 声道数变了，还是同一次连接：不重新问；分不了左右了就收起来。
    public mutating func change(_ scene: Scene) {
        guard isOn else { return }
        self.scene = scene
        guard scene == .face(canSplit: false) else { return }
        isPending = false
        tells = false
        phase = .round
    }

    public mutating func disconnect() {
        scene = nil
        phase = .round
        isPending = false
        isCovered = false
        isWaiting = false
        skipsSaved = false
    }

    /// 提醒变了、手指按下松开、有人开口时看一次谁在前面。
    public mutating func update(front: NoticeQueue.Front?, isHeld: Bool, isBusy: Bool) {
        guard isOn else { return }
        if front?.notice.tone != .success { skipsSaved = false }
        guard let front, !front.isCircle else {
            isCovered = false
            isWaiting = false
            return
        }
        guard !isCovered, !skipsSaved else { return }
        if front.notice.tone == .success, phase != .round {
            skipsSaved = true
            return
        }
        // 红的、黄的马上接管；灰的等耳机收起、等人说完。
        isWaiting = isHeld || front.notice.urgency > 1 && (phase != .round || isBusy)
        guard !isWaiting else { return }
        if phase == .ask, !hasAsked { isPending = true }
        isCovered = true
        phase = .round
    }

    /// 点了左边那个提醒圆：同一团连上、拉长，不管有没有人在说。
    public mutating func yield() {
        guard isOn else { return }
        isWaiting = false
        isCovered = true
        phase = .round
    }

    /// 可以接着出来了。隔 `pause` 秒再看一次，还是就叫 `ask()`。红的没点掉就一直不出来，点小圆照样能换。
    public func isDue(front: NoticeQueue.Front?, isBusy: Bool, isHeld: Bool) -> Bool {
        isOn && isPending && !isCovered && !isBusy && !isHeld && front?.notice.tone != .danger
    }

    /// 灰的在等，耳机这团已经收成圆：隔 `pause` 秒再看一次，还是就叫 `update`，轮到它说。
    public func isNext(isBusy: Bool, isHeld: Bool) -> Bool {
        isOn && isWaiting && phase == .round && !isPending && !isBusy && !isHeld
    }

    /// 展开：刚连上、点了小圆、按住小圆往旁边滑。
    public mutating func ask() {
        guard isOn, !isCovered else { return }
        isPending = false
        isFirst = !hasAsked
        phase = .ask
        turn -= 1
    }

    /// 选好了：白键滑过去，看一眼就收。`changed`：和刚才的不一样。
    public mutating func choose(_ use: HeadphoneUse, changed: Bool) {
        guard isOpen else { return }
        tells = use == .oneEach && (changed || tells && phase == .chosen || !hasAsked)
        hasAsked = true
        phase = .chosen
        turn -= 1
    }

    /// 停够了：刚选了「一人一只」的先提示右耳给对方，其余收成小圆。
    public mutating func rest() {
        guard isOpen else { return }
        guard phase == .chosen, tells else { return fold() }
        tells = false
        phase = .tip
        turn -= 1
    }

    /// 一开口、点了别处、点了展开着的那一格：马上收。
    public mutating func fold() {
        guard isOpen else { return }
        // 单向那句没让人选过，不算问过。
        if scene != .solo { hasAsked = true }
        tells = false
        phase = .round
    }

    /// 面对面这一行靠商标键的那一团；单向见 `soloNotice`、`soloEar`。面对面专注时不留耳机小圆，地方留给提醒。
    public func first(_ front: NoticeQueue.Front?, use: HeadphoneUse, sounding: [SpeechPlace] = [], isFocused: Bool = false,
                      isSwapped: Bool = false) -> NoticeQueue.Front? {
        guard let scene, !isCovered else { return front }
        if isFocused, phase == .round { return isWaiting || skipsSaved ? nil : front }
        let layout: HeadphoneFace.Layout, dwell: Double
        switch scene {
        case .solo: (layout, dwell) = (.solo, Self.soloDwell)
        case .face(canSplit: false): (layout, dwell) = (.single, Self.dwell)
        case .face:
            layout = isFirst ? .full : .short
            dwell = phase == .chosen ? Self.chosenDwell : phase == .tip ? Self.tipDwell : hasAsked ? Self.dwell : Self.firstDwell
        }
        let face = HeadphoneFace(use: use, layout: layout, isTip: phase == .tip && use == .oneEach, sounding: sounding, dwell: dwell,
                                 isSwapped: isSwapped)
        return .init(notice: .headphones(face), isCircle: phase == .round, turn: turn)
    }

    /// 排在耳机小圆左边、收成圆的那条提醒。
    public func second(_ front: NoticeQueue.Front?, isFocused: Bool = false) -> CapsuleNotice? {
        guard isOn, !isCovered, !isFocused, phase == .round, let front, front.isCircle else { return nil }
        return front.notice
    }

    // MARK: 单向：提醒在右，耳机在左，各是各的（2026-12-31 Ralph 定）

    /// 右边那条提醒。展开着的要等轮到它：耳机那句正说着、手指按着时先不出来。
    public func soloNotice(_ front: NoticeQueue.Front?) -> NoticeQueue.Front? {
        guard isOn, !isCovered, let front, !front.isCircle else { return front }
        return nil
    }

    /// 左边的耳机小圆，连着就一直在。哪只在出声不说：单向的图标只用一种颜色（2026-12-31 Ralph 定）。
    public func soloEar(use: HeadphoneUse) -> NoticeQueue.Front? {
        guard let scene, scene == .solo else { return nil }
        let face = HeadphoneFace(use: use, layout: .solo, dwell: Self.soloDwell)
        return .init(notice: .headphones(face), isCircle: isCovered || phase == .round, turn: turn)
    }
}

/// 手指推着白键走：按在胶囊哪里都行，1:1 跟手，快速一拨也算（2026-12-30 Ralph 看过小样定的）。
public struct HeadphoneSlide: Equatable, Sendable {
    /// 挪了这么远才算滑：展开着的、收成圆的。
    public static let slack: CGFloat = 4, circleSlack: CGFloat = 6
    /// 一秒 250 点算一拨。
    static let flick: CGFloat = 250
    /// 停了这么久再松手，不算有速度。
    static let still: TimeInterval = 0.08

    /// 已经在滑了：这一下不再算点。
    public private(set) var isSliding = false
    private let slack: CGFloat
    private var start: CGFloat
    private var last: CGFloat
    private var lastAt: TimeInterval
    /// 每秒多少点。
    private var speed: CGFloat = 0
    /// 开始滑时白键在哪。
    private var from: CGFloat = 0
    private var run: CGFloat = 1

    public init(at x: CGFloat, time: TimeInterval, isCircle: Bool) {
        start = x
        last = x
        lastAt = time
        slack = isCircle ? Self.circleSlack : Self.slack
    }

    /// 刚开始算滑返回 true：这时用 `begin` 告诉它白键在哪、能走多远。
    public func starts(at x: CGFloat) -> Bool { !isSliding && abs(x - start) > slack }

    /// 从这里开始算，不把前面那几点补上，白键不会跳一下。
    public mutating func begin(at x: CGFloat, time: TimeInterval, knob: CGFloat) {
        isSliding = true
        start = x
        last = x
        lastAt = time
        speed = 0
        from = knob
    }

    /// 白键现在在哪、多快（一秒走几个全程）。`run`：从一边到另一边走多远。
    public mutating func move(to x: CGFloat, time: TimeInterval, run: CGFloat) -> (knob: CGFloat, speed: CGFloat) {
        self.run = max(1, run)
        // 同一刻来的两下，按隔了一毫秒算。
        let dt = CGFloat(max(0.001, time - lastAt))
        if x != last || time - lastAt > Self.still { speed = speed / 2 + (x - last) / dt / 2 }
        last = x
        lastAt = time
        return (from + (x - start) / self.run, speed / self.run)
    }

    /// 松手：选哪一种、接着多快走。滑过约四成就换；被系统打断的按原来的。
    public func end(time: TimeInterval, isCancelled: Bool = false) -> (use: HeadphoneUse, speed: CGFloat) {
        let speed = time - lastAt > Self.still ? 0 : speed
        let wasLeft = from < 0.5, knob = from + (last - start) / run
        let isRight = isCancelled ? !wasLeft : speed > Self.flick ? true : speed < -Self.flick ? false : knob > (wasLeft ? 0.4 : 0.6)
        return (isRight ? .onlyMe : .oneEach, speed / run)
    }
}

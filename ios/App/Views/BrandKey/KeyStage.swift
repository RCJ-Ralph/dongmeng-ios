import SwiftUI
import UIKit
import Observation
import LiveTransCore

/// 商标键展开、进出专注这一刻走到哪了；动作由 `KeyFan` 一帧一帧走过去（画板「专注界面」，2026-12-27 做进 App）。
///
/// 总规则：手上正在做的事最先。小键开着、正在收、正在进出专注时，胶囊都先等着（`isClear`），停稳了再出来、从头计时。
@Observable final class KeyStage {
    typealias Petal = KeyFan.Petal

    /// 三个位置上现在各是什么：旁边是菜单；最左边平时是换用法，专注时是录音；正上方只有短频快有，是录音
    /// （2026-12-31 Ralph：「都照画板」，白色缩放键、按住往上推都拿掉，进出专注靠滑字幕）。
    enum Role { case menu, record, toDuo, toTalk }

    /// 每帧都变，只让真正要重画的小块去读（`KeyMoving`）。
    private(set) var fan: KeyFan
    /// 专注走到哪了，0 平时、1 专注。和 `fan` 分开，小键动的时候整页不用跟着重画（`FocusMoving`）。
    private(set) var focus: CGFloat
    /// 底栏沉下去多少。平时就是 `focus`；手指推着字幕时它跟手指走，中线、商标键照旧看 `focus`。
    private(set) var sink: CGFloat
    private(set) var isOpen = false
    private(set) var isFocused: Bool
    /// 都收好、停稳了，胶囊可以出来。
    private(set) var isClear: Bool
    /// 面板完全沉下去了。
    private(set) var isSunk: Bool
    /// 字幕要按专注时的高度留地方：一开始进就是，完全退出来才不是。
    private(set) var isRoomy: Bool
    /// 单向：底栏刚回来那一小会儿，中间那截先不理会手指，连着点两下空处，第二下不会误开转盘、误换模式（2026-12-31 定）。
    private(set) var isFresh = false
    /// 展开的时候胶囊正开着：那一条已经看到过，键不为它亮边。
    private(set) var seen: String?

    /// 小键按短频快来画。小键正在收的时候先不换，收干净了再换，图标不会当面跳成另一个。
    private(set) var isDuo = false
    @ObservationIgnored private var nextDuo = false

    /// 侧边菜单拉开多少，商标跟着收成「×」；菜单说了算的时候小键赶紧收。
    @ObservationIgnored private var menuFold: CGFloat
    @ObservationIgnored private var isHurried = false

    /// 我方正在说：专注时胶囊把地方让给锁。
    @ObservationIgnored var isNearTalking = false {
        didSet { if oldValue != isNearTalking { refresh() } }
    }

    /// 现在是单向：没有中线和商标键，只有底栏、录音键、话筒在动。
    @ObservationIgnored var isSolo = false

    @ObservationIgnored private let notices: NoticeStage
    @ObservationIgnored private let lock: TalkLock
    @ObservationIgnored private let clocks: ClockStage
    @ObservationIgnored private let isStill: Bool
    @ObservationIgnored private var held: Petal?
    @ObservationIgnored private var ticker: FrameTicker?
    @ObservationIgnored private var idle: Task<Void, Never>?
    @ObservationIgnored private var swap: Task<Void, Never>?

    /// 停在某个样子，截图用；平时都从没展开开始。
    struct Still {
        var isFocused = false
        var isOpen = false
    }

    init(notices: NoticeStage, lock: TalkLock, clocks: ClockStage, still: Still? = nil, menuFold: CGFloat = 0, motion: MotionStill? = nil) {
        self.notices = notices
        self.lock = lock
        self.clocks = clocks
        self.menuFold = menuFold
        isStill = still?.isOpen == true || motion != nil
        let start = motion.map { Still(isFocused: $0.isFocused) } ?? still ?? Still()
        isFocused = start.isFocused
        isOpen = start.isOpen
        var fan = KeyFan(settled: .init(isOpen: start.isOpen, isFocused: start.isFocused, menuFold: menuFold, hasSwitch: true, hasTop: false))
        if let motion { fan = motion.fan }
        self.fan = fan
        focus = fan.focus
        sink = fan.sink
        isClear = !start.isOpen && motion == nil
        isSunk = fan.sink > 0.995
        isRoomy = start.isFocused || fan.focus > 0.001
        if lock.focus != fan.focus { lock.focus = fan.focus }
    }

    private var goal: KeyFan.Goal {
        .init(isOpen: isOpen, held: held, isFocused: isFocused,
              waits: notices.notice != nil && notices.motion.out > 0.12, menuFold: menuFold, isHurried: isHurried, hasSwitch: true, hasTop: hasTop,
              pushed: pushing?.share.map { CGFloat($0) }, trails: isSolo)
    }

    // MARK: - 讨论、短频快

    func use(duo: Bool) {
        nextDuo = duo
        if isOpen || !fan.isOut { settleRoles() }
        // 截图停在展开的样子：不走动画，直接摆好。
        if isStill, isOpen { fan = KeyFan(settled: goal) }
    }

    /// 正上方那一枚只有短频快平时有。
    private var hasTop: Bool { isDuo && !isFocused }

    private func settleRoles() {
        if isDuo != nextDuo { isDuo = nextDuo }
    }

    func role(_ petal: Petal) -> Role {
        let isNear = focus > 0.5
        return switch petal {
        case .zoom: .record
        case .menu: .menu
        case .record: isNear ? .record : isDuo ? .toTalk : .toDuo
        }
    }

    /// 点了换用法那一枚：小键先收，紧接着再换。
    func turn(_ body: @escaping @MainActor () -> Void) {
        swap?.cancel()
        close()
        swap = Task { @MainActor in
            guard (try? await Task.sleep(for: .milliseconds(110))) != nil, !Task.isCancelled else { return }
            body()
        }
    }

    // MARK: - 展开、收起

    /// 小键多久没人碰就收。截图和界面测试用 `-LTKeyIdle 60` 放长。
    private static let idleSeconds: Double = {
        #if DEBUG || PREVIEW_BYPASS
        let value = UserDefaults.standard.double(forKey: "LTKeyIdle")
        if value > 0 { return value }
        #endif
        return 4
    }()

    func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        settleRoles()
        if !isOpen { seen = notices.isCircle ? nil : notices.notice?.text }
        if !isOpen { isOpen = true }
        run()
        arm()
    }

    func close() {
        idle?.cancel()
        held = nil
        // 截图停着的那一种不收，不然录音时间以为小键已经收起。
        guard isOpen, !isStill else { return }
        isOpen = false
        run()
    }

    /// 从头计时。手指按着、用旁白时不自己收。
    private func arm() {
        idle?.cancel()
        guard isOpen, !isStill, !UIAccessibility.isVoiceOverRunning else { return }
        idle = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(Self.idleSeconds))) != nil, !Task.isCancelled else { return }
            self?.close()
        }
    }

    /// 手指按在哪个小键上，抬起来是 nil。
    func press(_ petal: Petal?) {
        guard held != petal else { return }
        held = petal
        if petal == nil { arm() } else { idle?.cancel() }
        run()
    }

    /// 侧边菜单动了一下。
    func follow(fold: CGFloat, isHurried: Bool) {
        guard menuFold != fold || self.isHurried != isHurried else { return }
        menuFold = fold
        self.isHurried = isHurried
        run()
    }

    // MARK: - 专注

    func setFocus(_ focused: Bool) {
        guard isFocused != focused else { return }
        aim(focused)
        if !focused {
            rest.raised(at: now)
            waitToLower()
        }
        run()
    }

    /// 单向底栏回来以后多久才理会手指。
    private static let freshSeconds: Double = 0.4
    @ObservationIgnored private var freshening: Task<Void, Never>?

    private func aim(_ focused: Bool) {
        guard isFocused != focused else { return }
        isFocused = focused
        freshening?.cancel()
        let fresh = isSolo && !focused
        if isFresh != fresh { isFresh = fresh }
        guard fresh else { return }
        freshening = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(Self.freshSeconds))) != nil, !Task.isCancelled else { return }
            self?.isFresh = false
        }
    }

    // MARK: - 底栏自己收、自己回来（规则见 `BarRest`）

    /// 转盘、侧边菜单开着，或者正在换模式：底栏先不自己收。
    @ObservationIgnored var keepsBar = false {
        didSet {
            // 单向说着话时开过菜单：关上以后从头计时，不然底栏一直不收。
            guard isSolo, oldValue, !keepsBar, !isFocused else { return }
            rest.raised(at: now)
            waitToLower()
        }
    }
    @ObservationIgnored private var rest: BarRest = {
        var rest = BarRest()
        #if DEBUG || PREVIEW_BYPASS
        // 界面测试用 `-LTBarAgain 60` 放长。
        let value = UserDefaults.standard.double(forKey: "LTBarAgain")
        if value > 0 { rest.patience = value }
        #endif
        return rest
    }()
    @ObservationIgnored private var lowering: Task<Void, Never>?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// 我这边开口了、说完了。短频快的话筒还没有收起来的样子，先不收。
    func talkChanged() {
        #if DEBUG || PREVIEW_BYPASS
        // 只看底栏本身的那些测试：说话时让它留着。
        if UserDefaults.standard.bool(forKey: "LTBarStays") { return }
        #endif
        if isNearTalking, !nextDuo {
            rest.talkBegan(at: now, isSpoken: UIAccessibility.isVoiceOverRunning)
        } else {
            rest.talkEnded()
        }
        waitToLower()
    }

    /// 单向的话筒开着。
    @ObservationIgnored private(set) var isListening = false

    /// 单向：话筒开了、停了。`waits`：先滑回最新一句要多久；`isAtLatest`：停下时正停在最新一句。
    func listen(_ isOn: Bool, hasLines: Bool, waits: TimeInterval, isAtLatest: Bool) {
        isListening = isOn
        #if DEBUG || PREVIEW_BYPASS
        if UserDefaults.standard.bool(forKey: "LTBarStays") { return }
        #endif
        guard isOn else {
            let comesBack = rest.soloEnded(isAtLatest: isAtLatest)
            waitToLower()
            if comesBack { setFocus(false) }
            return
        }
        rest.talkBegan(at: now + waits, isSpoken: SoloSpoken.isOn, soon: hasLines ? BarRest.soloSoon : BarRest.soloFirst)
        waitToLower()
    }

    /// 到点就收；那一刻小键、转盘、菜单开着就不收。
    private func waitToLower() {
        lowering?.cancel()
        guard !isStill, let due = rest.due else { return }
        lowering = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(max(0, due - ProcessInfo.processInfo.systemUptime)))) != nil, !Task.isCancelled,
                  let self, !keepsBar, !isOpen, rest.isDue(at: max(due, now)) else { return }
            setFocus(true)
        }
    }

    /// 拖刻度往回翻：手指没在字上，底栏自己收。用旁白时不收，手指下的东西不能没了。
    func lowerToRead() {
        guard slides, !SoloSpoken.isOn, !isFocused else { return }
        rest.lowered(by: .reading)
        waitToLower()
        setFocus(true)
    }

    /// 不是手指翻的，自己回到了最新一句：因为往回翻才收的就回来。
    func cameToLatest() {
        if isFocused, rest.returnsAtLatest { setFocus(false) }
    }

    // MARK: - 滑字幕带着底栏收、放（规则见 `SlideFocus`）

    @ObservationIgnored private var pushing: SlideFocus?
    /// 中线这一帧要从哪挪到哪（都是专注走到几分）。手指按着字幕时，靠它把字按在原处。
    @ObservationIgnored var onFall: (@MainActor (_ from: CGFloat, _ to: CGFloat) -> Void)?
    /// 单向没有中线，字幕跟着底栏让出来的地方走：底栏这一帧要从几分走到几分。
    @ObservationIgnored var onSink: (@MainActor (_ from: CGFloat, _ to: CGFloat) -> Void)?
    /// 单向：手指带着底栏过了一半那一刻震一下。
    @ObservationIgnored private var feel: SlideFeel?

    /// 短频快不跟着收；单向一直跟。
    private var slides: Bool { isSolo || !nextDuo }

    func slideBegan() {
        guard slides else { return }
        pushing = SlideFocus()
        feel = isSolo ? SlideFeel(isDown: isFocused) : nil
        rest.touched(true, at: now)
        waitToLower()
    }

    /// `place`：从按下算起一共往上推了多少，画布上的。
    func slide(to place: Double) {
        guard var next = pushing else { return }
        let share = next.move(to: place, sink: Double(sink))
        pushing = next
        guard let share else { return }
        // 过了一半，中线、商标键才跟着走。
        if SlideTrial.current == .fall, (share > 0.5) != isFocused { aim(share > 0.5) }
        if let beat = feel?.move(to: share) { Hand.play(beat) }
        run()
    }

    /// 松手。`speed`：每秒往旧的那边多少；`onLatest`：会停在最新一句；`isCut`：被系统打断的。
    func slideEnded(speed: Double, canTurn: Bool, onLatest: Bool, isCut: Bool = false) {
        guard let last = pushing else { return }
        pushing = nil
        // 说话时收下去的，停在最新一句也不回来，要手指往回拉。
        let stays = last.staysDown(speed: speed, sink: Double(sink), canTurn: canTurn && rest.reason != .talking, onLatest: onLatest)
        rest.touched(false, at: now)
        if stays {
            rest.lowered(by: .reading)
        } else if last.share != nil || isFocused {
            rest.raised(at: now)
        }
        waitToLower()
        if let beat = feel?.end(isDown: stays), !isCut { Hand.play(beat) }
        feel = nil
        aim(stays)
        run()
    }

    // MARK: - 手指在商标键上

    @ObservationIgnored private var hasSlid = false
    @ObservationIgnored private var aimed: Petal?
    /// 这一下是什么时候按下的，按触摸自己的时刻算：主线程忙一下也不会把点一下认成按住。
    @ObservationIgnored private var began = Date()
    @ObservationIgnored private var holding: Task<Void, Never>?

    func keyDown(at time: Date) {
        began = time
        hasSlid = false
        aimed = nil
        holding?.cancel()
        guard !isOpen else { return }
        // 按住也是全部展开，手指不抬就能滑到哪个选哪个。
        holding = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(KeyTap.holdDelay))) != nil, !Task.isCancelled, let self else { return }
            hasSlid = true
            open()
        }
        #if DEBUG
        // 测试用：按下以后 App 卡这么久。
        let stall = UserDefaults.standard.double(forKey: "LTKeyStall")
        if stall > 0 { Thread.sleep(forTimeInterval: stall) }
        #endif
    }

    /// `moved`：从按下的地方走了多远；`point`、`center`：手指和商标键的圆心在屏幕上哪里。
    func keyMoved(by moved: CGSize, to point: CGPoint, center: CGPoint) {
        if !hasSlid {
            guard hypot(moved.width, moved.height) >= 12 else { return }
            holding?.cancel()
            hasSlid = true
            open()
        }
        idle?.cancel()
        let dx = (point.x - center.x) * (isFocused ? 1 : -1), dy = point.y - center.y
        let target = KeyFanPose.target(dx: dx, dy: dy, count: 3, isHolding: false, hasTop: hasTop,
                                       time: isFocused ? clocks.clock.width * clocks.clock.shown : 0)
        aimed = target
        if held != target {
            held = target
            run()
        }
    }

    /// 松手。选中了哪个小键就返回哪个。`time`：手指离开的时刻；来电、切后台取消的是 nil。
    func keyUp(at time: Date?) -> Petal? {
        let isCancelled = time == nil, length = time.map { $0.timeIntervalSince(began) } ?? .infinity
        holding?.cancel()
        let target = aimed
        aimed = nil
        guard hasSlid else {
            if KeyTap.isTap(length: length, hasGrown: false) { toggle() } else { arm() }
            return nil
        }
        hasSlid = false
        if let target, !isCancelled { return target }
        held = nil
        arm()
        run()
        return nil
    }

    // MARK: - 一帧一帧走

    /// 专注时我方正在说、或者锁还没收完：胶囊等着，把地方让给锁。
    private var yields: Bool { isFocused && isNearTalking }
    private var isLockOut: Bool { isFocused && lock.motion(.near).out > 0.12 }

    private func refresh() {
        let clear = fan.isClear(for: goal) && !yields && !isLockOut
        if isClear != clear { isClear = clear }
        if !clear { run() }
    }

    private func apply(_ next: KeyFan) {
        if fan != next { fan = next }
        if !next.isOut, !isOpen { settleRoles() }
        if sink != next.sink {
            if let onSink {
                let before = sink
                MainActor.assumeIsolated { onSink(before, next.sink) }
            }
            sink = next.sink
        }
        if focus != next.focus {
            if let onFall {
                let before = focus
                MainActor.assumeIsolated { onFall(before, next.focus) }
            }
            focus = next.focus
            lock.focus = next.focus
        }
        let sunk = next.sink > 0.995
        if isSunk != sunk { isSunk = sunk }
        let roomy = isFocused || next.focus > 0.001 || next.sink > 0.001
        if isRoomy != roomy { isRoomy = roomy }
    }

    /// 只在有东西要动的时候跟着屏幕刷新，停稳就歇。
    private func run() {
        guard !isStill else { return }
        let clear = fan.isClear(for: goal) && !yields && !isLockOut
        if isClear, !clear { isClear = false }
        guard ticker == nil else { return }
        let isCalm = UIAccessibility.isReduceMotionEnabled
        ticker = FrameTicker { [weak self] dt in
            guard let self else { return false }
            var next = fan
            let moves = next.step(dt, to: goal, isCalm: isCalm)
            // 减弱动态效果时进出专注一步到位，淡过去。
            if isCalm, abs(next.focus - fan.focus) > 0.5 { MainActor.assumeIsolated { PageFade.cross() } }
            apply(next)
            // 说完以后还要等锁收回去。
            let waits = isLockOut && !yields
            let clear = fan.isClear(for: goal) && !yields && !isLockOut
            if isClear != clear { isClear = clear }
            if !moves, !waits { ticker = nil }
            return moves || waits
        }
    }
}

/// 商标键每动一帧，只重画里面这一小块。
struct KeyMoving<Content: View>: View {
    let keys: KeyStage
    @ViewBuilder let content: (KeyFan) -> Content

    var body: some View { content(keys.fan) }
}

/// 进出专注每走一帧，只重画里面这一小块。
struct FocusMoving<Content: View>: View {
    let keys: KeyStage
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View { content(keys.focus) }
}

/// 底栏沉下去多少，字幕就跟着长高多少：`base` 加上那么多份 `grow`。
struct FocusHeight: ViewModifier {
    let keys: KeyStage
    var width: CGFloat?
    let base: CGFloat
    let grow: CGFloat
    var alignment: Alignment = .topLeading

    func body(content: Content) -> some View {
        content.frame(width: width, height: max(0, base + grow * keys.sink), alignment: alignment)
    }
}

/// 进专注时挪开多少。
struct FocusShift: ViewModifier {
    let keys: KeyStage
    let shift: CGSize

    func body(content: Content) -> some View {
        content.offset(x: shift.width * keys.focus, y: shift.height * keys.focus)
    }
}

/// 底部面板、录音键、模式键：进专注时一起沉到屏幕外面，沉下去以后整个不在。
struct FocusSink: ViewModifier {
    let keys: KeyStage
    /// 1pt 画板长度在屏幕上的长度。
    let unit: CGFloat

    func body(content: Content) -> some View {
        content
            .offset(y: 190 * unit * keys.sink)
            .opacity(keys.isSunk ? 0 : 1)
            // 回来的路上还在动，先不接：连点两下空处，第二下落在模式键上会误换模式。
            .allowsHitTesting(!keys.isFocused && keys.sink < 0.15 && !keys.isFresh)
    }
}

/// 两种语言的名字跟着面板往下走时先淡掉，不压在话筒上。
struct FocusFade: ViewModifier {
    let keys: KeyStage?

    func body(content: Content) -> some View {
        content.opacity(Double(max(0, min(1, 1 - 5 * (keys?.sink ?? 0)))))
    }
}

extension EnvironmentValues {
    /// 底部面板里的语言名靠它知道专注走到哪了。
    var keyStage: KeyStage? {
        get { self[KeyStageKey.self] }
        set { self[KeyStageKey.self] = newValue }
    }
}

private struct KeyStageKey: EnvironmentKey {
    static let defaultValue: KeyStage? = nil
}

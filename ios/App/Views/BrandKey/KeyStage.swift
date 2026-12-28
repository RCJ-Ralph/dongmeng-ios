import SwiftUI
import QuartzCore
import UIKit
import Observation
import LiveTransCore

/// 商标键展开、按住、进出专注这一刻走到哪了；动作由 `KeyFan` 一帧一帧走过去（画板「专注界面」，2026-12-27 做进 App）。
///
/// 总规则：手上正在做的事最先。小键开着、正在收、正在进出专注时，胶囊都先等着（`isClear`），停稳了再出来、从头计时。
@Observable final class KeyStage {
    typealias Petal = KeyFan.Petal

    /// 每帧都变，只让真正要重画的小块去读（`KeyMoving`）。
    private(set) var fan: KeyFan
    /// 专注走到哪了，0 平时、1 专注。和 `fan` 分开，小键动的时候整页不用跟着重画（`FocusMoving`）。
    private(set) var focus: CGFloat
    private(set) var isOpen = false
    /// 按住商标键长出来的：只有缩放键，还连着。
    private(set) var isHolding = false
    /// 推到缩放键上了，松手就进出专注。
    private(set) var isPushed = false
    private(set) var isFocused: Bool
    /// 都收好、停稳了，胶囊可以出来。
    private(set) var isClear: Bool
    /// 面板完全沉下去了。
    private(set) var isSunk: Bool
    /// 字幕要按专注时的高度留地方：一开始进就是，完全退出来才不是。
    private(set) var isRoomy: Bool
    /// 按住长出缩放键、推到位，各轻轻震一下。
    private(set) var growTicks = 0
    private(set) var placeTicks = 0
    /// 自己点的进出专注，软软地震一下；推到位已经震过的、换模式带出来的退出不算。
    private(set) var focusTicks = 0
    /// 展开的时候胶囊正开着：那一条已经看到过，键不为它亮边。
    private(set) var seen: String?

    /// 侧边菜单拉开多少，商标跟着收成「×」；菜单说了算的时候小键赶紧收。
    @ObservationIgnored private var menuFold: CGFloat
    @ObservationIgnored private var isHurried = false

    /// 我方正在说：专注时胶囊把地方让给锁。
    @ObservationIgnored var isNearTalking = false {
        didSet { if oldValue != isNearTalking { refresh() } }
    }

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
        var isHolding = false
        var isPushed = false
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
        isHolding = start.isHolding
        isPushed = start.isPushed
        let goal = KeyFan.Goal(isOpen: start.isOpen, isHolding: start.isHolding, isPushed: start.isPushed, isFocused: start.isFocused,
                               menuFold: menuFold)
        var fan = KeyFan(settled: goal)
        if start.isHolding {
            // 连着的那一截要走一会儿才有。
            fan = KeyFan(settled: .init(isFocused: start.isFocused))
            for _ in 0..<72 { _ = fan.step(1.0 / 60, to: goal) }
        }
        if let motion { fan = motion.fan }
        self.fan = fan
        focus = fan.focus
        isClear = !start.isOpen && motion == nil
        isSunk = fan.focus > 0.995
        isRoomy = start.isFocused || fan.focus > 0.001
        if lock.focus != fan.focus { lock.focus = fan.focus }
    }

    private var goal: KeyFan.Goal {
        .init(isOpen: isOpen, isHolding: isHolding, isPushed: isPushed, held: held, isFocused: isFocused,
              waits: notices.notice != nil && notices.motion.out > 0.12, menuFold: menuFold, isHurried: isHurried)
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
        begin(holding: false)
        arm()
    }

    /// 按住：先只长出缩放键，还连着。
    /// `isQuick`：一下推上去的，不为长出来震。
    private func hold(isQuick: Bool = false) {
        guard !isOpen else { return }
        begin(holding: true)
        if feel.grow(isQuick: isQuick) { growTicks += 1 }
    }

    private func begin(holding: Bool) {
        if !isOpen { seen = notices.isCircle ? nil : notices.notice?.text }
        idle?.cancel()
        if isHolding != holding { isHolding = holding }
        if isPushed { isPushed = false }
        if !isOpen { isOpen = true }
        run()
    }

    func close() {
        idle?.cancel()
        held = nil
        // 截图停着的那一种不收，不然录音时间以为小键已经收起。
        guard isOpen, !isStill else { return }
        isHolding = false
        isPushed = false
        isOpen = false
        run()
    }

    /// 从头计时。手指按着、用旁白时不自己收。
    private func arm() {
        idle?.cancel()
        guard isOpen, !isHolding, !isStill, !UIAccessibility.isVoiceOverRunning else { return }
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
        isFocused = focused
        run()
    }

    /// 点了缩放键：小键先动，紧接着进出专注。
    func zoom() {
        swap?.cancel()
        let feels = feel.turn()
        // 没有小键要收（单向的缩放键），马上进出。
        guard isOpen else { return turn(feels: feels) }
        close()
        swap = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(60))) != nil, !Task.isCancelled, let self else { return }
            turn(feels: feels)
        }
    }

    private func turn(feels: Bool) {
        if feels { focusTicks += 1 }
        setFocus(!isFocused)
    }

    // MARK: - 手指在商标键上

    @ObservationIgnored private var pressedAt = Date.distantPast
    @ObservationIgnored private var hasSlid = false
    @ObservationIgnored private var feel = PushFeel()
    @ObservationIgnored private var aimed: Petal?
    @ObservationIgnored private var holding: Task<Void, Never>?

    /// 按住四分之一秒左右就长出缩放键。
    private static let holdDelay = 0.24
    /// 按超过这么久再松手，不算点。
    static let tapLimit = 0.45

    func keyDown() {
        pressedAt = Date()
        feel = PushFeel()
        hasSlid = false
        aimed = nil
        holding?.cancel()
        guard !isOpen else { return }
        holding = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(Self.holdDelay))) != nil, !Task.isCancelled, let self else { return }
            hasSlid = true
            hold()
        }
    }

    /// `moved`：从按下的地方走了多远；`point`、`center`：手指和商标键的圆心在屏幕上哪里。
    func keyMoved(by moved: CGSize, to point: CGPoint, center: CGPoint) {
        if !hasSlid {
            guard hypot(moved.width, moved.height) >= 12 else { return }
            holding?.cancel()
            hasSlid = true
            // 直接往上一推就是进出专注，不用等它长出来；往别处滑就全部展开。
            if !isOpen, moved.height < 0, -moved.height > abs(moved.width) { hold(isQuick: true) } else { open() }
        }
        idle?.cancel()
        let dx = (point.x - center.x) * (isFocused ? 1 : -1), dy = point.y - center.y
        if isHolding, dx > 30, dy > -30 {
            isHolding = false
            isPushed = false
            _ = feel.push(false, after: 0)
            run()
        }
        var target = KeyFanPose.target(dx: dx, dy: dy, count: isFocused ? 3 : 2, isHolding: isHolding,
                                       time: clocks.clock.width * clocks.clock.shown)
        // 推过去以后要多退 4 才算退回来，停在界线上手抖不来回跳。
        if isHolding, isPushed, target == nil, abs(dx) < 38, dy < -22 { target = .zoom }
        aimed = target
        if isHolding {
            push(target == .zoom)
        } else if held != target {
            held = target
            run()
        }
    }

    private func push(_ pushed: Bool) {
        guard isPushed != pushed else { return }
        isPushed = pushed
        held = pushed ? .zoom : nil
        if feel.push(pushed, after: Date().timeIntervalSince(pressedAt)) { placeTicks += 1 }
        run()
    }

    /// 松手。选中了哪个小键就返回哪个。
    func keyUp(isCancelled: Bool) -> Petal? {
        holding?.cancel()
        let target = aimed
        aimed = nil
        guard hasSlid else {
            if !isCancelled, Date().timeIntervalSince(pressedAt) <= Self.tapLimit { toggle() } else { arm() }
            return nil
        }
        hasSlid = false
        if let target, !isCancelled { return target }
        feel = PushFeel()
        if isHolding {
            close()
        } else {
            held = nil
            arm()
            run()
        }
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
        if focus != next.focus {
            focus = next.focus
            lock.focus = next.focus
        }
        let sunk = next.focus > 0.995
        if isSunk != sunk { isSunk = sunk }
        let roomy = isFocused || next.focus > 0.001
        if isRoomy != roomy { isRoomy = roomy }
    }

    /// 只在有东西要动的时候跟着屏幕刷新，停稳就歇。
    private func run() {
        guard !isStill else { return }
        let clear = fan.isClear(for: goal) && !yields && !isLockOut
        if isClear, !clear { isClear = false }
        guard ticker == nil else { return }
        let isCalm = UIAccessibility.isReduceMotionEnabled
        let began = CACurrentMediaTime()
        var last = began, longest = 0.0, frames = 0
        NSLog("ASK 键开始动 目标 展开%d 专注%d 现在 focus=%.3f", isOpen ? 1 : 0, isFocused ? 1 : 0, fan.focus)
        ticker = FrameTicker { [weak self] dt in
            guard let self else { return false }
            let now = CACurrentMediaTime()
            longest = max(longest, now - last); last = now; frames += 1
            var next = fan
            let moves = next.step(dt, to: goal, isCalm: isCalm)
            // 减弱动态效果时进出专注一步到位，淡过去。
            if isCalm, abs(next.focus - fan.focus) > 0.5 { MainActor.assumeIsolated { PageFade.cross() } }
            apply(next)
            // 说完以后还要等锁收回去。
            let waits = isLockOut && !yields
            let clear = fan.isClear(for: goal) && !yields && !isLockOut
            if isClear != clear { isClear = clear }
            if !moves, !waits {
                ticker = nil
                NSLog("ASK 键停稳 展开%d 专注%d focus=%.3f 用了 %.2f 秒 %d 帧 最长一帧 %.2f 秒", isOpen ? 1 : 0, isFocused ? 1 : 0, fan.focus, now - began, frames, longest)
            }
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

/// 进专注时跟着长高：`base` 加上走到哪了那么多份 `grow`。
struct FocusHeight: ViewModifier {
    let keys: KeyStage
    var width: CGFloat?
    let base: CGFloat
    let grow: CGFloat
    var alignment: Alignment = .topLeading

    func body(content: Content) -> some View {
        content.frame(width: width, height: max(0, base + grow * keys.focus), alignment: alignment)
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
            .offset(y: 190 * unit * keys.focus)
            .opacity(keys.isSunk ? 0 : 1)
            .allowsHitTesting(!keys.isFocused)
    }
}

/// 两种语言的名字跟着面板往下走时先淡掉，不压在话筒上。
struct FocusFade: ViewModifier {
    let keys: KeyStage?

    func body(content: Content) -> some View {
        content.opacity(Double(max(0, min(1, 1 - 5 * (keys?.focus ?? 0)))))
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

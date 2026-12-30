import SwiftUI
import UIKit
import Observation
import LiveTransCore

/// 侧边菜单这一刻走到哪了；动作由 `MenuFlow` 一帧一帧走过去（画板「侧边菜单 · 新布局」，2026-12-27 做进 App）。
@Observable final class MenuStage {
    /// 每帧都变，只让真正要重画的小块去读（`MenuMoving`）。
    private(set) var flow = MenuFlow()
    private(set) var isOpen = false
    /// 手指正按住或拖着它。单独存一份，看它的不用每帧跟着 `flow` 重算。
    private var isGrabbed = false
    /// 露出来一点就算，关严了才收走。
    private(set) var isShown = false
    /// 关上了，页面也差不多到位了：胶囊可以出来。
    private(set) var isAway = true
    private(set) var isSearching = false
    /// 正往下看列表：「新建翻译」缩成一个圆。
    private(set) var isSlim = false
    /// 点了哪一行：它亮着，最后才走。
    private(set) var hit: String?
    /// 从屏幕上哪个高度荡开。
    private(set) var origin: CGFloat = 0
    var query = ""
    /// 哪几个项目展开、哪几个收着；没动过的照默认。
    var folds: [String: Bool] = [:]
    /// 打开时胶囊正开着：那一条已经看到过，「×」不为它亮边。
    private(set) var seen: String?
    /// 手指正拖着页面，列表先别跟着滑。
    private(set) var isDragged = false

    /// 商标键的小键、「×」跟着它走。
    @ObservationIgnored var onMove: (() -> Void)?
    /// 这一下触摸拖过页面，或者半路按住过它：松手时不算点。
    @ObservationIgnored private(set) var ateTouch = false
    /// 这一下触摸拖过页面。
    @ObservationIgnored private(set) var hasDragged = false
    @ObservationIgnored private var ticker: FrameTicker?
    @ObservationIgnored private var from: CGFloat = 0
    @ObservationIgnored private var speed: CGFloat = 0
    @ObservationIgnored private var last: (share: CGFloat, at: CFTimeInterval) = (0, 0)

    /// 一进来就开着，截图用。
    struct Still {
        var isSearching = false
        var query = ""
    }

    @ObservationIgnored private var isStill = false

    init(still: Still? = nil, motion: MotionStill? = nil) {
        if let motion, motion.showsMenu {
            flow = motion.flow
            isOpen = motion.motion == .menu
            isShown = true
            isAway = !isOpen && flow.share < 0.04
            origin = motion.isFace ? (motion.isFocused ? 799 : 667) : 82
            isStill = true
            return
        }
        guard let still else { return }
        isOpen = true
        isSearching = still.isSearching
        query = still.query
        isShown = true
        isAway = false
        flow = MenuFlow(settled: .init(isOpen: true, isSearching: still.isSearching))
    }

    private var goal: MenuFlow.Goal { .init(isOpen: isOpen, isSearching: isSearching, isSlim: isSlim) }

    /// 菜单说了算：小键和胶囊赶紧收。
    var isLeading: Bool { isOpen || isGrabbed }
    /// 商标收成「×」多少。
    var fold: CGFloat { isOpen && !flow.isDragging ? 1 : max(0, min(1, flow.share)) }

    func open(from y: CGFloat, seen: String?) {
        guard !isOpen else { return }
        begin(from: y, seen: seen)
        isOpen = true
        run()
    }

    private func begin(from y: CGFloat, seen: String?) {
        // 还没关严就又打开：从当下折回，不换地方荡开。
        if !isShown {
            origin = y
            self.seen = seen
        }
        hit = nil
    }

    func close(hit: String? = nil, from y: CGFloat? = nil) {
        guard isOpen else { return }
        if let y { origin = y }
        self.hit = hit
        isOpen = false
        run()
    }

    func search(_ searching: Bool) {
        guard isSearching != searching else { return }
        isSearching = searching
        if !searching { query = "" }
        run()
    }

    func slim(_ slim: Bool) {
        guard isSlim != slim else { return }
        isSlim = slim
        run()
    }

    // MARK: - 手指

    /// 新的一下触摸。页面还在走时按住它，它停在手指底下。
    func touchDown() {
        ateTouch = false
        hasDragged = false
        guard isShown, !flow.isDragging, flow.share > 0.02, flow.share < 0.98 else { return }
        ateTouch = true
        grab()
    }

    /// 认出是横着拖了，从 `y` 那里荡开。
    /// `speed`：认出来之前那一小段走得多快，每秒几个整程。
    /// `ahead`：认得晚了，手指已经多走了几分之几个整程。
    func beginDrag(from y: CGFloat, seen: String?, speed: CGFloat = 0, ahead: CGFloat = 0, at now: TimeInterval) {
        ateTouch = true
        hasDragged = true
        if !isShown { begin(from: y, seen: seen) }
        if !flow.isDragging { grab() }
        from = flow.share
        self.speed = speed
        last = (from + ahead, now)
        if !isDragged { isDragged = true }
        guard ahead != 0 else { return }
        var next = flow
        next.drag(to: from + ahead)
        apply(next)
    }

    private func grab() {
        var next = flow
        next.grab()
        apply(next)
        run()
    }

    /// `share`：从认出拖动那一刻起，手指又走了几分之几个整程。
    func drag(by share: CGFloat, at now: TimeInterval) {
        guard isDragged else { return }
        var next = flow
        next.drag(to: from + share)
        if now - last.at > 0.004 {
            speed = speed * 0.4 + 0.6 * (from + share - last.share) / CGFloat(now - last.at)
            last = (from + share, now)
        }
        apply(next)
        run()
    }

    /// 松手。返回这一下是不是把菜单拉开了。
    @discardableResult
    func endDrag(isCancelled: Bool, at now: TimeInterval) -> Bool {
        guard flow.isDragging else { return false }
        let wasOpen = isOpen
        var next = flow
        if isDragged {
            let rests = now - last.at > 0.09
            let opens = next.drop(velocity: rests ? 0 : speed)
            if !isCancelled { isOpen = opens }
        } else {
            // 按住没动就松手，照原来的方向走完。
            _ = next.drop(velocity: 0)
        }
        isDragged = false
        apply(next)
        run()
        return isOpen && !wasOpen
    }

    // MARK: - 一帧一帧走

    #if DEBUG
    /// 测试用：`-LTMenuHalt 0.5` 菜单开到一半就停住。
    private static let halt = CGFloat(UserDefaults.standard.double(forKey: "LTMenuHalt"))
    #endif

    private func apply(_ next: MenuFlow) {
        if flow != next { flow = next }
        if isGrabbed != next.isDragging { isGrabbed = next.isDragging }
        let shown = isLeading || next.share > 0
        if isShown != shown {
            isShown = shown
            if !shown { rest() }
        }
        let away = !isLeading && next.share < 0.04
        if isAway != away { isAway = away }
        onMove?()
    }

    /// 关严了：搜索清空，列表回到顶。
    private func rest() {
        hit = nil
        seen = nil
        if isSearching { isSearching = false }
        if !query.isEmpty { query = "" }
        if isSlim { isSlim = false }
    }

    private func run() {
        guard !isStill else { return }
        apply(flow)
        guard ticker == nil else { return }
        let isCalm = UIAccessibility.isReduceMotionEnabled
        ticker = FrameTicker { [weak self] dt in
            guard let self else { return false }
            var next = flow
            let moves = next.step(dt, to: goal, isCalm: isCalm)
            apply(next)
            #if DEBUG
            if isOpen, Self.halt > 0, next.share >= Self.halt {
                ticker = nil
                return false
            }
            #endif
            let goesOn = moves || flow.isDragging
            if !goesOn { ticker = nil }
            return goesOn
        }
    }
}

/// 菜单每动一帧，只重画里面这一小块。
struct MenuMoving<Content: View>: View {
    let menu: MenuStage
    @ViewBuilder let content: (MenuFlow) -> Content

    var body: some View { content(menu.flow) }
}

/// 主屏：往右让开、变圆角，左边一点阴影。压暗的那一层在 `MenuVeil`。
struct MenuPage: ViewModifier {
    let menu: MenuStage
    /// 1pt 画板长度在屏幕上的长度。
    let unit: CGFloat

    /// 屏幕自己有圆角的机型（都比两倍宽还长），一开始就按屏幕的圆角来。
    /// 不能在这里读窗口的安全边距：系统会马上再画一次主屏，自己等自己，App 打开就退出（2026-12-27 修）。
    let isRoundScreen: Bool

    func body(content: Content) -> some View {
        let flow = menu.flow, share = max(0, flow.share), isOut = menu.isShown
        let start: CGFloat = isRoundScreen ? 55 : 0
        let radius = isOut ? start + (SideMenuLayout.cardRadius * unit - start) * min(1, share) : 0
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .clipShape(shape)
            .background {
                if isOut { shape.fill(LT.Color.page).shadow(color: .black.opacity(0.5), radius: 17 * unit, x: -10 * unit) }
            }
            .overlay {
                if isOut {
                    shape.strokeBorder(LT.Color.divider.opacity(Double(flow.rim)), lineWidth: SideMenuLayout.cardStroke * unit)
                        .allowsHitTesting(false)
                }
            }
            .offset(x: SideMenuLayout.panelWidth * unit * share)
            .transaction { $0.animation = nil }
    }
}

/// 菜单打开时压暗整页，点一下就关上。排在开关菜单的那枚键底下，键还亮着。
struct MenuVeil: View {
    let menu: MenuStage

    var body: some View {
        if menu.isShown {
            MenuMoving(menu: menu) { flow in
                Color.black.opacity(Double(flow.veil))
            }
            .contentShape(Rectangle())
            .onTapGesture { if !menu.ateTouch { menu.close() } }
            .accessibilityElement()
            .accessibilityLabel("关闭菜单")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { menu.close() }
            .accessibilityIdentifier("menu.close")
        }
    }
}

/// 面对面的商标键平时在屏幕右边，页面让开时它挪到页面露出来的那条边上，所以一直在手指底下；
/// 专注时本来就在左边，跟着页面走就行，单向的菜单键也是。
struct MenuKeyShift: ViewModifier {
    let menu: MenuStage
    let keys: KeyStage
    let unit: CGFloat

    func body(content: Content) -> some View {
        content.offset(x: -317 * (1 - keys.focus) * max(0, menu.flow.share) * unit)
            .transaction { $0.animation = nil }
    }
}

/// 单向的菜单键：三条横线弯成「×」。
struct MenuBarsArt: View {
    let menu: MenuStage
    var color: Color = LT.Color.icon

    var body: some View {
        Canvas { context, size in
            let unit = size.width / 20
            let style = StrokeStyle(lineWidth: 1.75 * unit, lineCap: .round)
            for line in MenuBars(share: max(0, min(1, menu.flow.share))).lines where line.opacity > 0 {
                var path = Path()
                path.move(to: line.from)
                path.addQuadCurve(to: line.to, control: line.bend)
                context.stroke(path.applying(CGAffineTransform(scaleX: unit, y: unit)),
                               with: .color(color.opacity(Double(line.opacity))), style: style)
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }
}

/// 用手把菜单划开、划上：认出是横着划才跟手，竖着滑字幕、滑列表不算。
struct MenuDrag: View {
    let menu: MenuStage
    /// 主屏一共要走多远。
    let travel: CGFloat
    /// 从这一点起手，能不能把菜单划开。
    let canOpen: (CGPoint) -> Bool
    /// 手上没有别的事：没按着话筒，转盘、小键都没开。
    let isFree: () -> Bool
    let seen: () -> String?
    let onBegin: () -> Void
    let onOpen: () -> Void

    private final class Track {
        enum Phase { case undecided, following, ignored }
        var start = CGPoint.zero
        var startedAt: TimeInterval = 0
        var phase = Phase.ignored
        var isGrabbed = false
    }

    @State private var track = Track()
    private static let openSlop: CGFloat = 14
    private static let closeSlop: CGFloat = 8
    private static let grabSlop: CGFloat = 3
    private static let holds: TimeInterval = 0.4

    var body: some View {
        MenuTouch(onDown: down, onMove: move, onUp: up)
    }

    private func down(_ point: CGPoint, _ time: TimeInterval) -> Bool {
        menu.touchDown()
        guard menu.isShown || canOpen(point) else { return false }
        track.start = point
        track.startedAt = time
        track.phase = .undecided
        track.isGrabbed = menu.flow.isDragging
        return true
    }

    private func move(_ point: CGPoint, _ time: TimeInterval) {
        let dx = point.x - track.start.x, dy = point.y - track.start.y, isLevel = abs(dx) >= 1.2 * abs(dy)
        switch track.phase {
        case .ignored:
            break
        case .following:
            menu.drag(by: dx / travel, at: time)
        case .undecided:
            if track.isGrabbed {
                if abs(dx) >= Self.grabSlop { follow(from: point, slop: Self.grabSlop, time) }
            } else if menu.isOpen {
                // 在列表上按住不动，是长按弹菜单，不是拖页面：后面再挪手指去选，页面不跟着走。
                if time - track.startedAt >= Self.holds, track.start.x < travel {
                    track.phase = .ignored
                } else if -dx >= Self.closeSlop, isLevel { follow(from: point, slop: Self.closeSlop, time) } else if abs(dy) >= Self.closeSlop { track.phase = .ignored }
            } else if dx >= Self.openSlop, isLevel {
                if isFree() {
                    onBegin()
                    follow(from: point, slop: Self.openSlop, time)
                } else {
                    track.phase = .ignored
                }
            } else if abs(dy) >= Self.openSlop || dx <= -Self.openSlop {
                track.phase = .ignored
            }
        }
    }

    /// 从认出来的地方开始量，起步不跳；认得晚了，多走的那段补上。
    private func follow(from point: CGPoint, slop: CGFloat, _ time: TimeInterval) {
        let passed = CGFloat(max(0.008, time - track.startedAt))
        let late = MenuFlow.caughtUp(point.x - track.start.x, slop: slop)
        menu.beginDrag(from: point.y, seen: seen(), speed: (point.x - track.start.x) / travel / passed, ahead: late / travel, at: time)
        #if DEBUG
        HandLog.shared.note("menu.follow", "\(Int(point.x - track.start.x))")
        #endif
        track.start = CGPoint(x: point.x - late, y: point.y)
        track.phase = .following
    }

    private func up(_ isCancelled: Bool, _ time: TimeInterval) {
        #if DEBUG
        if track.phase == .following { HandLog.shared.note("menu.up", isCancelled ? "取消" : "\(Int(menu.flow.share * 100))") }
        #endif
        track.phase = .ignored
        if menu.endDrag(isCancelled: isCancelled, at: time) { onOpen() }
    }
}

/// 只盯住一根手指，不影响别的按键和滚动：开关菜单的拖动用。弹出来的页面上的触摸不算。
struct MenuTouch: UIViewRepresentable {
    /// 手指落下。返回要不要跟着它。时间都是手指碰到屏幕的那一刻，不是轮到我们处理的时候。
    let onDown: (CGPoint, TimeInterval) -> Bool
    let onMove: (CGPoint, TimeInterval) -> Void
    let onUp: (_ isCancelled: Bool, TimeInterval) -> Void

    func makeUIView(context: Context) -> HostView { HostView() }

    func updateUIView(_ view: HostView, context: Context) {
        view.finger.onDown = onDown
        view.finger.onMove = onMove
        view.finger.onUp = onUp
    }

    static func dismantleUIView(_ view: HostView, coordinator: ()) {
        view.finger.view?.removeGestureRecognizer(view.finger)
    }

    final class HostView: UIView, UIGestureRecognizerDelegate {
        let finger = Finger()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            finger.host = self
            finger.delegate = self
            finger.cancelsTouchesInView = false
            finger.delaysTouchesBegan = false
            finger.delaysTouchesEnded = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            finger.view?.removeGestureRecognizer(finger)
            window?.addGestureRecognizer(finger)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    final class Finger: UIGestureRecognizer {
        weak var host: UIView?
        var onDown: ((CGPoint, TimeInterval) -> Bool)?
        var onMove: ((CGPoint, TimeInterval) -> Void)?
        var onUp: ((Bool, TimeInterval) -> Void)?
        private weak var tracked: UITouch?

        /// 主屏所在的那一层；设置、存档这些盖在上面的页面不在里面。
        private var page: UIView? {
            var responder: UIResponder? = host
            while let current = responder {
                if let controller = current as? UIViewController { return controller.view }
                responder = current.next
            }
            return nil
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard tracked == nil else { return }
            let page = self.page
            for touch in touches {
                if let page, let view = touch.view, !view.isDescendant(of: page) { continue }
                if onDown?(touch.location(in: host), touch.timestamp) == true {
                    tracked = touch
                    return
                }
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            if let tracked, touches.contains(tracked) { onMove?(tracked.location(in: host), tracked.timestamp) }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches, event, isCancelled: false) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches, event, isCancelled: true) }

        private func finish(_ touches: Set<UITouch>, _ event: UIEvent, isCancelled: Bool) {
            if let tracked, touches.contains(tracked) {
                self.tracked = nil
                onUp?(isCancelled, tracked.timestamp)
            }
            let isDown = event.allTouches?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
            if !isDown { state = .failed }
        }

        override func reset() {
            super.reset()
            if tracked != nil {
                tracked = nil
                onUp?(true, ProcessInfo.processInfo.systemUptime)
            }
        }
    }
}

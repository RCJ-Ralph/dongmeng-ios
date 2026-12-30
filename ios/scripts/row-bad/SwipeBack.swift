import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 页面隐藏了系统返回键（换成我们自己画的圆钮，见 SettingsBackButton 和「自定义」页）后，
/// 系统的左滑返回也跟着失效。这里让导航控制器自己当左滑手势的代理，栈里多于一页时照样能左滑返回。
/// iOS 26 上别的设置页还是系统的返回键，从页面中间左滑也照样能返回；「自定义」只能从屏幕左边划，中间留给左滑删卡。
///
/// 「自定义」里添加窗口占满的时候，左上角是 ✕：`isPaused` 让左滑不会连整页一起退掉。
@MainActor enum SwipeBack {
    static var isPaused = false
}

extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === interactivePopGestureRecognizer else { return true }
        if SwipeBack.isPaused { return false }
        return viewControllers.count > 1 && transitionCoordinator == nil
    }
}

/// 从菜单直接点开的一条记录、一个项目：它是全屏页的第一页，导航栈的左滑返回管不到它。
/// 从右边进来，往右边退出去（2026-12-29 Ralph：「改成往右」），底下一直是打开的菜单。
/// 点「‹」、从屏幕左边往右划、删掉这一条，都从同一扇门出去，见 `EdgeDoor`。
struct EdgeBack: ViewModifier {
    let isOn: Bool
    let door: EdgeDoor
    /// 先进来的只有底色、键和标题（见 `LateContent`）：不用等画面稳，松手就滑。
    var isLight = false
    /// 里面又推进了一页时，左滑归导航栈。
    let isFirst: () -> Bool
    let onBack: () -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if isOn {
            content
                .background(EdgeBackHook(door: door, isLight: isLight, isFirst: isFirst, onBack: onBack).accessibilityHidden(true))
                // 透明的底，系统才把下面的菜单一直画着；页面自己有底，不划开看不到。
                .presentationBackground(.clear)
        } else {
            content
        }
    }
}

/// 整页进出的门。页面自己画进出，所以盖上来、收走都不要系统那一下从下往上的动画：用 `still`。
@MainActor @Observable
final class EdgeDoor {
    @ObservationIgnored fileprivate weak var hook: EdgeBackHook.Hook?
    /// 进来停稳了：里面的可以出来了。
    private(set) var isSettled = false
    /// 点开它的那一下，手指是什么时候松的。
    static var asked = 0.0

    fileprivate func settle() {
        guard !isSettled else { return }
        RowTrace.note("停")
        isSettled = true
    }

    /// 往右退出去，走完再做 `action`。连点两下只退一次。不是从菜单点开的，直接做。
    func leave(_ action: @escaping () -> Void) {
        if let hook { hook.leave(action) } else { action() }
    }

    static func still(_ change: () -> Void) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still, change)
    }
}

private struct EdgeBackHook: UIViewRepresentable {
    let door: EdgeDoor
    let isLight: Bool
    let isFirst: () -> Bool
    let onBack: () -> Void

    func makeUIView(context: Context) -> Hook {
        let hook = Hook()
        hook.isLight = isLight
        hook.door = door
        return hook
    }

    func updateUIView(_ hook: Hook, context: Context) {
        door.hook = hook
        hook.isFirst = isFirst
        hook.onBack = onBack
    }

    final class Hook: UIView, UIGestureRecognizerDelegate {
        var isFirst: () -> Bool = { false }
        var onBack: () -> Void = {}
        var isLight = false
        weak var door: EdgeDoor?
        private weak var page: UIViewController?
        private var isLeaving = false
        /// 手指按住时画面已经离左边多远：弹回去的途中又划，从那里接着走。
        private var grabbed: CGFloat = 0
        /// 进来之前先等页面排好，见 `enter`。
        private var starter: CADisplayLink?
        private var asked = 0.0
        private var lastTick = 0.0
        private var steady = 0
        private var width: CGFloat = 0
        private weak var shield: EdgeShield?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, page == nil else { return }
            guard let found = presented else {
                // 不是盖上来的（截图时直接摆着）：没有进来这一下，里面的马上出来。
                DispatchQueue.main.async { [weak door] in door?.settle() }
                return
            }
            page = found
            // 底下的菜单还画着，旁白只读这一页。
            found.view.superview?.accessibilityViewIsModal = true
            let pan = EdgePan(target: self, action: #selector(slide(_:)))
            pan.edges = .left
            pan.delegate = self
            found.view.addGestureRecognizer(pan)
            enter(found.view, from: window.bounds.width)
        }

        /// 盖上来的那一整页。
        private var presented: UIViewController? {
            var next: UIResponder? = self
            while let current = next {
                if let page = current as? UIViewController, page.parent == nil, page.presentingViewController != nil { return page }
                next = current.next
            }
            return nil
        }

        /// 只叠一段位移，页面本身已经在原位：系统摆它的时候不会打架，进来的途中点「‹」、右滑也接得上。
        ///
        /// 页面头一次排版要占住主线程一阵。动画要是这时就开始，等画面出来已经走了大半，看着像直接蹦出来。
        /// 所以先停在右边外面，排好了再走；手机上只差一两帧。
        private func enter(_ view: UIView, from width: CGFloat) {
            self.width = width
            let wait = CABasicAnimation(keyPath: EdgeMotion.isStill ? "opacity" : "position.x")
            wait.fromValue = EdgeMotion.isStill ? 0 : width
            wait.toValue = wait.fromValue
            wait.isAdditive = !EdgeMotion.isStill
            wait.duration = 60
            wait.fillMode = .both
            wait.isRemovedOnCompletion = false
            view.layer.add(wait, forKey: "edge.enter")
            asked = isLight ? EdgeDoor.asked : CACurrentMediaTime()
            if isLight { RowTrace.note("盖") }
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            starter = link
            DispatchQueue.main.async { [weak self, weak view] in
                if let view { self?.cover(view) }
            }
        }

        /// 连着两帧都按时到，就是主线程空出来了，开始滑。
        /// 等了 1 秒还不稳就直接显示，不滑：再等，人会以为没点上；这时候滑，画面也会一跳一跳。
        @objc private func tick() {
            if isLight {
                // 故意写坏：等主线程稳下来才滑。
                let now = CACurrentMediaTime(), gap = now - (lastTick == 0 ? asked : lastTick)
                steady = gap < 0.05 && lastTick != 0 ? steady + 1 : 0
                lastTick = now
                if steady > 1 { start() }
                return
            }
            #if DEBUG || PREVIEW_BYPASS
            // 界面测试用：一直不稳。
            if UserDefaults.standard.bool(forKey: "LTEdgeBusy") { Thread.sleep(forTimeInterval: 0.06) }
            #endif
            let isFirst = lastTick == 0, now = CACurrentMediaTime(), gap = now - (isFirst ? asked : lastTick)
            lastTick = now
            steady = gap < 0.05 && !isFirst ? steady + 1 : 0
            let isLate = now - asked > EdgeMotion.patience
            guard steady > 1 || isLate else { return }
            starter?.invalidate()
            starter = nil
            guard let view = page?.view, !isLeaving else { return }
            EdgeTrace.note(String(format: "等%.2f隔%.2f", now - asked, gap))
            if steady > 1 { slideIn(view) } else { showNow(view) }
        }

        /// 很轻的那种：第一遍排好、交出去了就滑，不看主线程忙不忙。滑是系统在画，主线程忙也不会一跳一跳。
        /// 只有从松手算起已经过了 1 秒的，直接显示。
        private func start() {
            guard let view = page?.view, !isLeaving else { return }
            cover(view)
            starter?.invalidate()
            starter = nil
            let late = CACurrentMediaTime() - asked
            EdgeTrace.note(String(format: "松%.3f", late))
            RowTrace.note("滑")
            if late > EdgeMotion.patience { showNow(view) } else { slideIn(view) }
        }

        private func showNow(_ view: UIView) {
            EdgeTrace.watch(view, "直接", for: 0.1)
            view.layer.removeAnimation(forKey: "edge.enter")
            shield?.removeFromSuperview()
            door?.settle()
        }

        private func slideIn(_ view: UIView) {
            let time = EdgeMotion.time(EdgeMotion.isStill ? EdgeMotion.fade : EdgeMotion.slide)
            let motion: CABasicAnimation
            if EdgeMotion.isStill {
                motion = CABasicAnimation(keyPath: "opacity")
                motion.fromValue = 0
                motion.toValue = 1
                motion.timingFunction = CAMediaTimingFunction(name: .easeOut)
            } else {
                // 和退出去同一条曲线：不回弹，到点正好停稳（剩千分之一）。
                let spring = CASpringAnimation(keyPath: "position.x"), pace = 9.23 / time
                spring.mass = 1
                spring.stiffness = pace * pace
                spring.damping = 2 * pace
                spring.fromValue = width
                spring.toValue = 0
                spring.isAdditive = true
                motion = spring
            }
            motion.duration = time
            EdgeTrace.watch(view, "进", for: time)
            view.layer.add(motion, forKey: "edge.enter")
            shield?.isWaiting = false
            DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self, weak shield] in
                shield?.removeFromSuperview()
                if let self, !isLeaving { door?.settle() }
            }
        }

        /// 画面还在往里走，点按却已经照停稳以后的位置算，点到的不是眼前看见的：走完之前先挡住。
        private func cover(_ view: UIView) {
            guard !isLeaving, starter != nil, shield == nil, let room = view.superview else { return }
            let shield = EdgeShield(frame: room.bounds)
            shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            room.addSubview(shield)
            self.shield = shield
        }

        /// 往右退出去，走完再收。
        func leave(speed: CGFloat = 0, _ action: @escaping () -> Void) {
            guard !isLeaving else { return }
            guard let view = page?.view, let room = view.superview, window != nil else { return action() }
            isLeaving = true
            starter?.invalidate()
            starter = nil
            view.isUserInteractionEnabled = false
            let width = max(room.bounds.width, 1), x = view.transform.tx
            // 手指已经划开了的，接着往右走完；没划就按「减弱动态效果」淡掉。
            if EdgeMotion.isStill, x == 0 {
                let time = EdgeMotion.time(EdgeMotion.fade)
                EdgeTrace.watch(view, "出", for: time)
                // 还在淡进来：从现在的深浅接着淡出去，不先跳成全亮。
                if view.layer.animation(forKey: "edge.enter") != nil {
                    let shown = CGFloat(view.layer.presentation()?.opacity ?? 1)
                    view.layer.removeAnimation(forKey: "edge.enter")
                    view.alpha = shown
                }
                UIView.animate(withDuration: time, delay: 0, options: .curveEaseOut) { view.alpha = 0 } completion: { _ in action() }
                return
            }
            let time = EdgeMotion.time(EdgeMotion.slide)
            EdgeTrace.watch(view, "出", for: time)
            UIView.animate(withDuration: time, delay: 0, usingSpringWithDamping: 1,
                           initialSpringVelocity: max(speed, 0) / max(width - x, 1)) {
                view.transform = CGAffineTransform(translationX: width, y: 0)
            } completion: { _ in action() }
        }

        override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let page, !isLeaving, !page.isBeingPresented, !page.isBeingDismissed, page.presentedViewController == nil else { return false }
            return isFirst()
        }

        /// 从边上往右划的，先归它；不是从边上开始的，它立刻让开。
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }

        @objc private func slide(_ pan: EdgePan) {
            // 已经在往外走了，手指剩下的动作不算。
            guard !isLeaving, let view = page?.view, let room = view.superview else { return }
            if pan.state == .began {
                grabbed = max(0, view.layer.presentation()?.affineTransform().tx ?? 0)
                view.layer.removeAnimation(forKey: "transform")
            }
            let width = max(room.bounds.width, 1), x = max(0, grabbed + pan.translation(in: room).x)
            // 停住再松手，只看划了多远：这时系统报的还可能是停住以前的速度。
            let speed = pan.rest > 0.1 ? 0 : pan.velocity(in: room).x
            if pan.state == .ended {
                EdgeTrace.note(String(format: "松手x%.0f报%.0f算%.0f停%.2f", x, pan.velocity(in: room).x, speed, pan.rest))
            }
            switch pan.state {
            case .began, .changed:
                view.transform = CGAffineTransform(translationX: x, y: 0)
            case .ended where x + speed * 0.15 > width / 2:
                // 已经划出去了，不再往下收一遍。
                leave(speed: speed) { [onBack] in EdgeDoor.still(onBack) }
            default:
                let time = EdgeMotion.time(0.3)
                EdgeTrace.watch(view, "回", for: time)
                // 弹回去的途中也接得住手指。
                UIView.animate(withDuration: time, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                               options: .allowUserInteraction) {
                    view.transform = .identity
                }
            }
        }
    }
}

/// 记着松手时手指已经停了多久。按触摸自己的时刻算，App 正忙、晚收到也不会算错。
private final class EdgePan: UIScreenEdgePanGestureRecognizer {
    private(set) var rest = 0.0
    private var moved = 0.0
    private var place = CGPoint.zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { (moved, place, rest) = (touch.timestamp, touch.location(in: nil), 0) }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first {
            let now = touch.location(in: nil)
            // 手指按着时自己会抖一点点，不算在走。
            if abs(now.x - place.x) > 1 { (moved, place) = (touch.timestamp, now) }
        }
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { rest = touch.timestamp - moved }
        super.touchesEnded(touches, with: event)
    }
}

/// 挡住点按，只放过左上角的「‹」和最左边那一条（右滑从那里开始）。
private final class EdgeShield: UIView {
    /// 页面还停在右边外面，看见的是菜单：哪儿都先不收。
    var isWaiting = true

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let back = CGRect(x: 0, y: 0, width: 96, height: safeAreaInsets.top + 72)
        return super.point(inside: point, with: event) && (isWaiting || point.x > 20 && !back.contains(point))
    }
}

/// 进出用的时间。
@MainActor
private enum EdgeMotion {
    static let slide = 0.36
    /// 「减弱动态效果」开着时不滑，淡进淡出，和别处的 `LT.Motion.quick` 一样长。
    static let fade = 0.2
    /// 进来之前最多等画面稳多久。界面测试用 `-LTEdgePatience 30`：测试机慢，忙起来自己就超过 1 秒，量不到「忙的时候也滑」。
    static var patience: Double {
        #if DEBUG || PREVIEW_BYPASS
        let seconds = UserDefaults.standard.double(forKey: "LTEdgePatience")
        if seconds > 0 { return seconds }
        #endif
        return 1
    }

    static var isStill: Bool {
        #if DEBUG || PREVIEW_BYPASS
        if UserDefaults.standard.bool(forKey: "LTEdgeStill") { return true }
        #endif
        return UIAccessibility.isReduceMotionEnabled
    }

    /// 界面测试用 `-LTEdgeSlow 8` 放慢，好在进来的途中点「‹」。
    static func time(_ seconds: Double) -> Double {
        #if DEBUG || PREVIEW_BYPASS
        let slow = UserDefaults.standard.double(forKey: "LTEdgeSlow")
        if slow > 1 { return seconds * slow }
        #endif
        return seconds
    }
}

#if DEBUG || PREVIEW_BYPASS
/// 只给界面测试看：整页进出时，屏幕上每一帧画在哪儿。读屏元素 debug.edge，值像「进 393,0,100 … 0,0,100 | 出 …」，
/// 三个数是离左边多远、离顶上多远、不透明度（百分比）。
@MainActor
final class EdgeTrace: NSObject, ObservableObject {
    static let shared = EdgeTrace()
    @Published private(set) var text = ""
    private weak var view: UIView?
    private var link: CADisplayLink?
    private var frames: [String] = []
    private var ends = 0.0
    private var noted = ""

    /// 松手那一刻的数，写在接下来那一次的开头。
    static func note(_ text: String) { shared.noted = text }

    static func watch(_ view: UIView, _ name: String, for seconds: Double) { shared.watch(view, name, for: seconds) }

    private func watch(_ view: UIView, _ name: String, for seconds: Double) {
        close()
        self.view = view
        frames = noted.isEmpty ? [name] : [name, noted]
        noted = ""
        ends = CACurrentMediaTime() + seconds + 0.1
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
        // 开始之前停在哪儿也记上。
        step()
    }

    @objc private func step() {
        if let view, view.window != nil, let shown = view.layer.presentation() {
            frames.append("\(Int(shown.frame.minX.rounded())),\(Int(shown.frame.minY.rounded())),\(Int((shown.opacity * 100).rounded()))")
        }
        if view?.window == nil || CACurrentMediaTime() > ends { close() }
    }

    private func close() {
        link?.invalidate()
        link = nil
        guard !frames.isEmpty else { return }
        text = String((text + " | " + frames.joined(separator: " ")).suffix(40_000))
        frames = []
    }
}

struct EdgeTraceElement: View {
    @ObservedObject private var trace = EdgeTrace.shared

    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("整页进出记录")
            .accessibilityValue(trace.text)
            .accessibilityIdentifier("debug.edge")
    }
}
#else
private enum EdgeTrace {
    static func watch(_ view: UIView, _ name: String, for seconds: Double) {}
    static func note(_ text: String) {}
}
#endif

import SwiftUI
import UIKit

// 竖向 ScrollView 里的左右滑翻页。
// SwiftUI 的 DragGesture 放在 ScrollView 里，滚动视图自己的拖动一开始识别，它就被取消，onEnded 不来，
// 所以存档日程、年视图、月历在模拟器上左右滑没反应（CI 49740023045）。
// 这里在窗口上挂一个 UIKit 横向拖动手势：和滚动同时识别，只在横向为主、起点落在这块内容里
// （而且触摸到的视图和这块内容在同一个页面控制器里，盖在上面的弹层不算）时开始。跟手和翻页规则同用量页（StatsSwipe：跟一半，松手超过 40pt 翻）。
// 挂窗口而不是挂滚动视图：CI 49743651473 里挂滚动视图仍然没反应，SwiftUI 不保证这块背景视图在滚动视图下面；
// 窗口一定是被触摸视图的祖先。

extension View {
    /// 左右滑翻页。`step`：往左滑 1（下一页），往右滑 -1。`offset` 是拖动中跟手的位移，交给 statsSlide。
    /// `isOn`：被别的一层盖着时关掉。手势挂在窗口上，`allowsHitTesting` 管不到它。
    func pageSwipe(isOn: Bool = true, offset: Binding<CGFloat>, onTurn: @escaping (_ step: Int) -> Void) -> some View {
        horizontalPan(
            isOn: isOn,
            onChanged: { _, dx in offset.wrappedValue = StatsSwipe.offset(dx, blocked: false) },
            onEnded: { dx in
                offset.wrappedValue = 0
                guard abs(dx) > 40 else { return }
                onTurn(dx < 0 ? 1 : -1)
            })
    }

    /// 底层：横向拖动的起点（这个视图自己的坐标）和横向位移；松手或被取消时 onEnded（取消时位移是 0）。
    func horizontalPan(isOn: Bool = true, onChanged: @escaping (_ start: CGPoint, _ dx: CGFloat) -> Void,
                       onEnded: @escaping (_ dx: CGFloat) -> Void) -> some View {
        background(PageSwipeProbe(isOn: isOn, onChanged: onChanged, onEnded: onEnded))
    }
}

#if DEBUG || PREVIEW_BYPASS
/// 只给界面测试看：左右滑手势走到了哪一步（挂上、收到触摸、被拦下的原因、开始、松手位移）。
/// 整个存档上挂一个看不见的读屏元素 debug.pageSwipe（PageSwipeTraceElement），测试失败时把它印出来。
@MainActor
final class PageSwipeTrace: ObservableObject {
    static let shared = PageSwipeTrace()
    @Published private(set) var text = ""
    /// 翻月没停在要去的月、靠兜底送回去的次数。单独数，不怕被上面那句挤掉；测试里不是 0 就算没过。
    @Published private(set) var misses = 0

    func note(_ event: String) {
        if event == "missed" { misses += 1 }
        text = String((text + " " + event).suffix(900))
    }

    /// 正式版里是空的，调用处不用包 #if。
    static func note(_ event: String) { shared.note(event) }
}

/// 读屏看得到、眼睛看不到的 1×1 元素 debug.pageSwipe，值是手势记录。
struct PageSwipeTraceElement: View {
    @ObservedObject private var trace = PageSwipeTrace.shared

    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("左右滑记录，没停准 \(trace.misses) 次")
            .accessibilityValue(trace.text)
            .accessibilityIdentifier("debug.pageSwipe")
    }
}
#else
enum PageSwipeTrace {
    static func note(_ event: String) {}
}
#endif

/// 这次触摸已经认成左右滑：松手时手指底下的按钮也会收到一下点击，这时不算点（单日页同一个原因）。
/// 不用 @State 的值：变了也不用重画整个月历。
@MainActor
final class SwipeGuard {
    private var isMoving = false
    private var endedAt = Date.distantPast

    /// 跟手位移照旧交给外面，顺便记下在不在滑。
    func watching(_ offset: Binding<CGFloat>) -> Binding<CGFloat> {
        Binding(get: { offset.wrappedValue }, set: { value in
            if value != 0 {
                self.isMoving = true
            } else if self.isMoving {
                self.isMoving = false
                self.endedAt = Date()
            }
            offset.wrappedValue = value
        })
    }

    /// 真的是点了一下。
    var allowsTap: Bool {
        let allows = !isMoving && Date().timeIntervalSince(endedAt) > 0.35
        PageSwipeTrace.note(allows ? "tap open" : "tap blocked")
        return allows
    }
}

/// 贴着屏幕左边起手的一条留给系统的「滑回上一页」，不翻页。
enum PageSwipeEdge {
    static let width: CGFloat = 24
}

private struct PageSwipeProbe: UIViewRepresentable {
    var isOn: Bool
    var onChanged: (CGPoint, CGFloat) -> Void
    var onEnded: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        context.coordinator.isOn = isOn
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
        context.coordinator.probe = view
    }

    static func dismantleUIView(_ view: ProbeView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class ProbeView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window else {
                coordinator?.detach()
                return
            }
            coordinator?.trace("win")
            // 等这一轮布局把视图接好再找所在页面控制器的根视图；找不到就只按位置判断。
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window === window else { return }
                var view = self.superview
                while let current = view, !(current.next is UIViewController) { view = current.superview }
                self.coordinator?.attach(to: window, scope: view)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChanged: (CGPoint, CGFloat) -> Void = { _, _ in }
        var onEnded: (CGFloat) -> Void = { _ in }
        var isOn = true
        weak var probe: UIView?
        /// 这块内容所在页面控制器的根视图；触摸到的视图要在它里面（盖在上面的弹层、别的页面不算）。
        private weak var scope: UIView?
        private var pan: CardSwipe?
        private var start = CGPoint.zero
        private var isSwiping = false

        func trace(_ event: @autoclosure () -> String) {
            #if DEBUG || PREVIEW_BYPASS
            PageSwipeTrace.shared.note("\(ObjectIdentifier(self).hashValue % 1000):" + event())
            #endif
        }

        func attach(to host: UIView, scope: UIView?) {
            trace("attach scope=" + (scope.map { String(describing: type(of: $0)) } ?? "nil"))
            self.scope = scope
            guard pan?.view !== host else { return }
            detach()
            let pan = CardSwipe(target: self, action: #selector(handle(_:)))
            pan.delegate = self
            // 认出是左右滑以后取消这次触摸：不然手指从日程块上滑过，松手时块上的按钮照样当成点了一下，
            // 直接打开那条记录（49768158618：滑完停在「供应商报价沟通」的记录详情）。
            // 只在手势开始后才取消，单纯点一下不受影响。
            pan.cancelsTouchesInView = true
            host.addGestureRecognizer(pan)
            self.pan = pan
        }

        func detach() {
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            pan = nil
        }

        @objc private func handle(_ pan: CardSwipe) {
            // 按窗口算：内容跟着手指挪（statsSlide 的 offset），按内容自己的坐标会把位移算小。
            // 系统的位移从「认出是滑动」才开始数，滑得快时少算一段，滑够了也不翻；从手指按下的地方量。
            let dx = pan.pull
            if pan.state != .changed { trace("state\(pan.state.rawValue) dx=\(Int(dx)) sys=\(Int(pan.translation(in: nil).x))") }
            switch pan.state {
            case .began:
                begin(pan, dx)
            case .changed: onChanged(start, dx)
            case .ended:
                // 整个滑动一次送来时，开始那一下可能没有单独来。
                if !isSwiping { begin(pan, dx) }
                isSwiping = false
                onEnded(dx)
            case .cancelled, .failed:
                isSwiping = false
                onEnded(0)
            default: break
            }
        }

        private func begin(_ pan: CardSwipe, _ dx: CGFloat) {
            isSwiping = true
            if let probe { start = pan.location(in: probe) }
            onChanged(start, dx)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard isOn else {
                trace("recv off")
                return false
            }
            guard let probe, probe.window != nil else {
                trace("recv noprobe")
                return false
            }
            guard touch.location(in: nil).x >= PageSwipeEdge.width else {
                trace("recv edge")
                return false
            }
            guard probe.bounds.contains(touch.location(in: probe)) else {
                trace("recv out \(Int(touch.location(in: probe).y))/\(Int(probe.bounds.height))")
                return false
            }
            guard let scope else { return true }
            let inside = touch.view.map { $0.isDescendant(of: scope) } ?? false
            trace("recv " + (inside ? "ok" : "scope " + (touch.view.map { String(describing: type(of: $0)) } ?? "nil")))
            return inside
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? CardSwipe else { return false }
            let velocity = pan.velocity(in: nil)
            trace("begin? \(Int(velocity.x)),\(Int(velocity.y))")
            // 一次送来的滑动没有速度可看，按走过的方向算。
            return velocity == .zero ? pan.isSideways : abs(velocity.x) > abs(velocity.y) * 1.2
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

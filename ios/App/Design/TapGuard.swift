import LiveTransCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 点、长按、滑挤在同一处的地方，点了要做事之前都从这里过一遍，规矩见核心包的 `TapCheck`。整个 App 只有这一份，`RootView` 装上。
/// 用法：`Button { TapGuard.tap { … } }`；那一行还能长按的，加 `within: TapGuard.hold`。
@MainActor
final class TapGuard {
    static let shared = TapGuard()
    static let hold = TapCheck.hold

    fileprivate var check = TapCheck()

    /// 真的是点才做。系统先叫到按键、松手还没记下时，等这一轮触摸都处理完再看。
    static func tap(within limit: Double = .infinity, _ action: @escaping @MainActor () -> Void) {
        guard !UIAccessibility.isVoiceOverRunning else { return action() }
        guard shared.check.isDown else {
            if shared.isTap(within: limit) { action() }
            return
        }
        DispatchQueue.main.async {
            if shared.isTap(within: limit) { action() }
        }
    }

    private func isTap(within limit: Double) -> Bool { check.isTap(now: ProcessInfo.processInfo.systemUptime, within: limit) }
}

extension View {
    /// 只看不抢：装在最外面，弹出来的页面也在同一个窗口里，一样看得到。
    func watchesTaps() -> some View {
        background { TapWatch().allowsHitTesting(false).accessibilityHidden(true) }
    }
}

private struct TapWatch: UIViewRepresentable {
    func makeUIView(context: Context) -> HostView { HostView() }
    func updateUIView(_ view: HostView, context: Context) {}

    static func dismantleUIView(_ view: HostView, coordinator: ()) {
        view.finger.view?.removeGestureRecognizer(view.finger)
    }

    final class HostView: UIView, UIGestureRecognizerDelegate {
        let finger = Finger()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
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

    /// 跟着最后按下的那根手指。
    final class Finger: UIGestureRecognizer {
        private weak var tracked: UITouch?
        private var start = CGPoint.zero

        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            // 震动按触摸自己的时刻认是哪一次，一次只震一下。这一层装在最外面，登录页上也在，比哪枚键都先知道。
            // 只记是哪一次，不叫醒引擎：翻设置、翻记录不用震。
            Hand.touched(at: event.timestamp, wakes: false)
            touches.forEach { CaretKeep.shared.touch($0) }
            guard let touch = touches.first else { return }
            tracked = touch
            start = touch.location(in: nil)
            TapGuard.shared.check.press(at: touch.timestamp)
            #if DEBUG
            // 只给界面测试用：手指一碰到，App 就卡这么久。按下这一下先处理完再卡。
            let stall = UserDefaults.standard.double(forKey: "LTHoldStall")
            if stall > 0 { RunLoop.main.perform(inModes: [.common]) { Thread.sleep(forTimeInterval: stall) } }
            // 还没轮到键就先卡住：按下和松手会挤在一起送到。
            let jam = UserDefaults.standard.double(forKey: "LTPressStall")
            if jam > 0 { Thread.sleep(forTimeInterval: jam) }
            #endif
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { follow(touches, event) }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches, event) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches, event) }

        private func follow(_ touches: Set<UITouch>, _ event: UIEvent) {
            guard let tracked, touches.contains(tracked) else { return }
            // 几段并成一次送来时，里面每一段都还在。
            for step in (event.coalescedTouches(for: tracked) ?? []) + [tracked] {
                let point = step.location(in: nil)
                TapGuard.shared.check.move(to: Double(hypot(point.x - start.x, point.y - start.y)))
            }
        }

        private func finish(_ touches: Set<UITouch>, _ event: UIEvent) {
            follow(touches, event)
            if let tracked, touches.contains(tracked) {
                self.tracked = nil
                TapGuard.shared.check.release(at: tracked.timestamp, seen: ProcessInfo.processInfo.systemUptime)
            }
            let isDown = event.allTouches?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
            if !isDown { state = .failed }
        }

        override func reset() {
            super.reset()
            guard tracked != nil else { return }
            tracked = nil
            let now = ProcessInfo.processInfo.systemUptime
            TapGuard.shared.check.release(at: now, seen: now)
        }
    }
}

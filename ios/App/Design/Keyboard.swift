import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 键盘。
@MainActor enum Keyboard {
    /// 马上收起来。页面正在淡走时只清焦点不够：输入框要等这一页真的拿掉才放手，键盘就晚半拍才落。
    static func drop() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// 关掉带输入框的一页：键盘先开始落，页面紧跟着走，两样一起。
    static func leave(_ go: @escaping () -> Void) {
        #if DEBUG
        let isControl = KeyboardLog.leaves()
        #endif
        drop()
        #if DEBUG
        if isControl {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { go() }
            return
        }
        KeyboardLog.note("走")
        #endif
        go()
    }
}

#if DEBUG
/// 只给界面测试看（`-LTKeyboardLog YES`）：手指抬起、点了返回、键盘开始弹、开始落、页面开始走、那一页真的拿掉，各在第几毫秒。读屏元素 debug.keyboard。
/// `-LTKeyboardCompare YES`：隔一次来一次对照，只收键盘、1.5 秒后那一页才走，记成「只收」。测试机收一次键盘自己就要一两百毫秒，要在同一台上比。
@MainActor final class KeyboardLog: NSObject {
    static let shared = KeyboardLog()
    static let isOn = UserDefaults.standard.bool(forKey: "LTKeyboardLog")

    /// 直接放在窗口上：登录页、存档、弹卡都读得到。
    private let spot = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    private var beats: [String] = []
    private var count = 0

    /// 这一次是不是对照。
    static func leaves() -> Bool {
        shared.count += 1
        let isControl = shared.count % 2 == 0 && UserDefaults.standard.bool(forKey: "LTKeyboardCompare")
        note(isControl ? "只收" : "返回")
        return isControl
    }

    static func note(_ name: String, at time: TimeInterval = CACurrentMediaTime(), _ more: Int = 0) {
        guard isOn else { return }
        shared.beats.append("\(name)@\(Int(time * 1000))@\(more)")
        shared.spot.accessibilityValue = shared.beats.joined(separator: " ")
    }

    /// 「通过邮箱继续」真的被按下、App 正在处理的那一刻。`-LTPressStall 4`：先让主线程停 4 秒再记，给对照用。
    /// 这个名字故意写长：太短的字程序里不单独存，查正式包里有没有这一段就查不出来（`ci-n14.sh`）。
    static func pressesEmail() {
        guard isOn else { return }
        let stall = UserDefaults.standard.double(forKey: "LTPressStall")
        if stall > 0 { Thread.sleep(forTimeInterval: stall) }
        note("按下通过邮箱继续")
    }

    /// 邮箱框跟系统要键盘，前后各记一笔「要键盘」「要完键盘」，后面跟着的是系统答没答应；中间隔多久就是主线程等键盘等了多久。
    /// `-LTFocusStall 4`：故意停 4 秒再要，给对照用。
    static func asksKeyboard(_ ask: () -> Bool) -> Bool {
        guard isOn else { return ask() }
        note("要键盘")
        let stall = UserDefaults.standard.double(forKey: "LTFocusStall")
        if stall > 0 { Thread.sleep(forTimeInterval: stall) }
        let isGiven = ask()
        note("要完键盘", isGiven ? 1 : 0)
        return isGiven
    }

    /// 主线程连着忙了半秒以上，忙完时记一笔「忙」，后面跟着的是忙了多少毫秒。减掉等键盘的，剩下的是排版、画图、跟系统交画面。
    private func watchMainThread() {
        var start = CACurrentMediaTime()
        let stages = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
        // 排在最后：交画面也是在睡下之前做的，要等它做完再记。
        let observer = CFRunLoopObserverCreateWithHandler(nil, stages, true, CFIndex.max) { _, activity in
            let now = CACurrentMediaTime()
            guard activity == .beforeWaiting else { start = now; return }
            let busy = now - start
            start = now
            guard busy > 0.5 else { return }
            MainActor.assumeIsolated { KeyboardLog.note("忙", at: now, Int(busy * 1000)) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    func show(in window: UIWindow) {
        guard spot.window !== window else { return }
        if spot.window == nil { watchMainThread() }
        spot.isAccessibilityElement = true
        spot.accessibilityIdentifier = "debug.keyboard"
        spot.isUserInteractionEnabled = false
        window.addSubview(spot)
        let lift = Lift()
        lift.cancelsTouchesInView = false
        lift.delaysTouchesBegan = false
        lift.delaysTouchesEnded = false
        window.addGestureRecognizer(lift)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(rises), name: UIResponder.keyboardWillShowNotification, object: nil)
        center.addObserver(self, selector: #selector(falls), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    /// 后面跟着的是键盘多高：接着实体键盘时只有一条，不算弹出来。
    @objc private func rises(_ notification: Notification) {
        let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
        Self.note("弹", Int(frame.height))
    }

    @objc private func falls(_ notification: Notification) { Self.note("落") }

    /// 只看手指什么时候抬，不抢。
    private final class Lift: UIGestureRecognizer {
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            if let touch = touches.first { KeyboardLog.note("抬", at: touch.timestamp) }
            state = .failed
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    }
}

/// `isRoot`：装在整个 App 上，把记录挂到窗口上。别的地方装在一页里，那一页真的拿掉时记一笔「没」。
struct KeyboardWatch: UIViewRepresentable {
    var isRoot = false

    func makeUIView(context: Context) -> Watch { Watch(isRoot: isRoot) }
    func updateUIView(_ view: Watch, context: Context) {}

    final class Watch: UIView {
        private let isRoot: Bool

        init(isRoot: Bool) {
            self.isRoot = isRoot
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if isRoot, let window { KeyboardLog.shared.show(in: window) }
            if !isRoot, window == nil { KeyboardLog.note("没") }
        }
    }
}
#endif

extension View {
    /// 测试时才装，平时什么都不加。
    @ViewBuilder func watchesKeyboard(isRoot: Bool = false) -> some View {
        #if DEBUG
        if KeyboardLog.isOn { background(KeyboardWatch(isRoot: isRoot)) } else { self }
        #else
        self
        #endif
    }
}

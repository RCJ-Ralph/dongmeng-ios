import LiveTransCore
import UIKit

/// 登录页、注册页几格的光标。刚点进去手机就卡住好几秒时，系统会当键盘断了，自己把光标收走
/// （53260974278：`_UIRemoteKeyboards` 的 `queue_failedConnection`）。那一次不放，键盘再叫它上来一下；字、光标在哪、密码盖没盖都不动。
/// 该不该拦由核心包的 `CaretWatch` 判断。下面这些都照放不误：我们自己收的、换到别的格、手指碰过别处、切走 App、这一页不在了、框锁着。
/// 同一时候只有一格有光标，整个 App 只有这一份。只在光标刚到的头一秒看几眼，平时什么都不跑。
@MainActor final class CaretKeep: NSObject {
    static let shared = CaretKeep()

    private var watch = CaretWatch()
    private weak var box: UITextField?
    /// 手指最近一次碰到这一格以外是什么时候。
    private var touched: Double?
    /// 我们自己在收。
    private var isEnding = false
    /// 有一格正在接光标，别的格要给它让。
    private var isTaking = false
    /// 第几次拿到，上一次排着的那几眼作废。
    private var turn = 0

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    override private init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(leavesApp), name: UIApplication.willResignActiveNotification, object: nil)
    }

    /// 我们自己收光标都包在这里面。
    @discardableResult func ends<T>(_ go: () -> T) -> T {
        let old = isEnding
        isEnding = true
        defer { isEnding = old }
        return go()
    }

    /// `becomeFirstResponder` 从这里过。
    func takes(_ view: UITextField, _ go: () -> Bool) -> Bool {
        guard !view.isFirstResponder else { return go() }
        let old = isTaking, start = Self.now
        isTaking = true
        defer { isTaking = old }
        guard go() else { return false }
        box = view
        // 从开始接的那一刻算：接的半路上卡住也算卡过。
        watch.take(at: start)
        turn += 1
        look(turn)
        return true
    }

    /// `resignFirstResponder` 从这里过。回 false 是没放。
    func gives(_ view: UITextField, _ go: () -> Bool) -> Bool {
        if keeps(view) {
            DispatchQueue.main.async { [weak view] in
                guard let view, view.isFirstResponder else { return }
                // 这一页刚好不在了：不留着。
                guard view.window != nil else {
                    view.resignFirstResponder()
                    return
                }
                view.reloadInputViews()
            }
            return false
        }
        let isGiven = go()
        if isGiven, view === box { watch.leave() }
        return isGiven
    }

    /// 每根手指按下都来说一声。碰的就是这一格不算：卡住的时候人会多点几下。
    func touch(_ touch: UITouch) {
        guard let box, box.window != nil, !box.bounds.contains(touch.location(in: box)) else { return }
        touched = touch.timestamp
    }

    private func keeps(_ view: UITextField) -> Bool {
        guard view === box, view.isFirstResponder, !isEnding, !isTaking, view.window != nil,
              UIApplication.shared.applicationState == .active, (view as? LoginTextField)?.isLocked != true else { return false }
        return watch.keeps(at: Self.now, touched: touched)
    }

    private func look(_ turn: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + CaretWatch.step) { [weak self] in
            guard let self, self.turn == turn, self.watch.look(at: Self.now) else { return }
            self.look(turn)
        }
    }

    @objc private func leavesApp() { watch.leave() }
}

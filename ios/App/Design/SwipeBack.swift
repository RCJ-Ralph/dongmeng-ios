import UIKit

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

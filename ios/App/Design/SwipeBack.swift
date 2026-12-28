import UIKit

/// 页面隐藏了系统返回键（换成我们自己画的圆钮，见 SettingsBackButton）后，
/// 系统的左滑返回也跟着失效。这里让导航控制器自己当左滑手势的代理，栈里多于一页时照样能左滑返回。
/// iOS 26 上设置页还是系统的返回键，从页面中间左滑也照样能返回。
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === interactivePopGestureRecognizer else { return true }
        return viewControllers.count > 1 && transitionCoordinator == nil
    }
}

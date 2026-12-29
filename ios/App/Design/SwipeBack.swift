import SwiftUI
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

/// 从菜单直接点开的一条记录、一个项目：它是全屏页的第一页，导航栈的左滑返回管不到它。
/// 从屏幕左边往右划，整页跟着手指走，底下露出原来的菜单；松手够远或够快就关掉，不够就弹回去。
/// 和返回键走同一条路：都是 `onBack`。
struct EdgeBack: ViewModifier {
    let isOn: Bool
    /// 里面又推进了一页时，左滑归导航栈。
    let isFirst: () -> Bool
    let onBack: () -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if isOn {
            content
                .background(EdgeBackHook(isFirst: isFirst, onBack: onBack).accessibilityHidden(true))
                // 透明的底，系统才把下面的菜单一直画着；页面自己有底，不划开看不到。
                .presentationBackground(.clear)
        } else {
            content
        }
    }
}

private struct EdgeBackHook: UIViewRepresentable {
    let isFirst: () -> Bool
    let onBack: () -> Void

    func makeUIView(context: Context) -> Hook { Hook() }

    func updateUIView(_ hook: Hook, context: Context) {
        hook.isFirst = isFirst
        hook.onBack = onBack
    }

    final class Hook: UIView, UIGestureRecognizerDelegate {
        var isFirst: () -> Bool = { false }
        var onBack: () -> Void = {}
        private weak var page: UIViewController?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, page == nil, let found = presented else { return }
            page = found
            // 底下的菜单还画着，旁白只读这一页。
            found.view.superview?.accessibilityViewIsModal = true
            let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(slide(_:)))
            pan.edges = .left
            pan.delegate = self
            found.view.addGestureRecognizer(pan)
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

        override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let page, !page.isBeingPresented, !page.isBeingDismissed, page.presentedViewController == nil else { return false }
            return isFirst()
        }

        /// 从边上往右划的，先归它；不是从边上开始的，它立刻让开。
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }

        @objc private func slide(_ pan: UIScreenEdgePanGestureRecognizer) {
            guard let view = page?.view, let room = view.superview else { return }
            let width = max(room.bounds.width, 1), x = max(0, pan.translation(in: room).x), speed = pan.velocity(in: room).x
            switch pan.state {
            case .began, .changed:
                view.transform = CGAffineTransform(translationX: x, y: 0)
            case .ended where x + speed * 0.15 > width / 2:
                view.isUserInteractionEnabled = false
                let left = max(width - x, 1)
                UIView.animate(withDuration: 0.36, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: max(speed, 0) / left) {
                    view.transform = CGAffineTransform(translationX: width, y: 0)
                } completion: { [onBack] _ in
                    // 已经划出去了，不再往下收一遍。
                    var still = Transaction()
                    still.disablesAnimations = true
                    withTransaction(still) { onBack() }
                }
            default:
                UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0) {
                    view.transform = .identity
                }
            }
        }
    }
}

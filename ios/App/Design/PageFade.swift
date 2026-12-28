import UIKit

/// 减弱动态效果时，整个页面从换之前的样子淡到换之后的样子：先叫它，再改状态。
enum PageFade {
    @MainActor static func cross(_ duration: Double = 0.2) {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        var top = windows.first?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        guard let layer = top?.view.layer else { return }
        let fade = CATransition()
        fade.type = .fade
        fade.duration = duration
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "page.fade")
    }
}

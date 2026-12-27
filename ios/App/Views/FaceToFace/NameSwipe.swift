import SwiftUI

/// 在底栏上左右划：换成上一张、下一张翻译卡。会变的那个名字跟着手指走，松手滑走，新的从另一边进来（画板「自定义」第四台手机）。
@MainActor @Observable final class NameSwipe {
    struct Look: Equatable {
        var x: CGFloat = 0
        var blur: CGFloat = 0
        var opacity: Double = 1
    }

    struct Sides: Equatable {
        var source = false
        var target = false
    }

    private(set) var source = Look()
    private(set) var target = Look()
    @ObservationIgnored private(set) var isFollowing = false
    @ObservationIgnored private var sides = Sides()

    /// 手指横着走了 `distance`；`sides` 是换过去以后哪边的名字会变。
    func follow(_ distance: CGFloat, sides: Sides) {
        isFollowing = true
        self.sides = sides
        let moving = Look(x: distance * 0.42, blur: min(3, abs(distance) / 24), opacity: 1 - Double(min(0.75, abs(distance) / 110)))
        let still = Look(x: distance * 0.06)
        source = sides.source ? moving : still
        target = sides.target ? moving : still
    }

    /// 没划够，弹回去。
    func back() {
        guard isFollowing else { return }
        isFollowing = false
        withAnimation(.spring(duration: 0.32)) { rest() }
    }

    /// 换过去：旧名字滑走，`change` 之后新名字从另一边进来。
    func turn(_ step: Int, change: @escaping () -> Void) {
        isFollowing = false
        guard !UIAccessibility.isReduceMotionEnabled else {
            rest()
            change()
            return
        }
        let away = CGFloat(step > 0 ? -34 : 34), sides = sides
        withAnimation(.easeIn(duration: 0.15)) { place(Look(x: away, blur: 4, opacity: 0), sides) }
        Task {
            try? await Task.sleep(for: .seconds(0.15))
            change()
            guard !isFollowing else { return }
            place(Look(x: -away, blur: 4, opacity: 0), sides)
            // 先让新名字在那一边摆好，再滑进来。
            try? await Task.sleep(for: .seconds(0.02))
            guard !isFollowing else { return }
            withAnimation(.timingCurve(0.2, 0.85, 0.25, 1, duration: 0.38)) { rest() }
        }
    }

    private func place(_ look: Look, _ sides: Sides) {
        source = sides.source ? look : Look()
        target = sides.target ? look : Look()
    }

    private func rest() {
        source = Look()
        target = Look()
    }
}

extension EnvironmentValues {
    @Entry var nameSwipe: NameSwipe?
}

/// 只有名字自己跟着动，面板不重画。
struct NameSlide: ViewModifier {
    let side: DialSide
    @Environment(\.nameSwipe) private var swipe

    func body(content: Content) -> some View {
        let look = side == .source ? swipe?.source : swipe?.target
        content
            .offset(x: look?.x ?? 0)
            .blur(radius: look?.blur ?? 0)
            .opacity(look?.opacity ?? 1)
    }
}

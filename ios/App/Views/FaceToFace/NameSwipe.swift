import SwiftUI

/// 点一枚胶囊换了语言，底栏上会变的那个名字滑走，新的从另一边进来（画板「自定义」第四台手机）。
@MainActor @Observable final class NameSwipe {
    /// 点胶囊换过去时往哪边滑：1 是旧的往左走、新的从右边进来。0 时名字直接换，转盘上转的时候就是。
    private(set) var step: CGFloat = 0
    @ObservationIgnored private var passing: Task<Void, Never>?

    /// 点了一枚胶囊：旧名字往一边走，新的同时从另一边进来。
    func pass(_ step: Int, change: @escaping () -> Void) {
        passing?.cancel()
        guard !UIAccessibility.isReduceMotionEnabled else { return change() }
        self.step = CGFloat(step)
        passing = Task {
            // 先让名字知道往哪边走，下一帧再换。
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled else { return }
            change()
            try? await Task.sleep(for: .seconds(0.5))
            if !Task.isCancelled { self.step = 0 }
        }
    }
}

extension EnvironmentValues {
    @Entry var nameSwipe: NameSwipe?
}

/// 底栏一边的语言名。
struct NameLabel: View {
    let name: String
    let size: CGFloat
    @Environment(\.nameSwipe) private var swipe

    private struct Away: ViewModifier {
        var x: CGFloat = 0
        var blur: CGFloat = 0
        var opacity: Double = 1

        func body(content: Content) -> some View { content.offset(x: x).blur(radius: blur).opacity(opacity) }
    }

    var body: some View {
        let step = swipe?.step ?? 0
        ZStack {
            Text(name)
                .font(LTFont.hanFixed(size, .medium))
                .foregroundStyle(LT.Color.icon)
                .lineLimit(1)
                .fixedSize()
                .id(name)
                .transition(step == 0 ? .identity : .asymmetric(
                    insertion: .modifier(active: Away(x: step * 34, blur: 4, opacity: 0), identity: Away())
                        .animation(.timingCurve(0.2, 0.85, 0.25, 1, duration: 0.38).delay(0.07)),
                    removal: .modifier(active: Away(x: -step * 34, blur: 4, opacity: 0), identity: Away()).animation(.easeIn(duration: 0.15))))
        }
        .animation(step == 0 ? nil : .easeOut(duration: 0.45), value: name)
    }
}

import SwiftUI
import os

func tapNote(_ s: String) { Logger(subsystem: "lt.tap", category: "tap").notice("LTTAP \(ProcessInfo.processInfo.systemUptime, privacy: .public) \(s, privacy: .public)") }

/// 单独浮着的玻璃键按下去：从中心放大、发亮，松手弹回来（量 Claude App 的菜单键得来，2026-12-26 定，2026-12-27 做进 App）。
///
/// 四边各多出 8 左右，所以 44 的圆是 1.36 倍，长一点的键倍数小一点。点得再快也亮够一下。
/// 底栏四个键够大，各有自己的反应，不用这个；商标键分裂出来的小键挨得近，放大到 1.2 倍，由 `KeyFan` 管。
struct Puff: ViewModifier {
    let isPressed: Bool
    /// 键有多长。
    let length: CGFloat
    @State private var isUp = false
    @State private var since = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 至少亮这么久。
    private static let shortest = 0.12

    func body(content: Content) -> some View {
        content
            .environment(\.isPuffed, isUp)
            .scaleEffect(isUp && !reduceMotion ? 1 + 16 / max(1, length) : 1)
            .animation(isUp ? .timingCurve(0.2, 1.35, 0.4, 1, duration: 0.22) : .timingCurve(0.3, 1.55, 0.5, 1, duration: 0.42), value: isUp)
            .onChange(of: isPressed) { _, isPressed in
                tapNote("puff pressed=\(isPressed)")
                if isPressed {
                    since = Date()
                    isUp = true
                }
            }
            .task(id: isPressed) {
                guard !isPressed, isUp else { return }
                let left = Self.shortest - Date().timeIntervalSince(since)
                if left > 0 { try? await Task.sleep(for: .seconds(left)) }
                // 又按下了就不收。
                if !Task.isCancelled { isUp = false }
            }
    }
}

/// 按住会放大、发亮的键。里面用 `PuffGlow` 垫底、`PuffInk` 画图标。
struct PuffStyle: ButtonStyle {
    var length: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(Puff(isPressed: configuration.isPressed, length: length))
    }
}

/// 键底上亮起来的那一层，下面比上面亮。
struct PuffGlow: View {
    @Environment(\.isPuffed) private var isPuffed

    var body: some View {
        Capsule(style: .circular)
            .fill(LinearGradient(colors: [LT.Color.text.opacity(0.26), LT.Color.text.opacity(0.5)], startPoint: .top, endPoint: .bottom))
            .opacity(isPuffed ? 1 : 0)
            .animation(.easeOut(duration: isPuffed ? 0.08 : 0.34), value: isPuffed)
            .allowsHitTesting(false)
    }
}

/// 图标平时是灰白的，按住时变白。
struct PuffInk<Icon: View>: View {
    @ViewBuilder let icon: (Color) -> Icon
    @Environment(\.isPuffed) private var isPuffed

    var body: some View {
        icon(LT.Color.icon)
            .overlay { icon(.white).opacity(isPuffed ? 1 : 0) }
            .animation(.easeInOut(duration: 0.3), value: isPuffed)
    }
}

extension EnvironmentValues {
    /// 这枚键正被按着。
    var isPuffed: Bool {
        get { self[PuffedKey.self] }
        set { self[PuffedKey.self] = newValue }
    }
}

private struct PuffedKey: EnvironmentKey {
    static let defaultValue = false
}

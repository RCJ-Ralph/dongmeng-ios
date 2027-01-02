import SwiftUI
import LiveTransCore

/// 回到最新一句的圆键（2026-12-31 Ralph 定，画板「单向滑动专注」3A）：直径 40，离右边 16，离底下的底栏或话筒 12，跟着底栏一起走。
/// 往回看时又来了新句子，箭头变亮，往下轻轻点一下。
struct SoloDown: View {
    let isOut: Bool
    /// 有没看过的新句子。
    let isBright: Bool
    /// 往回看时来了几次新句子，数字一变箭头点一下。
    let nods: Int
    let keys: KeyStage
    let sx: CGFloat
    let sy: CGFloat
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size: CGFloat = 40
    private static let trailing: CGFloat = 16
    private static let gap: CGFloat = 12
    /// 底栏的顶边；收着时换成话筒的顶边，低这么多。
    private static let barTop: CGFloat = 701
    private static let fall: CGFloat = 76
    /// 系统规定最小能点的大小。
    private static let touch: CGFloat = 44

    var body: some View {
        let size = Self.size * sx
        Button(action: action) {
            PuffInk { color in
                arrow(color).overlay { arrow(LT.Color.text).opacity(isBright ? 1 : 0) }
            }
            .animation(.easeInOut(duration: 0.3), value: isBright)
            .keyframeAnimator(initialValue: CGFloat(0), trigger: nods) { [reduceMotion] content, drop in
                content.offset(y: reduceMotion ? 0 : drop * sx)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(CGFloat(5), duration: 0.208)
                    CubicKeyframe(CGFloat(0), duration: 0.312)
                }
            }
            .frame(width: size, height: size)
            .background {
                // 玻璃叠在页面底色上，字不透上来。
                Circle().fill(LT.Color.glassOnPage).shadow(color: .black.opacity(0.34), radius: 7 * sx, y: 4 * sx)
                PuffGlow()
                Circle().inset(by: 0.375).stroke(LT.glassEdge, lineWidth: 0.75)
            }
            .frame(width: Self.touch * sx, height: Self.touch * sx)
            .contentShape(Rectangle())
        }
        .buttonStyle(PuffStyle(length: Self.size))
        .scaleEffect(isOut || reduceMotion ? 1 : 0.6)
        .animation(.timingCurve(0.3, 1.35, 0.5, 1, duration: 0.36), value: isOut)
        .opacity(isOut ? 1 : 0)
        .animation(.easeOut(duration: 0.22), value: isOut)
        .allowsHitTesting(isOut)
        // 收起来时旁白那一份整块没有，和 `MidlineLine` 一样。只写 accessibilityHidden(!isOut) 时测试工具还列得出这颗键（53199416058）；
        // 它什么都列，真旁白停不停得上去没验过，整块没有就不用猜。
        // 垫在后面，手指碰到的还是上面那颗键。
        .accessibilityHidden(true)
        .background {
            if isOut {
                Color.clear
                    .contentShape(Rectangle())
                    .accessibilityElement()
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("回到最新一句")
                    .accessibilityAction { action() }
                    .accessibilityIdentifier("solo.down")
                    .transition(.identity)
            }
        }
        .position(x: (SoloSubtitles.L.pageWidth - Self.trailing - Self.size / 2) * sx, y: middle)
    }

    private var middle: CGFloat {
        let edge = Self.barTop + Self.fall * max(0, keys.sink)
        return SoloSubtitles.L.line(edge, sx, sy) - (Self.gap + Self.size / 2) * sx
    }

    /// Lucide `arrow-down`（ISC）：24 画板，线宽 1.615。
    private func arrow(_ color: Color) -> some View {
        FigmaIcon.Stroke(draws: ["M12 5V19", "M19 12L12 19L5 12"], viewBox: CGSize(width: 24, height: 24), stroke: 1.615, color: color)
            .frame(width: 24 * sx, height: 24 * sx)
    }
}

/// 停在旧的地方多久没碰屏幕了，到点叫一声。规则见 `SoloHoming`。
@MainActor
final class SoloHomeWatch {
    private var homing = SoloHoming()
    private var waiting: Task<Void, Never>?

    /// 界面测试用 `-LTHomeWait 2` 缩短。
    private static let seconds: TimeInterval = {
        #if DEBUG || PREVIEW_BYPASS
        let value = UserDefaults.standard.double(forKey: "LTHomeWait")
        if value > 0 { return value }
        #endif
        return SoloHoming.wait
    }()

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func touch(_ isDown: Bool) { homing.touch(isDown, at: now) }

    /// 从现在的样子重新算几点回去。
    func wait(isListening: Bool, hasUnseen: Bool, isBusy: Bool, home: @escaping @MainActor () -> Void) {
        waiting?.cancel()
        waiting = nil
        guard let due = homing.due(isListening: isListening, hasUnseen: hasUnseen, isBusy: isBusy, wait: Self.seconds) else { return }
        let left = max(0, due - now)
        waiting = Task { @MainActor in
            guard (try? await Task.sleep(for: .seconds(left))) != nil, !Task.isCancelled else { return }
            home()
        }
    }
}

/// 旁白开着没有。模拟器的界面测试开不了旁白，用 `-LTAside YES` 当它开着，只有测试版认。
enum SoloSpoken {
    static var isOn: Bool {
        #if DEBUG || PREVIEW_BYPASS
        if UserDefaults.standard.bool(forKey: "LTAside") { return true }
        #endif
        return UIAccessibility.isVoiceOverRunning
    }
}

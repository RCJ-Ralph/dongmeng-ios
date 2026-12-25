import SwiftUI

/// 设计规范（02_设计规范/设计规范.html）里的颜色。全 App 只用深色暖灰。
enum LT {
    enum Color {
        static let scrim = SwiftUI.Color(hex: 0x090909)
        static let page = SwiftUI.Color(hex: 0x151515)
        static let well = SwiftUI.Color(hex: 0x1B1B1A)
        static let panel = SwiftUI.Color(hex: 0x1E1E1D)
        static let sheet = SwiftUI.Color(hex: 0x1F1F1E)
        static let card = SwiftUI.Color(hex: 0x20201F)
        static let pressed = SwiftUI.Color(hex: 0x2A2A29)
        static let hairline = SwiftUI.Color(hex: 0x30302F)
        static let divider = SwiftUI.Color(hex: 0x363635)
        static let primaryButton = SwiftUI.Color(hex: 0xF9F9F7)

        static let title = SwiftUI.Color.white
        static let text = SwiftUI.Color(hex: 0xF9F9F7)
        static let icon = SwiftUI.Color(hex: 0xC3C2B7)
        static let archiveSecondary = SwiftUI.Color(hex: 0xB6B5AB)
        /// 面对面分屏的字：正在看的一句是白色（`current` 1），历史句（0）对方说的亮一点，自己说的暗一点。
        static func subtitle(isMine: Bool, current: Double) -> SwiftUI.Color {
            let past: (Double, Double, Double) = isMine ? (168, 167, 157) : (204, 203, 193)
            func mix(_ value: Double) -> Double { (value + (255 - value) * current) / 255 }
            return SwiftUI.Color(.sRGB, red: mix(past.0), green: mix(past.1), blue: mix(past.2))
        }
        static let value = SwiftUI.Color(hex: 0x99999F)
        static let secondary = SwiftUI.Color(hex: 0x97958D)
        static let chevron = SwiftUI.Color(hex: 0x898781)
        static let muted = SwiftUI.Color(hex: 0x72716C)
        static let placeholder = SwiftUI.Color(hex: 0x6B6A64)
        static let disabled = SwiftUI.Color(hex: 0x4A4946)

        static let accent = SwiftUI.Color(hex: 0xF9804F)
        static let accentLight = SwiftUI.Color(hex: 0xFFA27D)
        /// 按住说话时的边框，深色模式的系统蓝；橙色只留给录音（2026-12-25 Ralph 定）。
        static let talk = SwiftUI.Color(hex: 0x0A84FF)
        /// 红、黄、绿都用深色模式的系统色（2026-12-25 Ralph 定，红原来是 #EB544D）。
        static let danger = SwiftUI.Color(hex: 0xFF453A)
        static let warning = SwiftUI.Color(hex: 0xFFD60A)
        static let success = SwiftUI.Color(hex: 0x30D158)

        /// 浅色芯片上的字（选中字母、选中的语言名）。
        static let onLight = SwiftUI.Color(hex: 0x151515)
        /// 菜单键的磨砂填充。
        static let glassTint = SwiftUI.Color(hex: 0xF9F9F7, opacity: 0.2)
        static let raised = SwiftUI.Color(hex: 0x3A3A3A)
    }

    /// 设计规范 §5 的动效曲线。减弱动态效果时退成几乎瞬间完成。
    enum Motion {
        static func press(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .linear(duration: 0.01) : .timingCurve(0.2, 0.8, 0.3, 1, duration: 0.2)
        }

        static func expand(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .linear(duration: 0.01) : .timingCurve(0.22, 1, 0.36, 1, duration: 0.4)
        }

        /// 对话中底栏鼓成转盘、再压回一条。弹簧：半路改主意，也从当下的位置和速度接着走。
        static func panel(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .linear(duration: 0.01) : .spring(response: 0.5, dampingFraction: 0.86)
        }

        /// 状态胶囊从菜单键后面出来、退回去（画板「我方状态胶囊 · 整屏效果」）。减弱动态效果时只淡入淡出。
        static func noticeReveal(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.34, dampingFraction: 0.85)
        }

        /// 胶囊从圆拉开、收成圆。
        static func noticeStretch(_ reduceMotion: Bool, opens: Bool) -> Animation {
            if reduceMotion { return .linear(duration: 0.01) }
            return opens ? .spring(response: 0.46, dampingFraction: 0.8) : .spring(response: 0.4, dampingFraction: 0.95)
        }

        /// 换了一种提示，长短接着变。
        static func noticeResize(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .linear(duration: 0.01) : .spring(response: 0.42, dampingFraction: 0.9)
        }

        static func noticePress(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .linear(duration: 0.01) : .spring(response: 0.22, dampingFraction: 0.75)
        }

        static func swap(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .linear(duration: 0.01) : .timingCurve(0.22, 1, 0.36, 1, duration: 0.45)
        }

        static func letter(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .linear(duration: 0.01) : .timingCurve(0.22, 1, 0.36, 1, duration: 0.3)
        }

        /// 展开、收起、换一边时，转盘转到那一侧的语言。
        static func turn(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .linear(duration: 0.01) : .timingCurve(0.22, 1, 0.36, 1, duration: 0.45)
        }

        /// 面对面字幕的对齐、放大、刻度归位：同一条曲线，时长看是怎么触发的。
        static func settle(_ reduceMotion: Bool, _ duration: Double) -> Animation {
            reduceMotion ? .linear(duration: 0.01) : .timingCurve(0.22, 1, 0.36, 1, duration: duration)
        }
    }

    /// 玻璃边（466:31136 菜单键量出来的）：大约 0.75pt，左上最亮，右下还有一圈淡的反光。
    /// 角度从 3 点钟顺时针，和取样一致。菜单键和顶栏状态胶囊共用。
    static let glassEdgeStops: [Gradient.Stop] = [
        .init(color: SwiftUI.Color.white.opacity(0.24), location: 0.00),
        .init(color: SwiftUI.Color.white.opacity(0.39), location: 0.125),
        .init(color: SwiftUI.Color.white.opacity(0.24), location: 0.25),
        .init(color: SwiftUI.Color.white.opacity(0.02), location: 0.38),
        .init(color: SwiftUI.Color.white.opacity(0.22), location: 0.50),
        .init(color: SwiftUI.Color.white.opacity(0.55), location: 0.62),
        .init(color: SwiftUI.Color.white.opacity(0.50), location: 0.70),
        .init(color: SwiftUI.Color.white.opacity(0.22), location: 0.78),
        .init(color: SwiftUI.Color.white.opacity(0.06), location: 0.90),
        .init(color: SwiftUI.Color.white.opacity(0.24), location: 1.00),
    ]

    static var glassEdge: AngularGradient {
        AngularGradient(stops: glassEdgeStops, center: .center, startAngle: .degrees(0), endAngle: .degrees(360))
    }

    /// 原型是 532 宽，393 pt 的 iPhone 上统一乘这个系数还原到 pt。
    static let scale: CGFloat = 393.0 / 532.0
    /// 页面左右边距 22 → pt。
    static let margin: CGFloat = 22 * scale
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

extension View {
    /// 液态玻璃：iOS 26 用系统 glassEffect，旧系统退回到半透明材质。
    @ViewBuilder
    func ltGlass<S: Shape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
        #endif
    }
}

/// 按下缩到 0.96，曲线见 `LT.Motion.press`。
struct LTPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(LT.Motion.press(reduceMotion), value: configuration.isPressed)
    }
}

/// 圆形玻璃按键（菜单键、返回键等），设计稿 52 → 38 pt。
struct GlassCircleButton: View {
    let systemImage: String
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(LT.Color.text)
                .frame(width: 44, height: 44)
                .ltGlass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

import SwiftUI
import LiveTransCore

/// 状态胶囊的图标（画板「我方状态胶囊 · 状态规范」）。24 画板，线宽 2，画成 20；多数取自 Lucide（ISC），弧线换成三次贝塞尔。
extension CapsuleNotice.Tone {
    /// 绿、黄、红是深色模式的系统色，和说话键的蓝边同一套（2026-12-25 Ralph 定）。
    var color: Color {
        switch self {
        case .success: LT.Color.success
        case .neutral: LT.Color.icon
        case .warning: LT.Color.warning
        case .danger: LT.Color.danger
        }
    }
}

struct CapsuleIcon: View {
    let icon: CapsuleNotice.Icon
    let color: Color

    var body: some View {
        switch icon {
        case .micOff: FigmaIcon.micOff(color: color)
        case .wifiOff: FigmaIcon.wifiOff(color: color)
        case .alert: FigmaIcon.circleAlert(color: color)
        default:
            FigmaIcon.Stroke(draws: draws, viewBox: CGSize(width: 24, height: 24), stroke: 2, color: color)
        }
    }

    private var draws: [String] {
        switch icon {
        case .check: ["M5 12.6L9.8 17.4L19 7.4"]
        case .clock: [Self.circle, "M12 6.5L12 12L15.6 14"]
        case .power: [
            "M12 2.5L12 11.5",
            "M18.4 6.6C21.89 10.13 21.86 15.81 18.35 19.3C14.84 22.8 9.16 22.8 5.65 19.3C2.14 15.81 2.11 10.13 5.6 6.6",
        ]
        case .cloudOff: [
            "M2 2L22 22",
            "M5.78 5.78C2.91 7.26 1.43 10.52 2.19 13.66C2.95 16.8 5.77 19 9 19L17.5 19C17.94 19 18.38 18.94 18.8 18.81",
            "M21.53 16.5C22.22 15.11 22.14 13.45 21.32 12.13C20.5 10.81 19.06 10 17.5 10L15.71 10C14.93 7.38 12.7 5.46 10 5.07",
        ]
        case .hourglass: [
            "M5 22L19 22",
            "M5 2L19 2",
            "M17 22L17 17.83C17 17.3 16.79 16.79 16.41 16.41L12 12L7.59 16.41C7.21 16.79 7 17.3 7 17.83L7 22",
            "M7 2L7 6.17C7 6.7 7.21 7.21 7.59 7.59L12 12L16.41 7.59C16.79 7.21 17 6.7 17 6.17L17 2",
        ]
        case .phone: [
            "M7 2L17 2C18.1 2 19 2.9 19 4L19 20C19 21.1 18.1 22 17 22L7 22C5.9 22 5 21.1 5 20L5 4C5 2.9 5.9 2 7 2Z",
            "M12 18L12.01 18",
        ]
        case .stop: [Self.circle, "M9.2 9.2L14.8 9.2L14.8 14.8L9.2 14.8Z"]
        case .key: [
            "M21 2L11.4 11.6",
            "M15.5 7.5L18.5 10.5L22 7L19 4",
            "M13 15.5C13 18.54 10.54 21 7.5 21C4.46 21 2 18.54 2 15.5C2 12.46 4.46 10 7.5 10C10.54 10 13 12.46 13 15.5",
        ]
        case .userOff: [
            "M16 21L16 19C16 16.79 14.21 15 12 15L6 15C3.79 15 2 16.79 2 19L2 21",
            "M13 7C13 9.21 11.21 11 9 11C6.79 11 5 9.21 5 7C5 4.79 6.79 3 9 3C11.21 3 13 4.79 13 7",
            "M17 8L22 13",
            "M22 8L17 13",
        ]
        case .recordingCut: [
            "M3 10L3 14",
            "M7.5 6L7.5 18",
            "M12 3L12 21",
            "M16.5 6L16.5 9",
            "M16 15L21 20",
            "M21 15L16 20",
        ]
        case .textCut: [
            "M15 2L6 2C4.9 2 4 2.9 4 4L4 20C4 21.1 4.9 22 6 22L18 22C19.1 22 20 21.1 20 20L20 7Z",
            "M14 2L14 6C14 7.1 14.9 8 16 8L20 8",
            "M14.5 12.5L9.5 17.5",
            "M9.5 12.5L14.5 17.5",
        ]
        case .cloudFull: [
            "M17.5 19L9 19C5.77 19 2.95 16.8 2.19 13.66C1.43 10.52 2.91 7.26 5.78 5.78C7.08 5.11 8.55 4.86 10 5.07C12.7 5.46 14.93 7.38 15.71 10L17.5 10C19.99 10 22 12.01 22 14.5C22 16.99 19.99 19 17.5 19Z",
            "M10.5 9.5L10.5 12.6",
            "M10.5 15.6L10.51 15.6",
        ]
        case .planEnding: Self.calendar + ["M12 13.2L12 15.6", "M12 18.4L12.01 18.4"]
        case .planEnded: Self.calendar + ["M14 14L10 18", "M10 14L14 18"]
        case .micOff, .wifiOff, .alert, .spinner, .usage: []
        }
    }

    private static let calendar = [
        "M5 4L19 4C20.1 4 21 4.9 21 6L21 20C21 21.1 20.1 22 19 22L5 22C3.9 22 3 21.1 3 20L3 6C3 4.9 3.9 4 5 4Z",
        "M3 10L21 10",
        "M8 2L8 6",
        "M16 2L16 6",
    ]

    private static let circle = "M22 12C22 17.52 17.52 22 12 22C6.48 22 2 17.52 2 12C2 6.48 6.48 2 12 2C17.52 2 22 6.48 22 12Z"
}

/// 正在连接：一小段弧在转，1.1 秒一圈。
struct CapsuleSpinner: View {
    var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let width = size * 2.6 / 36
        let inset = size * 4 / 36
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
            let turn = reduceMotion ? 4.0 : 1.1
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: turn) / turn
            ZStack {
                Circle().inset(by: inset).stroke(LT.Color.text.opacity(0.16), lineWidth: width)
                Circle().inset(by: inset).trim(from: 0, to: 0.295)
                    .stroke(LT.Color.icon, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(phase * 360))
            }
        }
        .frame(width: size, height: size)
    }
}

/// 用量圈：外圈是用了多少，中间只放数字，不带百分号。收成圆时圈就是胶囊的边。
struct UsageMeter: View {
    var percent: Int
    var color: Color
    var size: CGFloat

    var body: some View {
        let width = size * 3.5 / 44
        ZStack {
            Circle().inset(by: width / 2).stroke(LT.Color.text.opacity(0.14), lineWidth: width)
            Circle().inset(by: width / 2)
                .trim(from: 0, to: min(1, max(0, CGFloat(percent) / 100)))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: percent >= 100 ? .butt : .round))
                .rotationEffect(.degrees(-90))
            Text(String(percent))
                .font(LTFont.soraFixed(percent >= 100 ? 13.5 : 16, .semibold))
                .tracking(-0.5)
                .foregroundStyle(LT.Color.text)
                .fixedSize()
                // 展开时整圈缩到 36，数字跟着缩。
                .scaleEffect(min(1, max(0.84, 0.84 + (size - 36) / 8 * 0.16)))
        }
        .frame(width: size, height: size)
    }
}

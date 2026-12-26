import SwiftUI
import LiveTransCore

/// 顶栏状态胶囊（Figma 组件 `7:138`，画板 `21:5985` 翻译中未录音 / `21:6108` 录音中 / `21:6237` 已暂停）。
///
/// 尺寸是 393 原生值，不再乘 393/532。高度和左边菜单键一致：44（2026-12-22 Ralph 定；
/// Figma 组件还是 52，菜单键 12-16 从 52 改 44 时漏了胶囊）。文字字号不变，内边距和尾部按钮跟着收。
/// 宽度由内容决定：左 16 + 信息组 + 间距 12 + 尾部按钮 + 右 4。
/// 计时用 Sora Regular 17 的比例数字，所以宽度随数字变：03:12 / 05:21 → 190，12:48 → 259（已暂停）。
/// 只有静态样式，没有「顶部状态岛伸缩」动效（那条动效 Figma 里没有参数）。
struct StatusCapsule: View {
    typealias Kind = SessionStatus.Capsule

    var state: Kind
    /// 计时文字，例如 `03:12`。
    var timer: String
    /// 录音中：橙色停止键。
    var onStopRecording: () -> Void = {}
    /// 已暂停：白色「结束并保存」。
    var onEndAndSave: () -> Void = {}
    /// 翻译中未录音：深灰「开始录音」键。
    var onStartRecording: () -> Void = {}

    private enum L {
        static let height = ArchiveTopBarMetrics.key
        static let leading: CGFloat = 16
        static let spacing: CGFloat = 12
        static let infoSpacing: CGFloat = 10
        static let infoHeight: CGFloat = 26
        static let dot: CGFloat = 8
        /// 中文状态文字上移 1/3pt（3× 屏上正好 1 像素）。
        static let hanTextLift: CGFloat = -1.0 / 3.0
        /// 上下各留 4，和右边距一样。
        static let roundKey: CGFloat = 36
        /// 圆键画 36，可点区域向外补到 44。
        static let tapOutset: CGFloat = 4
        static let stopSquare: CGFloat = 12
        static let stopRadius: CGFloat = 3
        static let icon: CGFloat = 20
        /// 上下各留 4，和右边距一样，和 `NoticeCapsule` 的白键同高（2026-12-25 Ralph 定）。
        static let pillHeight: CGFloat = 36
        static let pillPadding: CGFloat = 16
        static let pillTapOutset: CGFloat = 4
        /// Figma 投影 0 4 16 rgba(0,0,0,0.30)。SwiftUI 的 radius 约等于模糊的一半。
        static let shadowRadius: CGFloat = 8
        static let shadowY: CGFloat = 4
        static let edgeWidth: CGFloat = 0.75
    }

    /// 英文文案和英文字体 Figma 只给了「Translating」（Sora SemiBold 16，393 隐藏图层 477:3257）。
    /// Recording / Paused / End & save 是我们补的，**待设计确认**。
    private var english: Bool { DialLanguage.prefersEnglish }

    private var label: String {
        switch state {
        case .recording: english ? "Recording" : "录音中"
        case .paused: english ? "Paused" : "已暂停"
        case .translating: english ? "Translating" : "翻译中"
        }
    }

    /// 录音中是白点，翻译中和已暂停是灰点（以节点为准；组件说明写的「橙点」和节点不符）。
    private var dotColor: SwiftUI.Color {
        state == .recording ? LT.Color.text : LT.Color.icon
    }

    var body: some View {
        HStack(spacing: L.spacing) {
            HStack(spacing: L.infoSpacing) {
                Circle()
                    .fill(dotColor)
                    .frame(width: L.dot, height: L.dot)
                Text(label)
                    .font(english ? LTFont.sora(16, .semibold) : LTFont.han(16, .bold))
                    .foregroundStyle(LT.Color.text)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityIdentifier("capsule.state")
                    .figmaTextBox()
                    // 中文状态文字比 Figma 低 0.33pt（3× 量尺：录音中顶边 104.33 对 104.0，翻译中 104.67 对 104.0）。
                    // 只挪绘制位置，不改布局，胶囊宽高不变；英文 Sora 已对齐，不动。
                    .offset(y: english ? 0 : L.hanTextLift)
                Text(timer)
                    .font(LTFont.sora(17))
                    .foregroundStyle(LT.Color.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityIdentifier("capsule.timer")
                    .figmaTextBox()
            }
            .frame(height: L.infoHeight)
            trailing
        }
        .padding(.leading, L.leading)
        .padding(.trailing, L.tapOutset)
        .frame(height: L.height)
        .background(Capsule().fill(LT.Color.glassTint))
        .overlay { Capsule().strokeBorder(LT.glassEdge, lineWidth: L.edgeWidth) }
        .shadow(color: .black.opacity(0.30), radius: L.shadowRadius, y: L.shadowY)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capsule")
    }

    @ViewBuilder private var trailing: some View {
        switch state {
        case .recording:
            Button(action: onStopRecording) {
                ZStack {
                    Circle().fill(LT.Color.accent)
                    RoundedRectangle(cornerRadius: L.stopRadius, style: .continuous)
                        .fill(LT.Color.onLight)
                        .frame(width: L.stopSquare, height: L.stopSquare)
                }
                .frame(width: L.roundKey, height: L.roundKey)
                .contentShape(Circle().inset(by: -L.tapOutset))
            }
            .buttonStyle(LTPressStyle())
            .accessibilityIdentifier("capsule.stopRecording")
            .accessibilityLabel(english ? "Stop recording" : "停止录音")
        case .paused:
            Button(action: onEndAndSave) {
                Text(english ? "End & save" : "结束并保存")
                    // 英文字体 Figma 没给，按状态文字的做法用 Sora SemiBold，待设计确认。
                    .font(english ? LTFont.sora(15, .semibold) : LTFont.han(15, .bold))
                    .foregroundStyle(LT.Color.onLight)
                    .lineLimit(1)
                    .fixedSize()
                    .figmaTextBox()
                    .padding(.horizontal, L.pillPadding)
                    .frame(height: L.pillHeight)
                    .background(Capsule().fill(LT.Color.primaryButton))
                    .contentShape(Capsule().inset(by: -L.pillTapOutset))
            }
            .buttonStyle(LTPressStyle())
            .accessibilityIdentifier("capsule.endAndSave")
        case .translating:
            Button(action: onStartRecording) {
                FigmaIcon.circleDot(color: LT.Color.icon)
                    .frame(width: L.icon, height: L.icon)
                    .frame(width: L.roundKey, height: L.roundKey)
                    .background(Circle().fill(LT.Color.raised))
                    .contentShape(Circle().inset(by: -L.tapOutset))
            }
            .buttonStyle(LTPressStyle())
            .accessibilityIdentifier("capsule.startRecording")
            .accessibilityLabel(english ? "Start recording" : "开始录音")
        }
    }
}

/// 截图入口用的固定胶囊（计时取 Figma 画板上的示例值）。
struct StatusCapsulePreview: Equatable {
    var state: StatusCapsule.Kind
    var timer: String

    static let recording = StatusCapsulePreview(state: .recording, timer: "03:12")
    static let paused = StatusCapsulePreview(state: .paused, timer: "12:48")
    static let translating = StatusCapsulePreview(state: .translating, timer: "05:21")
}

/// Figma 自动宽度的文字框把宽度向上取整到整 pt（实测：Sora 17 的 03:12 字宽 45.17 → 框 46，
/// 12:48 43.84 → 44，05:21 45.32 → 46；EN 的 Translating 92.11 → 93，胶囊 248）。
/// 胶囊是按这些整数框排出来的，所以这里也取整（高 52 时和 Figma 的 203 / 273 / 248 对得上）。文字靠左，多出来的在右边。
private struct FigmaTextBox: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let size = text.sizeThatFits(.unspecified)
        // 减一点点再取整，免得 48.0000001 这种浮点误差变成 49。
        return CGSize(width: (size.width - 0.01).rounded(.up), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let text = subviews.first else { return }
        let size = text.sizeThatFits(.unspecified)
        text.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(size))
    }
}

private extension View {
    func figmaTextBox() -> some View {
        FigmaTextBox { self }
    }
}

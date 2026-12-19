import SwiftUI
import LiveTransCore

/// 面对面翻译中：上下分屏（Figma 21:15858，532 稿，坐标已按 `x × 0.738722`、`y × 0.738722 − 4.626` 换到 393）。
///
/// - 上半给对面的人看，整块转 180°（21:15859）。离分隔线最近的是最新一句（Sora SemiBold 30 → 22.16，白），
///   往外是更早的（Sora SemiBold 17 → 12.56，`#898781`，越早越淡）。
/// - 下半给拿手机的人看（21:15892），同样最新的一句贴着分隔线，Noto Sans SC Bold 17 → 12.56。
/// - 每半只显示这一方的语言：自己说的显示原文，对方说的显示译文（和安卓端 `FaceToFaceScreen.kt` 一样）。
/// - 轮流说话（2026-12-16 Ralph 定）：底部原来的存档键换成我方话筒（在 `FaceToFaceBar`），
///   右上角加对方话筒，跟着对方那半屏倒置。点一下自己的话筒开始这一方，另一方正在说就先结束它；再点一下停止。
///   正在说的一方：话筒橙色光圈、图标变橙，这一半出现橙色输入光标（21:15891）。
/// - 历史刻度条（21:15868 / 21:15899）还没做，和单向翻译中一起做。
struct FaceToFaceSplitView: View {
    typealias Side = SubtitleTranscript.Side
    typealias Line = SubtitleTranscript.Line

    var lines: [Line]
    /// 正在收音的一方；没人在说是 nil。
    var talking: Side?
    /// 对话还在进行（录音键是停止）时才有两个话筒。结束后字幕留着，话筒收起。
    var showsKeys: Bool
    var sx: CGFloat
    var sy: CGFloat
    var onTalk: (Side) -> Void

    private enum L {
        static let halfHeight: CGFloat = 386.2
        static let textLeading: CGFloat = 32.5
        static let textWidth: CGFloat = 328
        static let dividerY: CGFloat = 386.2
        static let lineSize: CGFloat = 12.56
        static let tracking: CGFloat = 0.148
        // 上半（倒置后从分隔线往外量）
        static let farCursorTop: CGFloat = 14
        static let farCurrentTop: CGFloat = 50.2
        static let currentSize: CGFloat = 22.16
        static let currentToHistory: CGFloat = 14
        static let historyGap: CGFloat = 16.25
        /// 对方话筒占倒置坐标 236 往外，内容到这里为止，最后 40 渐隐。
        static let farContentHeight: CGFloat = 236
        // 下半
        static let nearCursorTop: CGFloat = 425.3
        static let nearListTop: CGFloat = 463
        static let nearGap: CGFloat = 15.5
        /// 「边缘淡出 · 底部」32:14017：553.9 开始淡，627.8 淡完。
        static let nearFadeStart: CGFloat = 553.9
        static let nearListBottom: CGFloat = 627.8
        static let cursorWidth: CGFloat = 1.477
        static let cursorHeight: CGFloat = 22.16
        /// 对方话筒：底栏我方话筒转 180° 的镜像（中心 y 111），x 和底部右键对齐。
        /// 菜单键 2026-12-16 挪到 y 82 后不跟着上移：65pt 的键放到 82 会顶到状态栏。
        static let farKey = CGPoint(x: 343.51, y: 111)
    }

    /// 下半每行的颜色和不透明度（21:15893–21:15898）。
    private static let nearStyles: [(Color, Double)] = [
        (LT.Color.archiveSecondary, 1), (LT.Color.archiveSecondary, 1), (LT.Color.archiveSecondary, 0.9),
        (LT.Color.secondary, 0.9), (LT.Color.chevron, 0.7), (LT.Color.chevron, 0.35),
    ]
    /// 上半历史的不透明度（21:15862 起，`#898781`）。
    private static let farOpacities: [Double] = [1, 0.9, 0.8, 0.7, 0.55, 0.4]

    /// 这一方看到的句子，最新的在前。
    static func texts(_ lines: [Line], for side: Side) -> [String] {
        lines.reversed().compactMap { line in
            let text = line.side == side ? line.source : line.translation
            return text.isEmpty ? nil : text
        }
    }

    var body: some View {
        let w = 393 * sx
        ZStack(alignment: .topLeading) {
            farHalf
                .frame(width: w, height: L.halfHeight * sy, alignment: .topLeading)
                .rotationEffect(.degrees(180))
            LT.Color.hairline
                .frame(width: L.textWidth * sx, height: max(1, 0.74 * sy))
                .offset(x: L.textLeading * sx, y: L.dividerY * sy)
            nearHalf
            if showsKeys {
                FaceToFaceMicKey(side: .far, talking: talking == .far, unit: sx) { onTalk(.far) }
                    .rotationEffect(.degrees(180))
                    .position(x: L.farKey.x * sx, y: L.farKey.y * sy)
            }
        }
        .frame(width: w, height: 852 * sy, alignment: .topLeading)
    }

    // MARK: - 上半（对方，倒置）

    private var farHalf: some View {
        let texts = Self.texts(lines, for: .far)
        return ZStack(alignment: .topLeading) {
            if talking == .far {
                cursor.offset(x: (L.textLeading + 1.5) * sx, y: L.farCursorTop * sy)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let current = texts.first {
                    Text(current)
                        .font(LTFont.sora(L.currentSize * sx, .semibold))
                        .foregroundStyle(LT.Color.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("f2f.far.current")
                }
                VStack(alignment: .leading, spacing: L.historyGap * sy) {
                    ForEach(Array(texts.dropFirst().prefix(Self.farOpacities.count).enumerated()), id: \.offset) { index, text in
                        Text(text)
                            .font(LTFont.sora(L.lineSize * sx, .semibold))
                            .tracking(L.tracking * sx)
                            .foregroundStyle(LT.Color.chevron)
                            .opacity(Self.farOpacities[index])
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, L.currentToHistory * sy)
            }
            .frame(width: L.textWidth * sx, alignment: .leading)
            .padding(.leading, L.textLeading * sx)
            .padding(.top, L.farCurrentTop * sy)
            .frame(width: 393 * sx, height: L.farContentHeight * sy, alignment: .topLeading)
            .clipped()
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("对方看的一半（倒置）")
    }

    // MARK: - 下半（我方）

    private var nearHalf: some View {
        let texts = Self.texts(lines, for: .near)
        let height = (L.nearListBottom - L.nearListTop) * sy
        let fade = (L.nearFadeStart - L.nearListTop) / (L.nearListBottom - L.nearListTop)
        return ZStack(alignment: .topLeading) {
            if talking == .near {
                cursor.offset(x: (L.textLeading + 1.5) * sx, y: L.nearCursorTop * sy)
            }
            VStack(alignment: .leading, spacing: L.nearGap * sy) {
                ForEach(Array(texts.prefix(Self.nearStyles.count).enumerated()), id: \.offset) { index, text in
                    let style = Self.nearStyles[index]
                    Text(text)
                        .font(LTFont.han(L.lineSize * sx, .bold))
                        .tracking(L.tracking * sx)
                        .foregroundStyle(style.0)
                        .opacity(style.1)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: L.textWidth * sx, height: height, alignment: .topLeading)
            .clipped()
            .mask {
                LinearGradient(stops: [.init(color: .black, location: fade), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .offset(x: L.textLeading * sx, y: L.nearListTop * sy)
            .allowsHitTesting(false)
        }
    }

    private var cursor: some View {
        LT.Color.accent
            .frame(width: L.cursorWidth * sx, height: L.cursorHeight * sy)
            .accessibilityHidden(true)
    }
}

/// 面对面的话筒键：井 65.008 `#2A2A29`，Lucide 话筒 19.207。正在说：图标橙、外圈 2.95 橙色光圈
/// （532 稿草案里是 4，Claude 画板「面对面 · 轮流说话」）。我方在底栏右键位（`FaceToFaceBar`），对方在右上角倒置。
struct FaceToFaceMicKey: View {
    var side: SubtitleTranscript.Side
    var talking: Bool
    var unit: CGFloat
    var action: () -> Void

    var body: some View {
        let u = unit
        let ring = 2.95 * u
        Button(action: action) {
            ZStack {
                Circle().fill(LT.Color.pressed)
                FigmaIcon.mic(color: talking ? LT.Color.accent : LT.Color.icon)
                    .frame(width: 19.207 * u, height: 19.207 * u)
            }
            .frame(width: FaceToFaceLayout.keyDiameter * u, height: FaceToFaceLayout.keyDiameter * u)
            .overlay {
                if talking {
                    Circle().inset(by: -ring / 2).stroke(LT.Color.accent, lineWidth: ring)
                }
            }
            .contentShape(Circle())
        }
        .buttonStyle(LTPressStyle())
        .accessibilityIdentifier(side == .near ? "f2f.mic.near" : "f2f.mic.far")
        .accessibilityLabel(side == .near ? "我方话筒" : "对方话筒")
        .accessibilityValue(talking ? "正在说" : "点一下开始说")
        .accessibilityAddTraits(talking ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}

import SwiftUI
import LiveTransCore

/// 两半都从中线往外排，最新一句在最前。上半给对方看，整体旋转 180°。
struct FaceToFaceSplitView: View {
    typealias Side = SubtitleTranscript.Side
    typealias Line = SubtitleTranscript.Line

    let lines: [Line]
    let talking: Side?
    let near: DialLanguage
    let far: DialLanguage
    let sx: CGFloat
    let sy: CGFloat

    private enum L {
        static let dividerY: CGFloat = 386.2
        static let textWidth: CGFloat = 328
        static let cursorTop: CGFloat = 14
        static let textTop: CGFloat = 50.2
        static let currentSize: CGFloat = 22.16
        static let lineSize: CGFloat = 12.56
        static let historyGap: CGFloat = 16.25
        // 预留顶部话筒和底部语言选择区，文字在边缘渐隐。
        static let contentHeight: CGFloat = 236
        static let fadeHeight: CGFloat = 40
    }

    /// 每一方只看自己的语言，自己说的显示原文，对方说的显示译文。
    static func texts(_ lines: [Line], for side: Side) -> [(id: UUID, text: String)] {
        lines.reversed().compactMap { line in
            let text = line.side == side ? line.source : line.translation
            return text.isEmpty ? nil : (line.id, text)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            half(.far, language: far)
                .rotationEffect(.degrees(180))
                .frame(height: L.dividerY * sy, alignment: .bottom)
            LT.Color.hairline
                .frame(width: L.textWidth * sx, height: max(1, 0.74 * sy))
            half(.near, language: near)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func half(_ side: Side, language: DialLanguage) -> some View {
        let texts = Self.texts(lines, for: side)
        let height = L.contentHeight - L.textTop
        return ZStack(alignment: .topLeading) {
            if talking == side {
                LT.Color.accent
                    .frame(width: 1.477 * sx, height: L.currentSize * sy)
                    .offset(x: 1.5 * sx, y: L.cursorTop * sy)
                    .accessibilityHidden(true)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: L.historyGap * sy) {
                    if let current = texts.first {
                        Text(current.text)
                            .font(LTFont.subtitle(L.currentSize, for: language))
                            .foregroundStyle(LT.Color.title)
                            .accessibilityIdentifier(side == .near ? "f2f.near.current" : "f2f.far.current")
                    }
                    ForEach(texts.dropFirst(), id: \.id) { line in
                        Text(line.text)
                            .font(LTFont.subtitle(L.lineSize, for: language))
                            .foregroundStyle(LT.Color.archiveSecondary)
                    }
                }
                .padding(.bottom, L.fadeHeight * sy)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: L.textWidth * sx, height: height * sy)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 1 - L.fadeHeight / height),
                                       .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .padding(.top, L.textTop * sy)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(side == .near ? "我方看的一半" : "对方看的一半（倒置）")
    }
}

/// 面对面的话筒键。正在说的一方显示橙色光圈。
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

import SwiftUI
import LiveTransCore

/// 同一轮的原文和译文共用一个气泡，按说话方向左右排列。
struct FaceToFaceConversationView: View {
    let lines: [SubtitleTranscript.Line]
    let near: DialLanguage
    let far: DialLanguage

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(lines) { line in
                        bubble(line)
                            .frame(maxWidth: .infinity, alignment: line.side == .near ? .leading : .trailing)
                            .id(line.id)
                    }
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
            .onChange(of: lines.last, initial: true) { _, latest in
                if let latest { proxy.scrollTo(latest.id, anchor: .bottom) }
            }
        }
    }

    private func bubble(_ line: SubtitleTranscript.Line) -> some View {
        let isNear = line.side == .near
        let source = isNear ? near : far
        let target = isNear ? far : near
        return VStack(alignment: .leading, spacing: 8) {
            Text(line.source.isEmpty ? "…" : line.source)
                .font(LTFont.subtitle(20, for: source))
                .foregroundStyle(LT.Color.text)
            Divider()
            Text(line.translation.isEmpty ? "…" : line.translation)
                .font(LTFont.subtitle(20, for: target))
                .foregroundStyle(LT.Color.accentLight)
        }
        .padding(12)
        .background(LT.Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(isNear ? "我方" : "对方")，原文：\(line.source)，译文：\(line.translation)")
        .accessibilityIdentifier(isNear ? "f2f.bubble.near" : "f2f.bubble.far")
        .padding(isNear ? .trailing : .leading, 52)
    }
}

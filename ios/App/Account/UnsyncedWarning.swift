import SwiftUI
import LiveTransCore

/// 「部分内容尚未同步」：退出登录会丢掉文字时先说清楚（画板第 25 条；文字 2026-12-27 Ralph 嫌口语，改过）。
/// 系统弹窗的「取消」做不成白底黑字（底色能换，字色换不了，白底上看不见），所以自己画。
struct UnsyncedWarning: View {
    let unsynced: HistoryStore.Unsynced
    /// 弹窗淡出以后才调用；`true` 是仍然退出。
    let onClose: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var titleFocused: Bool
    @State private var shown = false
    @State private var closing = false

    var body: some View {
        GeometryReader { proxy in
            let u = proxy.size.width / 393
            ZStack {
                LT.Color.scrim.opacity(0.55)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                card(u)
                    .scaleEffect(shown || reduceMotion ? 1 : 0.94)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .opacity(shown ? 1 : 0)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(.timingCurve(0.32, 0.72, 0, 1, duration: 0.26)) { shown = true }
            titleFocused = true
        }
    }

    private func card(_ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("部分内容尚未同步")
                .font(LTFont.han(17 * u, .bold, relativeTo: .headline))
                .foregroundStyle(LT.Color.text)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
                .padding(.horizontal, 8 * u)
            message(u)
                .font(LTFont.han(15 * u, relativeTo: .subheadline))
                .lineSpacing(0.3 * u)
                .foregroundStyle(LT.Color.icon)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6 * u)
                .padding(.horizontal, 8 * u)
            HStack(spacing: 10 * u) {
                key("取消", ink: LT.Color.onLight, fill: LT.Color.primaryButton, u) { close(leaving: false) }
                key("仍然退出", ink: LT.Color.danger, fill: Color(hex: 0x3A3A39), u) { close(leaving: true) }
            }
            .padding(.top, 20 * u)
        }
        .padding(EdgeInsets(top: 22 * u, leading: 16 * u, bottom: 16 * u, trailing: 16 * u))
        .frame(width: 301 * u)
        .background(LT.Color.pressed, in: RoundedRectangle(cornerRadius: 34 * u, style: .continuous))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("signout.unsynced")
        .accessibilityAction(.escape) { close(leaving: false) }
    }

    private func message(_ u: CGFloat) -> Text {
        Text("有 ") + Text("\(unsynced.turns)").font(LTFont.sora(15 * u))
            + Text(" 句翻译尚未同步到云端。退出登录后，这些内容\(unsynced.hasRecordings ? "和本机录音" : "")将被永久删除。")
    }

    private func key(_ title: String, ink: Color, fill: Color, _ u: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(LTFont.han(17 * u, .medium, relativeTo: .body))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity)
                .frame(height: 48 * u)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func close(leaving: Bool) {
        guard !closing else { return }
        closing = true
        withAnimation(.easeOut(duration: 0.18)) { shown = false } completion: { onClose(leaving) }
    }
}

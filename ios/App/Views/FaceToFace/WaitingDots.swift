import SwiftUI

/// 这一句还没有文字时先占位：三个点依次变亮。减弱动态效果时不动。
struct WaitingDots: View {
    var unit: CGFloat = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 6 * unit) {
                ForEach(0..<3, id: \.self) { index in
                    Circle().fill(LT.Color.icon)
                        .frame(width: 6 * unit, height: 6 * unit)
                        .opacity(reduceMotion ? 0.6 : Self.opacity(at: time - Double(index) * 0.16))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在听")
    }

    /// 1.1 秒一轮：前 0.35 变亮，到 0.7 变暗，其余时间停在 25%。
    private static func opacity(at time: TimeInterval) -> Double {
        let phase = time.truncatingRemainder(dividingBy: 1.1) / 1.1
        let rise = max(0, 1 - abs(phase - 0.35) / 0.35)
        return 0.25 + 0.75 * rise
    }
}

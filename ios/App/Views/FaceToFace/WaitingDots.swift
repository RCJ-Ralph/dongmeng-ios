import SwiftUI

/// 这一句还没有文字时先占位：三个点依次变亮。减弱动态效果时不动。
struct WaitingDots: View {
    var unit: CGFloat = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6 * unit) {
            ForEach(0..<3, id: \.self) { index in
                SystemSpot {
                    LoopDot(color: LT.Color.icon, loops: reduceMotion ? [] : [Self.loop(index)])
                        .opacity(reduceMotion ? 0.6 : 1)
                }
                .frame(width: 6 * unit, height: 6 * unit)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在听")
    }

    /// 1.1 秒一轮：前 0.35 变亮，到 0.7 变暗，其余时间停在 25%。后一个点晚 0.16 秒。
    private static func loop(_ index: Int) -> Loop {
        Loop(path: .opacity, values: Loop.samples(20) { 0.25 + 0.75 * max(0, 1 - abs($0 - 0.35) / 0.35) }, period: 1.1,
             start: Date(timeIntervalSinceReferenceDate: Double(index) * 0.16))
    }
}

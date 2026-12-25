import SwiftUI
import LiveTransCore

/// 按住说话时话筒的蓝边。最后 5 秒从正上方往两边收短，开始收的时候轻轻震一下；
/// 收完就自动松开（2026-12-25 Ralph 定）。这一句开始收音时出现，松开就移除，所以从出现起计时。
struct TalkLight: View {
    /// 1pt 画板长度在屏幕上的长度。
    var unit: CGFloat = 1

    @State private var endingSince: Date?

    var body: some View {
        // 用 ZStack 不用 Group：换分支时计时和震动要留在同一个视图上。
        ZStack {
            if let endingSince {
                // 减弱动态效果时也收短：这是在报剩余时间，不是装饰。
                TimelineView(.animation) { context in
                    edge(gone: TalkTurn.gone(after: context.date.timeIntervalSince(endingSince)))
                }
            } else {
                edge(gone: 0)
            }
        }
        .allowsHitTesting(false)
        .sensoryFeedback(.impact(weight: .light), trigger: endingSince != nil)
        .task {
            guard (try? await Task.sleep(for: .seconds(TalkTurn.limit - TalkTurn.warning))) != nil else { return }
            endingSince = .now
        }
    }

    /// 粗细和光晕跟录音键的 `EdgeLight` 一样。
    private func edge(gone: Double) -> some View {
        let line = TalkArc(gone: gone, inset: 1.25 * unit)
            .stroke(LT.Color.talk, style: StrokeStyle(lineWidth: 2.5 * unit, lineCap: .round))
        return ZStack {
            line.blur(radius: 3.4 * unit).opacity(0.7)
            line
        }
    }
}

/// 话筒键上的蓝边：说话时淡入，松开淡出。
struct TalkEdge: View {
    let isTalking: Bool
    var unit: CGFloat = 1

    var body: some View {
        ZStack {
            if isTalking {
                TalkLight(unit: unit).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: isTalking)
    }
}

/// 从正上方起画一圈胶囊（宽高相等时是圆），两头同时往正下方收。
private struct TalkArc: Shape {
    var gone: Double
    var inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let radius = r.height / 2
        var path = Path()
        path.move(to: CGPoint(x: r.midX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
        path.addArc(center: CGPoint(x: r.maxX - radius, y: r.midY), radius: radius,
                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: r.minX + radius, y: r.maxY))
        path.addArc(center: CGPoint(x: r.minX + radius, y: r.midY), radius: radius,
                    startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return gone > 0 ? path.trimmedPath(from: gone / 2, to: 1 - gone / 2) : path
    }
}

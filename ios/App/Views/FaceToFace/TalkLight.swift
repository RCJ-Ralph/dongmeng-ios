import SwiftUI
import LiveTransCore

/// 说话时话筒的蓝边。锁住以后 30 秒没人说话，就从正上方往两边慢慢收短，收完就结束；
/// 途中又有人说话，恢复整圈（2026-12-26 Ralph 定）。收短时不震，真正结束那一下才震，在 `MainView`（2026-12-28 Ralph 定）。
struct TalkLight: View {
    var isEnding = false
    /// 1pt 画板长度在屏幕上的长度。
    var unit: CGFloat = 1
    @Environment(\.talkEnding) private var ending

    var body: some View {
        Springing(value: isEnding ? 1 : 0) { gone in
            // 剩最后一点时淡掉，不留一个小点突然消失。
            edge(gone: Double(gone)).opacity(min(1, max(0, Double(1 - gone) / 0.06)))
        }
        // 减弱动态效果时也收短：这是在报剩余时间，不是装饰。
        // 慢慢起步，匀速收完；又开口时从当下的长短弹回整圈。
        .animation(isEnding ? .timingCurve(0.25, 0, 0.75, 0.75, duration: ending)
                            : .spring(response: 0.5, dampingFraction: 1), value: isEnding)
        .allowsHitTesting(false)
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
    var isEnding = false
    var unit: CGFloat = 1

    var body: some View {
        ZStack {
            // 撑住大小：蓝边拿掉以后这里还是整枚键那么大，正在淡掉的蓝边才留在原位。
            Color.clear
            if isTalking {
                TalkLight(isEnding: isEnding, unit: unit).transition(.opacity)
            }
        }
        .animation(.spring(response: isTalking ? 0.24 : Self.leaving, dampingFraction: 1), value: isTalking)
        .allowsHitTesting(false)
    }

    private static let leaving: Double = {
        #if DEBUG
        // 界面测试用 `-LTEdgeLeave 3` 放慢松手以后的淡出，好截到半路。
        let slow = UserDefaults.standard.double(forKey: "LTEdgeLeave")
        if slow > 0 { return slow }
        #endif
        return 0.24
    }()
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

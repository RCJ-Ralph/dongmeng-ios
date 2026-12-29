import CoreGraphics
import Foundation

/// 左上角那一枚：讨论时是长胶囊，里面是对方的话筒（图标倒过来，朝着对面的人）；短频快时收成圆键，里面是「翻正」的转圈箭头。
/// 是同一枚键、同一组线条在变，不是一个淡出一个淡入：话筒的外弧绕成圆，短杆和话筒身变成箭头的两笔。24 见方。
public struct FlipMic: Equatable, Sendable {
    /// 键有多宽。左边不动。
    public let width: CGFloat
    /// 外弧，从头到尾一条线。
    public let arc: [CGPoint]
    /// 短杆。
    public let stem: [CGPoint]
    /// 话筒身；压扁成一条线以后 `isFlat`，画横线就行。
    public let body: CGRect
    public let corner: CGFloat
    public let isFlat: Bool
    public let lineWidth: CGFloat
    /// 图标整个转了多少度。
    public let turn: Double

    /// `round`：0 是话筒，1 是翻正；`flip`：翻正转了多少。
    public init(round: Double, flip: Double = 0) {
        let k = CGFloat(round), u = min(1.06, max(-0.08, k))
        // 弹过头的那一点只留给外弧，线条不会打结。
        let a = u < 0 || u > 1 ? u : smooth(u)
        let w = smooth((k - 0.12) / 0.76), c = min(1, max(0, k))
        width = mix(96, 44, min(1.12, max(-0.12, k)))
        let z = mix(0.875, 0.8333, c)
        lineWidth = mix(1.846 * 0.875, 2.2 * 0.8333, c)
        turn = 180 * flip * Double(c)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 12 + (x - 12) * z, y: 12 + (y - 12) * z) }

        let radius = mix(7, 8.5, a), from = mix(180, 0, a), to = mix(360, 313, a)
        func onArc(_ degrees: CGFloat) -> CGPoint {
            let t = degrees * .pi / 180
            return CGPoint(x: 12 + radius * cos(t), y: 12 + radius * sin(t))
        }
        var points: [CGPoint] = []
        // 倒过来的话筒，弧开口朝下，两头各垂下一小截。
        let head = onArc(from), foot = onArc(to)
        if a < 0.98 { points.append(at(head.x, head.y + 2 * (1 - min(1, max(0, 2.2 * a))))) }
        for step in 0...60 {
            let spot = onArc(from + (to - from) * CGFloat(step) / 60)
            points.append(at(spot.x, spot.y))
        }
        points.append(at(mix(foot.x, 20.5, a), mix(foot.y + 2, 8.3, a)))
        arc = points

        stem = [at(mix(12, 20.5, w), mix(5, 8.3, w)), at(mix(12, 20.5, w), mix(2, 3.4, w))]
        let middle = at(mix(12, 18.05, w), mix(15.5, 8.3, w))
        let halfWidth = mix(3, 2.45, w) * z, halfHeight = mix(6.5, 0, w) * z
        body = CGRect(x: middle.x - halfWidth, y: middle.y - halfHeight, width: 2 * halfWidth, height: 2 * halfHeight)
        corner = min(halfWidth, halfHeight)
        isFlat = corner < 0.02
    }
}

private func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
private func smooth(_ value: CGFloat) -> CGFloat { let x = max(0, min(1, value)); return x * x * (3 - 2 * x) }

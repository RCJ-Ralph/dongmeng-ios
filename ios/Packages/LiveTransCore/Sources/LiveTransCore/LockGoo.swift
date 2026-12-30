import CoreGraphics
import Foundation

/// 话筒和锁合成的那一团，像水滴一样连着、拉断、融回去（画板「锁定说话 · 锁从话筒里分裂出来」，2026-12-26 Ralph 定）。
///
/// 原点是话筒靠锁那一端的圆心，x 朝锁；只算形状，往左还是往右由画的人翻。
public struct LockGoo: Equatable, Sendable {
    /// 一段不超过半圈的圆弧，由两头和半径定：两头永远接得上。`turn` 大于 0 是在屏幕上顺时针。
    public struct Arc: Equatable, Sendable {
        public let from: CGPoint
        public let to: CGPoint
        public let center: CGPoint
        public let radius: CGFloat
        /// 从起点的方向转多少弧度到终点。
        public let start: CGFloat
        public let turn: CGFloat

        init(from: CGPoint, to: CGPoint, radius: CGFloat, sweeps: Bool) {
            self.from = from
            self.to = to
            let dx = to.x - from.x, dy = to.y - from.y
            let half = (dx * dx + dy * dy).squareRoot() / 2
            // 半径够不着两头时按正好半圈算。
            let r = max(radius, half)
            guard half > 0.0001 else {
                // 两头重合：没有这一段。
                self.radius = 0
                center = from
                start = 0
                turn = 0
                return
            }
            self.radius = r
            let side: CGFloat = sweeps ? 1 : -1
            let rise = side * max(0, r * r - half * half).squareRoot() / (2 * half)
            let middle = CGPoint(x: from.x + dx / 2 - dy * rise, y: from.y + dy / 2 + dx * rise)
            center = middle
            start = atan2(from.y - middle.y, from.x - middle.x)
            turn = side * 2 * asin(min(1, half / r))
        }
    }

    private let micRadius: CGFloat
    private let lockRadius: CGFloat
    private let distance: CGFloat
    private let length: CGFloat
    /// 锁那一端中间直的一段：状态胶囊连着的时候就可以是长的。
    private let tail: CGFloat
    private let cut: CGFloat
    /// 还没分开，或者已经完全融进去了。
    private let isWhole: Bool
    /// 中间最细的地方，半高。
    private let waist: CGFloat
    private let mic: Fillet
    private let lock: Fillet

    /// 脖子那一小段圆弧：圆心离自己这一端圆心多远、多高，半径多少。
    private struct Fillet: Equatable {
        var x: CGFloat
        var y: CGFloat
        var radius: CGFloat
    }

    /// `distance`：两个圆心隔多远。`length`：话筒中间直的那一段。`cut`：0 连着，1 刚断，2 尖角收完。`neck`：连着时脖子半高。
    /// `waist`：不按距离算，中间就这么高（半高）。
    public init(micRadius r1: CGFloat, lockRadius r2: CGFloat, distance d: CGFloat, length: CGFloat, cut: CGFloat, neck: CGFloat,
                tail: CGFloat = 0, waist fixed: CGFloat? = nil) {
        micRadius = r1
        lockRadius = r2
        distance = d
        self.length = length
        self.tail = tail
        self.cut = cut
        let whole = d < max(1, r1 - r2 + 0.5)
        isWhole = whole
        let gap = d == 0 ? 1 : d
        let a = (d * d + r1 * r1 - r2 * r2) / (2 * gap)
        let b = (r1 - r2) / gap
        // 脖子变粗变细都要匀：两团刚碰上的那一下不能突然变快。
        let t = min(1, d / (2 * r1))
        let thick = neck * t * (2 - t)
        let y = r1 * r1 - a * a
        let k = 0.28 * r1 * r1 * t * t
        let soft = (y + (y * y + k * k).squareRoot()) / 2 - max(0, y)
        let joined = 1 - min(1, cut)
        let h = fixed ?? min(r1 - 0.5, (max(0, y) + (soft + thick * thick) * joined * joined).squareRoot())
        waist = h
        let c = a * a - r1 * r1 + h * h
        let e = r1 - h - a * b
        let f = whole ? 0 : max(0, c / (e + max(0, e * e - b * b * c).squareRoot()))
        let x = a + b * f
        let gone = min(1, max(0, cut - 1))
        func fillet(_ r: CGFloat, _ reach: CGFloat) -> Fillet {
            guard cut > 1 else { return Fillet(x: reach, y: h + f, radius: f) }
            let tip = max(r, reach + (r - reach) * gone)
            let q = (tip * tip - r * r) / (2 * r)
            return Fillet(x: tip, y: q, radius: q)
        }
        mic = fillet(r1, x)
        lock = fillet(r2, d - x)
    }

    /// 往里收 `inset` 的轮廓，描边用。连着时只有一圈；断开后第一圈是话筒，第二圈是锁。
    /// 脖子细得放不下描边时，两边各自收口。
    public func outline(inset i: CGFloat = 0) -> [[Arc]] {
        let r1 = micRadius - i, r2 = lockRadius - i, d = distance
        var pen = Pen(at: CGPoint(x: 0, y: -r1))
        func finishMic() {
            pen.arc(r1, to: CGPoint(x: 0, y: r1))
            pen.move(to: CGPoint(x: -length, y: r1))
            pen.arc(r1, to: CGPoint(x: -length - r1, y: 0))
            pen.arc(r1, to: CGPoint(x: -length, y: -r1))
        }
        func finishLock(_ pen: inout Pen, to end: CGPoint) {
            if tail > 0 {
                pen.arc(r2, to: CGPoint(x: d, y: -r2))
                pen.move(to: CGPoint(x: d + tail, y: -r2))
            }
            pen.arc(r2, to: CGPoint(x: d + tail + r2, y: 0))
            if tail > 0 {
                pen.arc(r2, to: CGPoint(x: d + tail, y: r2))
                pen.move(to: CGPoint(x: d, y: r2))
            }
            pen.arc(r2, to: end)
        }
        guard !isWhole else {
            pen.arc(r1, to: CGPoint(x: r1, y: 0))
            finishMic()
            return [pen.arcs]
        }
        let p1 = CGPoint(x: r1 * mic.x / (micRadius + mic.radius), y: r1 * mic.y / (micRadius + mic.radius))
        let p2 = CGPoint(x: d - r2 * lock.x / (lockRadius + lock.radius), y: r2 * lock.y / (lockRadius + lock.radius))
        let f1 = mic.radius + i, f2 = lock.radius + i
        pen.arc(r1, to: CGPoint(x: p1.x, y: -p1.y))
        if cut < 1, waist > i + 0.05 {
            pen.arc(f1, to: CGPoint(x: p2.x, y: -p2.y), sweeps: false)
            finishLock(&pen, to: p2)
            pen.arc(f1, to: p1, sweeps: false)
            finishMic()
            return [pen.arcs]
        }
        let tip1 = CGPoint(x: mic.x - max(0, f1 * f1 - mic.y * mic.y).squareRoot(), y: 0)
        let tip2 = CGPoint(x: d - lock.x + max(0, f2 * f2 - lock.y * lock.y).squareRoot(), y: 0)
        pen.arc(f1, to: tip1, sweeps: false)
        pen.arc(f1, to: p1, sweeps: false)
        finishMic()
        var other = Pen(at: tip2)
        other.arc(f2, to: CGPoint(x: p2.x, y: -p2.y), sweeps: false)
        finishLock(&other, to: p2)
        other.arc(f2, to: tip2, sweeps: false)
        return [pen.arcs, other.arcs]
    }

    /// 轮廓上密密的一圈点，好让每一点再各自挪到弯线上去。
    public func points(inset: CGFloat = 0) -> [[CGPoint]] {
        outline(inset: inset).map { arcs in
            var points: [CGPoint] = []
            for arc in arcs {
                if let last = points.last {
                    let gap = max(abs(arc.from.x - last.x), abs(arc.from.y - last.y))
                    for step in 1..<max(2, Int((gap / 6).rounded(.up))) where gap > 6 {
                        let x = CGFloat(step) / (gap / 6).rounded(.up)
                        points.append(CGPoint(x: last.x + (arc.from.x - last.x) * x, y: last.y + (arc.from.y - last.y) * x))
                    }
                }
                // 很平的长弧也要够密，不然挪到弯线上还是直的。
                let count = max(1, Int((abs(arc.turn) * max(1 / 0.11, arc.radius / 6)).rounded(.up)))
                for step in 0...count {
                    let angle = arc.start + arc.turn * CGFloat(step) / CGFloat(count)
                    points.append(CGPoint(x: arc.center.x + arc.radius * cos(angle), y: arc.center.y + arc.radius * sin(angle)))
                }
            }
            return points
        }
    }

    private struct Pen {
        var at: CGPoint
        var arcs: [Arc] = []

        init(at: CGPoint) { self.at = at }

        /// 直线不单独记：下一段圆弧从新的地方起，画的时候自然连上。
        mutating func move(to point: CGPoint) { at = point }

        mutating func arc(_ radius: CGFloat, to end: CGPoint, sweeps: Bool = true) {
            arcs.append(Arc(from: at, to: end, radius: radius, sweeps: sweeps))
            at = end
        }
    }
}

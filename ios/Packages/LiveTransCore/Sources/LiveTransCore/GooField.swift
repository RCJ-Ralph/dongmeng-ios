import CoreGraphics

/// 几个圆融成一团的轮廓（画板「专注界面」，2026-12-27 做进 App）。
///
/// 每一点到各个圆的距离平滑地取最小，再沿着 0 那条线描出来：脖子变细、拉断、收圆都是自己算出来的，不用一种一种画。
public struct GooField: Equatable, Sendable {
    /// 一个圆，或者往左拖长的一条。
    public struct Drop: Equatable, Sendable {
        public var center: CGPoint
        public var radius: CGFloat
        /// 往左拖出多长：中间是直的，两头半圆。0 就是一个圆。
        public var tail: CGFloat
        /// 离前面那些多近就融到一起。第一个用不上。
        public var blend: CGFloat

        public init(center: CGPoint, radius: CGFloat, tail: CGFloat = 0, blend: CGFloat = 0) {
            self.center = center
            self.radius = radius
            self.tail = tail
            self.blend = blend
        }

        fileprivate func distance(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            let ahead = x - center.x
            let dx: CGFloat = ahead > 0 ? ahead : (ahead < -tail ? ahead + tail : 0)
            let dy = y - center.y
            return (dx * dx + dy * dy).squareRoot() - radius
        }
    }

    /// 格子多大。圆的半径是 22，这么描出来看不出棱角。
    private static let cell: CGFloat = 2.5
    private static let margin: CGFloat = 14

    private let origin: CGPoint
    private let columns: Int
    private let rows: Int
    private let values: [CGFloat]

    public init(_ drops: [Drop]) {
        guard let first = drops.first else {
            origin = .zero
            columns = 0
            rows = 0
            values = []
            return
        }
        var left = CGFloat.infinity, top = CGFloat.infinity, right = -CGFloat.infinity, bottom = -CGFloat.infinity
        for drop in drops {
            left = min(left, drop.center.x - drop.radius - drop.tail)
            top = min(top, drop.center.y - drop.radius)
            right = max(right, drop.center.x + drop.radius)
            bottom = max(bottom, drop.center.y + drop.radius)
        }
        let x0 = left - Self.margin, y0 = top - Self.margin
        let nx = Int(((right + Self.margin - x0) / Self.cell).rounded(.up))
        let ny = Int(((bottom + Self.margin - y0) / Self.cell).rounded(.up))
        var field = [CGFloat](repeating: 0, count: (nx + 1) * (ny + 1))
        for j in 0...ny {
            let y = y0 + CGFloat(j) * Self.cell
            for i in 0...nx {
                let x = x0 + CGFloat(i) * Self.cell
                var value = first.distance(x, y)
                for drop in drops.dropFirst() {
                    let next = drop.distance(x, y)
                    let near = min(value, next)
                    if drop.blend > 0.01 {
                        let h = max(0, drop.blend - abs(value - next)) / drop.blend
                        value = near - h * h * drop.blend / 4
                    } else {
                        value = near
                    }
                }
                field[j * (nx + 1) + i] = value
            }
        }
        origin = CGPoint(x: x0, y: y0)
        columns = nx
        rows = ny
        values = field
    }

    /// 往里收 `inset` 的轮廓，每一团一圈。顺序跟着从上往下、从左往右遇到的先后，同样的输入总是同样的结果。
    public func outlines(inset: CGFloat = 0) -> [[CGPoint]] {
        guard !values.isEmpty else { return [] }
        let width = columns + 1
        // 每条格线一个号：横的是偶数，竖的是奇数。
        var next = [Int](repeating: -1, count: values.count * 2)
        var points = [CGPoint](repeating: .zero, count: values.count * 2)
        var starts: [Int] = []

        func crossing(_ p: Int, _ q: Int) -> Int {
            let low = min(p, q), isRow = abs(p - q) == 1
            let key = low * 2 + (isRow ? 0 : 1)
            let a = values[p] + inset, b = values[q] + inset
            let share = a / (a - b)
            let px = CGFloat(p % width), py = CGFloat(p / width)
            let qx = CGFloat(q % width), qy = CGFloat(q / width)
            points[key] = CGPoint(x: origin.x + (px + (qx - px) * share) * Self.cell,
                                  y: origin.y + (py + (qy - py) * share) * Self.cell)
            return key
        }

        for j in 0..<rows {
            for i in 0..<columns {
                let a = j * width + i
                let corners = [a, a + 1, a + width + 1, a + width]
                let isIn = corners.map { values[$0] + inset < 0 }
                if isIn[0] == isIn[1], isIn[1] == isIn[2], isIn[2] == isIn[3] { continue }
                for edge in 0..<4 where isIn[edge] && !isIn[(edge + 1) % 4] {
                    var side = edge
                    while isIn[(side + 3) % 4] { side = (side + 3) % 4 }
                    let from = crossing(corners[edge], corners[(edge + 1) % 4])
                    next[from] = crossing(corners[(side + 3) % 4], corners[side])
                    starts.append(from)
                }
            }
        }

        var loops: [[CGPoint]] = []
        for start in starts where next[start] >= 0 {
            var loop: [CGPoint] = [], at = start
            while next[at] >= 0 {
                let to = next[at]
                next[at] = -1
                loop.append(points[to])
                at = to
            }
            if loop.count > 5 { loops.append(loop) }
        }
        return loops
    }

    /// 两个圆还叠着时，融合会让整团发胖。按叠着多少收回来，粗细始终和键一样。
    public static func trimmed(_ drops: [Drop]) -> [Drop] {
        var result = drops
        for i in drops.indices {
            var fat: CGFloat = 0
            for n in drops.indices where n != i {
                let apart = hypot(drops[i].center.x - drops[n].center.x, drops[i].center.y - drops[n].center.y)
                let overlap = max(0, min(1, 1 - apart / 40))
                fat = max(fat, drops[max(i, n)].blend / 4 * overlap)
            }
            result[i].radius -= fat
        }
        return result
    }
}

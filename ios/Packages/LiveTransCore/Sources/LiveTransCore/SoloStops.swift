import Foundation

/// 单向翻译的字幕能停在哪（2026-12-31「单向滑动专注」定稿第 3 节）。位置从最新一句的底边往旧的量，最新是 0。
///
/// 每一句本来都停在最底下。可最旧那几句底下已经没有东西往上顶了，照这样停，屏幕上半截会空着。
/// 所以翻到头时最旧那句停在菜单键下面，最后这一段里，亮着的那句一路从底下挪到第一句。
public struct SoloStops: Equatable, Sendable {
    /// 翻到头，最旧那句的顶边停在屏幕多高。
    public static let top = 130.0
    /// 底栏收着时，最新一句的底边在屏幕多高。停在哪只按收着的样子算，底栏来回动的时候停的地方不变。
    public static let line = 757.0
    /// 最后这么长一段里，亮着的那句慢慢挪到第一句。
    public static let blend = 260.0

    /// 一句排在哪：`y` 是它的底边，`overflow` 是放不下一屏的部分（`LongSentence.overflow`）。
    public struct Row: Equatable, Sendable {
        public let y: Double
        public let height: Double
        public let overflow: Double

        public init(y: Double, height: Double, overflow: Double = 0) {
            self.y = y
            self.height = height
            self.overflow = overflow
        }
    }

    /// 各句停在哪，从新到旧。
    public let stops: [Double]
    /// 放不下一屏的一句，翻到它的开头时停在哪；放得下的和 `stops` 一样。
    public let ends: [Double]
    /// 从最新一句到头，一共能翻多远。0 是一屏放得下。
    public let room: Double

    /// 一屏放得下：没有刻度，没有回到最新的键，往下拉一点就拉不动。
    public var fits: Bool { room < 1 }

    /// - Parameters:
    ///   - rows: 从新到旧。
    ///   - unit: 画布上 1 点在屏幕上多长。
    ///   - isWhole: 最旧那句也排出来了。没排出来时还不知道头在哪，每句都照常停在最底下。
    public init(rows: [Row], unit: Double = 1, isWhole: Bool = true) {
        guard let first = rows.first, let last = rows.last else {
            self.stops = []
            self.ends = []
            self.room = 0
            return
        }
        guard isWhole else {
            self.stops = rows.map(\.y)
            self.ends = rows.map { $0.y + $0.overflow }
            self.room = last.y + last.overflow - first.y
            return
        }
        let far = max(0, last.y + last.height - first.y - (Self.line - Self.top) * unit)
        self.room = far
        guard far >= 1 else {
            self.stops = rows.map { _ in first.y }
            self.ends = rows.map { _ in first.y }
            return
        }
        let head = first.y + far
        // 最旧那句自己就比一屏高：它停得到最底下，照常停，再往上能翻到它的开头。
        guard last.y > head + 0.5 else {
            var plain: [Double] = rows.map { min($0.y, head) }
            // 只有一句时它也是最新一句，停在底下；有别的句子，又刚刚放得下的，直接停到头。
            if rows.count > 1, last.overflow == 0 { plain[rows.count - 1] = head }
            var heads: [Double] = rows.map { min(head, $0.y + $0.overflow) }
            heads[rows.count - 1] = head
            self.stops = plain
            self.ends = heads
            return
        }
        let span = min(Self.blend * unit, far), most = Double(rows.count - 1)
        func reading(at y: Double) -> Double {
            let left = min(1, max(0, (head - y) / span))
            return most - (most - Self.index(at: y, in: rows)) * left * (2 - left)
        }
        let spots: [Double] = rows.indices.map { (index: Int) -> Double in
            if index == 0 { return first.y }
            if index == rows.count - 1 { return head }
            // 还没翻到最后那一段：照常停在最底下，不用找。
            if rows[index].y <= head - span { return rows[index].y }
            // 越往旧翻，亮着的越旧，只有一个方向，对半找。
            var low = first.y, high = head
            for _ in 0..<32 {
                let middle = (low + high) / 2
                if reading(at: middle) < Double(index) { low = middle } else { high = middle }
            }
            return high
        }
        self.stops = spots
        self.ends = rows.indices.map { (index: Int) -> Double in
            guard rows[index].overflow > 0 else { return spots[index] }
            let next = index + 1 < spots.count ? spots[index + 1] : head
            return max(spots[index], min(next, rows[index].y + rows[index].overflow))
        }
    }

    /// 翻到 `y` 时，亮着的是第几句，带小数。一屏放得下时一直是最新一句。
    public func place(at y: Double) -> (index: Int, fraction: Double) {
        guard !fits else { return (0, 0) }
        return PositionBar.place(tops: stops, overflows: zip(stops, ends).map { $1 - $0 }, at: y)
    }

    /// 每一句都停在最底下时，翻到 `y` 是第几句。
    private static func index(at y: Double, in rows: [Row]) -> Double {
        guard let index = rows.lastIndex(where: { $0.y <= y }) else { return 0 }
        let start = rows[index].y + rows[index].overflow
        guard y > start, index + 1 < rows.count else { return Double(index) }
        return Double(index) + min(1, (y - start) / max(0.001, rows[index + 1].y - start))
    }
}

import Foundation

/// 快速定位条的换算：一格一句，第 0 句是最新一句。像拨轮：正在看的那句固定在一个位置，
/// 其余按格距排在两边，越早离中线越远。句子少就短，多一句长一格，直到铺满半页；格距始终一样。
public struct PositionBar: Equatable, Sendable {
    public let count: Int
    /// 格距，不随句子多少变。
    public let pitch: Double
    /// 手指拖多远换一句。句子很多时比格距小，拖半页就能从最新到最早。
    public let step: Double

    /// - Parameters:
    ///   - travel: 从最新拖到最早，手指最多走这么远。
    public init(count: Int, pitch: Double, travel: Double) {
        self.count = max(0, count)
        self.pitch = pitch
        step = min(pitch, travel / Double(max(1, count - 1)))
    }

    private init(count: Int, pitch: Double, step: Double) {
        self.count = count
        self.pitch = pitch
        self.step = step
    }

    /// 拖着的时候多了几句：手指走多远换一句照旧，不然已经拖出去的那段会跟着变。
    public func growing(to count: Int) -> PositionBar { PositionBar(count: max(0, count), pitch: pitch, step: step) }

    public func clamp(_ index: Int) -> Int {
        min(max(0, index), max(0, count - 1))
    }

    /// 从第 `start` 句开始拖，拖到第几句，带小数，刻度靠它连续跟手。
    /// 往中线拖（负）看更早的，和直接拉正文的方向一样。
    public func position(from start: Double, draggedBy distance: Double) -> Double {
        min(max(0, start - distance / step), Double(max(0, count - 1)))
    }

    /// 同上，取最近的一句。
    public func index(from start: Double, draggedBy distance: Double) -> Int {
        clamp(Int(position(from: start, draggedBy: distance).rounded()))
    }

    /// 正文滚到第几句：`tops` 是排出来的各句的顶（从新到旧），`line` 是正文第一行该在的高度。
    /// 返回停在这条线上的那一句，和它已经滑过去几分之几。差不到 0.6 算对齐。
    /// `overflows` 是各句放不下半页的部分（`LongSentence.overflow`）：在这段里上下看不算滑过去。
    public static func place(tops: [Double], overflows: [Double] = [], at line: Double) -> (index: Int, fraction: Double) {
        guard !tops.isEmpty else { return (0, 0) }
        var index = 0
        while index + 1 < tops.count, tops[index + 1] <= line + 0.6 { index += 1 }
        let start = tops[index] + (overflows.indices.contains(index) ? overflows[index] : 0)
        let gone = line - start
        guard gone > 0.6, index + 1 < tops.count else { return (index, 0) }
        return (index, min(1, gone / max(1, tops[index + 1] - start)))
    }

    /// 离当前格 `distance` 句远的刻度取什么值：`values` 是整数格上的值，中间按比例过渡，再远都取最后一个。
    public static func value(_ values: [Double], at distance: Double) -> Double {
        guard let last = values.last else { return 0 }
        let distance = max(0, distance)
        guard distance < Double(values.count - 1) else { return last }
        let index = Int(distance)
        return values[index] + (values[index + 1] - values[index]) * (distance - Double(index))
    }

    /// 点在离当前格 `offset` 远的地方。
    public func index(tappedAt offset: Double, current: Int) -> Int {
        clamp(current + Int((offset / pitch).rounded()))
    }

    /// 当前格前面 `before`、后面 `after` 这段距离里放得下哪几格。
    public func visible(around current: Int, before: Double, after: Double) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let current = clamp(current)
        return clamp(current - Int(before / pitch))..<(clamp(current + Int(after / pitch)) + 1)
    }
}

/// 面对面大字的字号：很长的一句缩一档，免得一句就占满半页。
public enum SubtitleSize {
    /// 汉字、假名、谚文等全角字算 2，其余算 1。
    public static func isLong(_ text: String) -> Bool {
        text.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E7F ? 2 : 1) } > 110
    }
}

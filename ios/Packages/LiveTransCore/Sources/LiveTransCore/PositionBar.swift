import Foundation

/// 快速定位条的换算：一格一句，第 0 句是最新一句。像拨轮：正在看的那句固定在一个位置，
/// 其余按格距排在两边，越早离中线越远。
public struct PositionBar: Equatable, Sendable {
    public let count: Int
    /// 格距。句子少时放宽，免得刻度缩成一小截。
    public let pitch: Double
    /// 手指拖多远换一句。句子很多时比格距小，拖半页就能从最新到最早。
    public let step: Double

    /// - Parameters:
    ///   - length: 刻度希望铺满的长度。
    ///   - travel: 从最新拖到最早，手指最多走这么远。
    public init(count: Int, minPitch: Double, maxPitch: Double, length: Double, travel: Double) {
        self.count = max(0, count)
        let gaps = Double(max(1, count - 1))
        pitch = min(maxPitch, max(minPitch, length / gaps))
        step = min(pitch, travel / gaps)
    }

    public func clamp(_ index: Int) -> Int {
        min(max(0, index), max(0, count - 1))
    }

    /// 从第 `start` 句开始拖，拖到第几句，带小数，刻度靠它连续跟手。
    /// 往中线拖（负）看更早的，和直接拉正文的方向一样。
    public func position(from start: Int, draggedBy distance: Double) -> Double {
        min(max(0, Double(start) - distance / step), Double(max(0, count - 1)))
    }

    /// 同上，取最近的一句。
    public func index(from start: Int, draggedBy distance: Double) -> Int {
        clamp(Int(position(from: start, draggedBy: distance).rounded()))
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

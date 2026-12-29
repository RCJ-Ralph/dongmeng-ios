import Foundation

/// 一句话高过半页时怎么停。放得下的句子只对齐开头；放不下的，开头和句尾之间哪里都能停，
/// 最新一句跟着停在句尾（2026-12-26 Ralph 定），字号不再缩小。
public struct LongSentence: Equatable, Sendable {
    /// 从正文第一行到半页底边多高。
    public let page: Double
    /// 其中最下面多高是渐隐。
    public let fade: Double

    public init(page: Double, fade: Double) {
        self.page = page
        self.fade = fade
    }

    /// 清楚看得见的高度。
    public var clear: Double { page - fade }

    /// 停在句尾时，开头要滑出去多少；放得下是 0。凑成整行，停下时最上面不会露半行。
    /// 半页再矮也留着最后一行。
    public func overflow(_ height: Double, line: Double) -> Double {
        guard line > 0, height > page - fade / 2 else { return 0 }
        let rows = ((height - clear) / line - 0.05).rounded(.up), last = (height / line).rounded() - 1
        return max(0, min(rows, last)) * line
    }

    /// 一句排在哪：`end` 是停在句尾时的位置，放得下的句子和 `top` 一样。
    public struct Row: Equatable, Sendable {
        public let top: Double
        public let end: Double

        public init(top: Double, end: Double) {
            self.top = top
            self.end = end
        }
    }

    /// 手抬起后停在哪。nil 是和长句子无关，照常对齐到一句的开头。
    /// - Parameters:
    ///   - proposed: 照惯性会停在哪。
    ///   - current: 抬手时在哪。
    ///   - reading: 正在看的（大字）是第几句。
    public static func rest(at proposed: Double, from current: Double, rows: [Row], reading: Int?) -> Double? {
        if let reading, rows.indices.contains(reading) {
            let row = rows[reading]
            if row.end > row.top, current >= row.top - 1, current <= row.end + 1 {
                // 从中间用力一滑，先停在这句的头或尾；再滑一次才去别的句子。
                if proposed > row.end, current < row.end - 1 { return row.end }
                if proposed < row.top, current > row.top + 1 { return row.top }
                if proposed >= row.top, proposed <= row.end { return proposed }
            }
        }
        guard let index = rows.lastIndex(where: { $0.top <= proposed }) else { return nil }
        let row = rows[index]
        guard row.end > row.top else { return nil }
        if proposed <= row.end { return proposed - row.top < row.end - proposed ? row.top : row.end }
        guard rows.indices.contains(index + 1) else { return row.end }
        let next = rows[index + 1].top
        return proposed - row.end < next - proposed ? row.end : next
    }
}

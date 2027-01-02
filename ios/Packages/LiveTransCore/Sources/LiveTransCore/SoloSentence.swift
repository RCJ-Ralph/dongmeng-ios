import CoreText
import Foundation

/// 单向的一行字。`start`、`end`：在整句里从第几个字到第几个字，行末断开处的空格不算在 `text` 里，算在两行中间。
public struct SoloLine: Equatable, Sendable {
    public let text: String
    public let start: Int
    public let end: Int

    public init(text: String, start: Int, end: Int) {
        self.text = text
        self.start = start
        self.end = end
    }
}

/// 单向字幕自己断行（2026-12-31 Ralph：大字始终留给最新一句，别的字号不变）。
/// 先按大字断好，收成小字以后照旧用这一份：一句话在哪断，从头到尾不变。
/// 一行放得下几个字就放几个，不为了好看把词往下挪，所以译文边长边排时，已经出来的词不换行。
public enum SoloBreaks {
    /// 一行多宽。字块宽 328，留 1 点：系统排字取整差一点，也不会自己再折一次。
    public static let width = 327.0
    /// 行和行之间用它隔开：同一段里换行。用回车的话，阿拉伯语每行会各自重新认方向，数字和外文的位置就变了。
    public static let separator = "\u{2028}"

    public static func lines(_ text: String, font: CTFont, width: Double = SoloBreaks.width) -> [SoloLine] {
        guard !text.isEmpty, width > 0 else { return [] }
        var lines: [SoloLine] = []
        var start = 0
        // 原文里本来就有的换行照旧换。
        for part in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            lines += broken(String(part), from: start, font: font, width: width)
            start += part.count + 1
        }
        return lines
    }

    /// 画出来的整句：每行之间换行。
    public static func joined(_ lines: [SoloLine]) -> String {
        lines.map(\.text).joined(separator: separator)
    }

    /// 一行字画出来多宽。
    public static func width(of text: String, font: CTFont) -> Double {
        CTLineGetTypographicBounds(CTLineCreateWithAttributedString(styled(text, font)), nil, nil, nil)
    }

    private static func styled(_ text: String, _ font: CTFont) -> CFAttributedString {
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        return NSAttributedString(string: text, attributes: [key: font]) as CFAttributedString
    }

    private static func broken(_ text: String, from first: Int, font: CTFont, width: Double) -> [SoloLine] {
        let whole = text as NSString
        guard whole.length > 0 else { return [SoloLine(text: "", start: first, end: first)] }
        let setter = CTTypesetterCreateWithAttributedString(styled(text, font))
        var lines: [SoloLine] = []
        var place = 0, count = first
        while place < whole.length {
            var taken = max(1, CTTypesetterSuggestLineBreak(setter, place, width))
            // 一个词比一行还长，只好从词中间断。
            let most = max(1, CTTypesetterSuggestClusterBreak(setter, place, width))
            if taken > most {
                let over = whole.substring(with: NSRange(location: place + most, length: min(taken, whole.length - place) - most))
                if !over.allSatisfy(\.isWhitespace) { taken = most }
            }
            // 不从一个字的中间切开。
            let last = whole.rangeOfComposedCharacterSequence(at: min(place + taken, whole.length) - 1)
            let end = max(place + 1, last.location + last.length)
            let piece = whole.substring(with: NSRange(location: place, length: end - place))
            var shown = Substring(piece)
            while let tail = shown.last, tail.isWhitespace { shown.removeLast() }
            lines.append(SoloLine(text: String(shown), start: count, end: count + shown.count))
            count += piece.count
            place = end
        }
        return lines
    }
}

/// 单向的字多大、一行多高、离上面多远。
public struct SoloFace: Equatable, Sendable {
    public let size: Double
    public let line: Double
    public let gap: Double

    public init(size: Double, line: Double, gap: Double) {
        self.size = size
        self.line = line
        self.gap = gap
    }

    /// 最新一句的原文、译文，译文很长时小一号。
    public static let source = SoloFace(size: 15, line: 21, gap: 0)
    public static let translation = SoloFace(size: 20, line: 26, gap: 3)
    public static let long = SoloFace(size: 17, line: 23, gap: 3)
    /// 别的句子。
    public static let smallSource = SoloFace(size: 13, line: 18, gap: 0)
    public static let smallTranslation = SoloFace(size: 15, line: 20, gap: 1)
}

/// 来了新的一句，上一句从大字收成小字。断行不变，所以一行一行整行收；粗的叠在细的正上面淡掉，细的一直在底下，中途不变暗。
public enum SoloShrink {
    /// 起步轻、收尾长。画板上剩下多少是 (1−x)³(1+3x)，这条曲线和它最多差千分之六。
    public static let duration: TimeInterval = 0.62
    public static let curve = (x1: 0.265, y1: 0.0, x2: 0.466, y2: 1.07)

    /// 一行画在哪、拉成多大。`x`、`y` 是相对自己本来大小的倍数，从左上角算。
    public struct Copy: Equatable, Sendable {
        public let top: Double
        public let x: Double
        public let y: Double
    }

    /// 大字那一份、小字那一份。
    public struct Line: Equatable, Sendable {
        public let bold: Copy
        public let light: Copy
    }

    public static func mix(_ small: Double, _ large: Double, _ big: Double) -> Double { small + (large - small) * big }

    /// 这一段开头离整句的顶多远。`above`：上面那一段有几行、是什么字。
    public static func top(big: Double, large: SoloFace, small: SoloFace, above: (lines: Int, large: SoloFace, small: SoloFace)?) -> Double {
        guard let above, above.lines > 0 else { return 0 }
        return Double(above.lines) * mix(above.small.line, above.large.line, big) + mix(small.gap, large.gap, big)
    }

    /// 第 `index` 行。`big`：1 是大字，0 是小字。`wide`、`narrow`：这一行用大字、小字排各有多宽。
    /// 粗细两份横着也对齐：一起从大字的宽度收到小字的宽度，每个字都叠在自己上面。
    public static func line(_ index: Int, big: Double, top: Double, large: SoloFace, small: SoloFace, wide: Double, narrow: Double) -> Line {
        let height = mix(small.line, large.line, big), size = mix(small.size, large.size, big)
        let place = top + Double(index) * height, width = mix(narrow, wide, big)
        func copy(_ face: SoloFace, _ own: Double) -> Copy {
            let y = size / face.size
            return Copy(top: place + (height - face.line * y) / 2, x: own > 0 ? width / own : y, y: y)
        }
        return Line(bold: copy(large, wide), light: copy(small, narrow))
    }
}

/// 新出来的字 0.34 秒由暗到亮，不是一截一截蹦出来。只管最新一句。
public struct SoloInk: Equatable, Sendable {
    public static let length: TimeInterval = 0.34
    /// 一秒画几次：亮度一共就分八九级。
    public static let rate = 30.0
    /// 刚出来时多亮。
    public static let first = 0.06

    private struct Run: Equatable, Sendable {
        let start: Int
        let end: Int
        let time: TimeInterval
    }

    private var runs: [Run] = []
    private var count: Int?

    public init() {}

    /// 这一句现在有 `count` 个字。`isOpen`：第一次见到它时还在说；早就说完的旧句子不用再亮一次。
    public mutating func feed(_ count: Int, at time: TimeInterval, isOpen: Bool) {
        runs.removeAll { time - $0.time >= Self.length }
        guard let known = self.count else {
            self.count = count
            if isOpen, count > 0 { runs = [Run(start: 0, end: count, time: time)] }
            return
        }
        if count > known {
            runs.append(Run(start: known, end: count, time: time))
        } else if count < known {
            runs = []
        }
        self.count = count
    }

    /// 到什么时候全亮；nil 是现在就全亮着。
    public var until: TimeInterval? { runs.last.map { $0.time + Self.length } }

    /// 第 `index` 个字有多亮。
    public func light(_ index: Int, at time: TimeInterval) -> Double {
        guard let run = runs.last(where: { $0.start <= index && index < $0.end }) else { return 1 }
        let share = max(0, (time - run.time) / Self.length)
        guard share < 1 else { return 1 }
        return Self.first + (1 - Self.first) * share * (2 - share)
    }

    public struct Piece: Equatable, Sendable {
        public let text: String
        public let light: Double
    }

    /// 整句按亮度切成几段，连起来就是画出来的字（见 `SoloBreaks.joined`）。
    public func pieces(_ lines: [SoloLine], at time: TimeInterval) -> [Piece] {
        let edges = Set(runs.flatMap { [$0.start, $0.end] })
        var pieces: [Piece] = []
        for (row, line) in lines.enumerated() {
            if row > 0 { pieces.append(Piece(text: SoloBreaks.separator, light: 1)) }
            let cuts = ([line.start, line.end] + edges.filter { $0 > line.start && $0 < line.end }).sorted()
            let letters = Array(line.text)
            for (from, to) in zip(cuts, cuts.dropFirst()) where to > from {
                pieces.append(Piece(text: String(letters[(from - line.start)..<(to - line.start)]), light: light(from, at: time)))
            }
        }
        return pieces
    }
}

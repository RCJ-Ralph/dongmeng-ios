import SwiftUI
import UIKit
import CoreText
import LiveTransCore

/// 一句问候语排好以后的样子：分成哪几行、每个字排到哪、光标多高。
/// 整句先排好再一个字一个字露出来，打到一半时前面的字不会自己换位置。
struct GreetingLayout {
    struct Key: Equatable {
        var text: String
        var language: String
        /// 一行最多多宽，1pt 画板长度在屏幕上的长度。
        var width: CGFloat
        var unit: CGFloat
        var lineHeight: CGFloat
    }

    struct Row {
        let text: String
        /// 第一个字是整句里的第几个。
        let start: Int
        let count: Int
        let font: UIFont
        /// 打出 n 个字时，光标该在哪；从左往右量。
        let stops: [CGFloat]
        let width: CGFloat
    }

    static let size: CGFloat = 34

    let rows: [Row]
    let isRightToLeft: Bool
    let lineHeight: CGFloat
    private let width: CGFloat
    private let caretRise: CGFloat
    private let caretHeight: CGFloat

    var height: CGFloat { lineHeight * CGFloat(rows.count) }

    init(_ key: Key) {
        let language = DialLanguage.all.first { $0.id == key.language } ?? .english
        let font = language.greetingFont(Self.size * key.unit)
        let whole = Array(key.text)
        var rows: [Row] = [], next = 0
        var rise: CGFloat = 0, drop: CGFloat = 0
        for text in GreetingBreak.lines(key.text, font: font, width: key.width) {
            // 断行的地方去掉了空格，字数照整句的数。
            while next < whole.count, next > 0, whole[next].isWhitespace { next += 1 }
            let line = Self.line(text, font)
            let natural = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            // 断成两行还放不下：缩一点。
            let scale = min(1, max(0.6, key.width / max(1, natural)))
            let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            rise = max(rise, ink.maxY)
            drop = max(drop, -ink.minY)
            var stops: [CGFloat] = [], at = 0
            for character in text {
                stops.append(CGFloat(CTLineGetOffsetForStringIndex(line, at, nil)) * scale)
                at += character.utf16.count
            }
            stops.append(CGFloat(CTLineGetOffsetForStringIndex(line, at, nil)) * scale)
            rows.append(Row(text: text, start: next, count: text.count, font: scale < 1 ? font.withSize(font.pointSize * scale) : font,
                            stops: stops, width: natural * scale))
            next += text.count
        }
        self.rows = rows
        isRightToLeft = language.isRightToLeft
        lineHeight = key.lineHeight
        width = key.width
        // 和这一句的笔画一样高，上下各多出 1。
        caretRise = max(24, rise + 1)
        caretHeight = caretRise + max(3, drop + 1)
    }

    private static func line(_ text: String, _ font: UIFont) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    }

    /// 第几行露出来几个字。
    func shown(_ row: Int, letters: Int) -> Int { min(max(0, letters - rows[row].start), rows[row].count) }

    /// 这一行从哪开始排。`isCentered` 是单向翻译正中那句：只有一行时跟着露出来的字居中，删完光标正好落在正中。
    func leading(_ row: Int, letters: Int, isCentered: Bool) -> CGFloat {
        let line = rows[row]
        guard isCentered else { return isRightToLeft ? width - line.width : 0 }
        guard rows.count == 1 else { return (width - line.width) / 2 }
        let stop = line.stops[shown(row, letters: letters)]
        return isRightToLeft ? width / 2 - (stop + line.width) / 2 : (width - stop) / 2
    }

    /// 光标贴在最后打出来的那个字后面，离它 2。一个字都没有时，正中那句站在正中，两边的和分隔线端头齐平。
    func caret(letters: Int, isCentered: Bool) -> SwitchLine.Caret {
        let gap: CGFloat = isRightToLeft ? -2 : 2
        let row = letters > 0 ? rows.lastIndex { $0.start < letters } ?? 0 : 0
        let x: CGFloat
        if letters > 0 {
            x = leading(row, letters: letters, isCentered: isCentered) + rows[row].stops[shown(row, letters: letters)] + gap
        } else if isCentered {
            x = rows.count == 1 ? width / 2 : leading(0, letters: 0, isCentered: true) + rows[0].stops[0]
        } else {
            x = isRightToLeft ? width - 1 : 1
        }
        let font = rows[row].font
        let baseline = lineHeight * (CGFloat(row) + 0.5) + (font.ascender + font.descender) / 2
        return .init(center: CGPoint(x: x, y: baseline - caretRise + caretHeight / 2), height: caretHeight)
    }
}

/// 一行放不下的问候语断成两行：只断在词之间，两行尽量一样长，有标点就优先断在标点后面。
enum GreetingBreak {
    static func lines(_ text: String, font: UIFont, width: CGFloat) -> [String] {
        func measure(_ line: String) -> CGFloat { (line as NSString).size(withAttributes: [.font: font]).width }
        guard measure(text) > width else { return [text] }
        var best: (lines: [String], cost: CGFloat)?
        for cut in cuts(text) {
            let first = text[..<cut].trimmingCharacters(in: .whitespaces)
            let second = text[cut...].trimmingCharacters(in: .whitespaces)
            guard !first.isEmpty, !second.isEmpty else { continue }
            let widest = max(measure(first), measure(second))
            var cost = widest
            if widest > width { cost += width }
            if let last = first.unicodeScalars.last, CharacterSet.punctuationCharacters.contains(last) { cost -= width * 0.2 }
            if best == nil || cost < best!.cost { best = ([first, second], cost) }
        }
        return best?.lines ?? [text]
    }

    /// 有空格的语言断在空格后；中、日、泰、老、高棉、缅语没有空格，用系统的分词。
    private static func cuts(_ text: String) -> [String.Index] {
        let spaces = text.indices.filter { text[$0] == " " }.map { text.index(after: $0) }
        if !spaces.isEmpty { return spaces }
        var starts: [String.Index] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            if range.lowerBound > text.startIndex { starts.append(range.lowerBound) }
        }
        return starts
    }
}

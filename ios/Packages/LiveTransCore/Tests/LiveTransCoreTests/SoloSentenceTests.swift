import CoreText
import XCTest
@testable import LiveTransCore

/// 单向换句：断行、上一句收小、新字由暗到亮。
final class SoloSentenceTests: XCTestCase {
    private let bold = CTFontCreateWithName("Helvetica-Bold" as CFString, 20, nil)
    private let light = CTFontCreateWithName("Helvetica" as CFString, 15, nil)

    private let sentences = [
        "I would like to change my return flight to next Friday, and could you also check whether the window seat is still free?",
        "我想把回程的机票改到下周五，另外麻烦你看一下靠窗的座位还有没有，如果没有的话走道也可以，谢谢你的帮忙。",
        "أود تغيير رحلة العودة إلى يوم الجمعة القادم، رقم الحجز هو LT 4821، وهل لا يزال المقعد بجانب النافذة متاحًا من فضلك؟",
        "ฉันอยากเปลี่ยนเที่ยวบินขากลับเป็นวันศุกร์หน้า และช่วยตรวจสอบให้หน่อยได้ไหมว่าที่นั่งริมหน้าต่างยังว่างอยู่หรือเปล่า",
    ]

    // MARK: 断行

    /// 四种文字都一样：字一个不少、每行都放得下；收成小字以后，照同样的断行也放得下。
    func testBreaksKeepEveryLetterAndFit() {
        for text in sentences {
            let lines = SoloBreaks.lines(text, font: bold)
            XCTAssertGreaterThan(lines.count, 1, text)
            let letters = Array(text)
            var place = 0
            for line in lines {
                XCTAssertTrue(letters[place..<line.start].allSatisfy(\.isWhitespace), "两行中间只能是空格")
                XCTAssertEqual(String(letters[line.start..<line.end]), line.text)
                XCTAssertFalse(line.text.isEmpty)
                XCTAssertLessThanOrEqual(SoloBreaks.width(of: line.text, font: bold), SoloBreaks.width + 0.5, line.text)
                XCTAssertLessThanOrEqual(SoloBreaks.width(of: line.text, font: light), SoloBreaks.width, "收成小字只会更窄")
                place = line.end
            }
            XCTAssertEqual(place, letters.count)
        }
    }

    /// 英文不从词中间断。
    func testWordsStayWhole() {
        let words = Set(sentences[0].split(separator: " ").map(String.init))
        for line in SoloBreaks.lines(sentences[0], font: bold) {
            for word in line.text.split(separator: " ") { XCTAssertTrue(words.contains(String(word)), String(word)) }
        }
    }

    /// 一个词一个词地来：已经出来的词还在原来那一行。
    func testWordsThatAreOutNeverMove() {
        var before: [SoloLine] = []
        var text = ""
        for word in sentences[0].split(separator: " ") {
            text += (text.isEmpty ? "" : " ") + String(word)
            let lines = SoloBreaks.lines(text, font: bold)
            for (old, new) in zip(before, lines) {
                XCTAssertEqual(old.start, new.start, text)
                XCTAssertTrue(new.text.hasPrefix(old.text), text)
            }
            before = lines
        }
    }

    func testOddTexts() {
        XCTAssertEqual(SoloBreaks.lines("", font: bold), [])
        XCTAssertEqual(SoloBreaks.lines("Hi", font: bold), [SoloLine(text: "Hi", start: 0, end: 2)])
        XCTAssertEqual(SoloBreaks.lines("Hi ", font: bold), [SoloLine(text: "Hi", start: 0, end: 2)], "末尾的空格不画")
        XCTAssertEqual(SoloBreaks.lines("Hi\nyou", font: bold), [SoloLine(text: "Hi", start: 0, end: 2), SoloLine(text: "you", start: 3, end: 6)])
        // 一个词比一行还长：只好从中间断，也不能停不下来。
        let long = String(repeating: "W", count: 90)
        let lines = SoloBreaks.lines(long, font: bold)
        XCTAssertGreaterThan(lines.count, 1)
        XCTAssertEqual(lines.map(\.text).joined(), long)
        // 表情由好几个码位拼成，不能切开。
        let family = String(repeating: "👨‍👩‍👧‍👦", count: 40)
        XCTAssertEqual(SoloBreaks.lines(family, font: bold).map(\.text).joined(), family)
        XCTAssertEqual(SoloBreaks.lines(family, font: bold).last?.end, 40)
    }

    func testJoinedStaysOneParagraph() {
        let lines = SoloBreaks.lines(sentences[2], font: bold)
        XCTAssertEqual(SoloBreaks.joined(lines).components(separatedBy: "\u{2028}").count, lines.count)
        XCTAssertFalse(SoloBreaks.joined(lines).contains("\n"), "用回车会让每行各自重新认方向")
    }

    // MARK: 收小

    /// 开头和大字一模一样，收完和小字一模一样：换成真的字时不会跳。
    func testShrinkStartsAndEndsExactly() {
        let pairs: [(large: SoloFace, small: SoloFace)] = [
            (SoloFace.translation, SoloFace.smallTranslation), (SoloFace.long, SoloFace.smallTranslation), (SoloFace.source, SoloFace.smallSource),
        ]
        for (large, small) in pairs {
            for index in 0..<6 {
                let start = SoloShrink.line(index, big: 1, top: 24, large: large, small: small, wide: 300, narrow: 214)
                XCTAssertEqual(start.bold.top, 24 + Double(index) * large.line, accuracy: 1e-9)
                XCTAssertEqual(start.bold.x, 1, accuracy: 1e-9)
                XCTAssertEqual(start.bold.y, 1, accuracy: 1e-9)
                let end = SoloShrink.line(index, big: 0, top: 19, large: large, small: small, wide: 300, narrow: 214)
                XCTAssertEqual(end.light.top, 19 + Double(index) * small.line, accuracy: 1e-9)
                XCTAssertEqual(end.light.x, 1, accuracy: 1e-9)
                XCTAssertEqual(end.light.y, 1, accuracy: 1e-9)
            }
        }
    }

    /// 一路上粗细两份一样宽、一样高，行不叠在一起，只变小不变大。
    func testCopiesStayTogether() {
        let large = SoloFace.translation, small = SoloFace.smallTranslation
        var width = Double.infinity
        for step in 0...100 {
            let big = 1 - Double(step) / 100
            let one = SoloShrink.line(0, big: big, top: 0, large: large, small: small, wide: 300, narrow: 214)
            let two = SoloShrink.line(1, big: big, top: 0, large: large, small: small, wide: 300, narrow: 214)
            XCTAssertEqual(one.bold.x * 300, one.light.x * 214, accuracy: 1e-9)
            XCTAssertEqual(one.bold.y * large.size, one.light.y * small.size, accuracy: 1e-9)
            XCTAssertLessThan(abs(one.bold.x / one.bold.y - 1), 0.06, "横竖差得不多，字不走样")
            XCTAssertEqual(two.bold.top - one.bold.top, SoloShrink.mix(small.line, large.line, big), accuracy: 1e-9)
            XCTAssertLessThan(one.bold.x * 300, width)
            width = one.bold.x * 300
        }
    }

    func testTranslationFollowsTheSource() {
        let above = (lines: 2, large: SoloFace.source, small: SoloFace.smallSource)
        XCTAssertEqual(SoloShrink.top(big: 1, large: .translation, small: .smallTranslation, above: above), 45, accuracy: 1e-9)
        XCTAssertEqual(SoloShrink.top(big: 0, large: .translation, small: .smallTranslation, above: above), 37, accuracy: 1e-9)
        XCTAssertEqual(SoloShrink.top(big: 0.5, large: .translation, small: .smallTranslation, above: nil), 0)
    }

    /// 曲线和画板上的算法对得上。
    func testCurveMatchesTheBoard() {
        let (x1, y1, x2, y2) = SoloShrink.curve
        for step in 0...1000 {
            let t = Double(step) / 1000, u = 1 - t
            let x = 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t
            let y = 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t
            XCTAssertEqual(1 - y, pow(1 - x, 3) * (1 + 3 * x), accuracy: 0.006)
        }
    }

    // MARK: 新字渐亮

    func testNewLettersBrighten() {
        var ink = SoloInk()
        ink.feed(4, at: 10, isOpen: true)
        XCTAssertEqual(ink.light(0, at: 10), SoloInk.first, accuracy: 1e-9)
        ink.feed(9, at: 10.2, isOpen: true)
        XCTAssertGreaterThan(ink.light(3, at: 10.2), 0.7)
        XCTAssertEqual(ink.light(4, at: 10.2), SoloInk.first, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(ink.until), 10.54, accuracy: 1e-9)
        XCTAssertEqual(ink.light(8, at: 10.54), 1, accuracy: 1e-9)
        for step in 0..<40 {
            let time = 10.2 + Double(step) / 100
            XCTAssertLessThanOrEqual(ink.light(8, at: time), ink.light(8, at: time + 0.01) + 1e-9, "只变亮，不闪")
        }
        ink.feed(9, at: 11, isOpen: true)
        XCTAssertNil(ink.until, "字没变，不用再画")
    }

    /// 旧句子、整句改短的，直接亮着。
    func testOldAndRewrittenLettersStayBright() {
        var ink = SoloInk()
        ink.feed(12, at: 5, isOpen: false)
        XCTAssertNil(ink.until)
        XCTAssertEqual(ink.light(3, at: 5), 1)
        ink.feed(14, at: 6, isOpen: false)
        XCTAssertLessThan(ink.light(13, at: 6), 0.1, "又长出来的照样渐亮")
        ink.feed(8, at: 6.1, isOpen: false)
        XCTAssertNil(ink.until)
    }

    func testPiecesAreTheWholeSentence() {
        let lines = SoloBreaks.lines(sentences[0], font: bold), count = sentences[0].count
        var ink = SoloInk()
        ink.feed(count - 50, at: 1, isOpen: false)
        ink.feed(count - 20, at: 2, isOpen: true)
        ink.feed(count, at: 2.1, isOpen: true)
        let pieces = ink.pieces(lines, at: 2.15)
        XCTAssertEqual(pieces.map(\.text).joined(), SoloBreaks.joined(lines))
        XCTAssertEqual(pieces.first?.light, 1)
        XCTAssertLessThan(try XCTUnwrap(pieces.last?.light), 0.4)
        XCTAssertEqual(ink.pieces(lines, at: 9).map(\.light), Array(repeating: 1, count: ink.pieces(lines, at: 9).count))
    }
}

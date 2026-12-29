import XCTest
@testable import LiveTransCore

final class LetterRowsTests: XCTestCase {
    /// 阿拉伯语 A、德语 D、英语 Y、中文 Z。
    private let letters = [0, 3, 24, 25]

    func testCrossingTheSeamMovesOneLetterOn() {
        XCTAssertEqual(LetterRows.letter(at: 3, letters: letters), 25)
        XCTAssertEqual(LetterRows.letter(at: 4, letters: letters), 26, "中文下一种是阿拉伯语：往前一个字母")
        XCTAssertEqual(LetterRows.letter(at: -1, letters: letters), -1, "往回也只走一个")
        XCTAssertEqual(LetterRows.letter(at: 1.5, letters: letters), 13.5)
        XCTAssertEqual(LetterRows.letter(at: 9, letters: letters), 55, "转了两圈")
    }

    /// 一直往前转，字母从来不往回跳，也不会一下跳很远。
    func testNeverJumps() {
        var last = LetterRows.letter(at: -8, letters: letters)
        for step in 1...1600 {
            let now = LetterRows.letter(at: -8 + Double(step) / 100, letters: letters)
            XCTAssertGreaterThanOrEqual(now, last - 1e-9)
            XCTAssertLessThan(now - last, 0.22)
            last = now
        }
    }

    func testRowChangesHalfway() {
        XCTAssertEqual(LetterRows.row(at: 25.49), 0)
        XCTAssertEqual(LetterRows.row(at: 25.51), 1)
        XCTAssertEqual(LetterRows.row(at: -0.49), 0)
        XCTAssertEqual(LetterRows.row(at: -0.51), -1)
        XCTAssertEqual(LetterRows.place(of: 26, in: 1), 0)
        XCTAssertEqual(LetterRows.place(of: 25.5, in: 0), 25.5)
    }

    /// 换排的前后两边，画的是同样两排：新的一排淡入时已经在那里了。
    func testBothRowsAreThereWhenTheyTrade() {
        XCTAssertEqual(LetterRows.pair(at: 25.49, row: 0), [0, 1])
        XCTAssertEqual(LetterRows.pair(at: 25.51, row: 1), [0, 1])
        XCTAssertEqual(LetterRows.pair(at: 3, row: 0), [-1, 0])
    }
}

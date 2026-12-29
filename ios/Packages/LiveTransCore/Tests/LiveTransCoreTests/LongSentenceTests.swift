import XCTest
@testable import LiveTransCore

final class LongSentenceTests: XCTestCase {
    /// 我方那半页：236 高，最下面 52 渐隐。
    private let near = LongSentence(page: 236, fade: 52)

    func testSentencesThatFitDoNotMove() {
        XCTAssertEqual(near.overflow(29, line: 29), 0)
        XCTAssertEqual(near.overflow(200, line: 25), 0)
        XCTAssertEqual(near.overflow(210, line: 25), 0)
        XCTAssertEqual(near.overflow(400, line: 0), 0)
    }

    /// 停在句尾时，最后一行在渐隐上方，最上面是完整的一行。
    func testLongSentenceStopsOnAWholeLineAboveTheFade() {
        for lines in 9...40 {
            let height = Double(lines) * 25
            let overflow = near.overflow(height, line: 25)
            XCTAssertGreaterThan(overflow, 0)
            XCTAssertEqual(overflow.truncatingRemainder(dividingBy: 25), 0, accuracy: 0.001)
            XCTAssertLessThanOrEqual(height - overflow, near.clear + 1.5)
            XCTAssertGreaterThan(height - overflow, near.clear - 25)
        }
    }

    /// 半页矮到只剩渐隐：最后一行留着，不整句滑出去。
    func testTheLastLineStaysOnATinyPage() {
        for page in stride(from: 0.0, through: 80, by: 4) {
            let tiny = LongSentence(page: page, fade: 52)
            XCTAssertEqual(tiny.overflow(29, line: 29), 0, "只有一行就不动")
            for lines in 2...9 {
                let height = Double(lines) * 29, overflow = tiny.overflow(height, line: 29)
                XCTAssertLessThanOrEqual(overflow, height - 29 + 0.001)
                XCTAssertGreaterThanOrEqual(overflow, 0)
            }
        }
    }

    private let rows = [LongSentence.Row(top: 0, end: 0), .init(top: 41, end: 191), .init(top: 403, end: 403), .init(top: 436, end: 436)]

    func testReadingALongSentenceStopsAnywhere() {
        XCTAssertEqual(LongSentence.rest(at: 120, from: 90, rows: rows, reading: 1), 120)
        XCTAssertEqual(LongSentence.rest(at: 41, from: 90, rows: rows, reading: 1), 41)
        XCTAssertEqual(LongSentence.rest(at: 191, from: 90, rows: rows, reading: 1), 191)
    }

    /// 用力一滑停在头或尾，不会直接滑过去；已经在头尾了才去别的句子。
    func testFlingStopsAtTheEdgeFirst() {
        XCTAssertEqual(LongSentence.rest(at: 900, from: 90, rows: rows, reading: 1), 191)
        XCTAssertEqual(LongSentence.rest(at: -80, from: 90, rows: rows, reading: 1), 41)
        XCTAssertNil(LongSentence.rest(at: 440, from: 191, rows: rows, reading: 1))
        XCTAssertNil(LongSentence.rest(at: 10, from: 41, rows: rows, reading: 1))
    }

    /// 从别的句子滑进来，停在近的那一头。
    func testEnteringALongSentenceStopsAtTheNearerEdge() {
        XCTAssertEqual(LongSentence.rest(at: 80, from: 0, rows: rows, reading: 0), 41)
        XCTAssertEqual(LongSentence.rest(at: 170, from: 403, rows: rows, reading: 2), 191)
        XCTAssertEqual(LongSentence.rest(at: 230, from: 403, rows: rows, reading: 2), 191)
        XCTAssertEqual(LongSentence.rest(at: 380, from: 191, rows: rows, reading: 1), 403)
    }

    func testShortSentencesAlignAsUsual() {
        XCTAssertNil(LongSentence.rest(at: 20, from: 0, rows: rows, reading: 0))
        XCTAssertNil(LongSentence.rest(at: 420, from: 403, rows: rows, reading: 2))
        XCTAssertNil(LongSentence.rest(at: -30, from: 0, rows: rows, reading: 0))
        XCTAssertNil(LongSentence.rest(at: 5, from: 0, rows: [], reading: nil))
    }

    /// 在长句子里上下看，定位条不动；滑过句尾才开始往下一格走。
    func testPositionStaysOnTheSentenceUntilItsEnd() {
        let tops: [Double] = [0, 41, 403], overflows: [Double] = [0, 150, 0]
        for line in [41.0, 100, 191] {
            let place = PositionBar.place(tops: tops, overflows: overflows, at: line)
            XCTAssertEqual(place.index, 1)
            XCTAssertEqual(place.fraction, 0)
        }
        XCTAssertEqual(PositionBar.place(tops: tops, overflows: overflows, at: 297).fraction, 0.5, accuracy: 0.001)
        XCTAssertEqual(PositionBar.place(tops: tops, overflows: overflows, at: 403).index, 2)
    }
}

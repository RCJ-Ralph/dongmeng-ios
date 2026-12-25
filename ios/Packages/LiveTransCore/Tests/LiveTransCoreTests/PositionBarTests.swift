import XCTest
@testable import LiveTransCore

final class PositionBarTests: XCTestCase {
    private func bar(_ count: Int) -> PositionBar {
        PositionBar(count: count, pitch: 11, travel: 260)
    }

    /// 句子多少都一样：格距不变，刻度铺满半页。
    func testTicksFillTheHalfWhateverTheCount() {
        for count in [2, 7, 25, 200] {
            XCTAssertEqual(bar(count).pitch, 11)
            XCTAssertEqual(bar(count).visible(around: 0, before: 36, after: 230), 0..<21)
        }
    }

    func testDraggingOnePitchMovesOneSentence() {
        let bar = self.bar(12)
        XCTAssertEqual(bar.index(from: 0, draggedBy: -3 * bar.pitch), 3)
        XCTAssertEqual(bar.index(from: 5, draggedBy: 2 * bar.pitch), 3)
        XCTAssertEqual(bar.index(from: 5, draggedBy: 0), 5)
    }

    func testPositionFollowsTheFingerBetweenSentences() {
        let bar = self.bar(12)
        XCTAssertEqual(bar.position(from: 2, draggedBy: -0.5 * bar.step), 2.5, accuracy: 0.001)
        XCTAssertEqual(bar.position(from: 2, draggedBy: 9_999), 0)
        XCTAssertEqual(bar.position(from: 2, draggedBy: -9_999), 11)
    }

    func testTickValueInterpolates() {
        let widths: [Double] = [18, 15, 12, 6]
        XCTAssertEqual(PositionBar.value(widths, at: 0), 18)
        XCTAssertEqual(PositionBar.value(widths, at: 0.5), 16.5, accuracy: 0.001)
        XCTAssertEqual(PositionBar.value(widths, at: 3), 6)
        XCTAssertEqual(PositionBar.value(widths, at: 40), 6)
        XCTAssertEqual(PositionBar.value([], at: 1), 0)
    }

    func testDraggingPastTheEndsStopsAtNewestAndOldest() {
        XCTAssertEqual(bar(12).index(from: 5, draggedBy: 9_999), 0)
        XCTAssertEqual(bar(12).index(from: 5, draggedBy: -9_999), 11)
    }

    func testLongConversationReachesTheOldestInOneDrag() {
        XCTAssertEqual(bar(200).index(from: 0, draggedBy: -260), 199)
        XCTAssertEqual(bar(200).index(from: 199, draggedBy: 260), 0)
    }

    func testTappingATick() {
        let bar = self.bar(12)
        XCTAssertEqual(bar.index(tappedAt: 3 * bar.pitch + 4, current: 2), 5)
        XCTAssertEqual(bar.index(tappedAt: -bar.pitch, current: 2), 1)
        XCTAssertEqual(bar.index(tappedAt: -500, current: 2), 0)
        // 点到句子后面多出来的刻度，停在最早一句。
        XCTAssertEqual(self.bar(3).index(tappedAt: 150, current: 0), 2)
    }

    func testVisibleTicks() {
        XCTAssertEqual(bar(200).visible(around: 100, before: 36, after: 230), 97..<121)
        XCTAssertEqual(bar(7).visible(around: 6, before: 36, after: 230), 3..<27)
        XCTAssertEqual(bar(0).visible(around: 0, before: 36, after: 230), 0..<0)
    }

    func testEmptyAndSingle() {
        XCTAssertEqual(bar(0).index(from: 0, draggedBy: -50), 0)
        XCTAssertEqual(bar(1).index(from: 0, draggedBy: -50), 0)
        XCTAssertEqual(bar(1).index(tappedAt: 80, current: 0), 0)
    }

    func testLongSentenceCountsWideCharactersTwice() {
        XCTAssertFalse(SubtitleSize.isLong(String(repeating: "货", count: 55)))
        XCTAssertTrue(SubtitleSize.isLong(String(repeating: "货", count: 56)))
        XCTAssertFalse(SubtitleSize.isLong(String(repeating: "a", count: 110)))
        XCTAssertTrue(SubtitleSize.isLong(String(repeating: "a", count: 111)))
    }
}

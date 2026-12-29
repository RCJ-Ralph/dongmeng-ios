import XCTest
@testable import LiveTransCore

final class PositionBarTests: XCTestCase {
    private func bar(_ count: Int) -> PositionBar {
        PositionBar(count: count, pitch: 11, travel: 260)
    }

    /// 多一句长一格，铺满半页为止；格距从头到尾不变。
    func testGrowsWithTheConversationAtTheSamePitch() {
        for (count, ticks) in [(2, 2), (7, 7), (20, 20), (25, 21), (200, 21)] {
            XCTAssertEqual(bar(count).pitch, 11)
            XCTAssertEqual(bar(count).visible(around: 0, before: 36, after: 230), 0..<ticks)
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

    /// 拖着的时候来了新句子：起点往后挪一句，正在看的不变；手指走多远换一句也不变。
    func testNewSentencesDoNotMoveTheOneBeingDragged() {
        for count in [12, 40] {
            let before = bar(count), after = before.growing(to: count + 2)
            XCTAssertEqual(after.count, count + 2)
            XCTAssertEqual(after.step, before.step)
            XCTAssertEqual(after.position(from: 5.5, draggedBy: -30), before.position(from: 3.5, draggedBy: -30) + 2, accuracy: 0.001)
        }
        XCTAssertEqual(bar(12).growing(to: 14).position(from: 5, draggedBy: -9_999), 13)
    }

    func testDragContinuesFromBetweenSentences() {
        XCTAssertEqual(bar(12).position(from: 2.5, draggedBy: -11), 3.5, accuracy: 0.001)
    }

    func testPlaceBetweenSentences() {
        let tops: [Double] = [22, 65, 98, 131]
        XCTAssertEqual(PositionBar.place(tops: tops, at: 22).index, 0)
        XCTAssertEqual(PositionBar.place(tops: tops, at: 22).fraction, 0)
        // 差一点点算对齐。
        XCTAssertEqual(PositionBar.place(tops: tops, at: 64.6).index, 1)
        XCTAssertEqual(PositionBar.place(tops: tops, at: 64.6).fraction, 0)
        XCTAssertEqual(PositionBar.place(tops: tops, at: 81.5).index, 1)
        XCTAssertEqual(PositionBar.place(tops: tops, at: 81.5).fraction, 0.5, accuracy: 0.001)
        // 两头拉过头。
        XCTAssertEqual(PositionBar.place(tops: tops, at: -30).index, 0)
        XCTAssertEqual(PositionBar.place(tops: tops, at: -30).fraction, 0)
        XCTAssertEqual(PositionBar.place(tops: tops, at: 400).index, 3)
        XCTAssertEqual(PositionBar.place(tops: tops, at: 400).fraction, 0)
        XCTAssertEqual(PositionBar.place(tops: [], at: 22).index, 0)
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
        // 点在最早一格后面的空处，也停在最早一句。
        XCTAssertEqual(self.bar(3).index(tappedAt: 150, current: 0), 2)
    }

    func testVisibleTicks() {
        XCTAssertEqual(bar(200).visible(around: 100, before: 36, after: 230), 97..<121)
        XCTAssertEqual(bar(7).visible(around: 6, before: 36, after: 230), 3..<7)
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

import XCTest
@testable import LiveTransCore

final class MonthReelTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    func testFingerScrollChangesTheTitle() {
        var reel = MonthReel(100)
        XCTAssertTrue(reel.arrive(101, at: at(0)))
        XCTAssertEqual(reel.key, 101)
        XCTAssertFalse(reel.arrive(101, at: at(1)), "同一个月不用再换")
    }

    /// 自己滚过去：路上的月份不算，到了也不用再换。
    func testMonthsPassedOnTheWayDoNotCount() {
        var reel = MonthReel(100)
        reel.jump(to: 103, at: at(0))
        for month in 101...103 { XCTAssertFalse(reel.arrive(month, at: at(0.2))) }
        XCTAssertNil(reel.settle(at: at(0.6)))
        XCTAssertEqual(reel.key, 103)
    }

    /// 半路被手指拖走，停在别的月：到点跟着换。
    func testDraggedAwayMidway() {
        var reel = MonthReel(100)
        reel.jump(to: 101, at: at(0))
        XCTAssertFalse(reel.arrive(101, at: at(0.2)))
        XCTAssertFalse(reel.arrive(102, at: at(0.4)))
        XCTAssertEqual(reel.settle(at: at(0.6)), 102)
        XCTAssertEqual(reel.key, 102)
    }

    /// 刚起步就被拖回原来的月：一路上没有新的通知，也要对回来。
    func testDraggedBackBeforeLeaving() {
        var reel = MonthReel(100)
        reel.jump(to: 101, at: at(0))
        XCTAssertEqual(reel.settle(at: at(0.6)), 100)
    }

    /// 连着换两次：前一次的到点检查不打断后一次。
    func testSecondJumpWins() {
        var reel = MonthReel(100)
        reel.jump(to: 101, at: at(0))
        _ = reel.arrive(101, at: at(0.3))
        reel.jump(to: 102, at: at(0.5))
        XCTAssertNil(reel.settle(at: at(0.6)))
        XCTAssertFalse(reel.arrive(102, at: at(0.9)))
        XCTAssertNil(reel.settle(at: at(1.1)))
        XCTAssertEqual(reel.key, 102)
    }

    /// 甩着的时候打开了年历：剩下那段惯性不带走标题，盖着时挑的月也不会被改回来。
    func testHiddenScrollDoesNotTurnTheTitle() {
        var reel = MonthReel(100)
        XCTAssertFalse(reel.arrive(102, at: at(0), isHidden: true))
        XCTAssertEqual(reel.key, 100)
        reel.jump(to: 91, at: at(1))
        XCTAssertFalse(reel.arrive(91, at: at(1), isHidden: true))
        XCTAssertNil(reel.settle(at: at(2)))
        XCTAssertEqual(reel.key, 91)
    }

    /// 第一次排版从一百年前排起，不能把标题带走。
    func testFarMonthsAreIgnored() {
        var reel = MonthReel(24000)
        XCTAssertFalse(reel.arrive(22800, at: at(0)))
        XCTAssertNil(reel.settle(at: at(5)))
        XCTAssertEqual(reel.key, 24000)
    }
}

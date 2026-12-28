import XCTest
@testable import LiveTransCore

/// 统计页翻到没取过的一周：留谁的数字。
final class LastShownTests: XCTestCase {
    func testKeepsTheOldPageOnlyWhileWaiting() {
        var last = LastShown<Int>()
        XCTAssertNil(last.source(for: 0, .waiting), "第一次进来没有旧的可留")
        last.see(0, .waiting)
        last.see(0, .ready)
        XCTAssertEqual(last.source(for: 0, .ready), 0)
        XCTAssertEqual(last.source(for: 1, .waiting), 0)
        last.see(1, .waiting)
        XCTAssertEqual(last.source(for: 1, .ready), 1)
    }

    /// 快翻两周：中间那周没显示过，留的一直是最早那份；中间那周晚到也不会盖上来。
    func testFlippingFastKeepsWhatWasReallyShown() {
        var last = LastShown<Int>()
        last.see(0, .ready)
        last.see(1, .waiting)
        last.see(2, .waiting)
        XCTAssertEqual(last.page, 0)
        XCTAssertEqual(last.source(for: 2, .waiting), 0)
        last.see(2, .ready)
        XCTAssertEqual(last.source(for: 3, .waiting), 2)
    }

    /// 取不到：旧数字不留；再翻走也不会又冒出来。
    func testFailureDropsTheOldPage() {
        var last = LastShown<Int>()
        last.see(0, .ready)
        last.see(1, .waiting)
        XCTAssertNil(last.source(for: 1, .failed))
        last.see(1, .failed)
        XCTAssertNil(last.source(for: 2, .waiting))
    }

    /// 等过才到的那页柱子要长；已经取过的、翻走再翻回来的不长。
    func testOnlyAPageThatWasWaitedForGrows() {
        var last = LastShown<Int>()
        last.see(0, .ready)
        XCTAssertNil(last.waited)
        last.see(1, .waiting)
        last.see(1, .ready)
        XCTAssertEqual(last.waited, 1)
        last.see(0, .ready)
        XCTAssertNil(last.waited)
        last.see(1, .ready)
        XCTAssertNil(last.waited)
    }
}

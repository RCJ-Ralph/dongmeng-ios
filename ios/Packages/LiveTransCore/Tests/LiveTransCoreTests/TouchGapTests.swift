import XCTest
@testable import LiveTransCore

/// 松手没送到 App 时，下一次点按会接在上一次滑动后面。要认得出来，又不能冤枉真的手指。
final class TouchGapTests: XCTestCase {
    /// 往左划到 -80，每 16 毫秒一步。
    private func swiped() -> TouchGap {
        var gap = TouchGap(x: 340, y: 300, at: 10)
        for step in 1...10 { gap.move(x: 340 - Double(step) * 8, y: 300, at: 10 + Double(step) * 0.016) }
        return gap
    }

    /// 停在半路好几秒，一步跨到别处：那是下一次点按。
    func testATapAfterALostReleaseIsBroken() {
        var gap = swiped()
        XCTAssertFalse(gap.isBroken)
        gap.move(x: 110, y: 300, at: 15)
        XCTAssertTrue(gap.isBroken)
        // 点完松开，还是作废的。
        gap.move(x: 110, y: 300, at: 15.08)
        XCTAssertTrue(gap.isBroken, "后面不再变回来")
        // 手指停着时也会报没挪窝的步子，照样算停着。
        gap = swiped()
        for step in 1...40 { gap.move(x: 260 + Double(step % 2), y: 300, at: 10.2 + Double(step) * 0.05) }
        gap.move(x: 110, y: 420, at: 12.3)
        XCTAssertTrue(gap.isBroken, "原地轻轻抖不算动过")
    }

    /// 真的停住好几秒再快划：中间每一步都有，不算。
    func testARestThenAFlickIsReal() {
        var gap = swiped(), x = 260.0
        for (step, length) in [6.0, 18, 30, 40, 43, 43].enumerated() {
            x -= length
            gap.move(x: x, y: 300, at: 15 + Double(step) * 0.016)
        }
        XCTAssertFalse(gap.isBroken)
    }

    /// 手机忙，整个滑动并成一步送来：手指没停过，不算。
    func testASwipeMergedIntoOneStepIsReal() {
        var gap = TouchGap(x: 340, y: 300, at: 10)
        gap.move(x: 90, y: 300, at: 10.5)
        XCTAssertFalse(gap.isBroken)
        gap = swiped()
        gap.move(x: 60, y: 300, at: 10.9)
        XCTAssertFalse(gap.isBroken, "停了不到 1 秒")
    }

    /// 慢慢挪着的不是停着；停久了只挪一点的也不算。
    func testSlowOrSmallMovesAreReal() {
        var gap = swiped()
        for step in 1...8 { gap.move(x: 260 - Double(step) * 4, y: 300, at: 10.2 + Double(step) * 0.5) }
        gap.move(x: 160, y: 300, at: 14.7)
        XCTAssertFalse(gap.isBroken, "一直在挪")
        gap = swiped()
        gap.move(x: 220, y: 300, at: 15)
        XCTAssertFalse(gap.isBroken, "只挪了 40")
    }
}

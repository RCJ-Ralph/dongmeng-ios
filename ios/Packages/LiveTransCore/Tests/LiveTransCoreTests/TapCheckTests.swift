import XCTest
@testable import LiveTransCore

final class TapCheckTests: XCTestCase {
    private func touch(down: Double, up: Double, seen: Double, way: [Double] = []) -> TapCheck {
        var check = TapCheck()
        check.press(at: down)
        way.forEach { check.move(to: $0) }
        check.release(at: up, seen: seen)
        return check
    }

    /// 手指只碰了 0.08 秒，App 晚了 2 秒才处理到：还是点。
    func testLateHandlingIsStillATap() {
        XCTAssertTrue(touch(down: 10, up: 10.08, seen: 12).isTap(now: 12.01, within: TapCheck.hold))
    }

    /// 按了 1 秒，不管处理得多晚都是长按。没有长按菜单的地方照旧算点。
    func testHoldIsNotATap() {
        XCTAssertFalse(touch(down: 10, up: 11, seen: 11).isTap(now: 11, within: TapCheck.hold))
        XCTAssertFalse(touch(down: 10, up: 11, seen: 13).isTap(now: 13.2, within: TapCheck.hold))
        XCTAssertTrue(touch(down: 10, up: 11, seen: 11).isTap(now: 11))
    }

    /// 挪过 10 是滑；划出去又划回来也是。手抖一点点还算点。
    func testSwipeIsNotATap() {
        XCTAssertFalse(touch(down: 10, up: 10.05, seen: 12, way: [24]).isTap(now: 12))
        XCTAssertFalse(touch(down: 10, up: 10.3, seen: 10.3, way: [6, 40, 2]).isTap(now: 10.3))
        XCTAssertTrue(touch(down: 10, up: 10.1, seen: 10.1, way: [3, 9]).isTap(now: 10.1))
    }

    /// 上一下的账不带到下一下，也不带给旁白、键盘。
    func testEachTouchStartsClean() {
        var check = touch(down: 10, up: 11, seen: 11, way: [80])
        XCTAssertTrue(check.isTap(now: 11.6, within: TapCheck.hold))
        check.press(at: 11.1)
        check.release(at: 11.2, seen: 11.2)
        XCTAssertTrue(check.isTap(now: 11.2, within: TapCheck.hold))
        XCTAssertTrue(TapCheck().isTap(now: 5, within: TapCheck.hold))
    }

    /// 松手还没轮到处理：按现在算。
    func testStillDown() {
        var check = TapCheck()
        check.press(at: 10)
        XCTAssertTrue(check.isDown)
        XCTAssertTrue(check.isTap(now: 10.2, within: TapCheck.hold))
        XCTAssertFalse(check.isTap(now: 10.6, within: TapCheck.hold))
        check.move(to: 11)
        XCTAssertFalse(check.isTap(now: 10.2))
    }
}

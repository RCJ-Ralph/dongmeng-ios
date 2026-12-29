import XCTest
@testable import LiveTransCore

final class NoticeTouchTests: XCTestCase {
    private func touch(born: Double = 0, down: Double, up: Double, seen: Double) -> NoticeTouch {
        var touch = NoticeTouch()
        touch.appear(at: born)
        touch.press(at: down)
        touch.release(at: up, seen: seen)
        return touch
    }

    /// 手指只碰了 0.08 秒，App 晚了 0.6 秒才处理到松手：还是点。
    func testLateHandlingIsStillATap() {
        XCTAssertTrue(touch(down: 10, up: 10.08, seen: 10.68).isTap(now: 10.69))
    }

    /// 真按了很久不算，处理得晚也不会混成点。
    func testRealHoldIsNotATap() {
        XCTAssertFalse(touch(down: 10, up: 10.6, seen: 10.6).isTap(now: 10.6))
        XCTAssertFalse(touch(down: 10, up: 10.6, seen: 11.4).isTap(now: 11.41))
        XCTAssertTrue(touch(down: 10, up: 10.45, seen: 10.45).isTap(now: 10.45))
    }

    /// 刚冒出来的第 1 秒点不动；按手指离开的时刻算，处理得晚也不放过。
    func testJustAppearedDoesNotCount() {
        XCTAssertFalse(touch(born: 10, down: 10.5, up: 10.6, seen: 10.6).isTap(now: 10.6))
        XCTAssertFalse(touch(born: 10, down: 10.5, up: 10.6, seen: 11.2).isTap(now: 11.21))
        XCTAssertTrue(touch(born: 10, down: 11, up: 11.1, seen: 11.1).isTap(now: 11.1))
    }

    /// 键盘、开关控制没有手指：只看是不是刚冒出来。
    func testWithoutAFinger() {
        var touch = NoticeTouch()
        XCTAssertTrue(touch.isTap(now: 5))
        touch.appear(at: 5)
        XCTAssertFalse(touch.isTap(now: 5.5))
        XCTAssertTrue(touch.isTap(now: 6))
        // 上一次松手很久以前了，也不算手指。
        touch.press(at: 7)
        touch.release(at: 9, seen: 9)
        XCTAssertTrue(touch.isTap(now: 20))
    }

    /// 松手还没轮到处理：按现在算。
    func testStillDown() {
        var touch = NoticeTouch()
        touch.press(at: 10)
        XCTAssertTrue(touch.isDown)
        XCTAssertTrue(touch.isTap(now: 10.3))
        XCTAssertFalse(touch.isTap(now: 10.6))
    }
}

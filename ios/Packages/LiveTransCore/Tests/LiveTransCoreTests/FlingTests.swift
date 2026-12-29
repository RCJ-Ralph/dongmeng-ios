import XCTest
@testable import LiveTransCore

final class FlingTests: XCTestCase {
    func testStillHandGivesNoSpeed() {
        XCTAssertEqual(Fling.initialVelocity(from: 0.4, to: 0, speed: 0), 0)
        XCTAssertEqual(Fling.initialVelocity(from: 1, to: 1, speed: 3), 0)
    }

    /// 往终点甩是正的，往反方向甩是负的，乘回剩下的路就是手指的速度。
    func testSpeedIsCarriedOver() {
        XCTAssertEqual(Fling.initialVelocity(from: 0.5, to: 0, speed: -2), 4, accuracy: 1e-9)
        XCTAssertEqual(Fling.initialVelocity(from: 0.5, to: 1, speed: -2), -4, accuracy: 1e-9)
        XCTAssertEqual(Fling.initialVelocity(from: 0.25, to: 1, speed: 3) * 0.75, 3, accuracy: 1e-9)
    }

    /// 停住再抬手才算停住；边动边抬手、还没抬手、又动起来都不算。
    func testFingerHeldStillBeforeLifting() {
        var touch = TouchRest()
        XCTAssertFalse(touch.wasStill)
        touch.move(at: 10)
        XCTAssertFalse(touch.wasStill, "还按着")
        touch.lift(at: 10.02)
        XCTAssertFalse(touch.wasStill, "甩出去的")
        touch.move(at: 20)
        XCTAssertFalse(touch.wasStill, "又按上来")
        touch.lift(at: 20.33)
        XCTAssertTrue(touch.wasStill, "停住再抬手")
    }
}

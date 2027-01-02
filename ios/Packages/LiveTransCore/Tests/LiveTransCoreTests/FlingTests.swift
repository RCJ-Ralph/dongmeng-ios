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

    /// 53037974075 的真记录：手指 422 毫秒停下、656 毫秒抬起，App 忙，最后一步连停着的那段一起到，盖的是 655。
    func testStillHandIsSeenInOneLateStep() {
        func at(_ time: Double, _ y: Double) -> TouchRest.Sample { .init(time: time, place: CGPoint(x: 196, y: y)) }
        var touch = TouchRest()
        touch.move([at(0.038, 208.3)])
        touch.move([at(0.355, 309.6), at(0.372, 314.0)])
        let held = stride(from: 0.439, through: 0.655, by: 0.018).map { at($0, 324.3) }
        touch.move([at(0.388, 318.0), at(0.405, 321.6), at(0.422, 324.3)] + held)
        touch.lift(at: 0.656)
        XCTAssertTrue(touch.wasStill, "停了 0.23 秒")
    }

    /// 停着的那段分两次到，也接着上一次的位置看；到最后还在动的照样不算停住。
    func testLateStepsStillCountRealMoves() {
        func at(_ time: Double, _ y: Double) -> TouchRest.Sample { .init(time: time, place: CGPoint(x: 196, y: y)) }
        var held = TouchRest()
        held.move([at(1, 100), at(1.02, 120)])
        held.move([at(1.1, 120), at(1.2, 120)])
        held.lift(at: 1.21)
        XCTAssertTrue(held.wasStill)
        var moving = TouchRest()
        moving.move([at(1, 100), at(1.1, 120), at(1.2, 140)])
        moving.lift(at: 1.21)
        XCTAssertFalse(moving.wasStill, "甩出去的")
        var nudged = TouchRest()
        nudged.move([at(1, 100), at(1.1, 100), at(1.2, 100.3)])
        nudged.lift(at: 1.21)
        XCTAssertFalse(nudged.wasStill, "抬手前又动了一点，和以前一样算在动")
    }
}

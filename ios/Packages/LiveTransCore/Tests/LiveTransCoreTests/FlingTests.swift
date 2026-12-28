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
}

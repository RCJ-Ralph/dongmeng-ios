import XCTest
@testable import LiveTransCore

final class CapsuleCoverTests: XCTestCase {
    /// 正中间在原来的地方淡完；圆键底下和右边一直盖着。
    func testMiddleEndsAtTheEdge() {
        XCTAssertEqual(CapsuleCover.alpha(x: -CapsuleCover.clear, y: 0), 1)
        XCTAssertEqual(CapsuleCover.alpha(x: -CapsuleCover.reach, y: 0), 0)
        XCTAssertEqual(CapsuleCover.alpha(x: 40, y: 22), 1)
        XCTAssertEqual(CapsuleCover.alpha(x: -22, y: 0), 1)
    }

    /// 换到面对面、换回来：淡出一直比商标键先一步，键背后看不到胶囊；越长越大、越来越深；长好就是平时那条圆弧，不跳。
    func testBloomLeadsTheKey() {
        XCTAssertEqual(CapsuleCover.bloom(0).depth, 0)
        XCTAssertEqual(CapsuleCover.bloom(1).size, 1, accuracy: 1e-9)
        XCTAssertEqual(CapsuleCover.bloom(1).depth, 1, accuracy: 1e-9)
        var last = CapsuleCover.bloom(0)
        for step in 1...100 {
            let key = Double(step) / 100, now = CapsuleCover.bloom(key)
            XCTAssertGreaterThanOrEqual(now.size, last.size)
            XCTAssertGreaterThanOrEqual(now.depth, last.depth)
            XCTAssertGreaterThanOrEqual(now.depth, CGFloat(ModeSwitch.soft(key, 0.1, 0.65)) - 1e-9)
            last = now
        }
    }

    /// 圆心对准最左边那枚键：平时是商标键，展开后是菜单键。
    func testCenterFollowsTheLeftmostKey() {
        XCTAssertEqual(CapsuleCover.key(fan: 0, notice: 0), 355)
        XCTAssertEqual(CapsuleCover.key(fan: 1, notice: 0), 299)
        XCTAssertEqual(CapsuleCover.key(fan: 0, notice: 1), 299)
        XCTAssertEqual(CapsuleCover.key(fan: 0, notice: 0) - CapsuleCover.clear, CapsuleYield.edge(fan: 0, notice: 0))
    }

    /// 边是弧：上下两头比中间更靠近圆键，上下对称，离圆键中心一样远的地方一样淡。
    func testEdgeFollowsTheKey() {
        let half = CapsuleFlow.height / 2
        func solid(_ y: CGFloat) -> CGFloat { stride(from: -CapsuleCover.reach, to: 0, by: 0.05).first { CapsuleCover.alpha(x: $0, y: y) >= 0.999 } ?? 0 }
        XCTAssertGreaterThan(solid(half) - solid(0), 6)
        XCTAssertEqual(solid(half), solid(-half))
        XCTAssertEqual(CapsuleCover.alpha(x: -42, y: 0), CapsuleCover.alpha(x: -42 * 0.8, y: 42 * 0.6), accuracy: 0.001)
    }

    /// 一路只会越来越实，没有跳。
    func testFadeOnlyGrows() {
        var last: CGFloat = 0
        for x in stride(from: -CapsuleCover.reach - 5, through: 0, by: 0.25) {
            let now = CapsuleCover.alpha(x: x, y: 0)
            XCTAssertGreaterThanOrEqual(now, last)
            XCTAssertLessThan(now - last, 0.03)
            last = now
        }
    }
}

import XCTest
@testable import LiveTransCore

final class CapsuleCoverTests: XCTestCase {
    /// 正中间在原来的地方淡完；圆键底下和右边一直盖着。
    func testMiddleEndsAtTheEdge() {
        XCTAssertEqual(CapsuleCover.alpha(x: -CapsuleCover.center, y: 0), 1)
        XCTAssertEqual(CapsuleCover.alpha(x: -CapsuleCover.reach, y: 0), 0)
        XCTAssertEqual(CapsuleCover.alpha(x: 40, y: 22), 1)
        XCTAssertEqual(CapsuleCover.alpha(x: -22, y: 0), 1)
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

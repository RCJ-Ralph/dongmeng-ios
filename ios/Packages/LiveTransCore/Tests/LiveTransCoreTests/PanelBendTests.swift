import CoreGraphics
import XCTest
@testable import LiveTransCore

final class PanelBendTests: XCTestCase {
    func testFlatIsAStraightLine() {
        let bend = PanelBend(0)
        XCTAssertEqual(bend.top, 701)
        XCTAssertEqual(bend.curvature, 0)
        let spot = PanelBend.spot(apex: CGPoint(x: 196.5, y: bend.top), curvature: bend.curvature, arc: 100)
        XCTAssertEqual(spot, PanelBend.Spot(point: CGPoint(x: 296.5, y: 701), degrees: 0))
    }

    /// 展开后和转盘定稿的几个圆重合：圆盘 230.4、刻度 236.39、语言名 258.7。
    func testRoundMatchesTheDial() {
        let bend = PanelBend(1)
        XCTAssertEqual(bend.top, 593)
        XCTAssertEqual(1 / bend.curvature, 230.4, accuracy: 0.1)
        XCTAssertEqual(1 / bend.curvature(outward: 6), 236.39, accuracy: 0.1)
        XCTAssertEqual(1 / bend.curvature(outward: 28.3), 258.7, accuracy: 0.1)
        let radius: CGFloat = 1 / bend.curvature
        let edge = PanelBend.spot(apex: CGPoint(x: 196.5, y: bend.top), curvature: bend.curvature,
                                  arc: radius * asin(196.5 / radius))
        XCTAssertEqual(edge.point.x, 393, accuracy: 0.01)
        XCTAssertEqual(edge.point.y, 703.1, accuracy: 0.1)
    }

    /// 中间没有突然跳动：每走一小步，上沿各处都只动一点点，而且一直往上。
    func testMovesWithoutJumps() {
        var last = PanelBend(0)
        for step in 1...200 {
            let next = PanelBend(CGFloat(step) / 200)
            for arc in stride(from: CGFloat(-190), through: 190, by: 38) {
                let a = PanelBend.spot(apex: CGPoint(x: 196.5, y: last.top), curvature: last.curvature, arc: arc)
                let b = PanelBend.spot(apex: CGPoint(x: 196.5, y: next.top), curvature: next.curvature, arc: arc)
                XCTAssertLessThan(hypot(a.point.x - b.point.x, a.point.y - b.point.y), 1.2)
                XCTAssertLessThan(abs(a.degrees - b.degrees), 0.5)
            }
            XCTAssertLessThan(next.top, last.top)
            last = next
        }
    }

    func testRampAndClamp() {
        XCTAssertEqual(PanelBend(-0.2).progress, 0)
        XCTAssertEqual(PanelBend(1.01).progress, 1.01)
        XCTAssertEqual(PanelBend(0.2).ramp(0.3, 0.9), 0)
        XCTAssertEqual(PanelBend(0.6).ramp(0.3, 0.9), 0.5, accuracy: 0.0001)
        XCTAssertEqual(PanelBend(1).ramp(0.3, 0.9), 1)
    }
}

import CoreGraphics
import XCTest
@testable import LiveTransCore

final class NoticeRowTests: XCTestCase {
    private func makeRow(_ progress: CGFloat, ring: CGFloat = 1, unit: CGFloat = 1) -> NoticeRow {
        NoticeRow(bend: PanelBend(progress), ring: ring, size: CGSize(width: 393 * unit, height: 852 * unit),
                  unit: unit, inset: 16 * unit)
    }

    /// 收成一条：底栏上面 12，菜单键右边距 16，胶囊在它左边 12。
    func testFlat() {
        let row = makeRow(0)
        XCTAssertEqual(row.curvature, 0)
        XCTAssertEqual(row.spot(row.key).point, CGPoint(x: 355, y: 667))
        XCTAssertEqual(row.spot(row.end).point.x, 321, accuracy: 0.001)
        let box = row.band(from: row.end - 160, to: row.end, thickness: 44).boundingBoxOfPath
        XCTAssertEqual(box.minX, 161, accuracy: 0.01)
        XCTAssertEqual(box.maxX, 321, accuracy: 0.01)
        XCTAssertEqual(box.minY, 645, accuracy: 0.01)
        XCTAssertEqual(box.maxY, 689, accuracy: 0.01)
    }

    /// 展开：和圆盘同心，离语言名外沿 12；菜单键还在同一个 x，图标转 31° 左右（画板上量的）。
    func testRound() {
        let row = makeRow(1)
        let radius = 1 / row.curvature
        XCTAssertEqual(radius, 230.4 + 39.8 + 34, accuracy: 0.1)
        XCTAssertEqual(row.apex.y + radius, 593 + 230.4, accuracy: 0.1)
        let key = row.spot(row.key)
        XCTAssertEqual(key.point.x, 355, accuracy: 0.001)
        XCTAssertEqual(key.degrees, 31.4, accuracy: 0.1)
        XCTAssertEqual(row.key - row.end, 34, accuracy: 0.001)
    }

    /// 刚切进面对面的弧形没有语言名，贴着圆盘。
    func testArcWithoutRing() {
        XCTAssertEqual(1 / makeRow(1, ring: 0).curvature, 264.4, accuracy: 0.1)
    }

    /// 弯了以后每一处还是一样厚。
    func testThicknessStaysTheSame() {
        for progress in [CGFloat(0), 0.4, 1] {
            let row = makeRow(progress)
            for s in stride(from: CGFloat(-140), through: 120, by: 20) {
                let top = row.spot(s, out: 22).point, bottom = row.spot(s, out: -22).point
                XCTAssertEqual(hypot(top.x - bottom.x, top.y - bottom.y), 44, accuracy: 0.001)
            }
        }
    }

    /// 从直到弯没有突然跳动，别的屏宽上菜单键也不动 x。
    func testMovesWithoutJumps() {
        for unit in [CGFloat(1), 430.0 / 393] {
            var last = makeRow(0, unit: unit)
            for step in 1...200 {
                let next = makeRow(CGFloat(step) / 200, unit: unit)
                XCTAssertEqual(next.spot(next.key).point.x, (393 - 16) * unit - 22, accuracy: 0.01)
                for back in stride(from: CGFloat(0), through: 270, by: 30) {
                    let a = last.spot(last.end - back).point, b = next.spot(next.end - back).point
                    XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 2)
                }
                last = next
            }
        }
    }

    /// iPhone SE 这种矮屏：转盘展开时胶囊还在我方这一半，也不压到语言名；别的机型不受影响。
    func testStaysInTheNearHalf() {
        for (width, height) in [(375.0, 667.0), (375, 812), (393, 852), (402, 874), (430, 932), (440, 956)] {
            let unit = CGFloat(width / 393), size = CGSize(width: width, height: height)
            for progress in stride(from: CGFloat(0), through: 1.06, by: 0.02) {
                let bend = PanelBend(progress)
                let row = NoticeRow(bend: bend, ring: 1, size: size, unit: unit, inset: 16 * unit)
                let top = row.apex.y - NoticeRow.height / 2
                // 弹簧冲过头的那一下（超过 1）可以多出去一点点。
                XCTAssertGreaterThanOrEqual(top, size.height / 2 - (progress > 1.001 ? 7 : 0.01), "\(width)×\(height) \(progress)")
                let ring = size.height - (852 - bend.top) * unit - NoticeRow.ringHeight * progress * unit
                XCTAssertGreaterThan(ring - top - NoticeRow.height, 1.99, "\(width)×\(height) \(progress) 不压到语言名")
            }
        }
    }

    func testStraightRow() {
        let row = NoticeRow(straightAt: 82, width: 393, inset: 16)
        XCTAssertEqual(row.spot(row.key).point, CGPoint(x: 355, y: 82), "缩放键")
        XCTAssertEqual(row.spot(row.end).point, CGPoint(x: 321, y: 82), "胶囊右端离缩放键 12")
        // 只剩 44 长时是一个圆。
        let box = row.band(from: row.end - 44, to: row.end, thickness: 44).boundingBoxOfPath
        XCTAssertEqual(box.width, 44, accuracy: 0.01)
        XCTAssertEqual(box.height, 44, accuracy: 0.01)
    }
}

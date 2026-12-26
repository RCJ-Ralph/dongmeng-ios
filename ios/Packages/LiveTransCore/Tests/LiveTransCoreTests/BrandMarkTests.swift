import XCTest
@testable import LiveTransCore

/// 数值由画板「专注界面」的脚本算出来。
final class BrandMarkTests: XCTestCase {
    private func assert(_ point: CGPoint, _ x: CGFloat, _ y: CGFloat, line: UInt = #line) {
        XCTAssertEqual(point.x, x, accuracy: 0.002, line: line)
        XCTAssertEqual(point.y, y, accuracy: 0.002, line: line)
    }

    func testRestsAsTheLogo() {
        let mark = BrandMark()
        XCTAssertEqual(mark.dots.count, 19)
        XCTAssertTrue(mark.strokes.isEmpty)
        XCTAssertTrue(mark.dots.allSatisfy { $0.radius == 1.4 })
        assert(mark.dots[0].center, -4.2, -7.275)
        assert(mark.dots[11].center, 8.4, 0)
        // 转六分之一圈和原来是同一个图形。
        for dot in mark.dots {
            let turn = CGFloat.pi / 3
            let spun = CGPoint(x: dot.center.x * cos(turn) - dot.center.y * sin(turn), y: dot.center.x * sin(turn) + dot.center.y * cos(turn))
            XCTAssertTrue(mark.dots.contains { hypot($0.center.x - spun.x, $0.center.y - spun.y) < 0.01 })
        }
    }

    func testFoldsIntoACross() {
        let half = BrandMark(fold: 0.5)
        assert(half.dots[0].center, -4.85, -5.985)
        assert(half.dots[1].center, 1.98, -4.665)
        assert(half.dots[11].center, 5.74, 2.64)
        XCTAssertEqual(half.dots[0].radius, 1.1476, accuracy: 0.0005)
        assert(half.strokes[0][20], 0.817, -0.817)

        let cross = BrandMark(fold: 1)
        assert(cross.strokes[0][20], 5.23, -5.23)
        assert(cross.strokes[1][0], -5.23, -5.23)
        // 点都落在两笔上，而且和笔画一样粗。
        for dot in cross.dots {
            XCTAssertEqual(abs(dot.center.x), abs(dot.center.y), accuracy: 0.001)
            XCTAssertEqual(dot.radius, BrandMark.strokeWidth / 2, accuracy: 0.0001)
        }
        XCTAssertEqual(BrandMark(fold: 1.1), cross, "弹簧过头也还是「×」")
    }

    func testCurlsWhileSpinning() {
        let fast = BrandMark(fold: 0.5, spin: 400)
        assert(fast.dots[0].center, -6.795, -3.628)
        assert(fast.dots[11].center, 6.284, 0.653)
        assert(fast.strokes[0][20], 0.452, -1.064)
        assert(fast.strokes[1][15], 0.479, 0.323)
        let back = BrandMark(fold: 0.7, spin: -600)
        assert(back.dots[1].center, 3.77, -2.486)
        assert(back.strokes[1][0], -1.361, -4.409)
    }

    func testTurnsLikeAGear() {
        XCTAssertEqual(BrandMark.gear(at: 3), 0)
        XCTAssertEqual(BrandMark.gear(at: 3.5), 30)
        XCTAssertEqual(BrandMark.gear(at: -0.25), 45)
        XCTAssertEqual(BrandMark.degrees(tilt: 31, gear: 30), 61)
        XCTAssertEqual(BrandMark.degrees(tilt: 31, gear: 30, fold: 1), 90)
        XCTAssertEqual(BrandMark.degrees(tilt: 0, focus: 1), -180)
    }
}

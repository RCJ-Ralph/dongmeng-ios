import XCTest
@testable import LiveTransCore

/// 数值由画板「专注界面」的脚本算出来。
final class KeyMarkTests: XCTestCase {
    private func assert(_ point: CGPoint, _ x: CGFloat, _ y: CGFloat, line: UInt = #line) {
        XCTAssertEqual(point.x, x, accuracy: 0.002, line: line)
        XCTAssertEqual(point.y, y, accuracy: 0.002, line: line)
    }

    func testRestsAsTheLogo() {
        let mark = KeyMark()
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
        let half = KeyMark(fold: 0.5)
        assert(half.dots[0].center, -4.85, -5.985)
        assert(half.dots[1].center, 1.98, -4.665)
        assert(half.dots[11].center, 5.74, 2.64)
        XCTAssertEqual(half.dots[0].radius, 1.1476, accuracy: 0.0005)
        assert(half.strokes[0][20], 0.817, -0.817)

        let cross = KeyMark(fold: 1)
        assert(cross.strokes[0][20], 5.23, -5.23)
        assert(cross.strokes[1][0], -5.23, -5.23)
        // 点都落在两笔上，而且和笔画一样粗。
        for dot in cross.dots {
            XCTAssertEqual(abs(dot.center.x), abs(dot.center.y), accuracy: 0.001)
            XCTAssertEqual(dot.radius, KeyMark.strokeWidth / 2, accuracy: 0.0001)
        }
        XCTAssertEqual(KeyMark(fold: 1.1), cross, "弹簧过头也还是「×」")
    }

    func testCurlsWhileSpinning() {
        let fast = KeyMark(fold: 0.5, spin: 400)
        assert(fast.dots[0].center, -6.795, -3.628)
        assert(fast.dots[11].center, 6.284, 0.653)
        assert(fast.strokes[0][20], 0.452, -1.064)
        assert(fast.strokes[1][15], 0.479, 0.323)
        let back = KeyMark(fold: 0.7, spin: -600)
        assert(back.dots[1].center, 3.77, -2.486)
        assert(back.strokes[1][0], -1.361, -4.409)
    }

    /// 换到面对面时，点从正中旋着散开，外圈慢半拍。
    func testBloomsFromTheMiddle() {
        let early = KeyMark(bloom: 0.3)
        assert(early.dots[0].center, 0, 0)
        assert(early.dots[4].center, -0.038, 0.0178)
        XCTAssertEqual(early.dots[9].radius, 0.5807, accuracy: 0.002)
        let half = KeyMark(bloom: 0.5)
        assert(half.dots[0].center, -0.8353, 0.2555)
        assert(half.dots[4].center, -1.7608, -0.3336)
        assert(half.dots[11].center, 0.1964, -0.8512)
        XCTAssertEqual(half.dots[0].radius, 0.2329, accuracy: 0.002)
        let late = KeyMark(bloom: 0.7)
        assert(late.dots[0].center, -4.3032, -1.6793)
        assert(late.dots[11].center, 3.6061, -2.887)
        XCTAssertEqual(KeyMark(bloom: 1), KeyMark())
    }

    func testTurnsLikeAGear() {
        XCTAssertEqual(KeyMark.gear(at: 3), 0)
        XCTAssertEqual(KeyMark.gear(at: 3.5), 30)
        XCTAssertEqual(KeyMark.gear(at: -0.25), 45)
        XCTAssertEqual(KeyMark.degrees(tilt: 31, gear: 30), 61)
        XCTAssertEqual(KeyMark.degrees(tilt: 31, gear: 30, fold: 1), 90)
        XCTAssertEqual(KeyMark.degrees(tilt: 0, focus: 1), -180)
    }
}

import XCTest
@testable import LiveTransCore

/// 拉中线：算法照画板脚本（「中线可拉」，2026-12-29）。
final class MidlineTests: XCTestCase {
    private let frame = 1.0 / 120
    private let limits = MidlineLimits(low: -186, high: 190)

    /// 和画板脚本一帧一帧对：拉过头、停、往回过正中、停、松手。每 10 帧记一行：
    /// 第几帧、位置、长开多少、亮度、中心、第 0/8/16/24/32 点画出来弯多少。
    func testMatchesTheBoardScript() {
        let expected: [[Double]] = [
            [10, 88.635, 0.5107, 0.8111, 167.5, -5.5539, -4.3261, -0.3577, -4.0446, -5.521],
            [20, 168.9852, 0.8461, 0.9643, 167.5, -8.5594, -6.6482, -0.528, -6.086, -8.2383],
            [30, 206.6034, 0.9597, 0.9933, 167.5, -6.3046, -4.4095, -0.3122, -3.8235, -5.7772],
            [40, 206.6035, 0.9905, 0.9987, 175.378, 0.2298, 0.0548, -0.0288, 0.2333, 0.4128],
            [50, 206.6035, 0.998, 0.9998, 185.33, 0.8556, 0.6085, 0.0664, 0.2681, 0.5338],
            [60, 179, 0.9996, 1, 171.695, 0.928, 0.8477, 0.1089, 0.5997, 0.7476],
            [70, 109, 0.9999, 1, 151.84, 6.1912, 4.1223, 0.4582, 4.682, 6.0943],
            [80, 39, 1, 1, 131.843, 6.2337, 3.0768, 1.6286, 6.8117, 8.0147],
            [90, -31, 1, 1, 111.843, 3.5795, 1.0487, 3.1919, 7.3014, 8.1962],
            [100, -31, 1, 1, 107.598, 0.0529, 0.081, 1.651, 4.5861, 5.659],
            [110, -31, 1, 0.4688, 107.502, 0.1934, 0.0023, -0.0412, -0.5866, -0.7243],
            [120, -31, 1, 0.2198, 107.5, 0.0002, 0.0001, -0.0004, -0.0129, 0.0938],
            [130, -31, 1, 0.103, 107.5, 0, 0, 0, 0, 0.0001],
            [140, -31, 1, 0.0483, 107.5, 0, 0, 0, 0, 0],
            [150, -31, 1, 0.0226, 107.5, 0, 0, 0, 0, 0],
            [160, -31, 0.6187, 0.0106, 107.5, 0, 0, 0, 0, 0]
        ]
        var motion = MidlineMotion(), beats = motion.press(x: 167.5, gap: 9, at: 0, limits: limits), count = 0, row = 0
        func check() {
            guard count % 10 == 0, row < expected.count else { return }
            let curve = motion.curve, want = expected[row]
            let got = [Double(count), motion.offset, motion.grow, motion.glow, motion.center] + [0, 8, 16, 24, 32].map { curve[$0] }
            for (index, value) in got.enumerated() { XCTAssertEqual(value, want[index], accuracy: 0.01, "第 \(count) 帧第 \(index) 个数") }
            row += 1
        }
        var x = 167.5, moved = 0.0
        for (frames, dx, dy) in [(30, 0.0, 8.0), (20, 1, 0), (40, -2, -7), (10, 0, 0)] {
            for _ in 0..<frames {
                x += dx
                moved += dy
                beats += motion.drag(x: x, moved: moved)
                beats += motion.step(frame)
                count += 1
                check()
            }
        }
        beats += motion.release(to: limits.fit(motion.offset))
        while motion.isRunning, count < 400 {
            beats += motion.step(frame)
            count += 1
            check()
        }
        XCTAssertEqual(row, expected.count)
        XCTAssertEqual(count, 161, "停稳就不再走")
        XCTAssertEqual(beats, [.grab, .end, .middle], "松手不震")
        XCTAssertTrue(motion.step(frame).isEmpty)
        XCTAssertFalse(motion.isRunning)
    }

    /// 拉过头越拉越紧，松手弹回边上，停在边上。
    func testPullsPastTheEndAndComesBack() {
        XCTAssertEqual(limits.banded(100), 100)
        XCTAssertLessThan(limits.banded(1000), 190 + 34)
        XCTAssertGreaterThan(limits.banded(-1000), -186 - 34)
        XCTAssertEqual(limits.banded(200) - 190, 34 * (1 - 1 / (10 * 0.55 / 34 + 1)), accuracy: 1e-9)
        var motion = MidlineMotion()
        _ = motion.press(x: 100, gap: 0, at: 0, limits: limits)
        _ = motion.drag(x: 100, moved: 400)
        XCTAssertGreaterThan(motion.offset, 190)
        _ = motion.release(to: limits.fit(motion.offset))
        var frames = 0
        while motion.isRunning, frames < 600 {
            _ = motion.step(frame)
            frames += 1
        }
        XCTAssertEqual(motion.offset, 190)
        XCTAssertNil(motion.home)
        XCTAssertLessThan(frames, 200)
    }

    /// 按偏了，线过去贴住指尖；没拉就算点一下，弹回去不震。连点两下回正中，到了震一下。
    func testGrabsTheFingerAndTaps() {
        var motion = MidlineMotion()
        XCTAssertEqual(motion.press(x: 100, gap: 60, at: 50, limits: limits), [.grab])
        for _ in 0..<60 { XCTAssertTrue(motion.step(frame).isEmpty) }
        XCTAssertEqual(motion.offset, 72, accuracy: 0.01, "最多过去 22")
        XCTAssertTrue(motion.isTap)
        _ = motion.drag(x: 100, moved: 3)
        XCTAssertTrue(motion.isTap)
        var beats = motion.release(to: 50)
        while motion.isRunning { beats += motion.step(frame) }
        XCTAssertEqual(motion.offset, 50)
        XCTAssertEqual(beats, [])

        _ = motion.press(x: 100, gap: 0, at: 50, limits: limits)
        beats = motion.release(to: 0, beats: true)
        while motion.isRunning { beats += motion.step(frame) }
        XCTAssertEqual(motion.offset, 0)
        XCTAssertEqual(beats, [.home])
    }

    /// 减弱动态效果：直接到位，不弯，也不用一帧一帧走。
    func testCalmGoesStraightThere() {
        var motion = MidlineMotion()
        _ = motion.press(x: 100, gap: 9, at: 0, limits: limits, isCalm: true)
        XCTAssertEqual(motion.offset, 9)
        XCTAssertEqual(motion.glow, 1)
        _ = motion.drag(x: 120, moved: 300, isCalm: true)
        XCTAssertFalse(motion.isRunning)
        XCTAssertEqual(motion.center, 120)
        XCTAssertTrue(motion.curve.allSatisfy { $0 == 0 })
        XCTAssertEqual(motion.release(to: 190, isCalm: true), [])
        XCTAssertEqual(motion.offset, 190)
        XCTAssertEqual(motion.glow, 0)
        _ = motion.press(x: 100, gap: 0, at: 190, limits: limits, isCalm: true)
        XCTAssertEqual(motion.release(to: 0, beats: true, isCalm: true), [.home])
    }

    /// 碰着头不反复震：离开边 8 以上再碰，才再震一下。
    func testEndBeatsOnce() {
        var motion = MidlineMotion()
        _ = motion.press(x: 100, gap: 0, at: 0, limits: limits)
        XCTAssertEqual(motion.drag(x: 100, moved: 195), [.end])
        XCTAssertEqual(motion.drag(x: 100, moved: 185), [])
        XCTAssertEqual(motion.drag(x: 100, moved: 195), [])
        XCTAssertEqual(motion.drag(x: 100, moved: 170), [])
        XCTAssertEqual(motion.drag(x: 100, moved: 195), [.end])
    }

    /// 两头放得下三行、不被压住，又不超过画板；15 Pro 平时是 −173 / +150。
    func testRoomForThreeLines() {
        var page = MidlinePage()
        XCTAssertEqual(page.limits(0), .init(low: -173, high: 150))
        XCTAssertEqual(page.limits(1), .init(low: -213, high: 240))
        XCTAssertEqual(page.limits(0.5), .init(low: -193, high: 195))
        page.greeting = .init(near: 42, far: 42)
        XCTAssertEqual(page.limits(0).high, 140, "问候语在的时候")
        page.greeting = .init(near: 84, far: 84)
        XCTAssertEqual(page.limits(0).high, 645 - 387 - 30 - 84 - 40, "问候语两行")
        page.greeting = nil
        // 字不跟着屏幕放大，屏幕越大越宽裕，也不超过画板。
        page.line = 20
        XCTAssertEqual(page.limits(0).low, -186)
        XCTAssertEqual(page.limits(1).low, -226)
        page.keyTop = 300
        XCTAssertEqual(page.limits(0).high, 0, "再挤也不会反过来")
    }

    /// 能划开菜单的那一段：没拉过时和原来一样；中线在哪都不颠倒，平时至少留 60 高。
    func testMenuAreaFollowsTheLine() {
        XCTAssertEqual(MidlinePage.menuArea(below: 386, isFocused: false), 386..<540)
        XCTAssertEqual(MidlinePage.menuArea(below: 426, isFocused: true), 426..<760)
        for middle in stride(from: 100.0, through: 800, by: 1) {
            for isFocused in [false, true] {
                let area = MidlinePage.menuArea(below: middle, isFocused: isFocused)
                XCTAssertEqual(area.lowerBound, middle)
                if middle <= MidlinePage.rest + 190 { XCTAssertGreaterThanOrEqual(area.upperBound - area.lowerBound, 60) }
            }
        }
    }
}

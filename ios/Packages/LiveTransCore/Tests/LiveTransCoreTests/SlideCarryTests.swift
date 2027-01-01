import XCTest
@testable import LiveTransCore

/// 松手以后字一路往一边走，不冲过去再退回来。
final class SlideCarryTests: XCTestCase {
    /// 走到停，返回每一步。
    private func walk(_ carry: SlideCarry, frame: Double) -> [Double] {
        var carry = carry, steps: [Double] = []
        while !carry.isDone, steps.count < 1000 { steps.append(carry.step(frame)) }
        return steps
    }

    func testOnlyGoesOneWay() {
        for left in [-90.0, -30, -4, 4, 30, 90] {
            for speed in [-3000.0, -400, -60, 0, 60, 400, 3000] {
                for frame in [1.0 / 120, 1.0 / 60, 0.05] {
                    let steps = walk(SlideCarry(left: left, speed: speed), frame: frame)
                    XCTAssertTrue(steps.allSatisfy { $0 * left >= 0 }, "还有 \(left)，速度 \(speed)，一帧 \(frame)：没有往回走")
                    XCTAssertEqual(steps.reduce(0, +), left, accuracy: 0.000_001, "正好走到")
                }
            }
        }
    }

    /// 帧快帧慢走的是同一条线。
    func testSameOnSlowScreens() {
        var quick = SlideCarry(left: 60, speed: 300), slow = quick
        for _ in 0..<12 { _ = quick.step(1.0 / 120) }
        for _ in 0..<2 { _ = slow.step(0.05) }
        XCTAssertEqual(quick.left, slow.left, accuracy: 0.000_1)
    }

    func testKeepsTheSpeedOfTheFinger() {
        var carry = SlideCarry(left: 60, speed: 300)
        XCTAssertEqual(carry.step(0.001), 0.3, accuracy: 0.01, "接着手指的快慢走")
        var against = SlideCarry(left: 60, speed: -300)
        XCTAssertLessThan(against.step(0.001), 0.01, "方向相反就从停着起步")
    }

    /// 屏幕只能停在整像素上。半页的边和滚动位置按同一个凑好的数走，画出来的字才真的一路往一边；各凑各的会来回抖。
    func testWholePixelsDoNotShake() {
        func shake(isWhole: Bool) -> Double {
            func pixel(_ y: Double) -> Double { SlideCarry.whole(y, scale: 3) }
            var worst = 0.0
            for start in 0..<12 {
                // 半页平时的边不一定正好在整像素上。
                let edge = (Double(start) + 0.5) / 36
                var carry = SlideCarry(left: -41, speed: -200), line = SlideCarry(left: 40, speed: 0)
                var fall = 0.0, moved = 0.0, walked = 0.0
                let first = pixel(edge)
                var last = first
                for _ in 0..<150 {
                    fall += line.step(1.0 / 120)
                    moved += carry.step(1.0 / 120)
                    let drop = isWhole ? pixel(fall) : fall
                    // 边画在哪，减去滚动位置。
                    let place = pixel(edge + drop) - pixel(drop - moved)
                    walked += abs(place - last)
                    last = place
                }
                worst = max(worst, walked - abs(last - first))
            }
            return worst
        }
        XCTAssertEqual(shake(isWhole: true), 0, accuracy: 0.000_1)
        XCTAssertGreaterThan(shake(isWhole: false), 1, "各凑各的，真的会抖")
    }

    func testSettlesInTime() {
        for speed in [0.0, 750] {
            XCTAssertLessThan(walk(SlideCarry(left: 60, speed: speed), frame: 1.0 / 60).count, 60, "一秒以内停好")
        }
    }

    func testOnlyWhenTheyPullApart() {
        XCTAssertTrue(SlideCarry.isNeeded(glide: 60, fall: 40), "往上滑，中线往下")
        XCTAssertTrue(SlideCarry.isNeeded(glide: -60, fall: -40), "往回拉，中线往上")
        XCTAssertFalse(SlideCarry.isNeeded(glide: 60, fall: -40), "本来就往一边走")
        XCTAssertFalse(SlideCarry.isNeeded(glide: 60, fall: 0), "中线不动，照常滑")
        XCTAssertFalse(SlideCarry.isNeeded(glide: 0, fall: 40), "不滑，跟着中线走")
        XCTAssertFalse(SlideCarry.isNeeded(glide: 400, fall: 40), "滑得远，照常滑")
    }
}

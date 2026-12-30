import XCTest
@testable import LiveTransCore

/// 2026-12-29 规则变了（不是放宽）：手指一按下键就震一下，长出来、松手都不再震；快推只有按下那一下。
final class PushFeelTests: XCTestCase {
    private enum Move { case press, grow(quick: Bool), push(Double), back(Double), lift }

    /// 一次按住里一共震几下。
    private func count(_ moves: [Move]) -> Int {
        var feel = PushFeel(), count = 0
        for move in moves {
            switch move {
            case .press:
                feel = PushFeel()
                count += 1
            case .grow(let quick): feel.grow(isQuick: quick)
            case .push(let time): if feel.push(true, after: time) { count += 1 }
            case .back(let time): if feel.push(false, after: time) { count += 1 }
            case .lift: break
            }
        }
        return count
    }

    func testTapIsFeltOnce() { XCTAssertEqual(count([.press, .lift]), 1) }

    /// 按住，长出缩放键，没推就松手：只有按下那一下。
    func testHoldingWithoutPushingIsFeltOnce() { XCTAssertEqual(count([.press, .grow(quick: false), .lift]), 1) }

    func testSlowPushIsFeltTwice() {
        XCTAssertEqual(count([.press, .grow(quick: false), .push(0.7), .lift]), 2)
        XCTAssertEqual(count([.press, .grow(quick: false), .push(0.3), .lift]), 2)
    }

    func testQuickPushIsFeltOnce() { XCTAssertEqual(count([.press, .grow(quick: true), .push(0.1), .lift]), 1) }

    /// 快推以后按着没松：一直停在位上，还是一下；退回来过了很久再慢慢推上去，过线算新的一下。
    func testQuickPushThenHolding() {
        XCTAssertEqual(count([.press, .grow(quick: true), .push(0.1), .back(0.2), .push(0.3), .lift]), 1)
        XCTAssertEqual(count([.press, .grow(quick: true), .push(0.1), .back(0.6), .push(0.9), .lift]), 2)
        XCTAssertEqual(count([.press, .grow(quick: true), .push(0.6), .lift]), 2)
    }

    /// 推上去又退回来松手：退回来、松手都不震。
    func testBackingOutIsNotFeltAgain() { XCTAssertEqual(count([.press, .grow(quick: false), .push(0.7), .back(1), .lift]), 2) }

    func testEveryCrossingIsFelt() {
        XCTAssertEqual(count([.press, .grow(quick: false), .push(0.7), .back(1), .push(1.3), .lift]), 3)
    }

    /// 阻力：手指停着没有，慢慢推越来越紧，到线是满的；一下快推没有。
    func testPullFollowsTheFinger() {
        var slow = PushFeel()
        slow.grow(isQuick: false)
        XCTAssertNil(slow.pull(moved: 0, need: 26, after: 0.3))
        XCTAssertNil(slow.pull(moved: -20, need: 26, after: 0.3))
        XCTAssertEqual(slow.pull(moved: 13, need: 26, after: 0.3) ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(slow.pull(moved: 40, need: 26, after: 0.3), 1)
        XCTAssertEqual(slow.pull(moved: 10, need: 0, after: 0.3), 1, "一开始就按在线边上")
        var quick = PushFeel()
        quick.grow(isQuick: true)
        XCTAssertNil(quick.pull(moved: 13, need: 26, after: 0.1))
        XCTAssertNotNil(quick.pull(moved: 13, need: 26, after: 0.6))
    }
}

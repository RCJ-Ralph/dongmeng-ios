import XCTest
@testable import LiveTransCore

final class PushFeelTests: XCTestCase {
    private enum Move { case grow(quick: Bool), push(Double), back(Double), turn }

    /// 一次按住里，长出来、到位、进出专注各震了几下。
    private func count(_ moves: [Move]) -> [Int] {
        var feel = PushFeel(), counts = [0, 0, 0]
        for move in moves {
            switch move {
            case .grow(let quick): if feel.grow(isQuick: quick) { counts[0] += 1 }
            case .push(let time): if feel.push(true, after: time) { counts[1] += 1 }
            case .back(let time): if feel.push(false, after: time) { counts[1] += 1 }
            case .turn: if feel.turn() { counts[2] += 1 }
            }
        }
        return counts
    }

    func testSlowPushIsFeltTwice() {
        XCTAssertEqual(count([.grow(quick: false), .push(0.7), .turn]), [1, 1, 0])
        XCTAssertEqual(count([.grow(quick: false), .push(0.3), .turn]), [1, 1, 0])
    }

    func testQuickPushIsFeltOnce() {
        XCTAssertEqual(count([.grow(quick: true), .push(0.1), .turn]), [0, 0, 1])
    }

    func testTappingTheKeyIsFeltOnce() {
        XCTAssertEqual(count([.turn]), [0, 0, 1])
    }

    /// 快推以后按着没松：不管手指一直停在位上，还是退回来过了很久再推上去，都是一下。
    func testQuickPushThenHoldingIsStillFeltOnce() {
        XCTAssertEqual(count([.grow(quick: true), .push(0.1), .turn]), [0, 0, 1])
        XCTAssertEqual(count([.grow(quick: true), .push(0.1), .back(0.6), .push(0.9), .turn]), [0, 1, 0])
        XCTAssertEqual(count([.grow(quick: true), .push(0.6), .turn]), [0, 1, 0])
        XCTAssertEqual(count([.grow(quick: true), .push(0.1), .back(0.2), .push(0.3), .turn]), [0, 0, 1])
    }

    /// 推上去又退回来松手：没有进出专注，也就没有那一下。
    func testBackingOutIsNotFeltAgain() {
        XCTAssertEqual(count([.grow(quick: false), .push(0.7), .back(1)]), [1, 1, 0])
    }

    func testEveryCrossingIsFelt() {
        XCTAssertEqual(count([.grow(quick: false), .push(0.7), .back(1), .push(1.3), .turn]), [1, 2, 0])
    }

    /// 上一次按住里震过到位，下一次点缩放键照旧震。
    func testTheNextTurnIsFelt() {
        XCTAssertEqual(count([.grow(quick: false), .push(0.7), .turn, .turn]), [1, 1, 1])
    }
}

import XCTest
@testable import LiveTransCore

final class MicrophoneTurnsTests: XCTestCase {
    private let turns = MicrophoneTurns()

    // 每秒 8 帧，便于精确指定采样点和两个采样点之间的按压时间。
    private func take(_ start: TimeInterval) -> [MicrophoneTurns.Slice] {
        turns.take(start: start, frameCount: 8, sampleRate: 8)
    }

    func testIdleBuffersAndFramesOutsideTheHoldAreDiscarded() {
        let id = UUID()
        XCTAssertTrue(take(0).isEmpty)
        turns.begin(id, at: 2)
        turns.end(id, at: 3)
        XCTAssertTrue(take(1).isEmpty)
        XCTAssertEqual(take(2), [.init(id: id, frames: 0..<8, isLast: true)])
        XCTAssertTrue(take(3).isEmpty)
    }

    func testDelayedCallbacksUseSampleTimesEvenAfterTheNextPress() {
        let first = UUID(), second = UUID()
        turns.begin(first, at: 10.25)
        turns.end(first, at: 11.5)
        turns.begin(second, at: 11.75)

        XCTAssertEqual(take(10), [.init(id: first, frames: 2..<8, isLast: false)])
        XCTAssertEqual(take(11), [
            .init(id: first, frames: 0..<4, isLast: true),
            .init(id: second, frames: 6..<8, isLast: false),
        ])
        turns.end(second, at: 12.125)
        XCTAssertEqual(take(12), [.init(id: second, frames: 0..<1, isLast: true)])
    }

    func testSwitchBetweenSamplesSplitsOneBufferWithoutDuplicatingAFrame() {
        let first = UUID(), second = UUID()
        turns.begin(first, at: 0.0625)
        turns.end(first, at: 0.4375)
        turns.begin(second, at: 0.4375)
        turns.end(second, at: 0.875)

        XCTAssertEqual(take(0), [
            .init(id: first, frames: 1..<4, isLast: true),
            .init(id: second, frames: 4..<7, isLast: true),
        ])
        XCTAssertTrue(take(1).isEmpty)
    }

    func testCancellingPendingAndActiveTurnsDoesNotSealOrBlockTheNextTurn() {
        let pending = UUID(), active = UUID(), next = UUID()
        turns.begin(pending, at: 0)
        turns.end(pending, at: 0.25)
        turns.begin(active, at: 0.25)
        turns.cancel(pending)
        turns.cancel(active)
        turns.begin(next, at: 0.5)
        turns.end(active, at: 0.75)
        XCTAssertEqual(take(0), [.init(id: next, frames: 4..<8, isLast: false)])
    }

    func testReleaseDuringSampleGapDeliversOneEmptyTailBeforeNextTurn() {
        let first = UUID(), second = UUID()
        turns.begin(first, at: 0)
        XCTAssertEqual(take(0), [.init(id: first, frames: 0..<8, isLast: false)])
        turns.end(first, at: 1.25)
        turns.begin(second, at: 2.5)

        XCTAssertEqual(take(2), [
            .init(id: first, frames: 0..<0, isLast: true),
            .init(id: second, frames: 4..<8, isLast: false),
        ])
        XCTAssertEqual(take(3), [.init(id: second, frames: 0..<8, isLast: false)])
    }

    func testPressShorterThanOneSampleClosesWithoutBorrowingAudio() {
        let id = UUID()
        turns.begin(id, at: 0.03125)
        turns.end(id, at: 0.0625)
        XCTAssertEqual(take(0), [.init(id: id, frames: 1..<1, isLast: true)])
        XCTAssertTrue(take(1).isEmpty)
    }
}

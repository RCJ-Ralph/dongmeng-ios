import XCTest
@testable import LiveTransCore

/// 念到一半停过以后：断掉的不补念，后面的按顺序念（2026-12-30 Ralph 定）。
final class SpeechRewindTests: XCTestCase {
    private func codes(_ items: [SpeechBacklog.Item]) -> [Int16] { items.map { $0.samples[0] } }

    /// 念完第一轮、第二轮念了两块时断的：第二轮不补念，从第三轮开头念，旧的「放完了」不算数。
    func testAnInterruptedTurnIsNotReadAgain() {
        var backlog = SpeechBacklog()
        let turns = [UUID(), UUID(), UUID()]
        var added: [SpeechBacklog.Item] = []
        for (n, turn) in turns.enumerated() {
            for k in 0..<4 { added.append(backlog.add([Int16(n * 10 + k)], speaker: .near, line: turn, turn: turn)) }
        }
        for item in added.prefix(6) { XCTAssertFalse(backlog.finish(item.id)) }
        let rest = backlog.skip()
        XCTAssertEqual(codes(rest), [20, 21, 22, 23])
        XCTAssertEqual(backlog.items, rest)
        for item in added { XCTAssertFalse(backlog.finish(item.id)) }
        // 停着的时候新到的排在后面；还没开始念的不算断过，松手一块不少。
        _ = backlog.add([31], speaker: .far, line: UUID(), turn: UUID())
        XCTAssertEqual(codes(backlog.renew()), [20, 21, 22, 23, 31])
    }

    /// 正好断在两轮之间：前一轮念完了，断的是刚轮到的那一轮。
    func testBetweenTurnsNothingIsRepeated() {
        var backlog = SpeechBacklog()
        let a = UUID(), b = UUID(), c = UUID()
        let first = backlog.add([1], speaker: .near, line: a, turn: a)
        _ = backlog.add([2], speaker: .far, line: b, turn: b)
        _ = backlog.add([3], speaker: .near, line: c, turn: c)
        _ = backlog.finish(first.id)
        XCTAssertEqual(codes(backlog.skip()), [3])
    }

    /// 一口气说了好几句、已经排着：分不出从哪一块起是下一句，整轮不要，不猜。
    func testSeveralSentencesInOneTurn() {
        var backlog = SpeechBacklog()
        let turn = UUID(), second = UUID()
        let pieces: [(Int16, UUID)] = [(1, turn), (2, turn), (11, second), (12, second)]
        let items = pieces.map { backlog.add([$0.0], speaker: .near, line: $0.1, turn: turn) }
        _ = backlog.finish(items[0].id)
        XCTAssertTrue(backlog.skip().isEmpty)
    }

    /// 只收到一半就断了，后一半后来才到：不念。同一轮之后新出的一句照念；再断一次也一样。
    func testTheRestArrivesLater() {
        var timeline = ConversationTimeline()
        let turn = UUID()
        timeline.begin(turn, side: .near)
        for (n, text) in ["One", "Two"].enumerated() {
            timeline.apply(turn, kind: .sourceFinal, text: text, segmentId: Int64(n + 1))
            timeline.apply(turn, kind: .translationFinal, text: text, segmentId: Int64(n + 1))
            XCTAssertEqual(timeline.audio(turn, data: Data([1])).map(\.data), [Data([1])], "新的一句")
            timeline.silence(turn)
            XCTAssertTrue(timeline.audio(turn, data: Data([2])).isEmpty, "断掉的后一半")
        }
    }

    /// 断过以后新的一句文字先到、声音还没到，这时又按了话筒：没在念它，不算断，照样念。
    func testPressingBeforeTheNextSentenceSpeaksKeepsIt() {
        var timeline = ConversationTimeline()
        let turn = UUID()
        timeline.begin(turn, side: .near)
        timeline.apply(turn, kind: .translationFinal, text: "One", segmentId: 1)
        XCTAssertFalse(timeline.audio(turn, data: Data([1])).isEmpty)
        timeline.silence()
        timeline.apply(turn, kind: .translationFinal, text: "Two", segmentId: 2)
        timeline.silence()
        XCTAssertEqual(timeline.audio(turn, data: Data([3])).map(\.data), [Data([3])])
    }

    /// 停掉以后什么都不剩。
    func testSkippingForgetsTheBrokenTurn() {
        var backlog = SpeechBacklog()
        let a = UUID(), b = UUID()
        let first = backlog.add([1], speaker: .near, line: a, turn: a)
        _ = backlog.add([2], speaker: .near, line: a, turn: a)
        _ = backlog.add([11], speaker: .far, line: b, turn: b)
        _ = backlog.finish(first.id)
        XCTAssertEqual(codes(backlog.skip()), [11])
        backlog.clear()
        XCTAssertTrue(backlog.renew().isEmpty)
    }
}

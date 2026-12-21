import XCTest
@testable import LiveTransCore

final class ConversationTimelineTests: XCTestCase {
    func testReusedSegmentNumbersStayInPressOrderWhenResultsArriveInReverse() throws {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID()
        timeline.begin(a, side: .near)
        timeline.begin(b, side: .far)
        let first = try XCTUnwrap(timeline.apply(b, kind: .sourceFinal, text: "Two", segmentId: 1))
        timeline.apply(a, kind: .sourceFinal, text: "一", segmentId: 1)
        timeline.apply(b, kind: .translationFinal, text: "二", segmentId: 1)
        XCTAssertTrue(timeline.finish(b).isEmpty)
        XCTAssertNil(timeline.apply(b, kind: .translationFinal, text: "late", segmentId: 1))
        timeline.apply(a, kind: .translationFinal, text: "One", segmentId: 1)
        XCTAssertEqual(timeline.lines.map(\.source), ["一", "Two"])
        XCTAssertEqual(timeline.lines.map(\.translation), ["One", "二"])
        XCTAssertEqual(timeline.lines.map(\.side), [.near, .far])
        let lines = timeline.lines
        XCTAssertEqual(lines.last?.id, first.line.id)
        XCTAssertTrue(timeline.finish(a).isEmpty)
        XCTAssertEqual(timeline.lines, lines)
        XCTAssertNil(timeline.apply(a, kind: .sourcePartial, text: "late", segmentId: nil))
    }

    func testAudioStreamsOnlyFromHeadAndDrainsFinishedTurnsInOrder() {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID(), c = UUID()
        timeline.begin(a, side: .near)
        timeline.begin(b, side: .far)
        timeline.begin(c, side: .near)
        XCTAssertEqual(timeline.audio(a, data: Data([1])).first?.side, .near)
        XCTAssertTrue(timeline.audio(c, data: Data([5])).isEmpty)
        XCTAssertTrue(timeline.audio(b, data: Data([3])).isEmpty)
        XCTAssertTrue(timeline.audio(b, data: Data([4])).isEmpty)
        XCTAssertTrue(timeline.finish(b).isEmpty)
        XCTAssertTrue(timeline.audio(b, data: Data([99])).isEmpty)
        XCTAssertEqual(timeline.audio(a, data: Data([2])).first?.data, Data([2]))
        let queued = timeline.finish(a)
        XCTAssertEqual(queued.map { $0.side }, [.far, .far, .near])
        XCTAssertEqual(queued.map { $0.data }, [Data([3]), Data([4]), Data([5])])
        XCTAssertEqual(timeline.audio(c, data: Data([6])).first?.data, Data([6]))
        XCTAssertTrue(timeline.finish(c).isEmpty)
        XCTAssertTrue(timeline.finish(b).isEmpty)
        XCTAssertTrue(timeline.audio(a, data: Data([99])).isEmpty)
    }

    func testEmptyTurnReleasesNextTurnWithoutCreatingBlankLines() {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID()
        timeline.begin(a, side: .near)
        timeline.begin(b, side: .far)
        timeline.apply(a, kind: .sourceFinal, text: "", segmentId: nil)
        timeline.apply(b, kind: .sourceFinal, text: "Hello", segmentId: nil)
        XCTAssertTrue(timeline.audio(b, data: Data([1])).isEmpty)
        XCTAssertEqual(timeline.lines.map(\.source), ["Hello"])
        XCTAssertEqual(timeline.finish(a).first?.side, .far)
        XCTAssertTrue(timeline.finish(b).isEmpty)
        XCTAssertEqual(timeline.lines.map(\.source), ["Hello"])
    }
}

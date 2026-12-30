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

    /// 一人一只耳机：两边各排各的，不等对方那句翻完（2026-12-30 Ralph 定）。
    func testSplitSidesDoNotWaitForEachOther() {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID(), c = UUID()
        timeline.begin(a, side: .near)
        timeline.begin(b, side: .far)
        timeline.begin(c, side: .near)
        XCTAssertTrue(timeline.audio(b, data: Data([1])).isEmpty)
        XCTAssertEqual(timeline.split(true).map(\.data), [Data([1])], "换成一人一只，等着的马上念")
        XCTAssertEqual(timeline.audio(b, data: Data([2])).map(\.data), [Data([2])])
        XCTAssertTrue(timeline.audio(c, data: Data([3])).isEmpty, "同一个人说的还是按先后")
        XCTAssertTrue(timeline.finish(b).isEmpty)
        XCTAssertEqual(timeline.finish(a).map(\.data), [Data([3])])
        XCTAssertTrue(timeline.split(false).isEmpty)
    }

    /// 念到一半换回来：念开头的那句接着念完，后面的又按先后。
    func testSpokenTurnGoesOnAfterSplitting() {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID()
        timeline.begin(a, side: .near)
        timeline.begin(b, side: .far)
        _ = timeline.split(true)
        XCTAssertFalse(timeline.audio(b, data: Data([1])).isEmpty)
        _ = timeline.split(false)
        XCTAssertEqual(timeline.audio(b, data: Data([2])).map(\.data), [Data([2])])
    }

    func testWaitingLineKeepsItsIdentityWhenTextArrives() throws {
        var timeline = ConversationTimeline()
        let a = UUID()
        timeline.begin(a, side: .near)
        XCTAssertTrue(timeline.shown.isEmpty, "误碰不能多出一句")
        timeline.reveal(a)
        let waiting = try XCTUnwrap(timeline.shown.first)
        XCTAssertTrue(waiting.isOpen)
        XCTAssertEqual(waiting.source, "")
        XCTAssertEqual(waiting.side, .near)
        XCTAssertTrue(timeline.lines.isEmpty)

        timeline.apply(a, kind: .sourceFinal, text: "你好", segmentId: 1)
        XCTAssertEqual(timeline.shown.map(\.id), [waiting.id])
        XCTAssertEqual(timeline.shown.first?.isOpen, true)
        timeline.apply(a, kind: .translationFinal, text: "Hello", segmentId: 1)
        timeline.apply(a, kind: .sourceFinal, text: "再见", segmentId: 2)
        XCTAssertEqual(Set(timeline.shown.map(\.id)).count, 2)
        _ = timeline.finish(a)
        XCTAssertEqual(timeline.shown.map(\.source), ["你好", "再见"])
        XCTAssertEqual(timeline.shown.first?.id, waiting.id)
        XCTAssertFalse(timeline.shown.contains { $0.isOpen })
    }

    func testRestartKeepsThePlaceAndDropsHalfAnswers() throws {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID()
        timeline.begin(a, side: .near)
        timeline.reveal(a)
        timeline.begin(b, side: .far)
        timeline.apply(a, kind: .sourcePartial, text: "提单和", segmentId: 7)
        timeline.apply(b, kind: .sourceFinal, text: "Hello", segmentId: 1)
        XCTAssertTrue(timeline.audio(b, data: Data([1])).isEmpty)

        timeline.restart(a)
        XCTAssertEqual(timeline.shown.map(\.source), ["", "Hello"])
        XCTAssertEqual(timeline.shown.first?.id, a, "还是原来那一句，不跳")

        timeline.apply(a, kind: .sourceFinal, text: "提单和装箱单", segmentId: 1)
        timeline.apply(a, kind: .translationFinal, text: "The bill", segmentId: 1)
        XCTAssertEqual(timeline.shown.map(\.source), ["提单和装箱单", "Hello"])
        XCTAssertEqual(timeline.shown.first?.id, a)
        XCTAssertEqual(timeline.finish(a).map(\.data), [Data([1])], "后面那句的声音不能丢")
        timeline.restart(a)
        XCTAssertEqual(timeline.lines.map(\.source), ["提单和装箱单", "Hello"])
    }

    func testWaitingLineDisappearsWhenNothingWasSaid() {
        var timeline = ConversationTimeline()
        let a = UUID()
        timeline.begin(a, side: .far)
        timeline.reveal(a)
        XCTAssertEqual(timeline.shown.count, 1)
        _ = timeline.finish(a)
        XCTAssertTrue(timeline.shown.isEmpty)
        timeline.reveal(a)
        XCTAssertTrue(timeline.shown.isEmpty)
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

    /// 按下话筒：正在念的那句停掉，后面传来的声音也不要；文字还在，后面的句子照常念。
    func testSilenceDropsOnlyTheSentenceBeingSpoken() {
        var timeline = ConversationTimeline()
        let first = UUID(), second = UUID()
        timeline.begin(first, side: .near)
        XCTAssertEqual(timeline.audio(first, data: Data([1])).map(\.data), [Data([1])])
        timeline.silence()
        timeline.begin(second, side: .far)
        XCTAssertTrue(timeline.audio(first, data: Data([2])).isEmpty)
        timeline.apply(first, kind: .translationFinal, text: "Hello", segmentId: 1)
        XCTAssertTrue(timeline.audio(second, data: Data([3])).isEmpty, "还没轮到它")
        XCTAssertEqual(timeline.finish(first).map(\.data), [Data([3])])
        XCTAssertEqual(timeline.lines.first?.translation, "Hello")
        XCTAssertEqual(timeline.audio(second, data: Data([4])).map(\.data), [Data([4])])
    }

    /// 前一句的声音收完了、喇叭里还在念，这时按话筒：停的是它，排在后面的那句后来的声音照常要。
    func testSilenceStopsTheTurnInTheSpeaker() {
        var timeline = ConversationTimeline()
        let first = UUID(), second = UUID()
        timeline.begin(first, side: .near)
        timeline.begin(second, side: .far)
        XCTAssertEqual(timeline.audio(first, data: Data([1])).map(\.turn), [first])
        XCTAssertTrue(timeline.audio(second, data: Data([2])).isEmpty)
        XCTAssertEqual(timeline.finish(first).map(\.turn), [second])
        timeline.silence(first)
        XCTAssertEqual(timeline.audio(second, data: Data([3])).map(\.data), [Data([3])])
        timeline.silence(second)
        XCTAssertTrue(timeline.audio(second, data: Data([4])).isEmpty)
    }

    /// 拔掉耳机：排着的几轮后面再来的都不要，之后新说的照常念。
    func testUnpluggingSilencesWhatWasQueued() {
        var timeline = ConversationTimeline()
        let first = UUID(), second = UUID()
        timeline.begin(first, side: .near)
        XCTAssertFalse(timeline.audio(first, data: Data([1])).isEmpty)
        timeline.silence(turns: [first])
        XCTAssertTrue(timeline.audio(first, data: Data([2])).isEmpty)
        timeline.begin(second, side: .far)
        XCTAssertTrue(timeline.finish(first).isEmpty)
        XCTAssertEqual(timeline.audio(second, data: Data([3])).map(\.data), [Data([3])])
    }

    func testSilenceBeforeAnySoundKeepsTheSentence() {
        var timeline = ConversationTimeline()
        let id = UUID()
        timeline.begin(id, side: .near)
        timeline.silence()
        XCTAssertEqual(timeline.audio(id, data: Data([1])).map(\.data), [Data([1])])
    }
}

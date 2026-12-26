import XCTest
@testable import LiveTransCore

final class SubtitleTranscriptTests: XCTestCase {
    func testStreamingTranslationUsesOneBubbleUntilFinal() throws {
        var transcript = SubtitleTranscript()
        let snapshots = ["对话和题目", "对话和题目都", "对话和题目都只", "对话和题目都只播放", "对话和题目都只播放一次"]
        let final = "对话和题目都只播放一次。"
        var firstID: UUID?

        for snapshot in snapshots {
            let event = try AgentProtocol.parse(#"{"type":"translation_partial","message":"\#(snapshot)"}"#)
            guard case let .subtitle(kind, text, segmentId, _) = event else { return XCTFail("Expected a subtitle") }
            let update = try XCTUnwrap(transcript.apply(kind: kind, text: text, segmentId: segmentId, side: .far))
            if firstID == nil { firstID = update.line.id }
            XCTAssertEqual(transcript.lines.count, 1)
            XCTAssertEqual(update.line.id, firstID)
            XCTAssertEqual(update.line.translation, snapshot)
            XCTAssertEqual(update.line.side, .far)
            XCTAssertNil(update.line.completedAt)
            XCTAssertEqual(update.characterDelta, 0)
        }

        let update = try XCTUnwrap(transcript.apply(kind: .translationFinal, text: final, segmentId: nil, side: .far))
        XCTAssertEqual(transcript.lines.count, 1)
        XCTAssertEqual(update.line.id, firstID)
        XCTAssertEqual(update.line.translation, final)
        XCTAssertNotNil(update.line.completedAt)
        XCTAssertEqual(update.characterDelta, final.count)

        // The next utterance can start with the same text.
        transcript.apply(kind: .translationPartial, text: snapshots[0], segmentId: nil, side: .far)
        XCTAssertEqual(transcript.lines.map(\.translation), [final, snapshots[0]])
    }

    func testUntaggedSourceAndTranslationCanFinishAtDifferentTimes() throws {
        var transcript = SubtitleTranscript()
        let completion = Date(timeIntervalSince1970: 20)

        transcript.apply(kind: .translationFinal, text: "第一句。", segmentId: nil, side: .far, at: completion)
        transcript.apply(kind: .translationPartial, text: "第二", segmentId: nil, side: .far)
        transcript.apply(kind: .sourcePartial, text: "Sentence", segmentId: nil, side: .far)
        let update = try XCTUnwrap(transcript.apply(kind: .sourceFinal, text: "Sentence one.", segmentId: nil, side: .far))
        transcript.apply(kind: .sourceFinal, text: "Sentence two.", segmentId: nil, side: .far)
        transcript.apply(kind: .translationFinal, text: "第二句。", segmentId: nil, side: .far)

        XCTAssertEqual(transcript.lines.map(\.source), ["Sentence one.", "Sentence two."])
        XCTAssertEqual(transcript.lines.map(\.translation), ["第一句。", "第二句。"])
        XCTAssertTrue(update.line.isSourceFinal)
        XCTAssertEqual(update.line.completedAt, completion)
        XCTAssertEqual(update.characterDelta, 0)
    }

    func testNumberedUpdatesStayInTheirOwnLineAndCountFinalTextOnce() throws {
        var transcript = SubtitleTranscript()
        let completion = Date(timeIntervalSince1970: 30)
        let first = try XCTUnwrap(transcript.apply(kind: .translationPartial, text: "一", segmentId: 1, side: .near))
        transcript.apply(kind: .sourceFinal, text: "Two", segmentId: 2, side: .near)
        let source = try XCTUnwrap(transcript.apply(kind: .sourceFinal, text: "One", segmentId: 1, side: .near))
        XCTAssertEqual(source.line.id, first.line.id)

        let final = try XCTUnwrap(transcript.apply(kind: .translationFinal, text: "一。", segmentId: 1, side: .near, at: completion))
        XCTAssertEqual(final.characterDelta, 2)
        XCTAssertNil(transcript.apply(kind: .translationFinal, text: "一。", segmentId: 1, side: .near))
        XCTAssertNil(transcript.apply(kind: .translationPartial, text: "一", segmentId: 1, side: .near))

        let corrected = try XCTUnwrap(transcript.apply(kind: .translationFinal, text: "一句。", segmentId: 1, side: .near))
        XCTAssertEqual(corrected.line.id, first.line.id)
        XCTAssertEqual(corrected.line.completedAt, completion)
        XCTAssertEqual(corrected.characterDelta, 1)
        XCTAssertEqual(transcript.lines.map(\.source), ["One", "Two"])
        XCTAssertEqual(transcript.lines.map(\.translation), ["一句。", ""])
    }

    func testNewSessionDoesNotReuseThePreviousSpeakersBubble() {
        var transcript = SubtitleTranscript()
        transcript.apply(kind: .translationPartial, text: "Old", segmentId: nil, side: .near)
        transcript.apply(kind: .translationFinal, text: "One", segmentId: 1, side: .near)
        let previous = transcript.lines

        transcript.beginSession()
        transcript.apply(kind: .translationPartial, text: "新", segmentId: nil, side: .far)
        transcript.apply(kind: .translationFinal, text: "一", segmentId: 1, side: .far)

        XCTAssertEqual(Array(transcript.lines.prefix(2)), previous)
        XCTAssertEqual(transcript.lines.map(\.translation), ["Old", "One", "新", "一"])
        XCTAssertEqual(transcript.lines.map(\.side), [.near, .near, .far, .far])
    }

    func testRestartDropsOnlyThisSessionsUnfinishedLines() {
        var transcript = SubtitleTranscript()
        transcript.apply(kind: .translationPartial, text: "Old", segmentId: 1, side: .near)
        transcript.beginSession()
        transcript.apply(kind: .translationFinal, text: "Done", segmentId: 1, side: .near)
        transcript.apply(kind: .sourceFinal, text: "Half", segmentId: 2, side: .near)

        transcript.restartSession()
        XCTAssertEqual(transcript.lines.map(\.translation), ["Old", "Done"])

        transcript.apply(kind: .translationFinal, text: "Again", segmentId: 1, side: .near)
        XCTAssertEqual(transcript.lines.map(\.translation), ["Old", "Done", "Again"])
    }
}

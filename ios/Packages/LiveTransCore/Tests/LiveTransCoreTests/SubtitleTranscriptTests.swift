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

    /// 断得太久，说到一半那句的声音已经不在了：字留着、当作说完，后面来的另起一行。
    func testALongOutageKeepsTheHalfFinishedText() {
        var transcript = SubtitleTranscript()
        transcript.apply(kind: .translationFinal, text: "done", segmentId: 1, side: .near)
        transcript.apply(kind: .sourcePartial, text: "说到一半", segmentId: 2, side: .near)
        transcript.apply(kind: .translationPartial, text: "half", segmentId: 2, side: .near)
        let kept = transcript.restartSession(keepsText: true)
        XCTAssertEqual(kept.map(\.source), ["说到一半"])
        XCTAssertTrue(kept.allSatisfy { $0.completedAt != nil && $0.isSourceFinal })
        transcript.apply(kind: .translationFinal, text: "next", segmentId: 2, side: .near)
        XCTAssertEqual(transcript.lines.map(\.translation), ["done", "half", "next"])
    }

    /// 上一段的最后一句晚到，新的一段已经在说：补进原来的位置，新说的接着写在自己那行。
    func testALateLastLineGoesBackToItsPlace() throws {
        for segment in [nil, 1] as [Int64?] {
            var old = SubtitleTranscript()
            old.apply(kind: .sourceFinal, text: "一", segmentId: segment, side: .near)
            var screen = old
            screen.beginSession()
            screen.apply(kind: .sourcePartial, text: "二", segmentId: segment, side: .near)

            let line = try XCTUnwrap(old.apply(kind: .translationFinal, text: "one", segmentId: segment, side: .near)).line
            screen.settle(line, after: nil)
            screen.apply(kind: .translationFinal, text: "two", segmentId: segment, side: .near)
            XCTAssertEqual(screen.lines.map(\.source), ["一", "二"])
            XCTAssertEqual(screen.lines.map(\.translation), ["one", "two"])
        }
    }

    /// 关麦时还没出字的那一句，屏幕上没有位置：插在上一段末尾，新的一段的编号跟着挪。
    func testALateNewLineIsInsertedBeforeTheNewSession() throws {
        for segment in [nil, 2] as [Int64?] {
            var old = SubtitleTranscript()
            old.apply(kind: .translationFinal, text: "one", segmentId: 1, side: .near)
            let first = old.lines[0].id
            var screen = old
            screen.beginSession()
            screen.apply(kind: .sourcePartial, text: "三", segmentId: segment, side: .near)

            let line = try XCTUnwrap(old.apply(kind: .translationFinal, text: "two", segmentId: 2, side: .near)).line
            screen.settle(line, after: first)
            screen.apply(kind: .translationFinal, text: "three", segmentId: segment, side: .near)
            XCTAssertEqual(screen.lines.map(\.translation), ["one", "two", "three"])
            XCTAssertEqual(screen.lines.last?.source, "三")

            // 新的一段断线重来：只撤它自己没说完的。
            screen.apply(kind: .sourcePartial, text: "四", segmentId: 9, side: .near)
            screen.restartSession()
            XCTAssertEqual(screen.lines.map(\.translation), ["one", "two", "three"])
        }
    }

    /// 关麦时刚开口、字还没出来，占的那一行跟着上一段走：马上又开麦，新说的不能也用它。两句共一个编号，存档里就只剩一句。
    func testANewSessionDoesNotTakeThePlaceKeptForTheLastSentence() throws {
        for segment in [nil, 1] as [Int64?] {
            let place = UUID()
            var screen = SubtitleTranscript()
            screen.nextLineID = place
            var old = screen
            screen.beginSession()

            // 上一句先出来一半，这时又说了一句，上一句的译文才到。
            let half = try XCTUnwrap(old.apply(kind: .sourcePartial, text: "一", segmentId: segment, side: .near)).line
            XCTAssertEqual(half.id, place)
            screen.settle(half, after: nil)
            screen.apply(kind: .translationFinal, text: "two", segmentId: segment, side: .near)
            let whole = try XCTUnwrap(old.apply(kind: .translationFinal, text: "one", segmentId: segment, side: .near)).line
            screen.settle(whole, after: nil)
            XCTAssertEqual(screen.lines.map(\.translation), ["one", "two"])
            XCTAssertEqual(Set(screen.lines.map(\.id)).count, 2)
        }
    }

    /// 断线换一条连接，接着说的还是那一句：占的那一行照旧给它。
    func testAReconnectKeepsThePlace() {
        let place = UUID()
        var transcript = SubtitleTranscript()
        transcript.nextLineID = place
        transcript.restartSession()
        transcript.apply(kind: .sourcePartial, text: "一", segmentId: 1, side: .near)
        XCTAssertEqual(transcript.lines.map(\.id), [place])
    }

    /// 点回旧记录以后才到的一句：照本来的先后放，前面那句不在屏幕上就接在再前面的后面。
    func testALateLineGoesToItsPlaceAmongTheShown() {
        func made(_ text: String) -> SubtitleTranscript.Line { .init(source: text, translation: text, completedAt: Date()) }
        let all = ["一", "二", "三", "四"].map(made), order = all.map(\.id)
        var screen = SubtitleTranscript(lines: [all[0], all[3]])
        screen.settle(all[2], in: order)
        XCTAssertEqual(screen.lines.map(\.source), ["一", "三", "四"])
        screen.settle(all[1], in: order)
        XCTAssertEqual(screen.lines.map(\.source), ["一", "二", "三", "四"])
        // 已经在的只换字。
        screen.settle(all[3], in: order)
        XCTAssertEqual(screen.lines.count, 4)
        // 前面的都不在，排最前。
        var rest = SubtitleTranscript(lines: [all[2]])
        rest.settle(all[0], in: order)
        XCTAssertEqual(rest.lines.map(\.source), ["一", "三"])
    }
}

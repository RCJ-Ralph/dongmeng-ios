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

    // MARK: - 说完了，没听到有人说话（2026-12-31 真机：连按几次话筒，好几句一直停在三个点）

    private func hears(_ playback: [ConversationTimeline.Playback]) -> [Data] { playback.map(\.data) }

    func testUnheardTurnLeavesNoWaitingLine() {
        var timeline = ConversationTimeline()
        let ids = (0..<4).map { _ in UUID() }
        for id in ids {
            timeline.begin(id, side: .near)
            timeline.reveal(id)
            XCTAssertEqual(timeline.shown.map(\.id), [id], "按着的时候照旧占一句")
            XCTAssertTrue(timeline.unheard(id).isEmpty)
            XCTAssertTrue(timeline.shown.isEmpty, "没人说话，松手就收掉")
        }
        for id in ids { XCTAssertTrue(timeline.finish(id).isEmpty) }
        XCTAssertTrue(timeline.shown.isEmpty)
    }

    /// 听到有人说话的照旧占着；滑到另一边，只收没声音的那一轮。
    func testOnlyTheUnheardTurnGivesUpItsPlace() {
        for quietFirst in [true, false] {
            var timeline = ConversationTimeline()
            let a = UUID(), b = UUID()
            timeline.begin(a, side: .near)
            timeline.reveal(a)
            timeline.begin(b, side: .far)
            timeline.reveal(b)
            _ = timeline.unheard(quietFirst ? a : b)
            XCTAssertEqual(timeline.shown.map(\.id), [quietFirst ? b : a])
            XCTAssertEqual(timeline.shown.map(\.isOpen), [true])
        }
    }

    /// 按着不放在两边来回滑、一直没说话（2026-12-31 Ralph 说的操作）：只有按着的这一方占着，松手一句不留；
    /// 空的那几轮都还没收完，接着说的一句照样出字、照样念。
    func testSlidingBackAndForthInSilence() {
        var timeline = ConversationTimeline()
        var ids: [UUID] = []
        for turn in 0..<10 {
            let id = UUID(), side: SubtitleTranscript.Side = turn.isMultiple(of: 2) ? .near : .far
            timeline.begin(id, side: side)
            if let last = ids.last { XCTAssertTrue(timeline.unheard(last).isEmpty) }
            ids.append(id)
            timeline.reveal(id)
            XCTAssertEqual(timeline.shown.map(\.id), [id], "第 \(turn + 1) 轮")
            XCTAssertEqual(timeline.shown.map(\.side), [side])
        }
        _ = timeline.unheard(ids[9])
        XCTAssertTrue(timeline.shown.isEmpty)
        let said = UUID()
        timeline.begin(said, side: .far)
        timeline.reveal(said)
        timeline.apply(said, kind: .sourceFinal, text: "Hello", segmentId: 1)
        XCTAssertEqual(timeline.shown.map(\.source), ["Hello"])
        XCTAssertEqual(hears(timeline.audio(said, data: Data([1]))), [Data([1])])
        for id in ids { XCTAssertTrue(timeline.finish(id).isEmpty) }
        XCTAssertEqual(hears(timeline.audio(said, data: Data([2]))), [Data([2])])
        _ = timeline.finish(said)
        XCTAssertEqual(timeline.lines.map(\.source), ["Hello"])
    }

    /// 说得很轻、没听出来：字来了照样显示，还在原来的位置。
    func testUnheardTurnComesBackWithItsWords() {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID()
        timeline.begin(a, side: .near)
        timeline.reveal(a)
        _ = timeline.unheard(a)
        timeline.begin(b, side: .far)
        timeline.reveal(b)
        timeline.apply(b, kind: .sourceFinal, text: "Hello", segmentId: 1)
        timeline.apply(a, kind: .sourcePartial, text: "", segmentId: 1)
        XCTAssertEqual(timeline.shown.map(\.source), ["Hello"], "空的不算出了字")
        timeline.apply(a, kind: .sourcePartial, text: "你好", segmentId: 1)
        XCTAssertEqual(timeline.shown.map(\.source), ["你好", "Hello"], "按开口的先后")
        XCTAssertEqual(timeline.shown.first?.id, a)
        XCTAssertEqual(timeline.shown.first?.isOpen, true)
        timeline.apply(a, kind: .sourceFinal, text: "你好", segmentId: 1)
        timeline.apply(a, kind: .translationFinal, text: "Hi", segmentId: 1)
        _ = timeline.finish(b)
        _ = timeline.finish(a)
        XCTAssertEqual(timeline.lines.map(\.source), ["你好", "Hello"])
        XCTAssertEqual(timeline.lines.map(\.side), [.near, .far])
    }

    /// 断线重连：收掉的不再冒出来；已经出过字的，照旧留着位置。
    func testRestartDoesNotBringTheWaitingLineBack() {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID()
        for id in [a, b] {
            timeline.begin(id, side: .near)
            timeline.reveal(id)
            _ = timeline.unheard(id)
        }
        timeline.apply(b, kind: .sourcePartial, text: "你", segmentId: 1)
        timeline.restart(a)
        timeline.reveal(a)
        timeline.restart(b)
        XCTAssertEqual(timeline.shown.map(\.id), [b])
        timeline.apply(a, kind: .sourceFinal, text: "早", segmentId: 1)
        XCTAssertEqual(timeline.shown.map(\.source), ["早", ""], "重连以后出了字还是显示")
    }

    /// 没声音的那一轮排在前面，后面的译音不等它；没标的照旧要等。
    func testUnheardTurnDoesNotHoldUpSpeech() {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID(), c = UUID()
        timeline.begin(a, side: .near)
        timeline.begin(b, side: .far)
        timeline.begin(c, side: .near)
        XCTAssertTrue(timeline.audio(b, data: Data([1])).isEmpty, "还不知道有没有人说，先等")
        XCTAssertEqual(hears(timeline.unheard(a)), [Data([1])], "等着的马上念")
        XCTAssertEqual(hears(timeline.audio(b, data: Data([2]))), [Data([2])])
        XCTAssertTrue(timeline.audio(c, data: Data([3])).isEmpty, "有声音的那几轮之间还是按先后")
        XCTAssertEqual(hears(timeline.finish(b)), [Data([3])])
        XCTAssertTrue(timeline.finish(a).isEmpty)
        XCTAssertEqual(hears(timeline.audio(c, data: Data([4]))), [Data([4])])
    }

    /// 晚到的声音：等正在念的那一轮念完再念，不插进半句里，也不丢；先收完也一样。
    func testLateSpeechWaitsForTheTurnBeingSpoken() {
        for endsEarly in [true, false] {
            var timeline = ConversationTimeline()
            let a = UUID(), b = UUID(), c = UUID()
            timeline.begin(a, side: .near)
            timeline.begin(b, side: .far)
            timeline.begin(c, side: .near)
            _ = timeline.unheard(a)
            XCTAssertEqual(hears(timeline.audio(b, data: Data([1]))), [Data([1])])
            timeline.apply(a, kind: .translationFinal, text: "Hi", segmentId: 1)
            XCTAssertTrue(timeline.audio(a, data: Data([5])).isEmpty)
            if endsEarly { XCTAssertTrue(timeline.finish(a).isEmpty) }
            XCTAssertEqual(hears(timeline.audio(b, data: Data([2]))), [Data([2])], "念开头的接着念")
            XCTAssertTrue(timeline.audio(c, data: Data([7])).isEmpty)
            XCTAssertEqual(hears(timeline.finish(b)), endsEarly ? [Data([5]), Data([7])] : [Data([5])])
            if !endsEarly {
                XCTAssertEqual(hears(timeline.audio(a, data: Data([6]))), [Data([6])])
                XCTAssertEqual(hears(timeline.finish(a)), [Data([7])])
            }
            XCTAssertEqual(timeline.lines.map(\.translation), ["Hi"])
        }
    }

    /// 一人一只耳机：晚到的只等同一边的。
    func testLateSpeechOnTheOtherEarDoesNotWait() {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID()
        timeline.begin(a, side: .near)
        timeline.begin(b, side: .far)
        _ = timeline.split(true)
        _ = timeline.unheard(a)
        XCTAssertFalse(timeline.audio(b, data: Data([1])).isEmpty)
        XCTAssertEqual(hears(timeline.audio(a, data: Data([2]))), [Data([2])])
    }

    /// 没声音的那一轮还排在最前面，按下话筒：停的是后面正在念的那句。
    func testSilenceReachesPastAnUnheardTurn() {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID()
        timeline.begin(a, side: .near)
        timeline.begin(b, side: .far)
        _ = timeline.unheard(a)
        XCTAssertFalse(timeline.audio(b, data: Data([1])).isEmpty)
        timeline.silence()
        XCTAssertTrue(timeline.audio(b, data: Data([2])).isEmpty)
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

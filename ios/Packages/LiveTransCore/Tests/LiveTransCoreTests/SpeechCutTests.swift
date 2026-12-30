import XCTest
@testable import LiveTransCore

/// 来电话耽搁的那几句不念，直接跟上最新的（2026-12-30 Ralph 定）。
final class SpeechCutTests: XCTestCase {
    private func line(_ text: String, source: String = "") -> SubtitleTranscript.Line { .init(source: source, translation: text) }

    func testEverythingPassesWithoutACall() {
        var cut = SpeechCut()
        XCTAssertTrue(cut.passes([]))
        XCTAssertTrue(cut.passes([line("a")]))
    }

    /// 旧句剩下的声音一直不念；新一句的译文出来以后才念。
    func testWaitsForTheNextTranslatedLine() {
        var cut = SpeechCut()
        let old = line("a"), said = line("", source: "b")
        cut.mark([old, said])
        XCTAssertFalse(cut.passes([old, said]))
        XCTAssertFalse(cut.passes([old, said, line("", source: "c")]), "只有原文，译文还没来")
        var translated = SubtitleTranscript.Line(id: said.id, source: "b", translation: "B")
        XCTAssertTrue(cut.passes([old, translated]), "断的时候还没翻的那句，恢复以后翻好了照常念")
        translated = line("d")
        XCTAssertTrue(cut.passes([old]), "放行以后不再拦")
    }

    /// 占着的时候文字还在来：恢复时再记一次，那些也算旧的。
    func testTextThatArrivedDuringTheCallIsOld() {
        var cut = SpeechCut()
        let a = line("a"), b = line("b")
        cut.mark([a])
        cut.mark([a, b])
        XCTAssertFalse(cut.passes([a, b]))
        XCTAssertTrue(cut.passes([a, b, line("c")]))
    }

    /// 声音比文字先到、已经在念的那一句，译文后来才出来，也还是旧的。
    func testTheLineBeingSpokenIsOldEvenWithoutText() {
        var cut = SpeechCut()
        let id = UUID()
        cut.mark([.init(id: id, source: "a")], speaking: id)
        XCTAssertFalse(cut.passes([.init(id: id, source: "a", translation: "A")]))
    }

    // MARK: - 面对面：一轮一轮的

    func testBrokenAndQueuedTurnsStayQuiet() {
        var timeline = ConversationTimeline()
        let speaking = UUID(), queued = UUID(), later = UUID()
        for (id, text) in [(speaking, "a"), (queued, "b")] {
            timeline.begin(id, side: .near)
            timeline.apply(id, kind: .translationFinal, text: text, segmentId: nil)
        }
        timeline.begin(later, side: .far)
        XCTAssertFalse(timeline.audio(speaking, data: Data([1])).isEmpty)
        XCTAssertTrue(timeline.audio(queued, data: Data([2])).isEmpty)
        timeline.cutSpeech()
        XCTAssertTrue(timeline.audio(speaking, data: Data([3])).isEmpty, "停着时传来的")
        timeline.cutSpeech()
        XCTAssertTrue(timeline.audio(speaking, data: Data([4])).isEmpty, "恢复以后才到的半句")
        XCTAssertTrue(timeline.finish(speaking).isEmpty, "排着的不念")
        XCTAssertTrue(timeline.audio(queued, data: Data([5])).isEmpty)
        XCTAssertTrue(timeline.finish(queued).isEmpty)
        timeline.apply(later, kind: .translationFinal, text: "c", segmentId: nil)
        XCTAssertEqual(timeline.audio(later, data: Data([6])).map(\.data), [Data([6])], "恢复以后新来的照常念")
        XCTAssertEqual(timeline.lines.map(\.translation), ["a", "b", "c"], "文字都在")
    }

    /// 停着的时候整句才到，前面又没有别的轮次：也算耽搁的。
    func testATurnThatArrivedDuringTheCallIsOld() {
        var timeline = ConversationTimeline()
        let id = UUID()
        timeline.begin(id, side: .near)
        timeline.cutSpeech()
        timeline.apply(id, kind: .translationFinal, text: "a", segmentId: nil)
        // 播放器那时不收，这里照样交出去。
        XCTAssertFalse(timeline.audio(id, data: Data([1])).isEmpty)
        timeline.cutSpeech()
        XCTAssertTrue(timeline.audio(id, data: Data([2])).isEmpty)
    }

    /// 锁着一直说、电话响了没接：恢复以后同一轮里新的一句照常念。
    func testTheSameTurnSpeaksItsNextSentence() {
        var timeline = ConversationTimeline()
        let id = UUID()
        timeline.begin(id, side: .near)
        timeline.apply(id, kind: .translationFinal, text: "a", segmentId: nil)
        XCTAssertFalse(timeline.audio(id, data: Data([1])).isEmpty)
        timeline.cutSpeech()
        timeline.cutSpeech()
        XCTAssertTrue(timeline.audio(id, data: Data([2])).isEmpty)
        timeline.apply(id, kind: .translationPartial, text: "b", segmentId: nil)
        XCTAssertEqual(timeline.audio(id, data: Data([3])).map(\.data), [Data([3])])
    }

    /// 说到一半来电话：那半句翻好了只出文字；没接成、接着说的是新的一轮，照常念。
    func testATalkCutByACallOnlyShowsText() {
        var timeline = ConversationTimeline()
        let half = UUID(), rest = UUID()
        timeline.begin(half, side: .near)
        timeline.cutSpeech()
        timeline.silence(turns: [half])
        timeline.begin(rest, side: .near)
        timeline.cutSpeech()
        timeline.apply(half, kind: .translationFinal, text: "a", segmentId: nil)
        XCTAssertTrue(timeline.audio(half, data: Data([1])).isEmpty)
        XCTAssertTrue(timeline.finish(half).isEmpty)
        timeline.apply(rest, kind: .translationFinal, text: "b", segmentId: nil)
        XCTAssertEqual(timeline.audio(rest, data: Data([2])).map(\.data), [Data([2])])
        XCTAssertEqual(timeline.lines.map(\.translation), ["a", "b"])
    }

    /// 收到的声音不到 0.2 秒才算没收到，才请人再说一次。
    func testOnlyAlmostNothingCountsAsUnheard() {
        XCTAssertFalse(TalkTurn.isSaid(samples: 0))
        XCTAssertFalse(TalkTurn.isSaid(samples: AudioFormat.sampleRate / 5 - 1))
        XCTAssertTrue(TalkTurn.isSaid(samples: AudioFormat.sampleRate / 5))
    }
}

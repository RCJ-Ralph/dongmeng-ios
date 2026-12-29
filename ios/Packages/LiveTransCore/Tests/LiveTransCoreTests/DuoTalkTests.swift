import XCTest
@testable import LiveTransCore

final class DuoTalkTests: XCTestCase {
    private let reach = 105.9

    func testOpensInDiscussionForNow() {
        XCTAssertFalse(DuoTalk.opensInDuo)
        XCTAssertFalse(DuoSwitch().isDuo)
    }

    // MARK: 换人

    func testSlidingPastTheLineHandsOver() {
        var slide = DuoSlide()
        XCTAssertFalse(slide.move(43.9, reach: reach))
        XCTAssertFalse(slide.isFar)
        XCTAssertEqual(slide.share, 43.9 / reach, accuracy: 0.001)
        XCTAssertTrue(slide.isTracking)
        XCTAssertTrue(slide.move(44, reach: reach))
        XCTAssertTrue(slide.isFar)
        XCTAssertEqual(slide.share, 1)
        XCTAssertFalse(slide.isTracking)
        // 接着往前滑，不再换。
        XCTAssertFalse(slide.move(90, reach: reach))
        XCTAssertTrue(slide.isFar)
    }

    /// 界线从最远处量：滑到 120 再回来，退过 40 就换回我，不用退到 4。
    func testComingBackIsMeasuredFromTheFarthestPoint() {
        var slide = DuoSlide()
        _ = slide.move(44, reach: reach)
        _ = slide.move(120, reach: reach)
        XCTAssertFalse(slide.move(80, reach: reach))
        XCTAssertTrue(slide.isFar)
        XCTAssertTrue(slide.move(79.9, reach: reach))
        XCTAssertFalse(slide.isFar)
        XCTAssertEqual(slide.share, 0)
        // 再去对方那边，也从刚换回来的地方量。
        XCTAssertFalse(slide.move(123, reach: reach))
        XCTAssertTrue(slide.move(124, reach: reach))
    }

    /// 先往反方向滑出去，再回来，一样只要 44。
    func testStartingTheWrongWayDoesNotCostMore() {
        var slide = DuoSlide()
        XCTAssertFalse(slide.move(-60, reach: reach))
        XCTAssertEqual(slide.share, 0)
        XCTAssertFalse(slide.move(-17, reach: reach))
        XCTAssertTrue(slide.move(-16, reach: reach))
    }

    /// 手指停在界线上抖，不会来回换。
    func testAShakyFingerOnTheLineDoesNotFlicker() {
        var slide = DuoSlide(), turns = 0
        for step in 0..<200 where slide.move(44 + (step % 2 == 0 ? 6 : -6), reach: reach) { turns += 1 }
        XCTAssertEqual(turns, 1)
        XCTAssertFalse(slide.move(.nan, reach: reach))
    }

    // MARK: 切换用法撞上有人说话

    func testSwitchingWhenNobodyTalks() {
        var state = DuoSwitch(isDuo: false)
        XCTAssertEqual(state.ask(true, while: .nobody), .turned)
        XCTAssertTrue(state.isDuo)
        XCTAssertNil(state.leaving)
        XCTAssertEqual(state.pressed(), .talk)
        XCTAssertEqual(state.ask(false, while: .nobody), .turned)
        XCTAssertFalse(state.isDuo)
    }

    /// 1 我手指按着：先不动，松手才切。
    func testSwitchWaitsForMyFinger() {
        var state = DuoSwitch(isDuo: false)
        XCTAssertEqual(state.ask(true, while: .near(isLocked: false)), .none)
        XCTAssertFalse(state.isDuo)
        XCTAssertEqual(state.wanted, true)
        XCTAssertEqual(state.fellQuiet(), true)
        XCTAssertTrue(state.isDuo)
        XCTAssertNil(state.wanted)
        // 短频快里说着话切回讨论，也等松手；又点了一下就是不切了。
        XCTAssertEqual(state.ask(false, while: .far(isLocked: false)), .none)
        XCTAssertTrue(state.isDuo)
        XCTAssertEqual(state.ask(true, while: .far(isLocked: false)), .none)
        XCTAssertNil(state.fellQuiet())
        XCTAssertTrue(state.isDuo)
    }

    /// 2 对方按着没松：底栏先换，左上角等着；这时按我的话筒不开口。
    func testSwitchWhileTheOtherSideHolds() {
        var state = DuoSwitch(isDuo: false)
        XCTAssertEqual(state.ask(true, while: .far(isLocked: false)), .turned)
        XCTAssertTrue(state.isDuo)
        XCTAssertEqual(state.leaving, .hold)
        XCTAssertEqual(state.pressed(), .refused)
        XCTAssertNil(state.fellQuiet())
        XCTAssertNil(state.leaving)
        XCTAssertTrue(state.isDuo)
        XCTAssertEqual(state.pressed(), .talk)
    }

    /// 3、4 有一方锁着：听完这句收锁；这时按我的话筒直接接管。
    func testSwitchWhileLocked() {
        for isNear in [true, false] {
            var state = DuoSwitch(isDuo: false)
            XCTAssertEqual(state.ask(true, while: isNear ? .near(isLocked: true) : .far(isLocked: true)), .turnedAndEnds)
            XCTAssertEqual(state.leaving, .lock(isNear: isNear))
            XCTAssertEqual(state.pressed(), .takeOver)
            _ = state.fellQuiet()
            XCTAssertNil(state.leaving)
            XCTAssertTrue(state.isDuo)
        }
    }

    /// 5 对方还没说完又切回讨论：马上回去，对方接着说。
    func testGoingBackBeforeTheyFinish() {
        for isLocked in [true, false] {
            var state = DuoSwitch(isDuo: false)
            _ = state.ask(true, while: .far(isLocked: isLocked))
            XCTAssertEqual(state.ask(false, while: .far(isLocked: isLocked)), .turned)
            XCTAssertFalse(state.isDuo)
            XCTAssertNil(state.leaving)
            XCTAssertNil(state.wanted)
        }
    }

    // MARK: 收锁前听完正在说的这句

    func testLastWordsEndAtAPause() {
        var words = DuoLastWords()
        XCTAssertFalse(words.feed(0.5, quiet: 0))
        XCTAssertFalse(words.feed(0.5, quiet: 0.5))
        XCTAssertTrue(words.feed(0.1, quiet: 0.6))
    }

    func testLastWordsAreAtMostThreeSeconds() {
        var words = DuoLastWords(), time = 0.0
        while !words.feed(0.1, quiet: 0) { time += 0.1; if time > 10 { break } }
        XCTAssertEqual(time, 2.9, accuracy: 0.11)
        var quiet = DuoLastWords()
        XCTAssertTrue(quiet.feed(0.02, quiet: 12))
    }

    /// 换过去、换回来、再换过去：前一次定的时间不能把这一次掐断，3 秒也从头数。
    func testChangingBackAndForthCountsAgain() {
        var end = DuoLockEnd()
        XCTAssertFalse(end.isOn)
        XCTAssertFalse(end.feed(5, quiet: 5), "没在等，不收")
        let first = end.begin()
        XCTAssertFalse(end.feed(2.5, quiet: 0))
        XCTAssertTrue(end.isDue(first))
        end.cancel()
        XCTAssertFalse(end.isDue(first))
        let second = end.begin()
        XCTAssertFalse(end.isDue(first), "前一次的不算")
        XCTAssertTrue(end.isDue(second))
        XCTAssertFalse(end.feed(2.5, quiet: 0), "从头数")
        XCTAssertTrue(end.feed(0.5, quiet: 0))
    }

    /// 声音里安静了多久，`TalkPace` 说得出来。
    func testPaceTellsHowLongItHasBeenQuiet() {
        var pace = TalkPace()
        let silence = [Int16](repeating: 0, count: AudioFormat.sampleRate / 10)
        for _ in 0..<8 { _ = pace.feed(silence, timeLeft: nil) }
        XCTAssertEqual(pace.quietFor, 0.8, accuracy: 0.05)
        pace.heard()
        XCTAssertEqual(pace.quietFor, 0)
    }

    // MARK: 正在念哪一句

    func testEachVoicedChunkKnowsItsLine() {
        var timeline = ConversationTimeline()
        let a = UUID(), b = UUID()
        timeline.begin(a, side: .near)
        timeline.begin(b, side: .far)
        XCTAssertEqual(timeline.audio(a, data: Data([1])).first?.line, a)
        XCTAssertTrue(timeline.audio(b, data: Data([2])).isEmpty)
        // 换边以后我那句还在前面，照样出声；它翻完了，才轮到对方那句。
        let next = timeline.finish(a)
        XCTAssertEqual(next.map(\.line), [b])
        XCTAssertEqual(next.first?.side, .far)
    }
}

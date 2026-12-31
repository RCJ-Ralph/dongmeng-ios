import XCTest
@testable import LiveTransCore

final class TalkTurnTests: XCTestCase {
    private var pace = TalkPace()

    private func tone(_ seconds: Double, level: Double = 3_000) -> [Int16] {
        (0..<Int(seconds * Double(AudioFormat.sampleRate))).map { Int16(level * sin(Double($0) * 0.2)) }
    }

    /// 一个字一个字地说：响 80 毫秒，歇 20 毫秒。
    private var syllable: [Int16] { tone(0.08) + tone(0.02, level: 0) }

    /// 像麦克风那样每次给 0.1 秒，返回第一个不是「接着收」的结果，和那时过了几秒。
    private func feed(_ seconds: Double, speaks: Bool = false, timeLeft: Double? = nil) -> (TalkPace.Next, Double) {
        let chunk = speaks ? syllable : tone(0.1, level: 0)
        for step in 0..<Int((seconds * 10).rounded()) {
            let elapsed = Double(step + 1) / 10
            let next = pace.feed(chunk, timeLeft: timeLeft.map { $0 - elapsed })
            if next != .keep { return (next, elapsed) }
        }
        return (.keep, seconds)
    }

    /// 有说有停，每句 2 秒、停 0.3 秒。
    private func talk(_ seconds: Double) {
        for _ in 0..<Int(seconds / 2.3) {
            XCTAssertEqual(feed(2, speaks: true).0, .keep)
            XCTAssertEqual(feed(0.3).0, .keep)
        }
    }

    /// 短频快滑过去：听到人说话就去连，没听到的录满 0.8 秒才连。来回滑时每边停 0.3 到 0.6 秒，一条都不连。
    func testSlidingLinksForSpeechOrAFullTurn() {
        func samples(_ seconds: Double) -> Int { Int(seconds * Double(AudioFormat.sampleRate)) }
        for stay in [0.3, 0.4, 0.5, 0.6] { XCTAssertFalse(TalkTurn.isWorthLinking(heard: false, samples: samples(stay))) }
        XCTAssertFalse(TalkTurn.isWorthLinking(heard: false, samples: samples(0.8) - 1))
        XCTAssertTrue(TalkTurn.isWorthLinking(heard: false, samples: samples(0.8)))
        XCTAssertTrue(TalkTurn.isWorthLinking(heard: true, samples: samples(0.1)))
    }

    /// 刚滑过去就说一个很短、不算响的字（0.2 秒，响度 300）：0.1 秒内就听得出来，不会当成没说。
    func testAShortSoftWordIsHeardAtOnce() {
        for start in [0, 0.1, 0.3, 0.5] {
            pace = TalkPace()
            _ = pace.feed(tone(start, level: 0), timeLeft: nil)
            XCTAssertFalse(pace.hasSpeech)
            _ = pace.feed(tone(0.1, level: 300 * 2.0.squareRoot()), timeLeft: nil)
            XCTAssertTrue(pace.hasSpeech, "停了 \(start) 秒")
        }
    }

    /// 周围有点吵（响度 160 往上）：偏向算成有人说话，也就是偏向去连。
    func testANoisyRoomLeansTowardsLinking() {
        _ = pace.feed(tone(0.1, level: 170 * 2.0.squareRoot()), timeLeft: nil)
        XCTAssertTrue(pace.hasSpeech)
    }

    func testHoldingHasNoTimeLimit() {
        talk(120)
        XCTAssertFalse(pace.isEnding)
        // 按着不说话也不结束。
        pace = TalkPace()
        XCTAssertEqual(feed(120).0, .keep)
        XCTAssertFalse(pace.isEnding)
    }

    func testLongTalkSplitsAtAPause() {
        talk(24)
        XCTAssertEqual(feed(2, speaks: true).0, .keep)
        let (next, at) = feed(3)
        XCTAssertEqual(next, .split)
        XCTAssertEqual(at, 0.6, accuracy: 0.15)
        pace.beginSegment()
        XCTAssertFalse(pace.hasSpeech)
        // 新的一段还短，停顿也不换。
        XCTAssertEqual(feed(2, speaks: true).0, .keep)
        XCTAssertEqual(feed(2).0, .keep)
    }

    func testShortTalkNeverSplits() {
        XCTAssertEqual(feed(10, speaks: true).0, .keep)
        XCTAssertEqual(feed(10).0, .keep)
    }

    func testExpiringGrantSplitsEvenWithoutAPause() {
        // 一口气说下去，剩 15 秒时换。
        let (next, at) = feed(60, speaks: true, timeLeft: 50)
        XCTAssertEqual(next, .split)
        XCTAssertEqual(at, 35, accuracy: 0.2)
        // 快到期时，短一点的停顿就换。
        pace = TalkPace()
        XCTAssertEqual(feed(26, speaks: true).0, .keep)
        XCTAssertEqual(feed(0.5, timeLeft: 40).0, .split)
        // 手机时间不准，授权看着早就到期：也不会每一批都换。
        pace = TalkPace()
        XCTAssertEqual(feed(24, speaks: true, timeLeft: -60).0, .keep)
    }

    func testLockedTurnEndsAfterQuiet() {
        XCTAssertEqual(feed(20).0, .keep)
        pace.isLocked = true
        // 从锁上那一刻起算。
        XCTAssertEqual(feed(29.5).0, .keep)
        XCTAssertFalse(pace.isEnding)
        XCTAssertEqual(feed(2).0, .keep)
        XCTAssertTrue(pace.isEnding)
        // 收短的途中又开口，恢复整圈，重新计时。
        XCTAssertEqual(feed(0.5, speaks: true).0, .keep)
        XCTAssertFalse(pace.isEnding)
        // 说完停下来先换一段，再从头数安静的时间。
        let (split, first) = feed(60)
        XCTAssertEqual(split, .split)
        pace.beginSegment()
        let (next, rest) = feed(60)
        XCTAssertEqual(next, .end)
        XCTAssertEqual(first + rest, TalkTurn.quiet + TalkTurn.ending, accuracy: 0.3)
    }

    func testQuietKeepsCountingAcrossSegments() {
        pace.isLocked = true
        XCTAssertEqual(feed(26, speaks: true).0, .keep)
        XCTAssertEqual(feed(5).0, .split)
        pace.beginSegment()
        XCTAssertEqual(feed(60).0, .end)
    }

    func testSubtitlesCountAsSpeech() {
        pace.isLocked = true
        XCTAssertEqual(feed(31).0, .keep)
        XCTAssertTrue(pace.isEnding)
        pace.heard()
        XCTAssertFalse(pace.isEnding)
        XCTAssertTrue(pace.hasSpeech)
    }

    func testActivityFollowsTheRoom() {
        var activity = SpeechActivity()
        XCTAssertFalse(activity.feed(tone(1, level: 0)))
        // 碰一下桌子不算。
        XCTAssertFalse(activity.feed(tone(0.02, level: 8_000)))
        XCTAssertFalse(activity.feed(tone(0.5, level: 0)))
        XCTAssertTrue(activity.feed(tone(0.2, level: 600)))
        // 机器一直响：过一阵就当成底噪，比它响得多才算有人说话。
        for _ in 0..<30 { _ = activity.feed(tone(1, level: 900)) }
        XCTAssertFalse(activity.feed(tone(1, level: 900)))
        XCTAssertTrue(activity.feed(tone(0.3, level: 6_000)))
    }
}

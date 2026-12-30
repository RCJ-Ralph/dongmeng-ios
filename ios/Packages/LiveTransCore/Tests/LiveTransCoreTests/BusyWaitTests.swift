import XCTest
@testable import LiveTransCore

final class BusyWaitTests: XCTestCase {
    func testKeepsTryingUntilTheLimit() {
        var wait = BusyWait()
        let start = Date(timeIntervalSince1970: 1_000)
        var now = start, tries = 0
        while let delay = wait.next(at: now, delay: 4) {
            tries += 1
            now += delay
        }
        XCTAssertEqual(tries, 5)
        XCTAssertEqual(now.timeIntervalSince(start), 20, accuracy: 0.001)
    }

    func testWaitsThreeToFiveSeconds() throws {
        for _ in 0..<50 {
            var wait = BusyWait()
            let delay = try XCTUnwrap(wait.next(at: Date()))
            XCTAssertTrue((3...5).contains(delay))
        }
    }

    func testGivesUpAfterALongSilence() {
        var wait = BusyWait()
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertNotNil(wait.next(at: start, delay: 3))
        XCTAssertNil(wait.next(at: start + 18, delay: 3))
    }

    /// 服务重启：说一声要重启，接着 15 秒左右都连不上，起来以后这句话还在。
    func testTurnOutlivesARestart() {
        var retry = TurnRetry()
        let start = Date(timeIntervalSince1970: 1_000)
        var now = start, cause = TurnRetry.Cause.startingUp
        while let delay = retry.next(cause, at: now, delay: 4) {
            now += delay
            cause = .unreachable
            if now.timeIntervalSince(start) >= 17 { break }
        }
        XCTAssertGreaterThanOrEqual(now.timeIntervalSince(start), 17)
        XCTAssertNotNil(retry.next(.dropped, at: now), "等重启不占用断线的那一次")
    }

    func testTurnRetryFirstDelays() {
        for (cause, delay) in [(TurnRetry.Cause.dropped, 0.4), (.unreachable, 0.4), (.startingUp, 2), (.busy, 3)] {
            var retry = TurnRetry()
            XCTAssertEqual(retry.next(cause, at: Date(), delay: 3), delay)
        }
    }

    /// 申请会话时正赶上服务重启：接着等。额度用完、要重新登录、没有网：马上说。
    func testOnlyARestartingServiceIsWorthWaitingFor() {
        for status in [502, 503, 504] { XCTAssertTrue(TurnRetry.isComingBack(CloudAPIError(statusCode: status, code: "x"))) }
        for status in [400, 401, 402, 403, 409, 429, 500] { XCTAssertFalse(TurnRetry.isComingBack(CloudAPIError(statusCode: status, code: "x"))) }
        for code in [URLError.Code.badServerResponse, .cannotConnectToHost, .networkConnectionLost] { XCTAssertTrue(TurnRetry.isComingBack(URLError(code))) }
        for code in [URLError.Code.notConnectedToInternet, .dataNotAllowed, .timedOut] { XCTAssertFalse(TurnRetry.isComingBack(URLError(code))) }
        XCTAssertFalse(TurnRetry.isComingBack(AgentProtocolError("QWEN_CONNECT_FAILED")))
    }

    func testDropRetriesOnlyOnce() {
        var retry = TurnRetry()
        XCTAssertNotNil(retry.next(.dropped, at: Date()))
        XCTAssertNil(retry.next(.dropped, at: Date()))
    }

    func testTurnGivesUpAfterTwentySeconds() {
        var retry = TurnRetry()
        let start = Date(timeIntervalSince1970: 1_000)
        var now = start, tries = 0
        while let delay = retry.next(.unreachable, at: now, delay: 3) { now += delay; tries += 1 }
        XCTAssertLessThanOrEqual(now.timeIntervalSince(start), 20)
        XCTAssertEqual(tries, 7)
    }

    /// 话筒没开成：前台、后台都试三次；之后在后台或被占着就留着，不然才算失败。
    func testReopenPlan() {
        for (isTaken, inBackground, end) in [(false, false, ReopenPlan.Step.fail), (true, false, .wait), (false, true, .wait), (true, true, .wait)] {
            var plan = ReopenPlan()
            for delay in [0.5, 1, 2] { XCTAssertEqual(plan.next(isTaken: isTaken, inBackground: inBackground), .retry(after: delay)) }
            XCTAssertEqual(plan.next(isTaken: isTaken, inBackground: inBackground), end)
        }
    }
}

final class RelinkPaceTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    /// 头 20 秒和以前一样，催得紧；之后慢慢拉开，最多隔 15 秒。
    func testSlowsDownAfterTwentySeconds() {
        var pace = RelinkPace(at: start), now = start, early: [TimeInterval] = [], late: [TimeInterval] = []
        while now < start + 120 {
            let delay = pace.next(at: now)
            if now < start + 20 { early.append(delay) } else { late.append(delay) }
            now += delay
        }
        for (got, want) in zip(early, [0.3, 0.6, 1.2, 2, 2]) { XCTAssertEqual(got, want, accuracy: 0.001) }
        XCTAssertEqual(early.max(), 2)
        XCTAssertEqual(Array(late.prefix(5)), [4, 8, 15, 15, 15])
    }

    /// 等了 8 秒没动静的那次：头 20 秒里马上重来，之后也照样拉开。
    func testAStuckTryDoesNotRushLater() {
        var pace = RelinkPace(at: start)
        XCTAssertEqual(pace.next(at: start + 8, isStuck: true), 0.2)
        XCTAssertEqual(pace.next(at: start + 9), 0.4, accuracy: 0.001)
        XCTAssertEqual(pace.next(at: start + 30, isStuck: true), 4)
        XCTAssertEqual(pace.next(at: start + 45, isStuck: true), 8)
    }

    func testGivesUpAfterTwentySecondsWithoutARecording() {
        var pace = RelinkPace(at: start)
        XCTAssertFalse(pace.isOver(at: start + 19, isRecording: false))
        XCTAssertTrue(pace.isOver(at: start + 20, isRecording: false))
    }

    /// 录着音就一直接；停了录音，再给 20 秒。
    func testKeepsGoingWhileRecording() {
        var pace = RelinkPace(at: start)
        for second in 0...600 { XCTAssertFalse(pace.isOver(at: start + Double(second), isRecording: true)) }
        XCTAssertFalse(pace.isOver(at: start + 619, isRecording: false))
        XCTAssertTrue(pace.isOver(at: start + 620, isRecording: false))
    }

    /// 20 秒以内就停了录音：和没录音一样，还是从断的时候算。
    func testAnEarlyStopDoesNotAddTime() {
        var pace = RelinkPace(at: start)
        XCTAssertFalse(pace.isOver(at: start + 15, isRecording: true))
        XCTAssertTrue(pace.isOver(at: start + 20, isRecording: false))
    }
}

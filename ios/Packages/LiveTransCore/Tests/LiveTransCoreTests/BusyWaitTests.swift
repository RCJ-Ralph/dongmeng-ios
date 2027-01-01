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

    private let offline: [URLError.Code] = [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .networkConnectionLost]

    /// 连接报了这个错，隔多久再试；nil 是不试了，照常提示。
    private func wait(_ retry: inout TurnRetry, after code: URLError.Code, at now: Date = Date()) -> TimeInterval? {
        guard let cause = retry.cause(of: URLError(code)) else { return nil }
        return retry.next(cause, at: now, delay: 3)
    }

    /// 说到一半从 Wi-Fi 换到蜂窝：旧的断了，新的还没接上，这时系统会说没有网。声音都在，接着等，别把这句丢了。
    func testChangingNetworksKeepsTheSentence() {
        for code in offline {
            var retry = TurnRetry()
            retry.linked()
            XCTAssertEqual(wait(&retry, after: .networkConnectionLost), 0.4)
            XCTAssertEqual(wait(&retry, after: code), 0.4, "\(code.rawValue)")
            XCTAssertEqual(wait(&retry, after: code), 3, "不止等一次：\(code.rawValue)")
        }
    }

    /// 断的那一下，系统直接说没有网。
    func testTheDropItselfMaySayOffline() {
        var retry = TurnRetry()
        retry.linked()
        XCTAssertEqual(wait(&retry, after: .notConnectedToInternet), 0.4)
    }

    /// 一直没有网：最多等 20 秒，照常提示。
    func testStayingOfflineStillGivesUp() {
        var retry = TurnRetry()
        retry.linked()
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertNotNil(wait(&retry, after: .networkConnectionLost, at: start))
        var now = start, tries = 0
        while tries < 50, let delay = wait(&retry, after: .notConnectedToInternet, at: now) {
            now += delay
            tries += 1
        }
        XCTAssertGreaterThan(now.timeIntervalSince(start), 15)
        XCTAssertLessThanOrEqual(now.timeIntervalSince(start), 20)
    }

    /// 锁着长谈时换了网：接着说的那一段是新的一条连接，也一样等。
    func testTheNextPartWaitsToo() {
        var first = TurnRetry()
        first.linked()
        var next = first.carriedOn()
        XCTAssertEqual(wait(&next, after: .notConnectedToInternet), 0.4)
        var unlinked = TurnRetry().carriedOn()
        XCTAssertNil(wait(&unlinked, after: .notConnectedToInternet), "前面也没连上过")
    }

    /// 换网时正好要申请新的会话，也一样等。
    func testChangingNetworksWhileAskingForASession() {
        var retry = TurnRetry()
        retry.linked()
        for code in offline { XCTAssertTrue(retry.comesBack(URLError(code)), "\(code.rawValue)") }
        XCTAssertFalse(retry.comesBack(CloudAPIError(statusCode: 402, code: "x")))
    }

    /// 一开始就没有网、关了蜂窝数据、等超时了：照旧马上提示。接回来又断的也照旧只试一次。
    func testWhatIsStillToldAtOnce() {
        for code in [URLError.Code.notConnectedToInternet, .dataNotAllowed, .timedOut] {
            var fresh = TurnRetry()
            XCTAssertNil(wait(&fresh, after: code), "\(code.rawValue)")
            XCTAssertFalse(fresh.comesBack(URLError(code)), "\(code.rawValue)")
        }
        var retry = TurnRetry()
        retry.linked()
        XCTAssertNil(wait(&retry, after: .dataNotAllowed))
        XCTAssertNil(wait(&retry, after: .timedOut))
        XCTAssertNotNil(wait(&retry, after: .networkConnectionLost))
        retry.linked()
        XCTAssertNil(wait(&retry, after: .networkConnectionLost))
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

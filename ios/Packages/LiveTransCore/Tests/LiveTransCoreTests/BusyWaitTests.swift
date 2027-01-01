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
            for _ in 0..<5 { XCTAssertEqual(wait(&retry, after: code), 1, "大约每秒一次：\(code.rawValue)") }
        }
    }

    /// 断的那一下，系统直接说没有网。
    func testTheDropItselfMaySayOffline() {
        var retry = TurnRetry()
        retry.linked()
        XCTAssertEqual(wait(&retry, after: .notConnectedToInternet), 0.4)
    }

    /// 一直没有网：从断的那一刻算，最多等 10 秒，照常提示。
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
        XCTAssertGreaterThan(now.timeIntervalSince(start), 8)
        XCTAssertLessThanOrEqual(now.timeIntervalSince(start), 10)
        XCTAssertTrue((8...11).contains(tries), "试了 \(tries) 次")
    }

    /// 卡在握手、申请会话里不报错：10 秒到点一样停。接上了就不算在内，补发声音、等译文多久都行。
    func testTenSecondsIsTheEndEvenWhenStuck() {
        let start = Date(timeIntervalSince1970: 1_000)
        for code in offline {
            var retry = TurnRetry()
            XCTAssertNil(retry.deadline, "还没断")
            retry.linked()
            XCTAssertNil(retry.deadline)
            XCTAssertNotNil(wait(&retry, after: code, at: start))
            XCTAssertEqual(retry.deadline, start + 10, "\(code.rawValue)")
            XCTAssertNotNil(wait(&retry, after: code, at: start + 3))
            XCTAssertEqual(retry.deadline, start + 10, "再断不重新算")
            XCTAssertFalse(retry.isOver(at: start + 9.9))
            XCTAssertTrue(retry.isOver(at: start + 10))
            XCTAssertTrue(retry.isLost)
            retry.linked()
            XCTAssertNil(retry.deadline, "接上了")
            XCTAssertFalse(retry.isOver(at: start + 60))
            XCTAssertFalse(retry.isLost)
        }
    }

    /// 连上过、断了以后服务说正在重启，或者用的人太多：照旧 20 秒，不在 10 秒就停。
    func testARestartStillHasTwentySeconds() {
        let start = Date(timeIntervalSince1970: 1_000)
        for first in [TurnRetry.Cause.startingUp, .busy, .unreachable] {
            var retry = TurnRetry()
            retry.linked()
            var now = start, tries = 0
            while tries < 50, let delay = retry.next(tries == 0 ? first : .unreachable, at: now, delay: 3) {
                XCTAssertNil(retry.deadline)
                now += delay
                tries += 1
            }
            XCTAssertGreaterThan(now.timeIntervalSince(start), 16)
            XCTAssertLessThanOrEqual(now.timeIntervalSince(start), 20)
        }
        // 先没网，网回来了服务正在重启：从断的那一刻起一共 20 秒。
        var retry = TurnRetry()
        retry.linked()
        XCTAssertNotNil(wait(&retry, after: .networkConnectionLost, at: start))
        XCTAssertNotNil(wait(&retry, after: .notConnectedToInternet, at: start + 1))
        XCTAssertNotNil(wait(&retry, after: .badServerResponse, at: start + 8))
        XCTAssertNil(retry.deadline)
        XCTAssertNotNil(wait(&retry, after: .badServerResponse, at: start + 16))
        XCTAssertNil(wait(&retry, after: .badServerResponse, at: start + 18))
    }

    /// 没连上过的：没有 10 秒这条线。
    func testNeverLinkedHasNoDeadline() {
        for cause in [TurnRetry.Cause.dropped, .busy, .startingUp, .unreachable] {
            var retry = TurnRetry()
            XCTAssertNotNil(retry.next(cause, at: Date(), delay: 3))
            XCTAssertNil(retry.deadline)
        }
    }

    /// 锁着长谈时换了网：接着说的那一段是新的一条连接，也一样等。
    func testTheNextPartWaitsToo() {
        var first = TurnRetry()
        first.linked()
        var next = first.carriedOn()
        XCTAssertNil(next.deadline, "前一段还通着")
        XCTAssertEqual(wait(&next, after: .notConnectedToInternet), 0.4)
        // 正断着的时候接着说：和前一段算同一个 10 秒。
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertNotNil(wait(&first, after: .networkConnectionLost, at: start))
        var later = first.carriedOn()
        XCTAssertEqual(later.deadline, start + 10)
        XCTAssertNil(wait(&later, after: .notConnectedToInternet, at: start + 9.8))
        // 前一段已经翻出了字、不再重来：接着说的那段从断的那一刻算，握手卡着也到点就停。
        var translated = TurnRetry()
        translated.broke(at: start)
        XCTAssertNil(translated.carriedOn().deadline, "没连上过")
        translated.linked()
        translated.broke(at: start)
        XCTAssertEqual(translated.carriedOn().deadline, start + 10)
        translated.broke(at: start + 5)
        XCTAssertEqual(translated.carriedOn().deadline, start + 10, "不重新算")
        var unlinked = TurnRetry().carriedOn()
        XCTAssertNil(wait(&unlinked, after: .notConnectedToInternet), "前面也没连上过")
    }

    /// 换网时正好要申请新的会话，也一样等。
    func testChangingNetworksWhileAskingForASession() {
        var retry = TurnRetry()
        retry.linked()
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertNotNil(wait(&retry, after: .networkConnectionLost, at: start))
        for code in offline + [.cannotConnectToHost] { XCTAssertEqual(retry.sessionCause(of: URLError(code)), .lost, "\(code.rawValue)") }
        for status in [402, 429] { XCTAssertNil(retry.sessionCause(of: CloudAPIError(statusCode: status, code: "x"))) }
        XCTAssertEqual(retry.sessionCause(of: CloudAPIError(statusCode: 503, code: "x")), .unreachable)
        XCTAssertEqual(TurnRetry().sessionCause(of: URLError(.cannotConnectToHost)), .unreachable, "从头就连不上")
    }

    /// 一开始就没有网、关了蜂窝数据、等超时了：照旧马上提示。接回来又断的也照旧只试一次。
    func testWhatIsStillToldAtOnce() {
        for code in [URLError.Code.notConnectedToInternet, .dataNotAllowed, .timedOut] {
            var fresh = TurnRetry()
            XCTAssertNil(wait(&fresh, after: code), "\(code.rawValue)")
            XCTAssertNil(fresh.sessionCause(of: URLError(code)), "\(code.rawValue)")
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

    /// 刚接上又断、没在录音：大约每秒接一次，10 秒到点就停。
    func testAShortLinkIsTriedForTenSeconds() {
        var pace = RelinkPace(at: start, isShort: true), now = start, delays: [TimeInterval] = []
        while !pace.isOver(at: now, isRecording: false) {
            let delay = pace.next(at: now)
            delays.append(delay)
            now += delay
        }
        for (got, want) in zip(delays, [0.3, 0.6, 1, 1, 1]) { XCTAssertEqual(got, want, accuracy: 0.001) }
        XCTAssertEqual(delays.max(), 1)
        XCTAssertTrue((10...12).contains(delays.count), "试了 \(delays.count) 次")
        XCTAssertFalse(pace.isOver(at: start + 9.9, isRecording: false))
        XCTAssertTrue(pace.isOver(at: start + 10, isRecording: false))
    }

    /// 这 10 秒里开始录音：照录音的规则，不停；停了录音再给 20 秒。
    func testRecordingDuringAShortLinkKeepsGoing() {
        var pace = RelinkPace(at: start, isShort: true)
        for second in 5...60 { XCTAssertFalse(pace.isOver(at: start + Double(second), isRecording: true)) }
        XCTAssertFalse(pace.isOver(at: start + 79, isRecording: false))
        XCTAssertTrue(pace.isOver(at: start + 80, isRecording: false))
    }

    /// 接上又断、再接上又断，都算同一个 10 秒；稳稳接上超过 10 秒再断，才算新的一次。
    func testFlappingDoesNotGoOnForever() {
        XCTAssertTrue(ShortLinks.isShort(10))
        XCTAssertFalse(ShortLinks.isShort(10.1))
        var links = ShortLinks()
        XCTAssertEqual(links.dropped(at: start), start)
        XCTAssertEqual(links.dropped(at: start + 4), start)
        XCTAssertEqual(links.dropped(at: start + 9.9), start)
        XCTAssertNil(links.dropped(at: start + 12), "10 秒过了，不再试")
        XCTAssertNil(links.dropped(at: start + 40), "还是没稳过")
        links.reset()
        XCTAssertEqual(links.dropped(at: start + 60), start + 60)
        // 每次接上 1 秒就断，一直这样：10 秒以后就停。
        links = ShortLinks()
        var now = start, drops = 0
        while drops < 100, links.dropped(at: now) != nil { now += 1.5; drops += 1 }
        XCTAssertTrue((6...7).contains(drops), "来回了 \(drops) 次")
    }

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

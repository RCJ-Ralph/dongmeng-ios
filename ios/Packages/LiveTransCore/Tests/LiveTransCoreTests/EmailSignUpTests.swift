import XCTest
@testable import LiveTransCore

/// 注册页甲（小样二，2026-12-31 Jason 定）走到哪、什么时候能重发、错几次、什么时候回到哪。
final class EmailSignUpTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let late = "登录响应超时，请重试"
    private let undelivered = CloudAPIError(statusCode: 503, code: "email_delivery_failed").userMessage
    private func error(_ status: Int, _ code: String) -> CloudAPIError { CloudAPIError(statusCode: status, code: code) }

    /// 发出去了，正在填验证码。
    private func filling(_ code: String = "") -> EmailSignUp {
        var all = EmailSignUp()
        all.type(email: "anna@gmail.com")
        XCTAssertEqual(all.send(at: start), .ask("anna@gmail.com"))
        all.sent(to: "anna@gmail.com", resendAfter: 60, at: start)
        if !code.isEmpty { _ = all.enter(code) }
        return all
    }

    private func refuse(_ all: inout EmailSignUp, _ times: Int) {
        for _ in 0..<times {
            _ = all.enter("")
            _ = all.enter("123456")
            XCTAssertNotNil(all.submit())
            XCTAssertEqual(all.refused(error(400, "invalid_email_code"), saying: ""), .wrong)
        }
    }

    // MARK: 邮箱

    func testWholeEmails() {
        for good in ["a@b.c", "anna.lee+x@mail.example.com", "安娜@例子.公司"] { XCTAssertTrue(EmailTypo.isWhole(good), good) }
        for bad in ["", "anna", "anna@", "@gmail.com", "anna@gmail", "anna@gmail.", "anna@.com", "a b@c.d", "a@b@c.d"] { XCTAssertFalse(EmailTypo.isWhole(bad), bad) }
    }

    func testMistypedDomains() {
        let pairs = ["anna@gmial.com": "anna@gmail.com", "anna@gmail.con": "anna@gmail.com", "anna@gmial.con": "anna@gmail.com", "Anna@GMAI.com": "Anna@gmail.com",
                     "a@hotmial.com": "a@hotmail.com", "a@outlok.com": "a@outlook.com", "a@iclod.com": "a@icloud.com", "a@yaho.com": "a@yahoo.com", "a@example.con": "a@example.com"]
        for (typed, right) in pairs { XCTAssertEqual(EmailTypo.fix(typed), right) }
        for fine in ["anna@gmail.com", "anna@GMAIL.com", "anna@mail.com", "anna@uq.edu.au", "anna", "anna@", "a@con"] { XCTAssertNil(EmailTypo.fix(fine), fine) }
    }

    /// 提示不拦发送；点了就改好，@ 前面不动。
    func testSuggestionDoesNotBlock() {
        var all = EmailSignUp()
        all.type(email: "anna@gmial.com")
        XCTAssertEqual(all.suggestion, "anna@gmail.com")
        var other = all
        XCTAssertEqual(other.send(at: start), .ask("anna@gmial.com"))
        XCTAssertNil(other.suggestion, "等的时候不提")
        all.takeSuggestion()
        XCTAssertEqual(all.email, "anna@gmail.com")
        XCTAssertNil(all.suggestion)
    }

    /// 点了发送才说没写全，一改动就收起来。
    func testUnfinishedEmail() {
        var all = EmailSignUp()
        XCTAssertEqual(all.send(at: start), .nothing)
        XCTAssertNil(all.problem, "没填时按钮是灰的，不报错")
        all.type(email: "anna@gmail")
        XCTAssertNil(all.problem)
        XCTAssertEqual(all.send(at: start), .nothing)
        XCTAssertEqual(all.problem, .unfinished)
        XCTAssertEqual(all.step, .email)
        all.type(email: "anna@gmail.")
        XCTAssertNil(all.problem)
    }

    func testNotSent() {
        var all = EmailSignUp()
        all.type(email: " anna@gmail.com ")
        XCTAssertEqual(all.send(at: start), .ask("anna@gmail.com"), "前后的空格不算")
        XCTAssertTrue(all.isBusy)
        XCTAssertTrue(all.back(), "等的时候返回不能点")
        XCTAssertEqual(all.step, .email)
        all.notSent(to: "anna@gmail.com", URLError(.notConnectedToInternet), saying: "x")
        XCTAssertEqual(all.problem, .offline)
        XCTAssertFalse(all.isBusy)
        XCTAssertEqual(all.send(at: start), .ask("anna@gmail.com"))
        all.notSent(to: "anna@gmail.com", error(429, "rate_limited"), saying: "太频繁")
        XCTAssertEqual(all.problem, .said("太频繁", canRetry: true))
        XCTAssertEqual(all.send(at: start), .ask("anna@gmail.com"))
        all.notSent(to: "anna@gmail.com", error(400, "invalid_input"), saying: "x")
        XCTAssertEqual(all.problem, .unfinished)
        XCTAssertFalse(all.back(), "在第一屏就该离开了")
    }

    /// 60 秒里没改邮箱又点发送：不再发，回去接着填；改了邮箱、过了 60 秒才真的发。
    func testDoesNotSendTwice() {
        var all = filling("12")
        XCTAssertTrue(all.back())
        XCTAssertEqual(all.step, .email)
        XCTAssertEqual(all.email, "anna@gmail.com", "邮箱留着")
        var other = all, late = all
        XCTAssertEqual(all.send(at: start + 20), .turn)
        XCTAssertEqual(all.step, .code)
        XCTAssertEqual(all.code, "")
        XCTAssertEqual(all.secondsLeft(at: start + 20), 40)
        other.type(email: "bob@gmail.com")
        XCTAssertEqual(other.send(at: start + 20), .ask("bob@gmail.com"))
        XCTAssertEqual(late.send(at: start + 60), .ask("anna@gmail.com"))
    }

    // MARK: 验证码

    func testTypingTheCode() {
        var all = filling()
        XCTAssertEqual(all.enter("1"), .typed)
        XCTAssertEqual(all.enter("1"), .ignored)
        XCTAssertEqual(all.enter("1a"), .ignored, "只认数字")
        XCTAssertEqual(all.enter("12"), .typed)
        XCTAssertEqual(all.enter("1"), .erased)
        XCTAssertNil(all.submit(), "没填满不交")
        XCTAssertEqual(all.enter("١٢٣٤٥٦"), .filled(from: 1), "阿拉伯键盘的数字也认")
        XCTAssertEqual(all.code, "123456")
        XCTAssertEqual(all.submit(), EmailSignUp.Ask(email: "anna@gmail.com", code: "123456", password: nil))
        XCTAssertEqual(all.enter("12345"), .ignored, "等的时候改不了")
        XCTAssertNil(all.submit())
        XCTAssertEqual(all.line(secondsLeft: 30), .signingIn)
    }

    func testSystemFillsTheCode() {
        var all = filling()
        XCTAssertEqual(all.enter("123 456"), .filled(from: 0))
        XCTAssertEqual(all.code, "123456")
        all = filling("12")
        XCTAssertEqual(all.enter("654321"), .filled(from: 0), "整个换掉")
        XCTAssertEqual(all.code, "654321")
        all = filling("12")
        XCTAssertEqual(all.enter("123456"), .filled(from: 2))
        all = filling()
        refuse(&all, 1)
        XCTAssertEqual(all.enter("123456654321"), .filled(from: 0), "红着时先清空再填")
        XCTAssertEqual(all.code, "654321")
        XCTAssertNil(all.problem)
    }

    /// 错了整排红着留在那里；再打从头开始，按删除是全清。
    func testWrongCode() {
        var all = filling()
        refuse(&all, 1)
        XCTAssertEqual(all.problem, .wrong)
        XCTAssertEqual(all.code, "123456")
        XCTAssertFalse(all.canRetry)
        var other = all
        XCTAssertEqual(all.enter("1234567"), .typed)
        XCTAssertEqual(all.code, "7")
        XCTAssertNil(all.problem)
        XCTAssertEqual(other.enter("12345"), .erased)
        XCTAssertEqual(other.code, "")
        XCTAssertNil(other.problem)
    }

    func testFiveWrongCodes() {
        var all = filling()
        refuse(&all, 4)
        XCTAssertFalse(all.isSpent)
        refuse(&all, 1)
        XCTAssertTrue(all.isSpent)
        XCTAssertEqual(all.enter("1"), .ignored)
        XCTAssertNil(all.submit())
        XCTAssertNil(all.resend(at: start + 59))
        XCTAssertEqual(all.line(secondsLeft: 1), .wait(1))
        XCTAssertEqual(all.line(secondsLeft: 0), .resend)
        // 退回去再来，还是这个用不了的。
        XCTAssertTrue(all.back())
        XCTAssertEqual(all.send(at: start + 30), .turn)
        XCTAssertTrue(all.isSpent)
        XCTAssertEqual(all.problem, .wrong)
        XCTAssertEqual(all.resend(at: start + 60), "anna@gmail.com")
        XCTAssertEqual(all.code, "")
        XCTAssertNil(all.problem)
        XCTAssertEqual(all.secondsLeft(at: start + 60), 60, "马上从头数")
        XCTAssertNil(all.resend(at: start + 61))
        all.sent(to: "anna@gmail.com", resendAfter: 60, at: start + 62)
        XCTAssertEqual(all.tries, 0)
        XCTAssertEqual(all.step, .code)
        XCTAssertEqual(all.enter("1"), .typed)
    }

    func testResendFails() {
        var all = filling("12")
        XCTAssertNotNil(all.resend(at: start + 60))
        var slow = all
        all.notSent(to: "anna@gmail.com", URLError(.notConnectedToInternet), saying: "")
        XCTAssertEqual(all.problem, .offline)
        slow.notSent(to: "anna@gmail.com", URLError(.timedOut), saying: late)
        XCTAssertEqual(slow.problem, .said(late, canRetry: true))
        for var one in [all, slow] {
            XCTAssertFalse(one.canRetry, "没有码可以重交")
            XCTAssertEqual(one.line(secondsLeft: one.secondsLeft(at: start + 61)), .resend, "马上可以再点")
            // 服务器可能根本没收到，旧的那个也许还能用：一打字照旧收起来，照旧能交。
            XCTAssertEqual(one.enter("123456"), .filled(from: 0))
            XCTAssertNil(one.shown)
            XCTAssertNotNil(one.submit())
        }
    }

    /// 服务器一直不回和没网分开说，每一步都是；都能再试。
    func testTimeoutIsNotOffline() {
        let slow = EmailSignUp.Problem.said(late, canRetry: true)
        var sending = EmailSignUp()
        sending.type(email: "anna@gmail.com")
        _ = sending.send(at: start)
        sending.notSent(to: "anna@gmail.com", URLError(.timedOut), saying: late)
        XCTAssertEqual(sending.problem, slow, "发验证码")
        XCTAssertEqual(sending.send(at: start + 1), .ask("anna@gmail.com"))

        var code = filling("123456")
        _ = code.submit()
        XCTAssertEqual(code.refused(URLError(.timedOut), saying: late), .other)
        XCTAssertEqual(code.problem, slow, "交验证码")
        XCTAssertTrue(code.canRetry)
        XCTAssertEqual(code.tries, 0, "不算错")
        XCTAssertEqual(code.submit()?.code, "123456")

        var proof = proving()
        _ = proof.submit(password: "pw")
        XCTAssertEqual(proof.refused(URLError(.timedOut), saying: late), .other)
        XCTAssertEqual(proof.step, .proof)
        XCTAssertEqual(proof.problem, slow, "补密码")
        XCTAssertNotNil(proof.submit(password: "pw"))

        for error in [URLError(.notConnectedToInternet), URLError(.networkConnectionLost), URLError(.cannotConnectToHost)] {
            var all = filling("123456")
            _ = all.submit()
            _ = all.refused(error, saying: "x")
            XCTAssertEqual(all.problem, .offline)
        }
    }

    // MARK: 发出去了，回应丢在路上

    private func tooOften(_ seconds: Int?) -> CloudAPIError { CloudAPIError(statusCode: 429, code: "rate_limited", retryAfter: seconds) }

    /// 点了「发送验证码」，没等到回应；`failures` 是依次遇到的，隔 `every` 秒点一次。
    private func unanswered(_ failures: [Error], every: Double = 4) -> EmailSignUp {
        var all = EmailSignUp()
        all.type(email: "anna@gmail.com")
        for (index, failure) in failures.enumerated() {
            XCTAssertEqual(all.send(at: start + every * Double(index)), .ask("anna@gmail.com"))
            all.notSent(to: "anna@gmail.com", failure, saying: "x")
            XCTAssertEqual(all.step, .email, "还不知道发没发出去，先留在这里")
        }
        return all
    }

    /// 信已经到了，人手里有验证码：照着「请重试」再点一次，要能填，不能说太频繁、等满一分钟再发一封。
    func testLostAnswerStillLetsTheCodeIn() {
        let lost = URLError(.networkConnectionLost)
        for failures in [[lost], [URLError(.timedOut)], [error(502, "http_502")], [lost, lost], [lost, URLError(.notConnectedToInternet)]] as [[Error]] {
            var all = unanswered(failures)
            let name = "\(failures)"
            XCTAssertEqual(all.send(at: start + 20), .ask("anna@gmail.com"), name)
            XCTAssertTrue(all.cameAnyway(to: "anna@gmail.com", tooOften(41), at: start + 20), name)
            XCTAssertEqual(all.step, .code, name)
            XCTAssertEqual(all.sentTo, "anna@gmail.com", name)
            XCTAssertFalse(all.isBusy, name)
            XCTAssertNil(all.shown, name)
            XCTAssertEqual(all.secondsLeft(at: start + 20), 41, "照服务器说的数")
            XCTAssertEqual(all.enter("123456"), .filled(from: 0), name)
            XCTAssertNotNil(all.submit(), name)
        }
    }

    /// 错满 5 次再重新发送，回应丢了：新的那封到了也要填得进去。
    func testLostResendStillLetsTheCodeIn() {
        var all = filling()
        refuse(&all, 5)
        XCTAssertNotNil(all.resend(at: start + 60))
        all.notSent(to: "anna@gmail.com", URLError(.networkConnectionLost), saying: "")
        XCTAssertNotNil(all.resend(at: start + 64))
        XCTAssertTrue(all.cameAnyway(to: "anna@gmail.com", tooOften(57), at: start + 64))
        XCTAssertEqual(all.step, .code)
        XCTAssertNil(all.shown)
        XCTAssertEqual(all.secondsLeft(at: start + 64), 57)
        XCTAssertEqual(all.enter("654321"), .filled(from: 0), "新的那个可以试")
        XCTAssertNotNil(all.submit())
    }

    /// 没有凭据就不能说发到了：照旧留在原地说太频繁。
    func testTooOftenIsNotAlwaysSent() {
        let lost = URLError(.networkConnectionLost)
        let cases: [(String, [Error], Error)] = [
            ("头一次就太频繁", [], tooOften(40)),
            ("根本没连上", [URLError(.notConnectedToInternet)], tooOften(40)),
            ("服务器说过没发成", [lost, error(503, "email_delivery_failed")], tooOften(40)),
            ("没说等多久", [lost], tooOften(nil)),
            ("一小时的次数用完了", [lost], tooOften(1800)),
            ("那封是这次点之前发的", [lost], tooOften(20)),
            ("不是太频繁", [lost], error(503, "service_unavailable")),
        ]
        for (name, failures, failure) in cases {
            var all = unanswered(failures)
            XCTAssertEqual(all.send(at: start + 20), .ask("anna@gmail.com"), name)
            XCTAssertFalse(all.cameAnyway(to: "anna@gmail.com", failure, at: start + 20), name)
            XCTAssertEqual(all.step, .email, name)
            XCTAssertNil(all.sentTo, name)
        }
        // 丢的是另一个邮箱的。
        var other = unanswered([lost])
        other.type(email: "bob@gmail.com")
        XCTAssertEqual(other.send(at: start + 20), .ask("bob@gmail.com"))
        XCTAssertFalse(other.cameAnyway(to: "bob@gmail.com", tooOften(41), at: start + 20))
        // 很久以前丢的那次，不能拿来证明现在这次。
        var old = unanswered([lost])
        XCTAssertEqual(old.send(at: start + 1200), .ask("anna@gmail.com"))
        XCTAssertFalse(old.cameAnyway(to: "anna@gmail.com", tooOften(41), at: start + 1200))
    }

    /// 没反应时连着点：等着的时候只问一次。
    func testImpatientTaps() {
        var all = EmailSignUp()
        all.type(email: "anna@gmail.com")
        XCTAssertEqual(all.send(at: start), .ask("anna@gmail.com"))
        for second in 1...5 { XCTAssertEqual(all.send(at: start + Double(second)), .nothing) }
        all.sent(to: "anna@gmail.com", resendAfter: 60, at: start + 6)
        XCTAssertNil(all.resend(at: start + 7), "倒数没完")
        XCTAssertEqual(all.resend(at: start + 66), "anna@gmail.com")
        XCTAssertNil(all.resend(at: start + 66), "刚点过")
        XCTAssertNil(all.resend(at: start + 130), "还没回话")
    }

    /// 粘贴来的前后带空格、换行，中间断开，都只认那 6 位。
    func testPastedWithSpacesAndNewlines() {
        for text in [" 481926", "481926\n", "\r\n481 926 ", "481\n926", "４８１９２６", "48-19-26"] {
            var all = filling()
            XCTAssertEqual(all.enter(text), .filled(from: 0), text)
            XCTAssertEqual(all.code, "481926", text)
        }
    }

    /// 服务器发信没成（503 email_delivery_failed）：不算发出去，留在填邮箱那屏，马上能再点，再点是真的再发。
    func testNotDelivered() {
        var all = EmailSignUp()
        all.type(email: "anna@gmail.com")
        XCTAssertEqual(all.send(at: start), .ask("anna@gmail.com"))
        let failure = error(503, "email_delivery_failed")
        all.notSent(to: "anna@gmail.com", failure, saying: failure.userMessage)
        XCTAssertEqual(all.step, .email)
        XCTAssertNil(all.sentTo, "没有「已发到」")
        XCTAssertNil(all.resendAt)
        XCTAssertFalse(all.isBusy)
        XCTAssertEqual(all.problem, .said("验证码发送失败，请重试", canRetry: true))
        XCTAssertEqual(all.send(at: start + 1), .ask("anna@gmail.com"))
    }

    /// 重新发送时服务器发信没成：旧的那个服务器已经作废。打字、填错、没网、再发一次又没成，都不能再说「已发到」，
    /// 也一直能重新发送，直到真的发成功。
    func testResendNotDelivered() {
        var all = filling("12")
        XCTAssertNotNil(all.resend(at: start + 60))
        all.notSent(to: "anna@gmail.com", error(503, "email_delivery_failed"), saying: undelivered)
        XCTAssertEqual(all.step, .code)
        XCTAssertEqual(all.problem, .said(undelivered, canRetry: true))
        XCTAssertFalse(all.canRetry, "没有码可以重交")
        XCTAssertEqual(all.line(secondsLeft: all.secondsLeft(at: start + 61)), .resend, "马上可以再点")
        let reason = EmailSignUp.Problem.said(undelivered, canRetry: true)
        func check(_ name: String, at seconds: Double) {
            XCTAssertEqual(all.shown, reason, name)
            XCTAssertEqual(all.line(secondsLeft: all.secondsLeft(at: start + seconds)), .resend, name)
        }
        check("刚没发出去", at: 61)
        XCTAssertEqual(all.enter("1"), .typed)
        XCTAssertEqual(all.enter("12"), .typed)
        XCTAssertEqual(all.code, "12", "还能接着打")
        check("打字", at: 61)
        refuse(&all, 1)
        XCTAssertEqual(all.problem, .wrong, "格子照样红")
        check("填了旧的", at: 62)
        _ = all.enter("")
        _ = all.enter("123456")
        XCTAssertNotNil(all.submit())
        XCTAssertEqual(all.shown, reason, "正在登录")
        _ = all.refused(URLError(.notConnectedToInternet), saying: "")
        XCTAssertEqual(all.shown, .offline)
        XCTAssertFalse(all.canRetry, "作废的再交一次没用")
        XCTAssertEqual(all.line(secondsLeft: 0), .resend)
        _ = all.enter("7")
        check("没网以后再打字", at: 62)

        XCTAssertEqual(all.resend(at: start + 62), "anna@gmail.com")
        XCTAssertEqual(all.shown, reason, "正在再发，还没发成功")
        XCTAssertNil(all.problem)
        all.notSent(to: "anna@gmail.com", error(503, "email_delivery_failed"), saying: undelivered)
        XCTAssertEqual(all.problem, reason, "又没成")
        check("又没成", at: 63)

        // 正在再发时退回去，再点「发送验证码」又回到这一屏。
        XCTAssertEqual(all.resend(at: start + 64), "anna@gmail.com")
        XCTAssertTrue(all.back())
        XCTAssertNil(all.shown, "填邮箱那屏不提")
        XCTAssertEqual(all.send(at: start + 65), .turn)
        XCTAssertEqual(all.shown, reason)

        all.sent(to: "anna@gmail.com", resendAfter: 60, at: start + 66)
        XCTAssertNil(all.shown, "真的发成功了")
        XCTAssertEqual(all.tries, 0)
        XCTAssertEqual(all.line(secondsLeft: all.secondsLeft(at: start + 66)), .wait(60))
        _ = all.enter("654321")
        _ = all.submit()
        _ = all.refused(URLError(.notConnectedToInternet), saying: "")
        XCTAssertTrue(all.canRetry, "新的那个照旧能重试")
    }

    /// 重新发送还没回话，旧的已经交上去了：不打断，登不进去再说没发出去。
    func testNotDeliveredWhileSigningIn() {
        var all = filling()
        XCTAssertNotNil(all.resend(at: start + 60))
        _ = all.enter("123456")
        XCTAssertNotNil(all.submit())
        all.notSent(to: "anna@gmail.com", error(503, "email_delivery_failed"), saying: undelivered)
        XCTAssertTrue(all.isBusy)
        XCTAssertEqual(all.refused(error(400, "invalid_email_code"), saying: ""), .wrong)
        XCTAssertEqual(all.shown, .said(undelivered, canRetry: true))
        XCTAssertEqual(all.line(secondsLeft: all.secondsLeft(at: start + 61)), .resend)
    }

    /// 只认 email_delivery_failed：别的 503、太频繁时，旧的那个还能用，照旧一打字就收。
    func testOnlyDeliveryFailureDropsTheCode() {
        let cases: [(CloudAPIError, EmailSignUp.Problem)] = [
            (error(503, "service_unavailable"), .said(busy, canRetry: true)),
            (error(503, "email_sign_in_not_enabled"), .said(closed, canRetry: false)),
            (error(429, "rate_limited"), .said("x", canRetry: true)),
        ]
        for (failure, reason) in cases {
            var all = filling()
            XCTAssertNotNil(all.resend(at: start + 60))
            all.notSent(to: "anna@gmail.com", failure, saying: "x")
            XCTAssertEqual(all.shown, reason, failure.code)
            _ = all.enter("1")
            XCTAssertNil(all.shown, failure.code)
        }
    }

    /// 发到手了，正在填验证码；这个码能用 `seconds` 秒。
    private func timed(_ code: String = "", for seconds: Int? = 600) -> EmailSignUp {
        var all = EmailSignUp()
        all.type(email: "anna@gmail.com")
        XCTAssertEqual(all.send(at: start), .ask("anna@gmail.com"))
        all.sent(to: "anna@gmail.com", resendAfter: 60, lastsFor: seconds, at: start)
        if !code.isEmpty { _ = all.enter(code) }
        return all
    }

    /// 码过了 10 分钟才填：服务器和填错回的是同一个，手机按发到手的时间分开说；重新发一个就能接着填、接着交。
    func testExpiredCode() {
        var all = timed("123456")
        let late = start + 601
        XCTAssertNotNil(all.submit())
        XCTAssertEqual(all.refused(error(400, "invalid_email_code"), saying: "", at: late), .wrong)
        XCTAssertEqual(all.step, .code)
        XCTAssertEqual(all.problem, .wrong)
        XCTAssertEqual(all.shown, .expired)
        _ = all.enter("1")
        XCTAssertEqual(all.shown, .expired, "一打字也不能又说「已发到」")
        _ = all.enter("")
        XCTAssertFalse(all.canRetry, "过期的码再交一次没用")
        XCTAssertEqual(all.line(secondsLeft: all.secondsLeft(at: late)), .resend)
        XCTAssertEqual(all.resend(at: late), "anna@gmail.com")
        XCTAssertEqual(all.code, "")
        all.sent(to: "anna@gmail.com", resendAfter: 60, lastsFor: 600, at: late + 1)
        XCTAssertNil(all.shown)
        XCTAssertEqual(all.enter("654321"), .filled(from: 0))
        XCTAssertEqual(all.submit(), EmailSignUp.Ask(email: "anna@gmail.com", code: "654321", password: nil))
        XCTAssertEqual(all.refused(error(400, "invalid_email_code"), saying: "", at: late + 30), .wrong)
        XCTAssertEqual(all.shown, .wrong, "新的那个从头算")
    }

    /// 没到时间就是填错了；多久失效听服务器的，没说就不猜。
    func testExpiryFollowsTheServer() {
        let cases: [(Int?, Double, EmailSignUp.Problem)] = [
            (600, 599, .wrong), (600, 600, .expired), (300, 299, .wrong), (300, 301, .expired), (nil, 9_999, .wrong), (0, 9_999, .wrong),
        ]
        for (lasts, at, shown) in cases {
            var all = timed("123456", for: lasts)
            XCTAssertNotNil(all.submit())
            _ = all.refused(error(400, "invalid_email_code"), saying: "", at: start + at)
            XCTAssertEqual(all.shown, shown, "能用 \(lasts ?? -1) 秒，第 \(at) 秒")
        }
    }

    /// 先前判错过的，过了时间也一样：这时换哪个码都没用。
    func testWrongThenExpired() {
        var all = timed("111111")
        XCTAssertNotNil(all.submit())
        _ = all.refused(error(400, "invalid_email_code"), saying: "", at: start + 30)
        XCTAssertEqual(all.shown, .wrong)
        for code in ["111111", "123456"] {
            _ = all.enter("")
            _ = all.enter(code)
            XCTAssertNotNil(all.submit())
            _ = all.refused(error(400, "invalid_email_code"), saying: "", at: start + 700)
            XCTAssertEqual(all.shown, .expired, code)
        }
    }

    /// 重新发送等不到结果：服务器可能已经换了新的，手机不知道新的什么时候失效，不说「已失效」。明确没发的，旧的时间照算。
    func testExpiryAfterAnUnclearResend() {
        func check(_ failure: Error?, _ shown: EmailSignUp.Problem) {
            var all = timed()
            XCTAssertNotNil(all.resend(at: start + 590))
            if let failure { all.notSent(to: "anna@gmail.com", failure, saying: "x") }
            _ = all.enter("123456")
            XCTAssertNotNil(all.submit())
            _ = all.refused(error(400, "invalid_email_code"), saying: "", at: start + 620)
            XCTAssertEqual(all.shown, shown, "\(String(describing: failure))")
        }
        check(nil, .wrong)
        check(URLError(.timedOut), .wrong)
        check(URLError(.networkConnectionLost), .wrong)
        check(error(500, "internal_error"), .wrong)
        check(error(429, "rate_limited"), .expired)
        check(URLError(.notConnectedToInternet), .expired)
    }

    /// 点了「重新发送」就退回去改邮箱：晚到的那次结果不把人带走，也不算到新邮箱头上。
    func testLateResendDoesNotMoveAnyone() {
        var all = filling()
        refuse(&all, 5)
        XCTAssertNotNil(all.resend(at: start + 60))
        XCTAssertTrue(all.back())
        var stays = all
        stays.sent(to: "anna@gmail.com", resendAfter: 60, at: start + 61)
        XCTAssertEqual(stays.step, .email)
        XCTAssertEqual(stays.send(at: start + 70), .turn)
        XCTAssertFalse(stays.isSpent, "新的那个可以试")
        all.type(email: "bob@gmail.com")
        XCTAssertEqual(all.send(at: start + 62), .ask("bob@gmail.com"))
        var fails = all
        all.sent(to: "anna@gmail.com", resendAfter: 60, at: start + 63)
        XCTAssertTrue(all.isBusy)
        XCTAssertEqual(all.step, .email)
        all.sent(to: "bob@gmail.com", resendAfter: 60, at: start + 64)
        XCTAssertEqual(all.step, .code)
        XCTAssertEqual(all.sentTo, "bob@gmail.com")
        fails.notSent(to: "anna@gmail.com", URLError(.timedOut), saying: "")
        XCTAssertNil(fails.problem)
        XCTAssertTrue(fails.isBusy)
    }

    /// 点了「重新发送」，新的还没回话，先填了信箱里旧的那个：错了。新的发到以后格子要空出来，不然六格占着，一位也打不进去。
    func testLateResendAfterAWrongCodeLeavesRoom() {
        var all = filling()
        XCTAssertNotNil(all.resend(at: start + 60))
        XCTAssertEqual(all.enter("111111"), .filled(from: 0))
        XCTAssertNotNil(all.submit())
        XCTAssertEqual(all.refused(error(400, "invalid_email_code"), saying: ""), .wrong)
        XCTAssertEqual(all.shown, .wrong)
        var fails = all
        all.sent(to: "anna@gmail.com", resendAfter: 60, at: start + 65)
        XCTAssertNil(all.shown)
        XCTAssertEqual(all.code, "")
        for (index, digit) in "481926".enumerated() {
            XCTAssertEqual(all.enter(all.code + String(digit)), .typed, "第 \(index + 1) 位")
        }
        XCTAssertEqual(all.code, "481926")
        XCTAssertEqual(all.submit()?.code, "481926")

        // 没发出去：错过的那个不再叫人「重试」，留着「重新发送」。
        fails.notSent(to: "anna@gmail.com", URLError(.timedOut), saying: late)
        XCTAssertEqual(fails.shown, .said(late, canRetry: true))
        XCTAssertEqual(fails.code, "")
        XCTAssertFalse(fails.canRetry, "服务器说过不对，再交一次也一样")
        XCTAssertEqual(fails.line(secondsLeft: fails.secondsLeft(at: start + 66)), .resend)
    }

    /// 填的那个没交上去，「重试」还在，这时重新发送的结果到了：填的可能就是新的，留着，「重试」也留着。
    func testLateResendKeepsTheCodeThatNeverWent() {
        var all = filling()
        XCTAssertNotNil(all.resend(at: start + 60))
        _ = all.enter("481926")
        XCTAssertNotNil(all.submit())
        _ = all.refused(URLError(.notConnectedToInternet), saying: "")
        XCTAssertTrue(all.canRetry)
        all.sent(to: "anna@gmail.com", resendAfter: 60, at: start + 65)
        XCTAssertEqual(all.code, "481926")
        XCTAssertTrue(all.canRetry, "不然六格占着，没有键可以交")
        XCTAssertEqual(all.submit()?.code, "481926")

        // 刚填满、还没交出去的，只填了几位的，都不动。
        for code in ["481926", "48"] {
            var typing = filling()
            XCTAssertNotNil(typing.resend(at: start + 60))
            _ = typing.enter(code)
            typing.sent(to: "anna@gmail.com", resendAfter: 60, at: start + 65)
            XCTAssertEqual(typing.code, code)
            XCTAssertNil(typing.shown)
        }
    }

    /// 重新发送还没回话就换了邮箱，新邮箱的先到：前一个邮箱的结果作废，不能让新邮箱的「重新发送」一直点不动。
    func testResendWorksAfterChangingTheEmail() {
        let results: [Error?] = [nil, URLError(.timedOut)]
        for result in results {
            var all = filling()
            XCTAssertNotNil(all.resend(at: start + 60))
            XCTAssertTrue(all.back())
            all.type(email: "bob@gmail.com")
            XCTAssertEqual(all.send(at: start + 62), .ask("bob@gmail.com"))
            all.sent(to: "bob@gmail.com", resendAfter: 60, lastsFor: 600, at: start + 63)
            if let result {
                all.notSent(to: "anna@gmail.com", result, saying: late)
            } else {
                all.sent(to: "anna@gmail.com", resendAfter: 60, at: start + 70)
            }
            XCTAssertEqual(all.sentTo, "bob@gmail.com")
            XCTAssertNil(all.shown)
            XCTAssertFalse(all.isResending)
            XCTAssertEqual(all.line(secondsLeft: all.secondsLeft(at: start + 124)), .resend)
            XCTAssertEqual(all.resend(at: start + 124), "bob@gmail.com", "点得动")
        }
    }

    /// 倒数按钟点算：走开再回来，少掉的是真的过去的时间。手机时间往回拨也不会超过 60。
    func testCountdown() {
        let all = filling()
        XCTAssertEqual(all.secondsLeft(at: start), 60)
        XCTAssertEqual(all.secondsLeft(at: start + 0.4), 60)
        XCTAssertEqual(all.secondsLeft(at: start + 1), 59)
        XCTAssertEqual(all.secondsLeft(at: start + 59.5), 1)
        XCTAssertEqual(all.secondsLeft(at: start + 600), 0)
        XCTAssertEqual(all.secondsLeft(at: start - 600), 60)
    }

    /// 没网：六位留着，「重试」把同一个再交一次；改动就从头填，删只删一位。
    func testRetryAfterOffline() {
        var all = filling("123456")
        XCTAssertNotNil(all.submit())
        XCTAssertEqual(all.refused(URLError(.networkConnectionLost), saying: ""), .other)
        XCTAssertEqual(all.problem, .offline)
        XCTAssertEqual(all.tries, 0, "没网不算错")
        XCTAssertTrue(all.canRetry)
        XCTAssertEqual(all.line(secondsLeft: 30), .nothing)
        var typed = all, erased = all
        XCTAssertEqual(all.submit()?.code, "123456")
        XCTAssertEqual(typed.enter("1234567"), .typed)
        XCTAssertEqual(typed.code, "7")
        XCTAssertEqual(erased.enter("12345"), .erased)
        XCTAssertEqual(erased.code, "12345")
        XCTAssertNil(erased.problem)
    }

    func testDisabledAccountCannotRetry() {
        var all = filling("123456")
        _ = all.submit()
        XCTAssertEqual(all.refused(error(403, "account_disabled"), saying: "停用"), .other)
        XCTAssertEqual(all.problem, .said("停用", canRetry: false))
        XCTAssertFalse(all.canRetry)
    }

    // MARK: 这几屏自己的说法（2027-01-01 Ralph 定）

    private let busy = "服务暂时不可用，请稍后重试", closed = "邮箱注册暂未开放，请使用 Apple 账户登录"

    /// 哪个码说哪一句，英文码一个都不露出来。`keeps`：同一个验证码能不能点「重试」再交。
    func testWordsForEachCode() {
        let cases: [(Int, String, String, Bool)] = [
            (500, "internal_error", busy, true),
            (502, "http_502", busy, true),
            (503, "http_503", busy, true),
            (504, "http_504", busy, true),
            (503, "email_sign_in_not_enabled", closed, false),
            (400, "invalid_request", "输入信息有误，请检查后重新提交", false),
            (409, "conflict", "操作未完成，请重试", true),
        ]
        for (status, code, words, keeps) in cases {
            let failure = error(status, code)
            var all = filling("123456")
            _ = all.submit()
            XCTAssertEqual(all.refused(failure, saying: failure.userMessage), .other, code)
            XCTAssertEqual(all.shown, .said(words, canRetry: keeps), code)
            XCTAssertEqual(all.canRetry, keeps, code)
            XCTAssertEqual(all.tries, 0, code)

            var proof = proving()
            _ = proof.submit(password: "pw")
            XCTAssertEqual(proof.refused(failure, saying: failure.userMessage), .other, code)
            XCTAssertEqual(proof.step, .proof, code)
            XCTAssertEqual(proof.shown, .said(words, canRetry: keeps), code)
        }
        // 发验证码那一步。
        for (status, code, words, keeps) in cases where status >= 500 {
            let failure = error(status, code)
            var all = EmailSignUp()
            all.type(email: "anna@gmail.com")
            _ = all.send(at: start)
            all.notSent(to: "anna@gmail.com", failure, saying: failure.userMessage)
            XCTAssertEqual(all.shown, .said(words, canRetry: keeps), code)
            XCTAssertEqual(all.step, .email, code)
        }
    }

    /// 已经有的那几句不变，用密码登录那一屏也不变；别处用的 `userMessage` 一个字不动。
    func testOtherWordsStay() {
        for (status, code) in [(429, "rate_limited"), (403, "account_disabled"), (503, "email_delivery_failed")] {
            let failure = error(status, code)
            var all = filling("123456")
            _ = all.submit()
            _ = all.refused(failure, saying: failure.userMessage)
            XCTAssertEqual(all.shown, .said(failure.userMessage, canRetry: status != 403), code)
        }
        XCTAssertEqual(error(500, "internal_error").userMessage, "服务暂时不可用（internal_error）")
        var all = EmailSignUp()
        all.type(email: "anna@gmail.com")
        all.openPassword()
        _ = all.signIn(password: "pw")
        _ = all.refused(error(500, "internal_error"), saying: "原来的")
        XCTAssertEqual(all.shown, .said("原来的", canRetry: true))
    }

    /// 日志里写什么：只有状态和错误码。
    func testTraceHasTheCode() {
        XCTAssertEqual(EmailSignUp.trace(error(503, "email_sign_in_not_enabled")), "503 email_sign_in_not_enabled")
        XCTAssertEqual(EmailSignUp.trace(URLError(.timedOut)), "URLError -1001")
        XCTAssertEqual(EmailSignUp.trace(CancellationError()), "CancellationError")
    }

    // MARK: 交成功了、回应丢在路上

    /// 交一次 `code`，等到的是 `failure`。
    private func submit(_ all: inout EmailSignUp, _ code: String, _ failure: Error) {
        if all.code != code {
            _ = all.enter("")
            _ = all.enter(code)
        }
        XCTAssertNotNil(all.submit())
        _ = all.refused(failure, saying: "x")
    }

    private var invalid: CloudAPIError { error(400, "invalid_email_code") }

    /// 结果不明以后点「重试」，服务器说这个码不行：多半是上次已经用掉了。说「已失效」，收起「重试」，只能重新发送。
    func testLostAnswerThenInvalid() {
        let unclear: [Error] = [URLError(.networkConnectionLost), URLError(.timedOut), error(500, "internal_error"), error(502, "http_502")]
        for lost in unclear {
            var all = filling()
            submit(&all, "123456", lost)
            XCTAssertTrue(all.canRetry, "\(lost)：还可以重试")
            XCTAssertNotNil(all.submit())
            XCTAssertEqual(all.refused(invalid, saying: ""), .wrong)
            XCTAssertEqual(all.shown, .expired, "\(lost)")
            XCTAssertEqual(all.problem, .wrong, "格子照样红")
            XCTAssertFalse(all.canRetry)
            XCTAssertEqual(all.line(secondsLeft: all.secondsLeft(at: start + 20)), .wait(40), "照旧数到能重新发送")
            XCTAssertEqual(all.line(secondsLeft: 0), .resend)
            // 一打字也不能又说「已发到」。
            _ = all.enter("1")
            XCTAssertEqual(all.shown, .expired)
            XCTAssertTrue(all.back())
            XCTAssertNil(all.shown, "填邮箱那屏不提")
            XCTAssertEqual(all.send(at: start + 30), .turn)
            XCTAssertEqual(all.shown, .expired)
            // 重新发到手了才收，新的从头算。
            XCTAssertNotNil(all.resend(at: start + 60))
            XCTAssertEqual(all.shown, .expired, "还没发成功")
            all.sent(to: "anna@gmail.com", resendAfter: 60, at: start + 61)
            XCTAssertNil(all.shown)
            submit(&all, "123456", invalid)
            XCTAssertEqual(all.shown, .wrong, "新的那个没有结果不明过")
        }
    }

    /// 补密码那屏也一样：退回填验证码那屏，说的是「已失效」。
    func testLostAnswerWhileProving() {
        var all = proving()
        _ = all.submit(password: "pw")
        _ = all.refused(URLError(.timedOut), saying: late)
        XCTAssertNotNil(all.submit(password: "pw"))
        XCTAssertEqual(all.refused(invalid, saying: ""), .wrong)
        XCTAssertEqual(all.step, .code)
        XCTAssertEqual(all.shown, .expired)
    }

    /// 这几种都还是「验证码错误」：直接被判错；根本没发出去；太频繁；没开放；换了一个码；早就被判错过的那个。
    func testClearlyWrongStaysWrong() {
        var plain = filling()
        submit(&plain, "111111", invalid)
        XCTAssertEqual(plain.shown, .wrong)

        let known: [Error] = [URLError(.notConnectedToInternet), URLError(.cannotFindHost), URLError(.cannotConnectToHost), URLError(.dnsLookupFailed),
                              error(429, "rate_limited"), error(503, "email_sign_in_not_enabled")]
        for reason in known {
            var all = filling()
            submit(&all, "111111", reason)
            submit(&all, "111111", invalid)
            XCTAssertEqual(all.shown, .wrong, "\(reason)：上一次没有交到")
        }

        var other = filling()
        submit(&other, "123456", URLError(.timedOut))
        submit(&other, "111111", invalid)
        XCTAssertEqual(other.shown, .wrong, "不是同一个码")

        var old = filling()
        submit(&old, "111111", invalid)
        submit(&old, "111111", URLError(.timedOut))
        submit(&old, "111111", invalid)
        XCTAssertEqual(old.shown, .wrong, "早就判错过")
    }

    /// 结果不明的那次其实没用掉验证码：后来服务器认了这个码，就不再算不明。
    func testLostAnswerThenAccepted() {
        var all = filling()
        submit(&all, "123456", URLError(.timedOut))
        XCTAssertNotNil(all.submit())
        XCTAssertEqual(all.refused(error(409, "password_required"), saying: ""), .needsPassword)
        XCTAssertNil(all.shown)
        _ = all.submit(password: "pw")
        XCTAssertEqual(all.refused(error(401, "invalid_credentials"), saying: ""), .wrong)
        XCTAssertEqual(all.shown, .wrong, "密码不对照旧")
        XCTAssertEqual(all.step, .proof)
    }

    /// 说了「已失效」以后换一个码，服务器明确说不对：那一句是「验证码错误」。
    func testAnotherCodeAfterExpired() {
        var all = filling()
        submit(&all, "123456", URLError(.timedOut))
        submit(&all, "123456", invalid)
        XCTAssertEqual(all.shown, .expired)
        submit(&all, "111111", invalid)
        XCTAssertEqual(all.shown, .wrong)
    }

    /// 信没发出去那次更要紧：旧的肯定作废了，还是说「发送失败」。
    func testUndeliveredWinsOverExpired() {
        var all = filling()
        submit(&all, "123456", URLError(.timedOut))
        XCTAssertNotNil(all.resend(at: start + 60))
        all.notSent(to: "anna@gmail.com", error(503, "email_delivery_failed"), saying: undelivered)
        submit(&all, "123456", invalid)
        XCTAssertEqual(all.shown, .said(undelivered, canRetry: true))
    }

    // MARK: 补一次密码

    private func proving() -> EmailSignUp {
        var all = filling("123456")
        _ = all.submit()
        XCTAssertEqual(all.refused(error(409, "password_required"), saying: ""), .needsPassword)
        return all
    }

    func testProof() {
        var all = proving()
        XCTAssertEqual(all.step, .proof)
        XCTAssertNil(all.problem)
        XCTAssertEqual(all.tries, 0, "要补密码不算错")
        XCTAssertNil(all.submit(password: ""))
        XCTAssertEqual(all.submit(password: "pw"), EmailSignUp.Ask(email: "anna@gmail.com", code: "123456", password: "pw"), "同一个验证码一起交")
        XCTAssertEqual(all.refused(error(401, "invalid_credentials"), saying: ""), .wrong)
        XCTAssertEqual(all.step, .proof)
        XCTAssertEqual(all.problem, .wrong)
        XCTAssertEqual(all.tries, 1)
        all.touch()
        XCTAssertNil(all.problem)
        XCTAssertTrue(all.back())
        XCTAssertEqual(all.step, .email)
    }

    /// 密码错也算进那 5 次，满了退回填验证码那一屏。
    func testFiveWrongPasswords() {
        var all = proving()
        for number in 1...5 {
            XCTAssertNotNil(all.submit(password: "pw"))
            XCTAssertEqual(all.refused(error(401, "invalid_credentials"), saying: ""), .wrong)
            XCTAssertEqual(all.step, number < 5 ? .proof : .code)
        }
        XCTAssertTrue(all.isSpent)
        XCTAssertEqual(all.problem, .wrong)
        XCTAssertEqual(all.code, "")
    }

    func testCodeExpiresWhileProving() {
        var all = proving()
        _ = all.submit(password: "pw")
        XCTAssertEqual(all.refused(error(400, "invalid_email_code"), saying: ""), .wrong)
        XCTAssertEqual(all.step, .code)
        XCTAssertEqual(all.problem, .wrong)
        XCTAssertEqual(all.code, "")
        XCTAssertEqual(all.shown, .wrong, "不知道几点失效，不猜")
    }

    /// 补密码补到过了时间：退回填验证码那屏，说「已失效」。
    func testCodeRunsOutWhileProving() {
        var all = timed("123456")
        XCTAssertNotNil(all.submit())
        XCTAssertEqual(all.refused(error(409, "password_required"), saying: "", at: start + 20), .needsPassword)
        XCTAssertNotNil(all.submit(password: "pw"))
        XCTAssertEqual(all.refused(error(400, "invalid_email_code"), saying: "", at: start + 601), .wrong)
        XCTAssertEqual(all.step, .code)
        XCTAssertEqual(all.code, "")
        XCTAssertEqual(all.shown, .expired)
        XCTAssertFalse(all.canRetry)
    }

    // MARK: 别的

    func testDecliningTheSwitch() {
        var all = filling("123456")
        _ = all.submit()
        all.declined()
        XCTAssertEqual(all.step, .email)
        XCTAssertEqual(all.email, "anna@gmail.com")
        XCTAssertEqual(all.send(at: start + 5), .ask("anna@gmail.com"), "那个验证码已经用掉了，要重新发")
    }

    func testPasswordPage() {
        var all = EmailSignUp()
        all.type(email: "anna@gmail.com")
        all.openPassword()
        XCTAssertEqual(all.step, .password)
        XCTAssertNil(all.signIn(password: ""))
        XCTAssertEqual(all.signIn(password: "pw"), "anna@gmail.com")
        XCTAssertEqual(all.refused(error(401, "invalid_credentials"), saying: "账户或密码不对"), .wrong)
        XCTAssertEqual(all.problem, .said("账户或密码不对", canRetry: false))
        XCTAssertEqual(all.tries, 0)
        all.type(email: "anna")
        XCTAssertNil(all.problem)
        XCTAssertEqual(all.signIn(password: "pw"), "anna", "用户名也行")
        XCTAssertEqual(all.refused(URLError(.timedOut), saying: late), .other)
        XCTAssertEqual(all.problem, .said(late, canRetry: true), "超时不说成没网")
        XCTAssertEqual(all.signIn(password: "pw"), "anna")
        XCTAssertEqual(all.refused(URLError(.notConnectedToInternet), saying: "x"), .other)
        XCTAssertEqual(all.problem, .offline)
        XCTAssertTrue(all.back())
        XCTAssertEqual(all.step, .email)
        XCTAssertEqual(all.email, "anna")
    }

    /// 并着的时候正好拼成一个框；分开以后是小样里的那六格。
    func testCells() {
        for index in 0..<6 {
            let joined = CodeCells.frame(index, in: 370, isJoined: true), apart = CodeCells.frame(index, in: 370, isJoined: false)
            XCTAssertEqual(joined.x, 61.667 * Double(index), accuracy: 0.01)
            XCTAssertEqual(joined.width, 61.667, accuracy: 0.01)
            XCTAssertEqual(joined.height, 52)
            XCTAssertEqual(16 + apart.x, [16, 79.2, 142.3, 205.5, 268.6, 331.8][index], accuracy: 0.1)
            XCTAssertEqual(apart.width, 54.2, accuracy: 0.01)
            XCTAssertEqual(apart.height, 60)
        }
        XCTAssertEqual(16 + CodeCells.center(4, in: 370), 295.74, accuracy: 0.1)
        for width in [343.0, 408.0] {
            let last = CodeCells.frame(5, in: width, isJoined: false)
            XCTAssertEqual(last.x + last.width, width, accuracy: 0.001)
        }
    }

    func testGlowSweeps() {
        for index in 0..<6 {
            let own = Double(index) * 0.09
            XCTAssertEqual(CodeCells.glow(index, at: own + 0.275), 1, accuracy: 0.001)
            XCTAssertEqual(CodeCells.glow(index, at: own + 0.7), 0.4, accuracy: 0.001)
            XCTAssertEqual(CodeCells.glow(index, at: own + 1.375), 1, accuracy: 0.001)
        }
        XCTAssertEqual(CodeCells.glow(5, at: 0.1), 1, "还没轮到的是亮的")
    }
}

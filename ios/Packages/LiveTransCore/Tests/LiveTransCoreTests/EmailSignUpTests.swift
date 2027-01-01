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
        for failure in [error(503, "service_unavailable"), error(503, "email_sign_in_not_enabled"), error(429, "rate_limited")] {
            var all = filling()
            XCTAssertNotNil(all.resend(at: start + 60))
            all.notSent(to: "anna@gmail.com", failure, saying: "x")
            XCTAssertEqual(all.shown, .said("x", canRetry: true))
            _ = all.enter("1")
            XCTAssertNil(all.shown, failure.code)
        }
    }

    /// 码过了 10 分钟才填：服务器和填错回的是同一个，说「不对，或者已经过期」；重新发一个就能接着填、接着交。
    func testExpiredCode() {
        var all = filling("123456")
        let late = start + 601
        XCTAssertNotNil(all.submit())
        XCTAssertEqual(all.refused(error(400, "invalid_email_code"), saying: ""), .wrong)
        XCTAssertEqual(all.step, .code)
        XCTAssertEqual(all.problem, .wrong)
        XCTAssertFalse(all.canRetry, "过期的码再交一次没用")
        XCTAssertEqual(all.line(secondsLeft: all.secondsLeft(at: late)), .resend)
        XCTAssertEqual(all.resend(at: late), "anna@gmail.com")
        XCTAssertEqual(all.code, "")
        all.sent(to: "anna@gmail.com", resendAfter: 60, at: late + 1)
        XCTAssertEqual(all.enter("654321"), .filled(from: 0))
        XCTAssertEqual(all.submit(), EmailSignUp.Ask(email: "anna@gmail.com", code: "654321", password: nil))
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

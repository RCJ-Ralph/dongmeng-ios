import XCTest
@testable import LiveTransCore

/// 后端的每个错误码最后显示成哪一种状态。改后端的错误码时，这里和 docs/handoff/STATUS-BACKEND-CONTRACT.md 一起改。
final class ServiceMessageTests: XCTestCase {
    private func agent(_ code: String, _ message: String) throws -> CapsuleNotice {
        switch try AgentProtocol.parse(#"{"type":"error","code":"\#(code)","message":"\#(message)"}"#) {
        case .error(let code, let message): return .failure(AgentProtocol.errorText(code: code, message: message))
        case .sessionTerminated(let reason): return .failure(reason.userMessage)
        default: throw AgentProtocolError("不是错误")
        }
    }

    func testCloudCodes() {
        let cases: [(Int, String, String, CapsuleNotice.Tone)] = [
            (401, "unauthorized", "登录已过期", .danger),
            (401, "session_expired", "登录已过期", .danger),
            (401, "not_logged_in", "登录已过期", .danger),
            (401, "sign_in_changed", "登录已过期", .danger),
            (403, "account_disabled", "账户已停用", .danger),
            (403, "no_entitlement", "套餐已到期", .danger),
            (403, "quota_exhausted", "用量已用完", .danger),
            (429, "rate_limited", "操作过于频繁", .warning),
            (503, "email_delivery_failed", "验证码发送失败", .warning),
            (500, "internal_error", "翻译服务暂不可用", .warning),
            (502, "http_502", "翻译服务暂不可用", .warning),
        ]
        for (status, code, text, tone) in cases {
            let notice = CapsuleNotice.failure(CloudAPIError(statusCode: status, code: code).userMessage)
            XCTAssertEqual(notice.text, text, code)
            XCTAssertEqual(notice.tone, tone, code)
        }
    }

    /// 路上换了人登录：多数地方不显示，真要显示也不带英文码，用已有的那句。
    func testSignInChangedHasNoCode() {
        XCTAssertEqual(CloudAPIError.signInChanged.userMessage, "登录已过期，请重新登录")
    }

    /// 邮箱验证码那几屏直接写这一句，不带英文码（2027-01-01 Ralph 定）。
    func testEmailCodeNotDelivered() {
        XCTAssertEqual(CloudAPIError(statusCode: 503, code: "email_delivery_failed").userMessage, "验证码发送失败，请重试")
    }

    func testAgentCodes() throws {
        let cases: [(String, String, String)] = [
            ("TRANSLATION_SESSION_REPLACED", "x", "已转至其他设备"),
            ("TRANSLATION_SESSION_ENDED", "x", "翻译会话已结束"),
            ("QUOTA_EXHAUSTED", "x", "用量已用完"),
            ("ACCOUNT_DISABLED", "x", "账户已停用"),
            ("QWEN_CONNECT_FAILED", "translation service is unavailable", "翻译服务启动失败"),
            ("VOLCENGINE_CONNECT_FAILED", "translation service is unavailable", "翻译服务启动失败"),
            ("VOLCENGINE_SESSION_FAILED", "translation session failed", "翻译服务暂不可用"),
            ("InternalError", "Qwen translation service error", "翻译服务暂不可用"),
            ("TRANSLATION_AUTH_UNAVAILABLE", "x", "翻译服务暂不可用"),
            ("TRANSLATION_AUTH_INVALID", "translation session authorization failed", "发生未知错误"),
            ("TRANSLATION_PROTOCOL_ERROR", "translation service returned invalid PCM", "发生未知错误"),
            ("AUDIO_QUEUE_OVERFLOW", "audio queue is full", "发生未知错误"),
            ("INVALID_START", "invalid start request", "发生未知错误"),
        ]
        for (code, message, text) in cases {
            let notice = try agent(code, message)
            XCTAssertEqual(notice.text, text, code)
            if notice.tone == .warning {
                XCTAssertTrue(notice.explanation?.contains("错误代码：\(code)") == true, code)
            }
        }
    }

    /// 服务端的英文说明一句都不该直接出现在胶囊上。
    func testEnglishFromTheServerIsNeverShown() throws {
        let notice = try agent("SOMETHING_NEW", "an unexpected thing happened")
        XCTAssertEqual(notice.text, "发生未知错误")
        XCTAssertEqual(notice.explanation, "请重试\n错误代码：SOMETHING_NEW")
        XCTAssertEqual(CapsuleNotice.failure(AgentProtocol.errorText(code: "UNKNOWN", message: "翻译服务错误。")).text, "发生未知错误")
    }

    func testQuotaUsesTheLimitThatRunsOutFirst() {
        XCTAssertEqual(AccountQuota(creditsTotal: 300, creditsUsed: 240).usedPercent, 80)
        XCTAssertEqual(AccountQuota(creditsTotal: 300, creditsUsed: 30, weeklySecondsTotal: 3_600, weeklySecondsUsed: 3_300).usedPercent, 91)
        // 没真的用完就不说用完。
        XCTAssertEqual(AccountQuota(creditsTotal: 1_000, creditsUsed: 999).usedPercent, 99)
        XCTAssertEqual(AccountQuota(creditsTotal: 1_000, creditsUsed: 1_200).usedPercent, 100)
        XCTAssertNil(AccountQuota(plan: "max", creditsTotal: 0, creditsUsed: 50).usedPercent)
        XCTAssertNil(AccountQuota().usedPercent)
    }

    func testPlanEndingOnlyOnTheLastDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Australia/Brisbane"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 19)))
        func ending(_ hours: Double, kind: String = "package", active: Bool = true) -> PlanEnding? {
            PlanEnding(.init(kind: kind, expiresAt: now.addingTimeInterval(hours * 3_600), active: active), at: now)
        }
        XCTAssertNil(ending(24.1))
        XCTAssertNil(ending(-1))
        XCTAssertNil(ending(2, active: false))
        XCTAssertNil(PlanEnding(.init(active: true), at: now))
        let tonight = try XCTUnwrap(ending(2.5, kind: "trial"))
        XCTAssertEqual(tonight.notice(at: now, calendar: calendar)?.text, "试用即将到期")
        XCTAssertEqual(tonight.notice(at: now, calendar: calendar)?.explanation, "今天 21:30 到期。")
        XCTAssertNil(tonight.notice(at: now.addingTimeInterval(3 * 3_600), calendar: calendar))
        let tomorrow = try XCTUnwrap(ending(14)?.notice(at: now, calendar: calendar))
        XCTAssertEqual(tomorrow.text, "套餐即将到期")
        XCTAssertEqual(tomorrow.explanation, "明天 09:00 到期。")
        XCTAssertEqual(tomorrow.tone, .warning)
    }

    func testExpiredPlanStaysOpenAndExplains() {
        let notice = CapsuleNotice.failure(CloudAPIError(statusCode: 403, code: "no_entitlement").userMessage)
        XCTAssertEqual(notice.icon, .planEnded)
        XCTAssertEqual(notice.action, .showUsage)
        XCTAssertEqual(notice.explanation, "续订后可以继续翻译")
        XCTAssertFalse(notice.collapses)
        XCTAssertEqual(CapsuleNotice.cloudFull.action, .openArchive)
        XCTAssertEqual(CapsuleNotice.cloudFull.tone, .warning)
    }
}

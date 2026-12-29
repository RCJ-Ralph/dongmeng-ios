import XCTest
@testable import LiveTransCore

final class CapsuleNoticeTests: XCTestCase {
    func testWarningsKeepTheConversationAndExplain() {
        let cases: [(String, String, CapsuleNotice.Icon, String?)] = [
            ("网络不可用", "网络连接已断开", .wifiOff, nil),
            ("翻译连接超时，请重新说一次", "翻译响应超时", .clock, "请重新说一次"),
            ("翻译服务启动失败\nQWEN_SESSION_REJECTED", "翻译服务启动失败", .power, "错误代码：QWEN_SESSION_REJECTED"),
            ("服务暂时不可用（internal_error）", "翻译服务暂不可用", .cloudOff, "错误代码：internal_error"),
            ("尝试太频繁，请稍后再试", "操作过于频繁", .hourglass, "请稍后再试"),
            ("出错了，请重试", "发生未知错误", .alert, "请重试"),
        ]
        for (message, text, icon, explanation) in cases {
            let notice = CapsuleNotice.failure(message)
            XCTAssertEqual(notice.text, text)
            XCTAssertEqual(notice.icon, icon, message)
            XCTAssertEqual(notice.tone, .warning, message)
            XCTAssertEqual(notice.action, .dismiss, message)
            XCTAssertEqual(notice.explanation, explanation, message)
        }
    }

    func testInterruptionsSayWhatTheKeyDoes() {
        let cases: [(String, String, CapsuleNotice.Action, String)] = [
            ("麦克风权限已关闭", "麦克风权限已关闭", .openSettings, "去设置"),
            ("已在另一台设备开始翻译", "已转至其他设备", .restart, "在此继续"),
            ("翻译已结束", "翻译会话已结束", .restart, "重新开始"),
            ("登录已过期，请重新登录", "登录已过期", .login, "重新登录"),
            ("账户或密码不对", "登录已过期", .login, "重新登录"),
            ("这个账户已停用", "账户已停用", .dismiss, "知道了"),
        ]
        for (message, text, action, title) in cases {
            let notice = CapsuleNotice.failure(message)
            XCTAssertEqual(notice.text, text)
            XCTAssertEqual(notice.tone, .danger, message)
            XCTAssertEqual(notice.action, action, message)
            XCTAssertEqual(notice.actionTitle, title, message)
        }
        XCTAssertTrue(CapsuleNotice.failure("这个账户已停用").staysAfterDismiss)
    }

    func testUnknownServerTextIsShownAsIs() {
        let notice = CapsuleNotice.failure("服务器维护中")
        XCTAssertEqual(notice.text, "服务器维护中")
        XCTAssertEqual(notice.icon, .alert)
    }

    func testUsageAppearsLateAndTurnsRedAtNinety() {
        XCTAssertNil(CapsuleNotice.usage(percent: 79))
        XCTAssertEqual(CapsuleNotice.usage(percent: 80)?.tone, .warning)
        XCTAssertEqual(CapsuleNotice.usage(percent: 89)?.text, "剩余用量不多")
        XCTAssertEqual(CapsuleNotice.usage(percent: 90)?.tone, .danger)
        XCTAssertEqual(CapsuleNotice.usage(percent: 90)?.text, "用量即将用完")
        XCTAssertEqual(CapsuleNotice.usage(percent: 130)?.icon, .usage(100))
        XCTAssertEqual(CapsuleNotice.usage(percent: 100)?.collapses, false)
        XCTAssertEqual(CapsuleNotice.failure("当前账户没有可用时长").text, "用量已用完")
        // 查到用量来的和翻译失败来的，说明是同一句；没用完的照旧没有。
        XCTAssertEqual(CapsuleNotice.usage(percent: 100)?.explanation, "当前账户没有可用时长")
        XCTAssertEqual(CapsuleNotice.usage(percent: 100)?.explanation, CapsuleNotice.failure("当前账户没有可用时长").explanation)
        XCTAssertNil(CapsuleNotice.usage(percent: 80)?.explanation)
        XCTAssertNil(CapsuleNotice.usage(percent: 90)?.explanation)
    }
}

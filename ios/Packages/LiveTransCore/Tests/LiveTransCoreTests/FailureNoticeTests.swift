import XCTest
@testable import LiveTransCore

final class FailureNoticeTests: XCTestCase {
    func testStartupErrorPutsTheCodeInTheExplanation() {
        let text = AgentProtocol.errorText(code: "QWEN_SESSION_REJECTED", message: "translation service is unavailable")
        let notice = FailureNotice(message: text)
        XCTAssertEqual(notice.title, "翻译服务启动失败")
        XCTAssertEqual(notice.code, "QWEN_SESSION_REJECTED")
        XCTAssertEqual(notice.explanation, "错误代码：QWEN_SESSION_REJECTED")
    }

    func testCodeInBrackets() {
        let notice = FailureNotice(message: "服务暂时不可用（http_502）")
        XCTAssertEqual(notice.title, "服务暂时不可用")
        XCTAssertEqual(notice.code, "http_502")
    }

    func testAdviceAfterTheComma() {
        let notice = FailureNotice(message: "登录已过期，请重新登录")
        XCTAssertEqual(notice.title, "登录已过期")
        XCTAssertEqual(notice.explanation, "请重新登录")
        XCTAssertNil(notice.code)
    }

    func testPlainMessagesStayWhole() {
        for message in ["网络不可用", "麦克风权限已关闭", "说明（不是代码）", "invalid start message"] {
            let notice = FailureNotice(message: message)
            XCTAssertEqual(notice.title, message)
            XCTAssertNil(notice.explanation)
        }
    }
}

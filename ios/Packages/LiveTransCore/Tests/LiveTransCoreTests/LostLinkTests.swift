import XCTest
@testable import LiveTransCore

/// 信号差时连接断掉，系统报的不一定是 URLError：也要认成没网，不能写「发生未知错误」。
final class LostLinkTests: XCTestCase {
    func testASocketThatDiedIsALostLink() {
        for code in [ECONNABORTED, ENOTCONN, ECONNRESET, ETIMEDOUT, ENETDOWN, ENETUNREACH, EHOSTUNREACH, EPIPE] {
            XCTAssertTrue(LostLink.isCause(of: NSError(domain: NSPOSIXErrorDomain, code: Int(code))), "\(code)")
        }
    }

    func testURLErrorsStillCount() {
        for code: URLError.Code in [.notConnectedToInternet, .timedOut, .networkConnectionLost] {
            XCTAssertTrue(LostLink.isCause(of: URLError(code)))
        }
    }

    /// 手机没空间、话筒打不开、服务器拒绝：不是网的事，照旧。
    func testOtherErrorsAreNotTheNetwork() {
        XCTAssertFalse(LostLink.isCause(of: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))))
        XCTAssertFalse(LostLink.isCause(of: NSError(domain: NSOSStatusErrorDomain, code: Int(ENOTCONN))))
        XCTAssertFalse(LostLink.isCause(of: CloudAPIError(statusCode: 500, code: "internal")))
        XCTAssertFalse(LostLink.isCause(of: CancellationError()))
    }
}

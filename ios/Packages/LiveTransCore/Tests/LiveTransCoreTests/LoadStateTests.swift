import XCTest
@testable import LiveTransCore

final class LoadStateTests: XCTestCase {
    private let offline = URLError(.notConnectedToInternet)

    func testRefreshFailureKeepsWhatIsShown() {
        let shown = LoadState.loaded(["iPhone"])
        XCTAssertEqual(shown.afterFailure(offline, message: "网络不可用"), shown)
        XCTAssertEqual(shown.afterFailure(CloudAPIError(statusCode: 500, code: "internal"), message: "服务暂时不可用"), shown)
    }

    func testFirstLoadFailureShowsTheReason() {
        XCTAssertEqual(LoadState<[String]>.loading.afterFailure(offline, message: "网络不可用"), .failed("网络不可用"))
        XCTAssertEqual(LoadState<[String]>.failed("旧的").afterFailure(offline, message: "网络不可用"), .failed("网络不可用"))
    }

    func testExpiredLoginReplacesWhatIsShown() {
        let shown = LoadState.loaded(["iPhone"])
        XCTAssertEqual(shown.afterFailure(CloudAPIError(statusCode: 401, code: "session_expired"), message: "登录已过期"),
                       .failed("登录已过期"))
    }
}

import XCTest
@testable import LiveTransCore

/// 时间和手机差 `ahead` 秒的假服务器：授权从它的「现在」起能用 5 分钟。
private final class SkewedServer: HTTPTransport, @unchecked Sendable {
    private let ahead: TimeInterval
    private let wait: TimeInterval
    private let tellsTime: Bool

    init(ahead: TimeInterval, wait: TimeInterval = 0, tellsTime: Bool = true) {
        self.ahead = ahead
        self.wait = wait
        self.tellsTime = tellsTime
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        let now = Date().addingTimeInterval(ahead)
        let fraction = ISO8601DateFormatter()
        fraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let until = fraction.string(from: now.addingTimeInterval(300))
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = TimeZone(identifier: "GMT")
        clock.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let headers = tellsTime ? ["Date": clock.string(from: now)] : [:]
        if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        let body = #"{"session_id":"s","user_id":"u","install_id":"i","token":"t","expires_at":"\#(until)"}"#
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: headers)!)
    }
}

/// 授权到几点，是服务器的时间。手机时间不准时，要按还剩多久算，不能直接拿手机的时间去比。
final class ServerClockTests: XCTestCase {
    private func ask(_ server: SkewedServer) async throws -> TranslationSessionGrant {
        let tokens = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        return try await CloudAPIClient(baseURL: URL(string: "https://api.example.com")!, tokens: tokens, transport: server)
            .createTranslationSession(installId: "i", sourceLanguage: "zh", targetLanguage: "en")
    }

    /// 手机慢 3 分钟：照样在 5 分钟到之前换；服务器到点断开，认得出是到期，不当成「翻译已结束」。
    func testASlowPhoneStillRenewsBeforeTheServerCloses() async throws {
        let grant = try await ask(SkewedServer(ahead: 180))
        let now = Date()
        let wait = try XCTUnwrap(grant.renewalDelay(at: now))
        XCTAssertLessThanOrEqual(wait, 256)
        XCTAssertGreaterThanOrEqual(wait, 250)
        XCTAssertTrue(grant.hasExpired(at: now.addingTimeInterval(300)))
        XCTAssertFalse(grant.hasExpired(at: now.addingTimeInterval(240)))
        // 只剩 40 秒的不再拿去开下一句。
        XCTAssertFalse(grant.canStartNextTurn(at: now.addingTimeInterval(260)))
    }

    /// 手机快 6 分钟：刚拿到的授权不能当成过期的，下一句接着用。
    func testAFastPhoneKeepsUsingAFreshGrant() async throws {
        let grant = try await ask(SkewedServer(ahead: -360))
        let now = Date()
        XCTAssertTrue(grant.canStartNextTurn(at: now))
        // 刚开始就被结束，是在别处退出的，不是到期。
        XCTAssertFalse(grant.hasExpired(at: now))
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(grant.renewalDelay(at: now)), 250)
        XCTAssertTrue(grant.hasExpired(at: now.addingTimeInterval(300)))
    }

    /// 手机时间是准的：服务器说几点就是几点，网慢也一样。
    func testAnAccuratePhoneTakesTheServerAtItsWord() async throws {
        for wait in [0, 0.7] {
            let before = Date()
            let grant = try await ask(SkewedServer(ahead: 0, wait: wait))
            let until = try XCTUnwrap(grant.expiresAt)
            XCTAssertGreaterThanOrEqual(until.timeIntervalSince(before), 300 + wait - 0.01)
            XCTAssertLessThanOrEqual(until.timeIntervalSince(Date()), 300 - wait + 0.01)
        }
    }

    /// 回答里没有服务器的时间：照原来的，直接用 `expires_at`。
    func testWithoutTheServerTimeNothingChanges() async throws {
        let grant = try await ask(SkewedServer(ahead: 180, tellsTime: false))
        XCTAssertEqual(try XCTUnwrap(grant.expiresAt).timeIntervalSinceNow, 480, accuracy: 5)
    }
}

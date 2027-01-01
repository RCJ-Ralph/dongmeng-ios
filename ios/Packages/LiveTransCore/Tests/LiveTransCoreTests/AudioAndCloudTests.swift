import XCTest
@testable import LiveTransCore

final class PCMPacketizerTests: XCTestCase {
    func testEmitsFixedPacketsAndKeepsRemainder() {
        var packetizer = PCMPacketizer()
        XCTAssertTrue(packetizer.append(Array(repeating: 1, count: 1_000)).isEmpty)
        let packets = packetizer.append(Array(repeating: 2, count: 2_000))
        XCTAssertEqual(packets.count, 2)
        XCTAssertTrue(packets.allSatisfy { $0.count == AudioFormat.bytesPerPacket })
        let tail = packetizer.flush()
        XCTAssertEqual(tail?.count, AudioFormat.bytesPerPacket)
        XCTAssertNil(packetizer.flush())
    }

    func testLittleEndianRoundTrip() {
        let samples: [Int16] = [0, 1, -1, .max, .min, 258]
        let data = PCMPacketizer.encode(samples)
        XCTAssertEqual(Array(data.prefix(4)), [0x00, 0x00, 0x01, 0x00])
        XCTAssertEqual(PCMPacketizer.decode(data), samples)
    }
}

final class EndpointTests: XCTestCase {
    func testSocketURLFollowsScheme() {
        XCTAssertEqual(Endpoints.translationSocketURL(for: URL(string: "https://example.com")!).absoluteString, "wss://example.com/ws/translate")
        XCTAssertEqual(Endpoints.translationSocketURL(for: URL(string: "http://10.0.0.2:8080/x?y=1")!).absoluteString, "ws://10.0.0.2:8080/ws/translate")
    }

    func testSocketRequestIncludesOriginAndSessionSubprotocols() {
        let base = URL(string: "https://api.example.com:443/api?trace=1")!
        let client = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore())
        let request = client.translationSocketRequest(token: "test-token")

        XCTAssertEqual(request.url?.absoluteString, "wss://api.example.com:443/ws/translate")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), "https://api.example.com")
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Sec-WebSocket-Protocol"),
            "translation.v1, translation.jwt.test-token"
        )
        XCTAssertEqual(request.timeoutInterval, 15)
    }

    func testSocketOriginKeepsNonDefaultPort() {
        let base = URL(string: "http://10.0.0.2:8080/api")!
        let client = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore())
        let request = client.translationSocketRequest(token: "test-token")

        XCTAssertEqual(request.url?.absoluteString, "ws://10.0.0.2:8080/ws/translate")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), "http://10.0.0.2:8080")
    }
}

private final class FakeTransport: HTTPTransport, @unchecked Sendable {
    var responses: [(Int, String)]
    var requests: [URLRequest] = []
    init(_ responses: [(Int, String)]) { self.responses = responses }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let (status, body) = responses.removeFirst()
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

/// 一直没网。
private final class OfflineTransport: HTTPTransport, @unchecked Sendable {
    private(set) var paths: [String] = []
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        paths.append(request.url?.lastPathComponent ?? "")
        throw URLError(.notConnectedToInternet)
    }
}

/// 旧令牌一律 401；换令牌要等一会儿，`refresh` 决定换的结果。
private final class RefreshTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private let refresh: Result<(Int, String), URLError>
    var refreshes: Int { lock.withLock { count } }

    init(refresh: Result<(Int, String), URLError>) { self.refresh = refresh }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        func reply(_ status: Int, _ body: String) -> (Data, HTTPURLResponse) {
            (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        if request.url!.path.hasSuffix("auth/refresh") {
            lock.withLock { count += 1 }
            // 被取消时这里会抛错，等于请求断在半路。
            try await Task.sleep(for: .milliseconds(80))
            let (status, body) = try refresh.get()
            return reply(status, body)
        }
        guard request.value(forHTTPHeaderField: "Authorization") == "Bearer a2" else { return reply(401, "{}") }
        return reply(200, #"{"plan":"free"}"#)
    }
}

final class CloudAPIClientTests: XCTestCase {
    private func expiredClient(_ refresh: Result<(Int, String), URLError>) -> (CloudAPIClient, RefreshTransport, InMemoryTokenStore) {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = RefreshTransport(refresh: refresh)
        return (CloudAPIClient(baseURL: base, tokens: store, transport: transport), transport, store)
    }

    func testReadsTheAccountFromTheToken() {
        func tokens(_ payload: String) -> AuthTokens {
            let body = Data(payload.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            return AuthTokens(accessToken: "h.\(body).s", refreshToken: "r")
        }
        for role in ["user", "users", "admin?>"] {
            XCTAssertEqual(tokens(#"{"role":"\#(role)","sub":"0E8F-aa"}"#).userID, "0e8f-aa")
        }
        XCTAssertNil(tokens(#"{"role":"user"}"#).userID)
        XCTAssertNil(tokens(#"{"sub":""}"#).userID)
        XCTAssertNil(AuthTokens(accessToken: "a", refreshToken: "r").userID)
    }

    /// 同一个 refresh token 用两次，服务器会把整组令牌作废。
    func testConcurrentRequestsRefreshOnce() async throws {
        let (client, transport, store) = expiredClient(.success((200, #"{"access_token":"a2","refresh_token":"r2"}"#)))
        async let first = client.currentSubscription()
        async let second = client.currentSubscription()
        async let third = client.currentSubscription()
        _ = try await (first, second, third)
        XCTAssertEqual(transport.refreshes, 1)
        XCTAssertEqual(store.read(), AuthTokens(accessToken: "a2", refreshToken: "r2"))
    }

    func testCancelledRequestStillKeepsTheNewTokens() async throws {
        let (client, _, store) = expiredClient(.success((200, #"{"access_token":"a2","refresh_token":"r2"}"#)))
        let request = Task { try await client.currentSubscription() }
        try await Task.sleep(for: .milliseconds(30))
        request.cancel()
        _ = await request.result
        XCTAssertEqual(store.read(), AuthTokens(accessToken: "a2", refreshToken: "r2"))
    }

    func testNetworkFailureWhileRefreshingKeepsTheLogin() async {
        for refresh: Result<(Int, String), URLError> in [.failure(URLError(.timedOut)), .success((503, "{}")), .success((429, "{}"))] {
            let (client, _, store) = expiredClient(refresh)
            do {
                _ = try await client.currentSubscription()
                XCTFail("应该报错")
            } catch {
                XCTAssertNotEqual((error as? CloudAPIError)?.code, "session_expired")
            }
            XCTAssertEqual(store.read(), AuthTokens(accessToken: "a", refreshToken: "r"))
        }
    }

    func testLogoutWhileRefreshingDoesNotLogBackIn() async throws {
        let (client, _, store) = expiredClient(.success((200, #"{"access_token":"a2","refresh_token":"r2"}"#)))
        let request = Task { try await client.currentSubscription() }
        try await Task.sleep(for: .milliseconds(30))
        await client.clearTokens()
        _ = await request.result
        XCTAssertNil(store.read())
    }

    let base = URL(string: "https://api.example.com")!

    /// 发往 Cloud 的请求（登录、查询、换令牌、换完再试）和连 Agent 的，都说自己是哪个 App、哪个版本。
    func testEveryRequestSaysWhichAppSentIt() async throws {
        let agent = AppAgent.value(version: "0.1.0", commit: "ba9a8ec", system: "26.1")
        XCTAssertEqual(agent, "LiveTrans/0.1.0+ba9a8ec (iOS 26.1)")
        let tokens = #"{"access_token":"a1","refresh_token":"r1"}"#
        let transport = FakeTransport([(200, tokens), (401, #"{"error":"unauthorized"}"#), (200, tokens), (200, #"{"devices":[]}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(), transport: transport,
                                    device: DeviceReport(installId: "i1", platform: "ios", model: "iPhone 16 Pro"), userAgent: agent)
        try await client.login(identifier: "jason", password: "pw")
        _ = try await client.devices()
        XCTAssertEqual(transport.requests.compactMap { $0.url?.lastPathComponent }, ["login", "devices", "refresh", "devices"])
        for request in transport.requests + [client.translationSocketRequest(token: "test-token")] {
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), agent, request.url?.path ?? "")
        }
    }

    /// 后端认的样子：字母、数字和 . + _ -，最长 32 个字符；短号拿不到就只写版本。
    func testAppAgentKeepsToWhatTheBackendReads() {
        func name(_ version: String?, _ commit: String?, _ system: String = "26.1") -> String {
            AppAgent.value(version: version, commit: commit, system: system)
        }
        for missing in [nil, "", "$(LT_COMMIT)", "ba9", "ba9a8ec dirty"] as [String?] {
            XCTAssertEqual(name("0.1.0", missing), "LiveTrans/0.1.0 (iOS 26.1)", missing ?? "nil")
        }
        XCTAssertEqual(name("0.1.0", "ba9a8ec", "17.0.1"), "LiveTrans/0.1.0+ba9a8ec (iOS 17.0.1)")
        XCTAssertEqual(name(nil, "ba9a8ec"), "LiveTrans/0+ba9a8ec (iOS 26.1)")
        XCTAssertEqual(name("-1.0 测试\n", nil), "LiveTrans/1.0 (iOS 26.1)")
        XCTAssertEqual(name(String(repeating: "1", count: 40), "ba9a8ec"), "LiveTrans/\(String(repeating: "1", count: 32)) (iOS 26.1)")
        XCTAssertEqual(name(String(repeating: "1", count: 24), "ba9a8ec"), "LiveTrans/\(String(repeating: "1", count: 24))+ba9a8ec (iOS 26.1)")
        XCTAssertEqual(name(String(repeating: "1", count: 25), "ba9a8ec"), "LiveTrans/\(String(repeating: "1", count: 25)) (iOS 26.1)")
    }

    func testLoginStoresTokens() async throws {
        let store = InMemoryTokenStore()
        let transport = FakeTransport([(200, #"{"access_token":"a1","refresh_token":"r1"}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        try await client.login(identifier: "jason", password: "pw")
        XCTAssertEqual(store.read(), AuthTokens(accessToken: "a1", refreshToken: "r1"))
        XCTAssertEqual(transport.requests.first?.timeoutInterval, 20, "登录页不让人等一分钟")
        XCTAssertEqual(transport.requests.first?.url?.path, "/api/v1/auth/login")
        let body = try XCTUnwrap(transport.requests.first?.httpBody)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: body) as? [String: String], ["identifier": "jason", "password": "pw"])
    }

    /// 换账户登录要先问：问的时候令牌不能已经存下，不然 App 一关，再打开就当成同意了。
    func testFreshTokensAreNotKeptUntilAskedTo() async throws {
        let old = AuthTokens(accessToken: "old", refreshToken: "old-r"), store = InMemoryTokenStore(old)
        let transport = FakeTransport([(200, #"{"access_token":"a1","refresh_token":"r1"}"#),
                                       (200, #"{"access_token":"a2","refresh_token":"r2","created":true}"#),
                                       (200, #"{"id":"u2","username":"second"}"#), (204, "")])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let email = try await client.freshTokens(identifier: "second", password: "pw")
        XCTAssertEqual(email, AuthTokens(accessToken: "a1", refreshToken: "r1"))
        let apple = try await client.freshAppleTokens(identityToken: "jwt", rawNonce: "raw")
        XCTAssertEqual(apple.tokens, AuthTokens(accessToken: "a2", refreshToken: "r2"))
        XCTAssertTrue(apple.created)
        let user = try await client.me(as: apple.tokens)
        XCTAssertEqual(user.id, "u2")
        XCTAssertEqual(transport.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer a2", "问的是新的那个人")
        await client.revoke(apple.tokens)
        XCTAssertEqual(transport.requests.last?.url?.path, "/api/v1/auth/logout")
        XCTAssertEqual(store.read(), old, "本机存着的一直没动")
        await client.keep(email)
        XCTAssertEqual(store.read(), email)
    }

    /// 用邮箱验证码登录的两个接口（后端交接 A9）：发到哪、带什么；令牌先不存；不够的、不对的照服务器说的抛出来。
    func testEmailCodes() async throws {
        let store = InMemoryTokenStore(nil)
        let transport = FakeTransport([(202, #"{"expires_in":600,"resend_after":60}"#), (409, #"{"error":"password_required"}"#),
                                       (200, #"{"access_token":"a1","refresh_token":"r1","created":true}"#), (400, #"{"error":"invalid_email_code"}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        func sent(_ index: Int) throws -> [String: String]? {
            try JSONSerialization.jsonObject(with: XCTUnwrap(transport.requests[index].httpBody)) as? [String: String]
        }
        let ticket = try await client.requestEmailCode(to: "anna@example.com")
        XCTAssertEqual(ticket, EmailCodeTicket(expiresIn: 600, resendAfter: 60))
        XCTAssertEqual(transport.requests[0].url?.path, "/api/v1/auth/email-codes")
        XCTAssertEqual(try sent(0), ["email": "anna@example.com"])
        do {
            _ = try await client.freshTokens(email: "anna@example.com", code: "123456")
            XCTFail("要补密码")
        } catch let error as CloudAPIError { XCTAssertEqual(error.code, "password_required") }
        XCTAssertEqual(transport.requests[1].url?.path, "/api/v1/auth/email-codes/confirm")
        XCTAssertEqual(try sent(1), ["email": "anna@example.com", "code": "123456"], "没有密码就不带这一项")
        let fresh = try await client.freshTokens(email: "anna@example.com", code: "123456", password: "pw")
        XCTAssertEqual(try sent(2), ["email": "anna@example.com", "code": "123456", "password": "pw"])
        XCTAssertEqual(fresh.tokens, AuthTokens(accessToken: "a1", refreshToken: "r1"))
        XCTAssertTrue(fresh.created)
        XCTAssertNil(store.read(), "换账户要先问，先不存")
        do {
            _ = try await client.freshTokens(email: "anna@example.com", code: "000000")
            XCTFail("不对")
        } catch let error as CloudAPIError { XCTAssertEqual(error.code, "invalid_email_code") }
        for request in transport.requests {
            XCTAssertEqual(request.timeoutInterval, 20)
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(request.url?.query, "邮箱、验证码不进网址")
        }
    }

    func testCreatesSessionAndDecodesGrant() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([(201, #"{"session_id":"s","user_id":"u","install_id":"i","token":"t","expires_at":"x"}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let grant = try await client.createTranslationSession(installId: "i")
        XCTAssertEqual(grant, TranslationSessionGrant(sessionId: "s", userId: "u", installId: "i", token: "t"))
        XCTAssertEqual(transport.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer a")
        let body = try XCTUnwrap(transport.requests.first?.httpBody)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: body) as? [String: String], ["install_id": "i"])
    }

    func testClosingASessionRetriesUntilTheServerAnswers() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        // 第一次服务器出错；第二次说用量已经收过，照样结束会话。
        let transport = FakeTransport([(503, "{}"), (409, #"{"error":"conflict"}"#), (204, "")])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        await client.closeSession("s", audioSeconds: 60, characters: 5, retryAfter: [0.01])
        XCTAssertEqual(transport.requests.compactMap { $0.url?.lastPathComponent }, ["usage-records", "usage-records", "end"])
        XCTAssertTrue(transport.responses.isEmpty)
    }

    /// 退出登录：本机马上清掉；访问令牌过期了就换一次再退，换来的不写回本机。
    func testLogoutForgetsFirstThenTellsTheServer() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([(401, "{}"), (200, #"{"access_token":"a2","refresh_token":"r2"}"#), (204, "")])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let forgotten = await client.forgetTokens()
        let old = try XCTUnwrap(forgotten)
        XCTAssertNil(store.read(), "不等服务器")
        // 这时换了一个人登录，不能受影响。
        store.write(AuthTokens(accessToken: "b", refreshToken: "rb"))
        await client.revoke(old)
        XCTAssertEqual(transport.requests.compactMap { $0.url?.lastPathComponent }, ["logout", "refresh", "logout"])
        XCTAssertEqual(transport.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer a2")
        XCTAssertEqual(store.read()?.refreshToken, "rb")
    }

    /// 退出时还在翻译：先用旧令牌结掉会话，再让它作废。过期了只换一次，换来的不写回本机。
    func testLogoutSettlesOpenSessionsWithTheOldTokenFirst() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([(401, "{}"), (200, #"{"access_token":"a2","refresh_token":"r2"}"#), (204, ""), (204, ""),
                                       (404, "{}"), (204, "")])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let forgotten = await client.forgetTokens()
        let old = try XCTUnwrap(forgotten)
        // 第二个没翻译过，只结束；它已经结过了，也不影响退出。
        await client.revoke(old, settling: [SessionSettlement(sessionId: "s", audioSeconds: 60, characters: 5),
                                            SessionSettlement(sessionId: "t")])
        XCTAssertEqual(transport.requests.compactMap { $0.url?.path.replacingOccurrences(of: "/api/v1/", with: "") },
                       ["usage-records", "auth/refresh", "usage-records", "translation-sessions/s/end",
                        "translation-sessions/t/end", "auth/logout"])
        XCTAssertEqual(transport.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer a")
        XCTAssertEqual(transport.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer a2")
        let body = try XCTUnwrap(transport.requests.last?.httpBody)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: body) as? [String: String], ["refresh_token": "r2"])
        XCTAssertNil(store.read(), "旧令牌不能回来")
    }

    /// 删完就退出登录：没推上去的删除和改名用旧令牌送完，才让它作废。不行的那一条拿掉，别的照送；老服务器不认项目，也不连累前面的。
    func testLogoutSendsWaitingDeletionsWithTheOldToken() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([(200, #"{"cursors":[1]}"#), (409, #"{"error":"conflict","operation_id":"o2"}"#),
                                       (200, #"{"cursors":[2]}"#), (400, #"{"error":"invalid_request"}"#), (204, "")])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let forgotten = await client.forgetTokens()
        let old = try XCTUnwrap(forgotten)
        await client.revoke(old, history: [.deleteSession(sessionId: "gone", operationId: "o1"),
                                           .patchTitle(sessionId: "elsewhere", title: "一", operationId: "o2"),
                                           .patchTitle(sessionId: "kept", title: "二", operationId: "o3"),
                                           .deleteProject("p", operationId: "o4")])
        XCTAssertEqual(transport.requests.compactMap { $0.url?.path.replacingOccurrences(of: "/api/v1/", with: "") },
                       ["history/sync/push", "history/sync/push", "history/sync/push", "history/sync/push", "auth/logout"])
        let sent = try transport.requests.dropLast().map { request -> [String] in
            let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
            let operations = body?["operations"] as? [[String: Any]] ?? []
            return operations.compactMap { $0["operation_id"] as? String }
        }
        XCTAssertEqual(sent, [["o1"], ["o2", "o3"], ["o3"], ["o4"]])
        XCTAssertEqual(transport.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer a")
        XCTAssertNil(store.read(), "旧令牌不能回来")
    }

    /// 没网就退出：送一次不行就算了，不一样一样地等。
    func testLogoutGivesUpOnDeletionsWhenOffline() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = OfflineTransport()
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let forgotten = await client.forgetTokens()
        let old = try XCTUnwrap(forgotten)
        await client.revoke(old, history: [.deleteSession(sessionId: "gone"), .patchTitle(sessionId: "kept", title: "二")])
        XCTAssertEqual(transport.paths, ["push", "logout"])
    }

    func testClosingAnUnusedSessionReportsNoUsage() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([(204, "")])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        await client.closeSession("s")
        XCTAssertEqual(transport.requests.first?.url?.path, "/api/v1/translation-sessions/s/end")
        XCTAssertEqual(transport.requests.count, 1)
    }

    func testSessionSendsTheLanguagePairOnlyWhenBothAreKnown() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let grant = #"{"session_id":"s","user_id":"u","install_id":"i","token":"t"}"#
        let transport = FakeTransport([(201, grant), (201, grant)])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        _ = try await client.createTranslationSession(installId: "i", sourceLanguage: "zh", targetLanguage: "fil")
        _ = try await client.createTranslationSession(installId: "i", sourceLanguage: "zh", targetLanguage: nil)
        let bodies = try transport.requests.map { try JSONSerialization.jsonObject(with: XCTUnwrap($0.httpBody)) as? [String: String] }
        XCTAssertEqual(bodies, [["install_id": "i", "source_language": "zh", "target_language": "fil"], ["install_id": "i"]])
    }

    func testNextTurnRequiresEnoughTimeToConnectBeforeExpiry() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([
            (201, #"{"session_id":"s","user_id":"u","install_id":"i","token":"t","expires_at":"2026-12-22T01:00:00Z"}"#),
            (201, #"{"session_id":"s2","user_id":"u","install_id":"i","token":"t2"}"#)
        ])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let grant = try await client.createTranslationSession(installId: "i")
        let expiry = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-22T01:00:00Z"))
        XCTAssertTrue(grant.canStartNextTurn(at: expiry.addingTimeInterval(-60)))
        XCTAssertFalse(grant.canStartNextTurn(at: expiry.addingTimeInterval(-45)))
        XCTAssertFalse(grant.canStartNextTurn(at: expiry))
        let legacy = try await client.createTranslationSession(installId: "i")
        XCTAssertFalse(legacy.canStartNextTurn(at: expiry.addingTimeInterval(-60)))
        // 到期可以续上；没到期就被结束，是在别处退出的。
        XCTAssertTrue(grant.hasExpired(at: expiry.addingTimeInterval(1)))
        XCTAssertFalse(grant.hasExpired(at: expiry.addingTimeInterval(-60)))
        XCTAssertFalse(legacy.hasExpired(at: expiry.addingTimeInterval(1)))
    }

    /// 后端说连着时自动延长：不再每 5 分钟换一次，满 55 分钟再换。说不延长、或者没说：照旧在到期前 45 秒。
    func testRenewalFollowsWhetherTheServerExtendsTheSession() async throws {
        let expires = #""expires_at":"2026-12-22T01:00:00Z""#
        let transport = FakeTransport([
            (201, #"{"session_id":"s1","user_id":"u","install_id":"i","token":"t","extends_while_connected":true,\#(expires)}"#),
            (201, #"{"session_id":"s2","user_id":"u","install_id":"i","token":"t","extends_while_connected":false,\#(expires)}"#),
            (201, #"{"session_id":"s3","user_id":"u","install_id":"i","token":"t",\#(expires)}"#),
            (201, #"{"session_id":"s4","user_id":"u","install_id":"i","token":"t","extends_while_connected":null,\#(expires)}"#),
            (201, #"{"session_id":"s5","user_id":"u","install_id":"i","token":"t"}"#),
        ])
        let client = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r")), transport: transport)
        let expiry = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-22T01:00:00Z"))
        let start = expiry.addingTimeInterval(-300)
        let extended = try await client.createTranslationSession(installId: "i")
        XCTAssertTrue(extended.extendsWhileConnected)
        XCTAssertEqual(extended.renewalDelay(at: start), 3_300)
        // 连着的不管 expires_at；新开连接还要看它。
        XCTAssertEqual(extended.renewalDelay(at: expiry.addingTimeInterval(60)), 3_300)
        XCTAssertFalse(extended.canStartNextTurn(at: expiry))
        for _ in 0..<3 {
            let fixed = try await client.createTranslationSession(installId: "i")
            XCTAssertFalse(fixed.extendsWhileConnected)
            XCTAssertEqual(fixed.renewalDelay(at: start), 255)
            XCTAssertEqual(fixed.renewalDelay(at: expiry.addingTimeInterval(-60)), 120)
        }
        let legacy = try await client.createTranslationSession(installId: "i")
        XCTAssertFalse(legacy.extendsWhileConnected)
        XCTAssertNil(legacy.renewalDelay(at: start))
    }

    func testSessionRetriesWithoutLanguagesWhenLegacyServerRejectsThePair() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([
            (400, #"{"error":"invalid_request"}"#),
            (201, #"{"session_id":"s","user_id":"u","install_id":"i","token":"t"}"#),
            (201, #"{"session_id":"s2","user_id":"u","install_id":"i","token":"t2"}"#),
        ])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let grant = try await client.createTranslationSession(installId: "i", sourceLanguage: "zh", targetLanguage: "en")
        // 知道是旧版以后，第二次直接不带语言，不再多跑一趟。
        let second = try await client.createTranslationSession(installId: "i", sourceLanguage: "zh", targetLanguage: "en")

        XCTAssertEqual(grant.sessionId, "s")
        XCTAssertEqual(second.sessionId, "s2")
        let bodies = try transport.requests.map { try JSONSerialization.jsonObject(with: XCTUnwrap($0.httpBody)) as? [String: String] }
        XCTAssertEqual(bodies, [["install_id": "i", "source_language": "zh", "target_language": "en"], ["install_id": "i"], ["install_id": "i"]])
        XCTAssertEqual(transport.requests.last?.url?.path, "/api/v1/translation-sessions")
        XCTAssertEqual(transport.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer a")
    }

    func testSessionDoesNotRetryOtherErrorsOrAnInstallOnlyRequest() async throws {
        let cases: [(Int, String, String?)] = [
            (403, "no_entitlement", "en"), (400, "other", "en"),
            (503, "invalid_request", "en"), (400, "invalid_request", nil),
        ]
        for (status, code, target) in cases {
            let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
            let transport = FakeTransport([(status, #"{"error":"\#(code)"}"#), (500, "{}")])
            let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
            do {
                _ = try await client.createTranslationSession(installId: "i", sourceLanguage: "zh", targetLanguage: target)
                XCTFail("Expected the original session error")
            } catch let error as CloudAPIError {
                XCTAssertEqual(error, CloudAPIError(statusCode: status, code: code))
            }
            XCTAssertEqual(transport.requests.count, 1)
        }
    }

    func testRefreshesOnceAfter401() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "old", refreshToken: "r"))
        let transport = FakeTransport([
            (401, #"{"error":"unauthorized"}"#),
            (200, #"{"access_token":"new","refresh_token":"r2"}"#),
            (201, #"{"session_id":"s","user_id":"u","install_id":"i","token":"t"}"#),
        ])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        _ = try await client.createTranslationSession(installId: "i")
        XCTAssertEqual(store.read()?.accessToken, "new")
        XCTAssertEqual(transport.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer new")
    }

    func testDisabledAccountIsNotReportedAsAnExpiredLogin() async {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "old", refreshToken: "r"))
        let transport = FakeTransport([(401, "{}"), (403, #"{"error":"account_disabled"}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        do {
            _ = try await client.createTranslationSession(installId: "i")
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? CloudAPIError, CloudAPIError(statusCode: 403, code: "account_disabled"))
        }
        XCTAssertNotNil(store.read())
    }

    func testQuotaIsNilUntilTheServerHasIt() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([
            (404, "404 page not found"),
            (200, #"{"plan":"pro","period_end":"2027-01-01T00:00:00Z","credits_total":300,"credits_used":270}"#),
            (200, #"{"plan":"pro","seconds_total":18000,"seconds_used":7560,"credits_total":18000,"credits_used":7560}"#),
            (200, #"{"plan":"max","seconds_used":24759,"credits_used":24759}"#),
        ])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let missing = try await client.accountQuota()
        XCTAssertNil(missing)
        let quota = try await client.accountQuota()
        XCTAssertEqual(quota?.usedPercent, 90)
        XCTAssertNotNil(quota?.periodEnd)
        XCTAssertEqual(transport.requests.last?.url?.path, "/api/v1/account/quota")
        let seconds = try await client.accountQuota()
        XCTAssertEqual(seconds?.usage(at: PlanTable.builtIn.rate), .limited(used: 126, total: 300, percent: 42))
        let unlimited = try await client.accountQuota()
        XCTAssertEqual(unlimited?.usage(at: PlanTable.builtIn.rate), .unlimited(used: 412))
    }

    func testClearsTokensWhenRefreshFails() async {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "old", refreshToken: "r"))
        let transport = FakeTransport([(401, "{}"), (401, #"{"error":"invalid_refresh"}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        do {
            _ = try await client.createTranslationSession(installId: "i")
            XCTFail("expected error")
        } catch let error as CloudAPIError {
            XCTAssertTrue(error.requiresLogin)
        } catch { XCTFail("\(error)") }
        XCTAssertNil(store.read())
    }

    func testSignInWithAppleSendsRawNonceAndStoresTokens() async throws {
        let store = InMemoryTokenStore()
        let transport = FakeTransport([(200, #"{"access_token":"a","refresh_token":"r","token_type":"Bearer","expires_in":900,"created":true}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let created = try await client.signInWithApple(identityToken: "jwt", rawNonce: "raw")
        XCTAssertTrue(created)
        XCTAssertEqual(store.read(), AuthTokens(accessToken: "a", refreshToken: "r"))
        XCTAssertEqual(transport.requests.first?.url?.path, "/api/v1/auth/apple")
        XCTAssertNil(transport.requests.first?.value(forHTTPHeaderField: "Authorization"))
        let body = try XCTUnwrap(transport.requests.first?.httpBody)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: body) as? [String: String], ["identity_token": "jwt", "nonce": "raw"])
    }

    func testSubmitPurchasesDecodesSubscription() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([(200, #"{"subscription":{"plan":"max","product_id":"com.livetrans.max.yearly","expires_at":"2027-11-25T10:00:00Z","original_transaction_id":"1"},"applied":1,"skipped":2}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let result = try await client.submitPurchases(signedTransactions: ["jws1", "jws2"])
        XCTAssertEqual(result.subscription.plan, .max)
        XCTAssertEqual(result.subscription.productId, "com.livetrans.max.yearly")
        XCTAssertEqual(result.subscription.expiresAt, ISO8601DateFormatter().date(from: "2027-11-25T10:00:00Z"))
        XCTAssertEqual(result.applied, 1)
        XCTAssertEqual(result.skipped, 2)
        XCTAssertEqual(transport.requests.first?.url?.path, "/api/v1/purchases/apple")
        let body = try XCTUnwrap(transport.requests.first?.httpBody)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: body) as? [String: [String]], ["signed_transactions": ["jws1", "jws2"]])
    }

    func testCurrentSubscriptionFreeAndFractionalDates() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([(200, #"{"plan":"free"}"#), (200, #"{"plan":"pro","expires_at":"2026-12-25T00:00:00.123Z"}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let free = try await client.currentSubscription()
        XCTAssertEqual(free, .free)
        let pro = try await client.currentSubscription()
        XCTAssertEqual(pro.plan, .pro)
        XCTAssertNotNil(pro.expiresAt)
    }

    func testAppleNonceHashMatchesServerContract() {
        XCTAssertEqual(AppleNonce.sha256Hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let nonce = AppleNonce.random()
        XCTAssertEqual(nonce.raw.count, 32)
        XCTAssertNotEqual(nonce.raw, AppleNonce.random().raw)
        XCTAssertEqual(nonce.hashed, AppleNonce.sha256Hex(nonce.raw))
    }

    func testLanguagesIsPublicGetAndDecodes() async throws {
        // 已登录也不带令牌：语言清单是公开接口。
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = FakeTransport([(200, #"{"version":"3f2a9c01b7de","languages":[{"code":"zh"},{"code":"en"},{"code":"fr"},{"code":"vi"}]}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: store, transport: transport)
        let list = try await client.languages()
        XCTAssertEqual(list, SupportedLanguageList(version: "3f2a9c01b7de", codes: ["zh", "en", "fr", "vi"]))
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.url?.path, "/api/v1/languages")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.httpBody)
    }

    func testLanguagesAcceptsIntegerVersionAndWorksLoggedOut() async throws {
        let transport = FakeTransport([(200, #"{"version":7,"languages":[{"code":"zh"},{"code":"ja"}]}"#)])
        let client = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(), transport: transport)
        let list = try await client.languages()
        XCTAssertEqual(list.version, "7")
        XCTAssertEqual(list.codes, ["zh", "ja"])
    }

    func testLanguagesSurfacesHTTPFailure() async {
        let client = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(), transport: FakeTransport([(503, "")]))
        do {
            _ = try await client.languages()
            XCTFail("expected error")
        } catch let error as CloudAPIError {
            XCTAssertEqual(error.statusCode, 503)
        } catch { XCTFail("\(error)") }
    }

    func testLanguagesRejectsMalformedBody() async {
        let client = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(), transport: FakeTransport([(200, #"{"languages":["zh","en"]}"#)]))
        do {
            _ = try await client.languages()
            XCTFail("expected decoding error")
        } catch is DecodingError {
        } catch { XCTFail("\(error)") }
    }

    func testSurfacesServerErrorCode() async {
        let client = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(), transport: FakeTransport([(429, #"{"error":"rate_limited"}"#)]))
        do {
            try await client.login(identifier: "a", password: "b")
            XCTFail("expected error")
        } catch let error as CloudAPIError {
            XCTAssertEqual(error, CloudAPIError(statusCode: 429, code: "rate_limited"))
        } catch { XCTFail("\(error)") }
    }

    /// 太频繁时还要等几秒，写在回应的头里；写的不是数字就当没说。
    func testReadsHowLongToWait() async {
        for (sent, seconds) in [("42", 42), ("Wed, 21 Oct 2026 07:28:00 GMT", nil as Int?)] {
            let client = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(), transport: BusyTransport(wait: sent))
            do {
                _ = try await client.requestEmailCode(to: "anna@gmail.com")
                XCTFail("expected error")
            } catch let error as CloudAPIError {
                XCTAssertEqual(error, CloudAPIError(statusCode: 429, code: "rate_limited", retryAfter: seconds))
            } catch { XCTFail("\(error)") }
        }
    }
}

private struct BusyTransport: HTTPTransport {
    let wait: String

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        (Data(#"{"error":"rate_limited"}"#.utf8),
         HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": wait])!)
    }
}

import XCTest
@testable import LiveTransCore

private final class RecordingTransport: HTTPTransport, @unchecked Sendable {
    var responses: [(Int, String)]
    var requests: [URLRequest] = []
    init(_ responses: [(Int, String)]) { self.responses = responses }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let (status, body) = responses.removeFirst()
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

/// 字段名、路径、方法都对照 livetrans-backend 的 cloud-api（internal/http/business.go、history.go）。
final class AccountAPITests: XCTestCase {
    let base = URL(string: "https://api.example.com")!
    private func client(_ responses: [(Int, String)]) -> (CloudAPIClient, RecordingTransport, InMemoryTokenStore) {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = RecordingTransport(responses)
        return (CloudAPIClient(baseURL: base, tokens: store, transport: transport), transport, store)
    }

    func testDevicesDecodes() async throws {
        let (api, transport, _) = client([(200, #"{"devices":[{"id":"d1","install_id":"i1","last_seen_at":"2026-12-01T08:00:00.123Z","created_at":"2026-11-01T08:00:00Z"}]}"#)])
        let devices = try await api.devices()
        XCTAssertEqual(devices.map(\.installId), ["i1"])
        XCTAssertEqual(transport.requests.first?.url?.path, "/api/v1/users/me/devices")
        XCTAssertEqual(transport.requests.first?.httpMethod, "GET")
    }

    func testDevicesDecodeModelAndVirtual() async throws {
        let (api, _, _) = client([(200, #"{"devices":[{"id":"d1","install_id":"i1","platform":"ios","model":"iPhone 16 Pro","app_version":"1.0","virtual":"simulator","last_seen_at":"2026-12-01T08:00:00Z","created_at":"2026-11-01T08:00:00Z"}]}"#)])
        let device = try await api.devices().first
        XCTAssertEqual(device?.platform, "ios")
        XCTAssertEqual(device?.model, "iPhone 16 Pro")
        XCTAssertEqual(device?.virtual, "simulator")
    }

    /// 登录和换令牌带上设备请求头；没配设备信息时不带。
    func testLoginAndRefreshSendDeviceHeaders() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let tokens = #"{"access_token":"a2","refresh_token":"r2"}"#
        let transport = RecordingTransport([(200, tokens), (401, #"{"error":"unauthorized"}"#), (200, tokens), (200, #"{"devices":[]}"#)])
        let device = DeviceReport(installId: "i1", platform: "ios", model: "iPhone 16 Pro", appVersion: "1.0", virtual: "simulator")
        let api = CloudAPIClient(baseURL: base, tokens: store, transport: transport, device: device)
        try await api.login(identifier: "ralph", password: "pw")
        _ = try await api.devices()
        let login = transport.requests[0], refresh = transport.requests[2]
        XCTAssertEqual(refresh.url?.path, "/api/v1/auth/refresh")
        for request in [login, refresh] {
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-LiveTrans-Install-ID"), "i1")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-LiveTrans-Device-Model"), "iPhone 16 Pro")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-LiveTrans-Virtual"), "simulator")
        }
        XCTAssertNil(transport.requests[3].value(forHTTPHeaderField: "X-LiveTrans-Install-ID"))

        let (plain, plainTransport, _) = client([(200, tokens)])
        try await plain.login(identifier: "ralph", password: "pw")
        XCTAssertNil(plainTransport.requests[0].value(forHTTPHeaderField: "X-LiveTrans-Install-ID"))
    }

    func testSignOutDevices() async throws {
        let store = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        let transport = RecordingTransport([(204, ""), (204, "")])
        let api = CloudAPIClient(baseURL: base, tokens: store, transport: transport,
                                 device: DeviceReport(installId: "i1", platform: "ios", model: "iPhone"))
        try await api.signOutDevice(id: "d2")
        try await api.signOutOtherDevices()
        XCTAssertEqual(transport.requests[0].httpMethod, "DELETE")
        XCTAssertEqual(transport.requests[0].url?.path, "/api/v1/users/me/devices/d2")
        XCTAssertEqual(transport.requests[1].url?.path, "/api/v1/users/me/devices/sign-out-others")
        XCTAssertEqual(transport.requests[1].value(forHTTPHeaderField: "X-LiveTrans-Install-ID"), "i1")
        XCTAssertEqual(String(decoding: transport.requests[1].httpBody ?? Data(), as: UTF8.self), #"{"refresh_token":"r"}"#)
    }

    func testOverviewWithActiveEntitlement() async throws {
        let (api, _, _) = client([(200, #"{"username":"ralph","entitlement":{"kind":"trial","starts_at":"2026-12-01T00:00:00Z","expires_at":"2026-12-04T00:00:00Z","active":true,"remaining_seconds":7200},"usage":{"audio_seconds":95,"session_count":3,"last_used_at":"2026-12-02T10:00:00Z"}}"#)])
        let overview = try await api.accountOverview()
        XCTAssertEqual(overview.username, "ralph")
        XCTAssertEqual(overview.entitlement.kind, "trial")
        XCTAssertTrue(overview.entitlement.active)
        XCTAssertEqual(overview.entitlement.remainingSeconds, 7200)
        XCTAssertEqual(overview.usage.sessionCount, 3)
        XCTAssertNotNil(overview.usage.lastUsedAt)
    }

    /// 没有权益时后端仍给 entitlement 对象：Go 零时间、kind 省略、active=false。
    func testOverviewWithoutEntitlement() async throws {
        let (api, _, _) = client([(200, #"{"username":"ralph","entitlement":{"starts_at":"0001-01-01T00:00:00Z","expires_at":"0001-01-01T00:00:00Z","active":false,"remaining_seconds":0},"usage":{"audio_seconds":0,"session_count":0,"last_used_at":null}}"#)])
        let overview = try await api.accountOverview()
        XCTAssertNil(overview.entitlement.kind)
        XCTAssertNil(overview.entitlement.expiresAt)
        XCTAssertFalse(overview.entitlement.active)
        XCTAssertNil(overview.usage.lastUsedAt)
    }

    /// 自动续费的订阅：period_starts_at 是最近一次续费，starts_at 还是第一次购买。旧后端没有这个字段时为 nil。
    func testOverviewSubscriptionPeriodStart() async throws {
        let (api, _, _) = client([(200, #"{"username":"ralph","entitlement":{"kind":"subscription","starts_at":"2026-10-01T00:00:00Z","period_starts_at":"2026-12-01T00:00:00Z","expires_at":"2026-12-31T00:00:00Z","active":true,"remaining_seconds":60},"usage":{"audio_seconds":0,"session_count":0,"last_used_at":null}}"#)])
        let overview = try await api.accountOverview()
        XCTAssertEqual(overview.entitlement.startsAt, ISO8601DateFormatter().date(from: "2026-10-01T00:00:00Z"))
        XCTAssertEqual(overview.entitlement.periodStartsAt, ISO8601DateFormatter().date(from: "2026-12-01T00:00:00Z"))

        let (old, _, _) = client([(200, #"{"username":"ralph","entitlement":{"kind":"trial","starts_at":"2026-12-01T00:00:00Z","expires_at":"2026-12-04T00:00:00Z","active":true,"remaining_seconds":60},"usage":{"audio_seconds":0,"session_count":0,"last_used_at":null}}"#)])
        let oldOverview = try await old.accountOverview()
        XCTAssertNil(oldOverview.entitlement.periodStartsAt)
    }

    func testUsageSendsBothPagingParameters() async throws {
        let (api, transport, _) = client([(200, #"{"usage":[{"session_id":"s1","started_at":"2026-12-01T08:00:00Z","ended_at":"2026-12-01T08:05:00Z","duration_seconds":300,"source_language":"zh","target_language":"en"}]}"#)])
        let items = try await api.accountUsage(limit: 80, offset: -3)
        XCTAssertEqual(items.first?.durationSeconds, 300)
        let components = URLComponents(url: try XCTUnwrap(transport.requests.first?.url), resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.path, "/api/v1/account/usage")
        XCTAssertEqual(components?.queryItems, [URLQueryItem(name: "limit", value: "50"), URLQueryItem(name: "offset", value: "0")])
    }

    func testUsageNullListIsEmpty() async throws {
        let (api, _, _) = client([(200, #"{"usage":null}"#)])
        let items = try await api.accountUsage()
        XCTAssertEqual(items, [])
    }

    func testUsageStatsQueryAndDecoding() async throws {
        let body = #"""
        {"time_zone":"Asia/Shanghai","from":"2026-12-14","to":"2026-12-16",
         "totals":{"seconds":600,"sessions":2,"active_days":1,"longest_streak_days":1,"current_streak_days":1},
         "days":[{"date":"2026-12-14","seconds":0,"sessions":0},{"date":"2026-12-15","seconds":600,"sessions":2},{"date":"2026-12-16","seconds":0,"sessions":0}],
         "hours":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,600,0,0,0,0],
         "languages":[{"source_language":"zh","target_language":"en","seconds":420,"sessions":1,"days":[0,420,0],
                       "hours":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,420,0,0,0,0]}],
         "unknown_language_seconds":180,"truncated":false,
         "previous":{"from":"2026-12-07","to":"2026-12-13","seconds":480,"sessions":3,"active_days":2}}
        """#
        let (api, transport, _) = client([(200, body)])
        let shanghai = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        // 2026-12-16 02:00 UTC 在上海已经是 12 月 16 日上午 10 点。
        let end = Date(timeIntervalSince1970: 1_797_386_400)
        let stats = try await api.accountUsageStats(days: 3, timeZone: shanghai, end: end, previousDays: 7)
        XCTAssertEqual(stats.totals.seconds, 600)
        XCTAssertEqual(stats.days.map(\.seconds), [0, 600, 0])
        XCTAssertEqual(stats.hours[19], 600)
        XCTAssertEqual(stats.languages.first?.targetLanguage, "en")
        XCTAssertEqual(stats.languages.first?.days, [0, 420, 0])
        XCTAssertEqual(stats.languages.first?.hours?[19], 420)
        XCTAssertEqual(stats.unknownLanguageSeconds, 180)
        XCTAssertEqual(stats.previous?.activeDays, 2)
        let components = URLComponents(url: try XCTUnwrap(transport.requests.first?.url), resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.path, "/api/v1/account/usage/stats")
        XCTAssertEqual(components?.queryItems, [URLQueryItem(name: "days", value: "3"), URLQueryItem(name: "tz", value: "Asia/Shanghai"),
                                                URLQueryItem(name: "end", value: "2026-12-16"), URLQueryItem(name: "previous_days", value: "7")])
    }

    func testUsageStatsWithoutComparisonHasNoPrevious() async throws {
        let (api, transport, _) = client([(200, #"{"time_zone":"UTC","from":"2026-12-16","to":"2026-12-16","totals":{"seconds":0,"sessions":0,"active_days":0,"longest_streak_days":0,"current_streak_days":0},"days":[{"date":"2026-12-16","seconds":0,"sessions":0}],"hours":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],"languages":[],"unknown_language_seconds":0,"truncated":false}"#)])
        // 不用 "UTC"：macOS 上 TimeZone(identifier: "UTC") 的 identifier 是 "GMT"。
        let stats = try await api.accountUsageStats(days: 900, timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        XCTAssertNil(stats.previous)
        let components = URLComponents(url: try XCTUnwrap(transport.requests.first?.url), resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.queryItems, [URLQueryItem(name: "days", value: "371"), URLQueryItem(name: "tz", value: "Asia/Tokyo")])
    }

    func testUsageSessionsSendsLocalDatesAndPair() async throws {
        let body = #"""
        {"time_zone":"Asia/Shanghai","from":"2026-12-14","to":"2026-12-20","truncated":true,
         "sessions":[{"session_id":"a","started_at":"2026-12-16T12:12:00Z","ended_at":"2026-12-16T12:18:00Z","audio_seconds":360,"source_language":"zh","target_language":"en"},
                     {"session_id":"b","started_at":"2026-12-14T01:23:00Z","audio_seconds":1080,"source_language":"zh","target_language":"en"}]}
        """#
        let (api, transport, _) = client([(200, body)])
        let shanghai = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        // 2026-12-14 00:30 和 2026-12-20 12:00（上海时间）。
        let monday = Date(timeIntervalSince1970: 1_797_179_400)
        let sunday = Date(timeIntervalSince1970: 1_797_739_200)
        let list = try await api.accountUsageSessions(from: monday, to: sunday, timeZone: shanghai, pair: ("zh", "en"), limit: 900)
        XCTAssertEqual(list.sessions.map(\.id), ["a", "b"])
        XCTAssertEqual(list.sessions.first?.audioSeconds, 360)
        XCTAssertNotNil(list.sessions.first?.endedAt)
        XCTAssertNil(list.sessions.last?.endedAt)
        XCTAssertTrue(list.truncated)
        let components = URLComponents(url: try XCTUnwrap(transport.requests.first?.url), resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.path, "/api/v1/account/usage/sessions")
        XCTAssertEqual(components?.queryItems, [URLQueryItem(name: "from", value: "2026-12-14"), URLQueryItem(name: "to", value: "2026-12-20"),
                                                URLQueryItem(name: "tz", value: "Asia/Shanghai"), URLQueryItem(name: "source_language", value: "zh"),
                                                URLQueryItem(name: "target_language", value: "en"), URLQueryItem(name: "limit", value: "500")])
    }

    func testIdentityDecodes() async throws {
        let (api, _, _) = client([(200, #"{"username":"ralph","email":"r@example.com","masked_phone":"138****0000"}"#)])
        let identity = try await api.accountIdentity()
        XCTAssertEqual(identity, AccountIdentity(username: "ralph", email: "r@example.com", maskedPhone: "138****0000"))
    }

    func testDeleteAccountSendsUsernameAndClearsTokens() async throws {
        let (api, transport, store) = client([(204, "")])
        try await api.deleteAccount(confirmingUsername: "ralph")
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.url?.path, "/api/v1/account")
        XCTAssertEqual(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String], ["username": "ralph"])
        XCTAssertNil(store.read())
    }

    /// 服务器说得出是哪一条不行，就只认那一条；云端满了、服务器出错、旧服务器不说，都不算。
    func testRejectedHistoryOperationIsNamed() async {
        let cases: [(Int, String, String?)] = [(409, #"{"error":"conflict","operation_id":"o1"}"#, "o1"),
                                               (400, #"{"error":"invalid_input","operation_id":"o2"}"#, "o2"),
                                               (409, #"{"error":"history_limit_exceeded","operation_id":"o3"}"#, nil),
                                               (404, #"{"error":"not_found","operation_id":"o5"}"#, "o5"),
                                               (404, #"{"error":"not_found"}"#, nil),
                                               (503, #"{"error":"unavailable","operation_id":"o4"}"#, nil),
                                               (409, #"{"error":"conflict"}"#, nil)]
        for (status, body, expected) in cases {
            let (api, _, _) = client([(status, body)])
            do {
                try await api.pushHistory([.deleteSession(sessionId: "s", operationId: "o1")])
                XCTFail("expected \(status)")
            } catch let error as CloudAPIError {
                XCTAssertEqual(error.rejectedOperation, expected, body)
            } catch { XCTFail("\(error)") }
        }
    }

    func testDeleteAccountWrongUsernameKeepsTokens() async {
        let (api, _, store) = client([(409, #"{"error":"conflict"}"#)])
        do {
            try await api.deleteAccount(confirmingUsername: "someone")
            XCTFail("expected conflict")
        } catch let error as CloudAPIError {
            XCTAssertEqual(error.code, "conflict")
            XCTAssertNotNil(store.read())
        } catch { XCTFail("\(error)") }
    }
}

final class HistoryAPITests: XCTestCase {
    let base = URL(string: "https://api.example.com")!

    func testPushEncodesSnakeCaseAndOmitsMissingFields() async throws {
        let transport = RecordingTransport([(200, #"{"cursors":[7,8]}"#)])
        let api = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r")), transport: transport)
        let cursors = try await api.pushHistory([
            .upsertTurn(sessionId: "s", turnId: "t", plaintext: Data("你好".utf8), operationId: "o1"),
            .deleteSession(sessionId: "s", operationId: "o2"),
        ])
        XCTAssertEqual(cursors, [7, 8])
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(transport.requests.first?.httpBody)) as? [String: Any]
        let operations = try XCTUnwrap(body?["operations"] as? [[String: String]])
        XCTAssertEqual(operations[0], ["operation_id": "o1", "kind": "turn.upsert", "session_id": "s", "turn_id": "t", "payload": Data("你好".utf8).base64EncodedString()])
        XCTAssertEqual(operations[1], ["operation_id": "o2", "kind": "session.delete", "session_id": "s"])
    }

    func testPullDecodesChangesAndTombstones() async throws {
        let payload = Data(#"{"a":1}"#.utf8).base64EncodedString()
        let json = """
        {"changes":[
          {"cursor":3,"session":{"id":"s","created_at":"2026-12-01T00:00:00Z","deleted_at":null,"title":"会议","title_updated_at":"2026-12-01T00:00:01Z"},
           "turn":{"id":"t","session_id":"s","created_at":"2026-12-01T00:00:02Z","deleted_at":null,"payload":"\(payload)"}},
          {"cursor":4,"session":{"id":"s2","created_at":"2026-12-01T00:00:00Z","deleted_at":"2026-12-02T00:00:00Z"}}
        ],"next_cursor":4,"has_more":false}
        """
        let transport = RecordingTransport([(200, json)])
        let api = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r")), transport: transport)
        let page = try await api.pullHistory(after: 2)
        XCTAssertEqual(page.nextCursor, 4)
        XCTAssertFalse(page.hasMore)
        XCTAssertEqual(page.changes[0].session?.title, "会议")
        XCTAssertEqual(page.changes[0].turn?.plaintext, Data(#"{"a":1}"#.utf8))
        XCTAssertNotNil(page.changes[1].session?.deletedAt)
        XCTAssertNil(page.changes[1].turn)
        XCTAssertEqual(URLComponents(url: try XCTUnwrap(transport.requests.first?.url), resolvingAgainstBaseURL: false)?.queryItems,
                       [URLQueryItem(name: "cursor", value: "2")])
    }

    /// 项目：push 不带会话，pull 带 projects=1，只改项目的变更没有 session。
    func testProjectOperationsAndProjectAwarePull() async throws {
        let project = HistoryProject(id: "p", name: "海防港 · 进口", color: 0xC99A5B, sourceLanguage: "zh", targetLanguage: "en")
        let document = project.document().base64EncodedString()
        let json = """
        {"changes":[
          {"cursor":5,"project":{"id":"p","created_at":"2026-12-01T00:00:00Z","updated_at":"2026-12-01T00:00:00Z","deleted_at":null,"payload":"\(document)"}},
          {"cursor":6,"session":{"id":"s","created_at":"2026-12-01T00:00:00Z","project_id":"p"},"project":{"id":"p","created_at":"2026-12-01T00:00:00Z","updated_at":"2026-12-01T00:00:00Z"}}
        ],"next_cursor":6,"has_more":false}
        """
        let transport = RecordingTransport([(200, #"{"cursors":[1,2,3]}"#), (200, json)])
        let api = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r")), transport: transport)
        try await api.pushHistory([
            .upsertProject(project, operationId: "o1"),
            .moveSession("s", to: nil, operationId: "o2"),
            .deleteProject("p", operationId: "o3"),
        ])
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(transport.requests.first?.httpBody)) as? [String: Any]
        let operations = try XCTUnwrap(body?["operations"] as? [[String: String]])
        XCTAssertEqual(operations[0], ["operation_id": "o1", "kind": "project.upsert", "project_id": "p", "payload": document])
        XCTAssertEqual(operations[1], ["operation_id": "o2", "kind": "session.project", "session_id": "s"])
        XCTAssertEqual(operations[2], ["operation_id": "o3", "kind": "project.delete", "project_id": "p"])

        let page = try await api.pullHistory(after: 4, includeProjects: true)
        XCTAssertNil(page.changes[0].session)
        XCTAssertEqual(page.changes[0].project?.document.flatMap { HistoryProject(id: "p", document: $0) }, project)
        XCTAssertEqual(page.changes[1].session?.projectId, "p")
        XCTAssertEqual(URLComponents(url: try XCTUnwrap(transport.requests.last?.url), resolvingAgainstBaseURL: false)?.queryItems,
                       [URLQueryItem(name: "cursor", value: "4"), URLQueryItem(name: "projects", value: "1")])
    }

    func testDeleteSessionSendsIdempotencyKey() async throws {
        let transport = RecordingTransport([(200, #"{"cursor":9}"#)])
        let api = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r")), transport: transport)
        let cursor = try await api.deleteHistorySession("s", idempotencyKey: "k")
        XCTAssertEqual(cursor, 9)
        XCTAssertEqual(transport.requests.first?.httpMethod, "DELETE")
        XCTAssertEqual(transport.requests.first?.url?.path, "/api/v1/history/sessions/s")
        XCTAssertEqual(transport.requests.first?.value(forHTTPHeaderField: "Idempotency-Key"), "k")
    }

    /// 服务器没开历史时是 404：调用方据此当作「云端历史未开通」。
    func testHistoryDisabledSurfaces404() async {
        let transport = RecordingTransport([(404, #"{"error":"not_found"}"#)])
        let api = CloudAPIClient(baseURL: base, tokens: InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r")), transport: transport)
        do {
            _ = try await api.pullHistory(after: 0)
            XCTFail("expected 404")
        } catch let error as CloudAPIError {
            XCTAssertEqual(error.statusCode, 404)
        } catch { XCTFail("\(error)") }
    }
}

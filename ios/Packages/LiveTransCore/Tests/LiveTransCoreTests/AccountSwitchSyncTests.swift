import XCTest
@testable import LiveTransCore

/// 记下每个请求；`onSend` 里可以趁请求还在路上时换人登录，再决定回什么。
private final class SwitchTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [(path: String, bearer: String, body: String)] = []
    var onSend: (String, String) async -> (Int, String) = { _, _ in (200, "{}") }
    var requests: [(path: String, bearer: String, body: String)] { lock.withLock { sent } }
    func pushes(as bearer: String) -> Int { requests.filter { $0.path == "push" && $0.bearer == bearer }.count }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url?.lastPathComponent ?? ""
        let bearer = (request.value(forHTTPHeaderField: "Authorization") ?? "").replacingOccurrences(of: "Bearer ", with: "")
        let content = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        lock.withLock { sent.append((path: path, bearer: bearer, body: content)) }
        let (status, body) = await onSend(path, bearer)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

private func signedIn(_ user: String, _ version: Int = 1) -> AuthTokens {
    let body = Data(#"{"sub":"\#(user)","v":\#(version)}"#.utf8).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    return AuthTokens(accessToken: "h.\(body).s", refreshToken: "\(user)-\(version)")
}

/// 本机的存档，只在内存里。
@MainActor
private final class Shelf: HistorySyncHost {
    private(set) var library = HistoryLibrary()
    func update(_ change: (inout HistoryLibrary) -> Void) { change(&library) }

    func say(_ count: Int) {
        let start = Date(timeIntervalSince1970: 1_796_515_200)
        for index in 0..<count {
            library.record(HistoryTurnRecord(sourceLanguage: "zh", targetLanguage: "en", sourceText: "第 \(index) 句", translatedText: "T",
                                             completedAt: start.addingTimeInterval(Double(index))),
                           sessionId: "s", kind: .solo, startedAt: start)
        }
    }
}

private let accepted = (200, #"{"cursors":[1]}"#)
private let emptyPage = (200, #"{"changes":[],"next_cursor":7,"has_more":false}"#)

/// 甲的句子不能送到乙的账户里：登录正好落在同步的两步中间。
@MainActor
final class AccountSwitchSyncTests: XCTestCase {
    private func connect(_ tokens: AuthTokens) -> (CloudAPIClient, SwitchTransport) {
        let transport = SwitchTransport()
        let phone = DeviceReport(installId: "i1", platform: "ios", model: "iPhone")
        return (CloudAPIClient(baseURL: URL(string: "https://api.example.com")!, tokens: InMemoryTokenStore(tokens), transport: transport, device: phone), transport)
    }

    /// 问「我是谁」的路上换了人：回答说的是甲，不能当成现在登录着的乙。
    func testWhoAmIIsDroppedAfterTheSwitch() async throws {
        let old = signedIn("jia"), new = signedIn("yi"), (client, transport) = connect(old)
        transport.onSend = { _, bearer in
            guard bearer == old.accessToken else { return (200, #"{"id":"yi","username":"yi"}"#) }
            await client.keep(new)
            return (200, #"{"id":"jia","username":"jia"}"#)
        }
        do {
            let user = try await client.meInThisSignIn()
            XCTFail("甲的回答不能算：\(user.id)")
        } catch {
            XCTAssertEqual((error as? CloudAPIError)?.code, "sign_in_changed")
        }
        let user = try await client.meInThisSignIn()
        XCTAssertEqual(user.id, "yi", "乙自己问照旧")
    }

    /// 网很慢：甲的推送还在路上，乙登录进来了，服务器才说甲的登录过期。不能拿乙的令牌再发一遍。
    func testAnExpiredPushIsNotSentAgainAsTheNextPerson() async {
        let old = signedIn("jia"), new = signedIn("yi"), (client, transport) = connect(old)
        transport.onSend = { _, bearer in
            guard bearer == old.accessToken else { return (200, #"{"cursors":[1]}"#) }
            await client.keep(new)
            return (401, #"{"error":"unauthorized"}"#)
        }
        do {
            try await client.pushHistory([.deleteSession(sessionId: "s")])
            XCTFail("该报错")
        } catch {}
        XCTAssertEqual(transport.pushes(as: old.accessToken), 1)
        XCTAssertEqual(transport.pushes(as: new.accessToken), 0, "没有送到乙的名下")
    }

    /// 本机看过一眼还是甲，真正发出去之前乙登录好了：一条都不发。
    func testNothingIsSentAfterTheNextPersonSignsIn() async {
        let (client, transport) = connect(signedIn("jia"))
        guard let cloud = await client.history(ownedBy: "JIA") else { return XCTFail("是同一个人") }
        await client.keep(signedIn("yi"))
        await checkChanged { try await cloud.pushHistory([.deleteSession(sessionId: "s")]) }
        await checkChanged { _ = try await cloud.pullHistory(after: 0, includeProjects: true) }
        XCTAssertEqual(transport.requests.count, 0)
    }

    /// 乙已经登录好、本机还是甲的记录：不给开始。
    func testTheNextPersonCannotSyncTheOldRecords() async {
        let (client, _) = connect(signedIn("yi"))
        let stranger = await client.history(ownedBy: "jia"), mine = await client.history(ownedBy: "yi"), fresh = await client.history(ownedBy: nil)
        XCTAssertNil(stranger)
        XCTAssertNotNil(mine)
        XCTAssertNotNil(fresh, "新装的手机，记录还没有主人")
    }

    /// 收回来的那一页是甲的，这时登录的已经是乙：不算。
    func testAPageThatArrivesAfterTheSwitchIsDropped() async {
        let (client, transport) = connect(signedIn("jia"))
        guard let cloud = await client.history(ownedBy: "jia") else { return XCTFail("是同一个人") }
        transport.onSend = { _, _ in
            await client.keep(signedIn("yi"))
            return emptyPage
        }
        await checkChanged { _ = try await cloud.pullHistory(after: 0, includeProjects: true) }
    }

    /// 150 句分两批，第一批在路上时换了人：第二批不发，本机一句都不划掉。同一个人重新登录以后接着推完。
    func testSwitchingHalfwayStopsTheRest() async throws {
        let old = signedIn("jia"), (client, transport) = connect(old), shelf = Shelf(), sync = HistorySync()
        shelf.say(150)
        guard let cloud = await client.history(ownedBy: "jia") else { return XCTFail("是同一个人") }
        transport.onSend = { path, bearer in
            if bearer == old.accessToken { await client.keep(signedIn("yi")) }
            return path == "push" ? accepted : emptyPage
        }
        await checkChanged { try await sync.exchange(with: cloud, host: shelf) { true } }
        XCTAssertEqual(transport.requests.map(\.bearer), [old.accessToken], "换了人以后一个请求都没有")
        XCTAssertEqual(shelf.library.outbox.count, 150, "一句都没划掉")
        XCTAssertEqual(shelf.library.cursor, 0)

        let again = signedIn("jia", 2)
        await client.keep(again)
        guard let next = await client.history(ownedBy: "jia") else { return XCTFail("是同一个人") }
        try await sync.exchange(with: next, host: shelf) { true }
        XCTAssertEqual(transport.pushes(as: again.accessToken), 2)
        XCTAssertEqual(shelf.library.outbox.count, 0, "都推上去了")
        XCTAssertEqual(shelf.library.cursor, 7)
    }

    /// 平常令牌到期：换一个接着推，还是同一次登录，不停也不多发。
    func testRefreshingIsStillTheSameSignIn() async throws {
        let old = signedIn("jia"), renewed = signedIn("jia", 2), (client, transport) = connect(old), shelf = Shelf()
        shelf.say(150)
        transport.onSend = { path, bearer in
            if path == "refresh" { return (200, #"{"access_token":"\#(renewed.accessToken)","refresh_token":"\#(renewed.refreshToken)"}"#) }
            guard bearer == renewed.accessToken else { return (401, #"{"error":"unauthorized"}"#) }
            return path == "push" ? accepted : emptyPage
        }
        guard let cloud = await client.history(ownedBy: "jia") else { return XCTFail("是同一个人") }
        try await HistorySync().exchange(with: cloud, host: shelf) { true }
        XCTAssertEqual(transport.requests.map(\.path), ["push", "refresh", "push", "push", "pull"])
        XCTAssertEqual(shelf.library.outbox.count, 0)
    }

    /// 不是同步的请求：同一个人重新登录了，照旧换上新的再发一次。
    func testOtherRequestsStillRetryForTheSamePerson() async throws {
        let old = signedIn("jia"), again = signedIn("jia", 2), (client, transport) = connect(old)
        transport.onSend = { _, bearer in
            guard bearer == old.accessToken else { return (200, #"{"plan":"free"}"#) }
            await client.keep(again)
            return (401, #"{"error":"unauthorized"}"#)
        }
        _ = try await client.currentSubscription()
        XCTAssertEqual(transport.requests.map(\.bearer), [old.accessToken, again.accessToken])
    }

    /// 甲点了「退出所有其他设备」，还在路上时乙登录进来，服务器说甲的登录过期：不能拿乙的令牌再发，那会把乙的别的设备退掉。
    func testSigningOutOthersIsNotSentAsTheNextPerson() async {
        let old = signedIn("jia"), new = signedIn("yi"), (client, transport) = connect(old)
        transport.onSend = { _, bearer in
            guard bearer == old.accessToken else { return (204, "") }
            await client.keep(new)
            return (401, #"{"error":"unauthorized"}"#)
        }
        await checkChanged { try await client.signOutOtherDevices() }
        XCTAssertEqual(transport.requests.map(\.bearer), [old.accessToken], "没有替乙发")
    }

    /// 甲的令牌先换了新的，再发的那一次还在路上时换了人：回来的是普通的登录过期，照样不能替乙发。
    func testSigningOutOthersStopsWhenTheSecondTryIsLate() async {
        let old = signedIn("jia"), renewed = signedIn("jia", 2), new = signedIn("yi"), (client, transport) = connect(old)
        transport.onSend = { path, bearer in
            if path == "refresh" { return (200, #"{"access_token":"\#(renewed.accessToken)","refresh_token":"\#(renewed.refreshToken)"}"#) }
            if bearer == new.accessToken { return (204, "") }
            if bearer == renewed.accessToken { await client.keep(new) }
            return (401, #"{"error":"unauthorized"}"#)
        }
        await checkChanged { try await client.signOutOtherDevices() }
        XCTAssertEqual(transport.requests.filter { $0.bearer == new.accessToken }.count, 0, "没有替乙发")
    }

    /// 平常令牌到期：换好再发，最后那次告诉服务器留下的是换好的这一组。
    func testSigningOutOthersStillWorksAfterRefreshing() async throws {
        let old = signedIn("jia"), renewed = signedIn("jia", 2), (client, transport) = connect(old)
        transport.onSend = { path, bearer in
            if path == "refresh" { return (200, #"{"access_token":"\#(renewed.accessToken)","refresh_token":"\#(renewed.refreshToken)"}"#) }
            let keepsNew = transport.requests.last?.body.contains(renewed.refreshToken) == true
            return bearer == renewed.accessToken && keepsNew ? (204, "") : (401, #"{"error":"unauthorized"}"#)
        }
        try await client.signOutOtherDevices()
        XCTAssertEqual(transport.requests.map(\.path), ["sign-out-others", "refresh", "sign-out-others", "sign-out-others"])
        XCTAssertEqual(transport.requests.last?.body, #"{"refresh_token":"\#(renewed.refreshToken)"}"#)
    }

    /// 同一个人重新登录了：还是他自己点的，照旧发。
    func testSigningOutOthersStillWorksForTheSamePerson() async throws {
        let old = signedIn("jia"), again = signedIn("jia", 2), (client, transport) = connect(old)
        transport.onSend = { _, bearer in
            if bearer == old.accessToken { await client.keep(again) }
            let keepsNew = transport.requests.last?.body.contains(again.refreshToken) == true
            return bearer == again.accessToken && keepsNew ? (204, "") : (401, #"{"error":"unauthorized"}"#)
        }
        try await client.signOutOtherDevices()
        XCTAssertEqual(transport.requests.last?.bearer, again.accessToken)
    }

    /// 甲点了删除账户，网慢，先退出换成乙登录了，这时才说删好了：乙的登录不能跟着清掉。
    func testDeletingLateDoesNotSignOutTheNextPerson() async {
        let new = signedIn("yi"), (client, transport) = connect(signedIn("jia"))
        transport.onSend = { _, _ in
            await client.keep(new)
            return (204, "")
        }
        await checkChanged { try await client.deleteAccount(confirmingUsername: "jia") }
        XCTAssertEqual(client.signedInUserID, "yi", "乙还登录着")
    }

    /// 翻译卡先读再存：读的时候换了人，甲的卡不能存到乙的账户里。
    func testCardsAreNotSavedForTheNextPerson() async {
        let old = signedIn("jia"), (client, transport) = connect(old)
        let store = PreferencesStore(cloud: client, pause: .seconds(60))
        store.edit { $0.add(CardPair("zh", "ja")) }
        transport.onSend = { _, _ in
            await client.keep(signedIn("yi"))
            return (200, #"{"preferences":null}"#)
        }
        await store.sync()
        XCTAssertEqual(transport.requests.map(\.bearer), [old.accessToken], "没有替乙存")
    }

    /// 乙已经登录好、这台手机上还是甲的卡：不给开始。
    func testTheNextPersonCannotSyncTheOldCards() async {
        let (client, transport) = connect(signedIn("yi"))
        let store = PreferencesStore(owner: { "JIA" }, cloud: client, pause: .seconds(60))
        store.edit { $0.add(CardPair("zh", "ja")) }
        await store.sync()
        XCTAssertEqual(transport.requests.count, 0)
    }

    /// 自己的卡照旧先读再存。
    func testOwnCardsAreStillSaved() async {
        let (client, transport) = connect(signedIn("jia"))
        let store = PreferencesStore(owner: { "JIA" }, cloud: client, pause: .seconds(60))
        store.edit { $0.add(CardPair("zh", "ja")) }
        transport.onSend = { _, _ in (200, #"{"preferences":null}"#) }
        await store.sync()
        XCTAssertEqual(transport.requests.map(\.path), ["preferences", "preferences"])
        XCTAssertTrue(transport.requests.last?.body.contains("ja") == true)
    }

    /// 甲的购买，登录着的已经是乙：不交。
    func testPurchasesAreNotSentForTheNextPerson() async {
        let (client, transport) = connect(signedIn("yi"))
        await checkChanged { _ = try await client.submitPurchases(signedTransactions: ["jws"], for: "jia") }
        XCTAssertEqual(transport.requests.count, 0)
    }

    private func checkChanged(line: UInt = #line, _ work: () async throws -> Void) async {
        do {
            try await work()
            XCTFail("该停下", line: line)
        } catch {
            XCTAssertEqual(error as? CloudAPIError, .signInChanged, line: line)
        }
    }
}

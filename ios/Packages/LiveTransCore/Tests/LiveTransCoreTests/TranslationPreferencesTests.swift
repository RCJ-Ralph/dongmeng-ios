import XCTest
@testable import LiveTransCore

private let en = CardPair("zh", "en"), ja = CardPair("zh", "ja"), ko = CardPair("zh", "ko"), fr = CardPair("zh", "fr")

final class TranslationPreferencesTests: XCTestCase {
    private func saved(_ pairs: [CardPair], _ mode: TranslationPreferences.StartMode = .solo) -> TranslationPreferences {
        TranslationPreferences(startMode: mode, languagePairs: pairs)
    }

    func testKeepsOneOfEachAndAtMostTwelve() {
        XCTAssertEqual(saved([en, CardPair("en", "zh"), CardPair("zh", "zh"), CardPair("", "en"), ja]).languagePairs, [en, ja])
        XCTAssertEqual(saved([]).languagePairs, [en])
        let many = (0..<20).map { CardPair("zh", "x\($0)") }
        XCTAssertEqual(saved(many).languagePairs.count, 12)
        var full = saved(many)
        XCTAssertTrue(full.isFull)
        XCTAssertFalse(full.add(ja))
    }

    func testAddRemoveArrange() {
        var cards = saved([en])
        XCTAssertFalse(cards.remove(en), "最后一张删不掉")
        XCTAssertFalse(cards.add(CardPair("en", "zh")), "反过来的算同一张")
        XCTAssertTrue(cards.add(ja))
        XCTAssertTrue(cards.add(ko))
        cards.arrange([ko, en, ja])
        XCTAssertEqual(cards.languagePairs, [ko, en, ja])
        XCTAssertTrue(cards.remove(CardPair("ko", "zh")))
        XCTAssertEqual(cards.languagePairs, [en, ja])
    }

    /// 这一版不认识的语言留在原处。
    func testArrangeLeavesUnknownInPlace() {
        let odd = CardPair("zh", "xx")
        var cards = saved([en, odd, ja])
        cards.arrange([ja, en])
        XCTAssertEqual(cards.languagePairs, [ja, odd, en])
    }

    func testMergeKeepsBothSidesChanges() {
        let base = saved([en, ja])
        let mine = saved([en, ja, ko]), theirs = saved([en, fr], .faceToFace)
        XCTAssertEqual(TranslationPreferences.merge(base: base, mine: mine, theirs: theirs), saved([en, fr, ko], .faceToFace))
        // 这台换了默认，另一台加了一张。
        XCTAssertEqual(TranslationPreferences.merge(base: base, mine: saved([ja, en]), theirs: saved([en, ja, fr])), saved([ja, en, fr]))
        // 没改过：就是另一台的样子。
        XCTAssertEqual(TranslationPreferences.merge(base: base, mine: base, theirs: saved([fr], .faceToFace)), saved([fr], .faceToFace))
        // 这台删光了另一台剩下的：至少留一张。
        XCTAssertEqual(TranslationPreferences.merge(base: base, mine: saved([ja]), theirs: saved([en])).languagePairs, [ja])
    }

    func testMergeStopsAtTwelve() {
        let base = saved([en]), many = (0..<11).map { CardPair("zh", "x\($0)") }
        let merged = TranslationPreferences.merge(base: base, mine: saved([en, ja]), theirs: saved([en] + many))
        XCTAssertEqual(merged.languagePairs.count, 12)
        XCTAssertFalse(merged.contains(ja))
        // 这台还换过顺序：照样是先存到云端的留下。
        let moved = TranslationPreferences.merge(base: saved([en, fr]), mine: saved([fr, en, ja]), theirs: saved([en, fr] + many.prefix(10)))
        XCTAssertEqual(moved.languagePairs.count, 12)
        XCTAssertEqual(moved.languagePairs.prefix(2), [fr, en])
        XCTAssertFalse(moved.contains(ja))
        XCTAssertTrue(many.prefix(10).allSatisfy(moved.contains))
    }

    func testReadsUnknownModeAsSolo() throws {
        let data = Data(#"{"startMode":"party","languagePairs":[{"sourceLanguage":"zh","targetLanguage":"ja"}]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(TranslationPreferences.self, from: data), saved([ja]))
    }
}

/// 假的云端：和后端一样按 `updated_at` 认是不是改过。
private actor FakeCloud: PreferencesCloud {
    var stored: SavedPreferences?
    var isOld = false, isOffline = false, refuses = false
    private(set) var loads = 0, saves = 0
    private var count = 0

    func set(_ preferences: TranslationPreferences?) {
        count += 1
        stored = preferences.map { SavedPreferences($0, updatedAt: "t\(count)") }
    }
    func become(old: Bool = false, offline: Bool = false, refusing: Bool = false) { (isOld, isOffline, refuses) = (old, offline, refusing) }

    func loadPreferences() async throws -> CloudPreferences {
        loads += 1
        if isOffline { throw URLError(.notConnectedToInternet) }
        if isOld { return .unavailable }
        return stored.map(CloudPreferences.saved) ?? .empty
    }

    func savePreferences(_ preferences: TranslationPreferences, base: String?) async throws -> SavedPreferences {
        saves += 1
        if isOffline { throw URLError(.notConnectedToInternet) }
        if refuses { throw CloudAPIError(statusCode: 400, code: "invalid_request") }
        if let base, base != stored?.updatedAt { throw CloudAPIError(statusCode: 409, code: "conflict") }
        count += 1
        let saved = SavedPreferences(preferences, updatedAt: "t\(count)")
        stored = saved
        return saved
    }
}

@MainActor
final class PreferencesStoreTests: XCTestCase {
    private var disk: Data?

    private func store(_ cloud: FakeCloud?) -> PreferencesStore {
        PreferencesStore(data: disk, cloud: cloud, pause: .seconds(60)) { [weak self] in self?.disk = $0 }
    }

    /// 从来没改过，云端也没有：不往云端写。
    func testNothingToSave() async {
        let cloud = FakeCloud(), one = store(cloud)
        await one.sync()
        let saves = await cloud.saves
        XCTAssertEqual(saves, 0)
        XCTAssertEqual(one.current, .standard)
    }

    func testSavesAndComesBackAfterRelaunch() async {
        let cloud = FakeCloud(), one = store(cloud)
        one.edit { $0.add(ja) }
        XCTAssertEqual(store(nil).current.languagePairs, [en, ja], "没联网也存在这台手机上")
        await one.sync()
        let stored = await cloud.stored
        XCTAssertEqual(stored?.preferences.languagePairs, [en, ja])
        // 对上以后再问，不重复写。
        await store(cloud).sync()
        let saves = await cloud.saves
        XCTAssertEqual(saves, 1)
    }

    func testAnotherPhoneChangedToo() async {
        let cloud = FakeCloud(), one = store(cloud)
        one.edit { $0.add(ja) }
        await one.sync()
        await cloud.set(.init(startMode: .faceToFace, languagePairs: [en, ja, fr]))
        one.edit { $0.add(ko) }
        await one.sync()
        XCTAssertEqual(one.current, .init(startMode: .faceToFace, languagePairs: [en, ja, fr, ko]))
        let stored = await cloud.stored
        XCTAssertEqual(stored?.preferences, one.current)
    }

    /// 两台同时加、合起来满了：先存的留下，这台没加上的那张记一下，主页好不换语言。
    func testRemembersWhichCardDidNotFit() async {
        let cloud = FakeCloud(), one = store(cloud), many = (0..<11).map { CardPair("zh", "x\($0)") }
        await cloud.set(.init(languagePairs: [en]))
        await one.sync()
        one.edit { $0.add(ja) }
        await cloud.set(.init(languagePairs: [en] + many))
        await one.sync()
        XCTAssertEqual(one.current.languagePairs, [en] + many)
        XCTAssertEqual(one.takeCrowdedOut(), [ja])
        XCTAssertTrue(one.takeCrowdedOut().isEmpty)
        // 另一台删掉的不算没加上。
        await cloud.set(.init(languagePairs: [en]))
        await one.sync()
        XCTAssertTrue(one.takeCrowdedOut().isEmpty)
        XCTAssertEqual(one.current.languagePairs, [en])
    }

    /// 换新手机登录：账户里的卡直接出现，不被这台的默认那张盖掉。
    func testNewPhoneGetsTheCards() async {
        let cloud = FakeCloud()
        await cloud.set(.init(startMode: .faceToFace, languagePairs: [ko, ja]))
        let one = store(cloud)
        await one.sync()
        XCTAssertEqual(one.current, .init(startMode: .faceToFace, languagePairs: [ko, ja]))
    }

    func testOfflineKeepsTheChangeForLater() async {
        let cloud = FakeCloud(), one = store(cloud)
        await cloud.become(offline: true)
        one.edit { $0.startMode = .faceToFace }
        await one.sync()
        XCTAssertEqual(one.current.startMode, .faceToFace)
        await cloud.become()
        await store(cloud).sync()
        let stored = await cloud.stored
        XCTAssertEqual(stored?.preferences.startMode, .faceToFace)
    }

    /// 服务器还没更新：只存本机，这次打开 App 不再问。
    func testOldServer() async {
        let cloud = FakeCloud(), one = store(cloud)
        await cloud.become(old: true)
        one.edit { $0.add(ja) }
        await one.sync()
        await one.sync()
        let loads = await cloud.loads, saves = await cloud.saves
        XCTAssertEqual([loads, saves], [1, 0])
        XCTAssertEqual(one.current.languagePairs, [en, ja])
    }

    /// 服务器不收的那一份不反复发，改了才再试。
    func testRefusedIsNotRepeated() async {
        let cloud = FakeCloud(), one = store(cloud)
        await cloud.become(refusing: true)
        one.edit { $0.add(ja) }
        await one.sync()
        await one.sync()
        let once = await cloud.saves
        XCTAssertEqual(once, 1)
        await cloud.become()
        one.edit { $0.add(ko) }
        await one.sync()
        let stored = await cloud.stored
        XCTAssertEqual(stored?.preferences.languagePairs, [en, ja, ko])
    }

    /// 登出再登录同一个账户，卡和打开方式都还在；中间换别人登录看不到（2026-12-28 Ralph 真机：每次重新登录卡全没了）。
    func testCardsComeBackAfterSigningInAgain() async throws {
        let shelf = try XCTUnwrap(UserDefaults(suiteName: "cards-\(UUID().uuidString)"))
        // 线上服务器还没有存卡的接口。
        let cloud = FakeCloud()
        await cloud.become(old: true)
        let one = store(cloud)
        one.enter(owner: "ralph", shelf: shelf)
        await one.sync()
        one.edit { $0.add(ja); $0.add(ko); $0.startMode = .faceToFace }
        let mine = one.current
        one.leave(owner: "ralph", shelf: shelf)
        XCTAssertEqual(one.current, .standard, "登出以后眼前是干净的")
        XCTAssertNil(disk)
        one.enter(owner: "someone", shelf: shelf)
        XCTAssertEqual(one.current, .standard, "别人登录看不到")
        one.leave(owner: "someone", shelf: shelf)
        one.enter(owner: "ralph", shelf: shelf)
        XCTAssertEqual(one.current, mine)
        XCTAssertNotNil(disk, "关掉 App 再打开也在")
    }

    /// 收着的那份拿回来以后，照常和云端合并：别的手机删过的不会复活，这台没存上去的补上去。
    func testCardsFromTheShelfStillMerge() async throws {
        let shelf = try XCTUnwrap(UserDefaults(suiteName: "cards-\(UUID().uuidString)"))
        let cloud = FakeCloud(), one = store(cloud)
        one.edit { $0.add(ja) }
        await one.sync()
        one.leave(owner: "ralph", shelf: shelf)
        await cloud.set(TranslationPreferences(languagePairs: [en, ko]))
        one.enter(owner: "ralph", shelf: shelf)
        await one.sync()
        XCTAssertEqual(one.current.languagePairs, [en, ko])
    }

    func testResetForgetsEverything() async {
        let cloud = FakeCloud(), one = store(cloud)
        one.edit { $0.add(ja) }
        await one.sync()
        one.reset()
        XCTAssertEqual(one.current, .standard)
        XCTAssertNil(disk)
    }
}

private final class PreferencesTransport: HTTPTransport, @unchecked Sendable {
    var responses: [(Int, String)]
    var requests: [URLRequest] = []
    init(_ responses: [(Int, String)]) { self.responses = responses }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let (status, body) = responses.removeFirst()
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

/// 路径、字段名对照 cloud-api 的 internal/http/preferences.go。
final class PreferencesAPITests: XCTestCase {
    private func client(_ transport: PreferencesTransport) -> CloudAPIClient {
        CloudAPIClient(baseURL: URL(string: "https://api.example.com")!, tokens: InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r")),
                       transport: transport)
    }

    func testLoadAndSave() async throws {
        let at = "2026-12-27T09:00:00.123456Z"
        let body = #"{"preferences":{"start_mode":"face_to_face","language_pairs":[{"source_language":"zh","target_language":"ja"}],"updated_at":"\#(at)"}}"#
        let transport = PreferencesTransport([(200, body), (200, body), (200, #"{"preferences":null}"#), (404, #"{"error":"not_found"}"#)])
        let api = client(transport)
        guard case .saved(let saved) = try await api.loadPreferences() else { return XCTFail() }
        XCTAssertEqual(saved.preferences, .init(startMode: .faceToFace, languagePairs: [ja]))
        XCTAssertEqual(saved.updatedAt, at, "原样留着，微秒不能丢")
        _ = try await api.savePreferences(saved.preferences, base: saved.updatedAt)
        let empty = try await api.loadPreferences(), old = try await api.loadPreferences()
        XCTAssertEqual(empty, .empty)
        XCTAssertEqual(old, .unavailable)

        XCTAssertEqual(transport.requests[0].url?.path, "/api/v1/account/preferences")
        XCTAssertEqual(transport.requests[1].httpMethod, "PUT")
        let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: transport.requests[1].httpBody ?? Data()) as? [String: Any])
        XCTAssertEqual(sent["start_mode"] as? String, "face_to_face")
        XCTAssertEqual(sent["base_updated_at"] as? String, at)
        XCTAssertEqual(sent["language_pairs"] as? [[String: String]], [["source_language": "zh", "target_language": "ja"]])
    }
}

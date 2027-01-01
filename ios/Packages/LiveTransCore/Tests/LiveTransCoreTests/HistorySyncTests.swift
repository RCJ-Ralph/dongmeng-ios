import XCTest
@testable import LiveTransCore

/// 假的云端，规则照 `cloud-api`：一批里逐条收，收到放不下的那条就停，前面的已经收下；同一个 operation_id 只算一次。
private actor FakeCloud: HistoryCloud {
    struct Session { var isDeleted = false; var title: String?; var projectId: String? }

    private(set) var sessions: [String: Session] = [:]
    private(set) var turns: [(id: String, session: String, payload: String)] = []
    private(set) var pushes: [[HistoryOperation]] = []
    private(set) var pulls = 0
    private var seen: Set<String> = []
    private var log: [(session: String?, turn: String?, project: String?)] = []
    private var projects: [String: String] = [:]
    private var maxTurns: Int
    private let namesOperation: Bool
    private var isOffline = false
    /// 上传卡住太久，服务器等不下去了。
    private var isStuck = false
    /// 这几句的内容服务器不收（400）；nil 是什么都不收。
    private var refusedTexts: Set<String>? = []

    init(maxTurns: Int, namesOperation: Bool = false) {
        self.maxTurns = maxTurns
        self.namesOperation = namesOperation
    }

    func setOffline(_ value: Bool) { isOffline = value }
    func setStuck(_ value: Bool) { isStuck = value }
    func setMaxTurns(_ value: Int) { maxTurns = value }
    func setRefusedTexts(_ value: Set<String>?) { refusedTexts = value }
    func texts() -> [String] {
        turns.compactMap { HistoryTurnRecord(id: $0.id, payload: Data(base64Encoded: $0.payload) ?? Data())?.sourceText }
    }

    /// 别的设备做的。
    func otherDevice(_ operations: [HistoryOperation]) throws { for operation in operations { try apply(operation) } }

    func pushHistory(_ operations: [HistoryOperation]) async throws -> [Int64] {
        if isOffline { throw URLError(.notConnectedToInternet) }
        pushes.append(operations)
        if isStuck { throw CloudAPIError(statusCode: 408, code: "request_timeout") }
        for operation in operations {
            do { try apply(operation) } catch var error as CloudAPIError {
                if namesOperation { error.operationId = operation.operationId }
                throw error
            }
        }
        return operations.map { _ in 0 }
    }

    private func apply(_ operation: HistoryOperation) throws {
        guard !seen.contains(operation.operationId) else { return }
        let session = operation.sessionId ?? ""
        guard let refusedTexts else { throw CloudAPIError(statusCode: 400, code: "invalid_request") }
        switch operation.kind {
        case .turnUpsert:
            let text = HistoryTurnRecord(id: operation.turnId ?? "", payload: Data(base64Encoded: operation.payload ?? "") ?? Data())?.sourceText
            if let text, refusedTexts.contains(text) { throw CloudAPIError(statusCode: 400, code: "invalid_request") }
            if sessions[session]?.isDeleted == true { throw CloudAPIError(statusCode: 409, code: "conflict") }
            if !turns.contains(where: { $0.id == operation.turnId }) {
                guard turns.count < maxTurns else { throw CloudAPIError(statusCode: 409, code: "history_limit_exceeded") }
                turns.append((operation.turnId ?? "", session, operation.payload ?? ""))
            }
            if sessions[session] == nil { sessions[session] = Session() }
        case .sessionDelete:
            sessions[session] = Session(isDeleted: true)
            turns.removeAll { $0.session == session }
        case .titlePatch, .sessionProject:
            guard let current = sessions[session] else { throw CloudAPIError(statusCode: 404, code: "not_found") }
            if current.isDeleted { throw CloudAPIError(statusCode: 409, code: "conflict") }
            if operation.kind == .titlePatch {
                sessions[session]?.title = operation.payload.flatMap { Data(base64Encoded: $0) }.map { String(decoding: $0, as: UTF8.self) }
            } else {
                sessions[session]?.projectId = operation.projectId
            }
        case .projectUpsert: projects[operation.projectId ?? ""] = operation.payload
        case .projectDelete:
            projects[operation.projectId ?? ""] = nil
            // 服务器把还在这个项目里的都移出来，别的项目里的不动。
            for (id, session) in sessions where session.projectId == operation.projectId { sessions[id]?.projectId = nil }
        }
        seen.insert(operation.operationId)
        log.append((operation.sessionId, operation.turnId, operation.projectId))
    }

    func pullHistory(after cursor: Int64, includeProjects: Bool) async throws -> HistoryPage {
        if isOffline { throw URLError(.notConnectedToInternet) }
        pulls += 1
        let date = Date(timeIntervalSince1970: 1_796_515_200)
        let end = min(Int(cursor) + 100, log.count)
        let changes = (Int(cursor)..<end).map { index -> HistoryChange in
            let entry = log[index]
            var change = HistoryChange(cursor: Int64(index + 1))
            if let id = entry.session, let session = sessions[id] {
                change.session = .init(id: id, createdAt: date, deletedAt: session.isDeleted ? date : nil, projectId: session.projectId)
                if let turn = turns.first(where: { $0.id == entry.turn }) {
                    change.turn = .init(id: turn.id, sessionId: id, createdAt: date, payload: turn.payload)
                }
            } else if let id = entry.project, let payload = projects[id] {
                change.project = .init(id: id, createdAt: date, updatedAt: date, payload: payload)
            }
            return change
        }
        return HistoryPage(changes: changes, nextCursor: Int64(end), hasMore: end < log.count)
    }
}

/// 一台手机：存档写进真的文件，`reopen` 从文件里重新读。
@MainActor
private final class Phone: HistorySyncHost {
    private(set) var library = HistoryLibrary()
    private let file: HistoryFile
    private(set) var sync: HistorySync
    var clock = Date(timeIntervalSince1970: 1_796_515_200)

    init(folder: URL) {
        file = HistoryFile(url: folder.appendingPathComponent("\(UUID().uuidString).json"))
        sync = HistorySync()
        reopen()
    }

    func flush() { file.flush() }

    func reopen() {
        flush()
        if case .library(let saved) = file.load() { library = saved }
        sync = HistorySync { [weak self] in MainActor.assumeIsolated { self?.clock ?? Date() } }
    }

    func update(_ change: (inout HistoryLibrary) -> Void) {
        change(&library)
        file.save(library) { XCTFail("写不进去") }
    }

    func say(_ text: String, in session: String, project: String? = nil, isAdded: Bool = false, isKept: Bool = false) {
        update { library in
            XCTAssertTrue(library.record(HistoryTurnRecord(sourceLanguage: "zh", targetLanguage: "en", sourceText: text,
                                                           translatedText: "T", completedAt: clock),
                                         sessionId: session, kind: .solo, startedAt: clock, projectId: project, isAdded: isAdded, isKept: isKept), text)
        }
        clock += 1
    }

    func exchange(_ cloud: FakeCloud) async throws {
        try await sync.exchange(with: cloud, host: self) { true }
    }
}

/// 云端历史满了以后（2026-12-27 Ralph 定）：手机照常存，云端腾出地方自动补传。
@MainActor
final class HistorySyncTests: XCTestCase {
    private var folder: URL!
    private var phones: [Phone] = []

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        // 存盘在后台排着，写完再删文件夹。
        phones.forEach { $0.flush() }
        phones = []
        try FileManager.default.removeItem(at: folder)
    }

    private func newPhone() -> Phone {
        let phone = Phone(folder: folder)
        phones.append(phone)
        return phone
    }

    /// 云端放得下 `max` 句；手机里「旧」这场对话正好占满。
    private func fullPhone(max: Int = 3, namesOperation: Bool = false) async throws -> (Phone, FakeCloud) {
        let phone = newPhone(), cloud = FakeCloud(maxTurns: max, namesOperation: namesOperation)
        for index in 1...max { phone.say("旧\(index)", in: "old") }
        try await phone.exchange(cloud)
        XCTAssertFalse(phone.library.quotaExceeded)
        XCTAssertEqual(phone.library.unsyncedTurnCount, 0)
        return (phone, cloud)
    }

    func testFullCloudKeepsSavingOnThePhone() async throws {
        let (phone, cloud) = try await fullPhone()
        phone.say("新1", in: "new")
        try await phone.exchange(cloud)
        XCTAssertTrue(phone.library.quotaExceeded)
        XCTAssertTrue(phone.library.showsFullNotice)
        phone.say("新2", in: "new")
        phone.reopen()
        XCTAssertEqual(phone.library.session("new")?.turns.map(\.sourceText), ["新1", "新2"])
        XCTAssertEqual(phone.library.unsyncedTurnCount, 2)
        XCTAssertTrue(phone.library.quotaExceeded)
    }

    func testDeletingOldRecordsSendsTheRestInOrder() async throws {
        for namesOperation in [false, true] {
            let (phone, cloud) = try await fullPhone(max: 4, namesOperation: namesOperation)
            for index in 1...3 { phone.say("新\(index)", in: index < 3 ? "a" : "b") }
            try await phone.exchange(cloud)
            phone.reopen()
            phone.update { $0.delete("old") }
            try await phone.exchange(cloud)
            let texts = await cloud.texts()
            XCTAssertEqual(texts, ["新1", "新2", "新3"])
            XCTAssertFalse(phone.library.quotaExceeded)
            XCTAssertTrue(phone.library.outbox.isEmpty)
            XCTAssertEqual(phone.library.unsyncedTurnCount, 0)
            XCTAssertEqual(phone.library.session("a")?.turns.map(\.sourceText), ["新1", "新2"])
        }
    }

    /// 别的设备删了旧记录：不用在这台手机上做什么，下一次对完就补上。
    func testAnotherDeviceMakingRoom() async throws {
        let (phone, cloud) = try await fullPhone()
        phone.say("新1", in: "new")
        try await phone.exchange(cloud)
        try await cloud.otherDevice([.deleteSession(sessionId: "old")])
        try await phone.exchange(cloud)
        let texts = await cloud.texts()
        XCTAssertEqual(texts, ["新1"])
        XCTAssertFalse(phone.library.quotaExceeded)
        XCTAssertNil(phone.library.session("old"))
        XCTAssertEqual(phone.library.unsyncedTurnCount, 0)
    }

    /// 腾出来的地方不够：放得下的先上去，剩下的接着等，数目是真的，也不会传两遍。
    func testPartOfTheBacklogFits() async throws {
        for namesOperation in [false, true] {
            let phone = newPhone(), cloud = FakeCloud(maxTurns: 4, namesOperation: namesOperation)
            phone.say("小", in: "small")
            for index in 1...3 { phone.say("旧\(index)", in: "old") }
            try await phone.exchange(cloud)
            for index in 1...3 { phone.say("新\(index)", in: "new") }
            try await phone.exchange(cloud)
            XCTAssertEqual(phone.library.unsyncedTurnCount, 3)
            phone.update { $0.dismissFullNotice() }
            phone.update { $0.delete("small") }
            try await phone.exchange(cloud)
            var texts = await cloud.texts()
            XCTAssertEqual(texts, ["旧1", "旧2", "旧3", "新1"])
            XCTAssertEqual(phone.library.unsyncedTurnCount, 2)
            XCTAssertTrue(phone.library.quotaExceeded)
            XCTAssertFalse(phone.library.showsFullNotice, "还是同一次满，不再弹")
            phone.update { $0.delete("old") }
            try await phone.exchange(cloud)
            texts = await cloud.texts()
            XCTAssertEqual(texts, ["新1", "新2", "新3"])
            XCTAssertFalse(phone.library.quotaExceeded)
        }
    }

    /// 已经在云端的，改标题、移项目、删除不被推不动的新句子挡住；没上去的那场，标题和项目跟在第一句后面。
    func testEditsPassTheWaitingSentences() async throws {
        let phone = newPhone(), cloud = FakeCloud(maxTurns: 3)
        phone.say("甲", in: "a")
        phone.say("乙", in: "b")
        phone.say("丙", in: "c")
        try await phone.exchange(cloud)
        phone.say("新1", in: "new")
        try await phone.exchange(cloud)
        phone.update { library in
            let project = library.createProject(name: "项目", color: 1, sourceLanguage: nil, targetLanguage: nil)!
            library.rename("new", to: "没上去的", at: phone.clock)
            library.move("new", to: project.id)
            library.rename("a", to: "已经在云端", at: phone.clock)
            library.move("b", to: project.id)
        }
        let project = try XCTUnwrap(phone.library.projects.first?.id)
        try await phone.exchange(cloud)
        var sessions = await cloud.sessions
        XCTAssertEqual(sessions["a"]?.title, "已经在云端")
        XCTAssertEqual(sessions["b"]?.projectId, project)
        XCTAssertNil(sessions["new"])
        XCTAssertEqual(phone.library.outbox.map(\.kind), [.turnUpsert, .titlePatch, .sessionProject])
        phone.update { $0.delete("c") }
        try await phone.exchange(cloud)
        sessions = await cloud.sessions
        XCTAssertEqual(sessions["c"]?.isDeleted, true)
        XCTAssertEqual(sessions["new"]?.title, "没上去的")
        XCTAssertEqual(sessions["new"]?.projectId, project)
        XCTAssertTrue(phone.library.outbox.isEmpty)
    }

    /// 从甲项目移到乙项目，还没推上去就把乙删了：云端以为它还在甲里。要告诉云端移出来，不然再说一句，它又回到甲。
    func testDeletingTheNewProjectTakesTheRecordOut() async throws {
        let phone = newPhone(), cloud = FakeCloud(maxTurns: 100)
        phone.say("甲", in: "a")
        phone.update { library in
            let first = library.createProject(name: "甲项目", color: 1, sourceLanguage: nil, targetLanguage: nil)!
            library.move("a", to: first.id)
            _ = library.createProject(name: "乙项目", color: 2, sourceLanguage: nil, targetLanguage: nil)
        }
        try await phone.exchange(cloud)
        try await phone.exchange(cloud)
        let old = try XCTUnwrap(phone.library.projects.first { $0.name == "甲项目" }?.id)
        let new = try XCTUnwrap(phone.library.projects.first { $0.name == "乙项目" }?.id)
        var sessions = await cloud.sessions
        XCTAssertEqual(sessions["a"]?.projectId, old)

        phone.update { library in
            library.move("a", to: new)
            library.deleteProject(new)
        }
        XCTAssertNil(phone.library.session("a")?.projectId)
        try await phone.exchange(cloud)
        sessions = await cloud.sessions
        XCTAssertNil(sessions["a"]?.projectId, "云端还在原来的项目里")
        phone.say("乙", in: "a")
        try await phone.exchange(cloud)
        XCTAssertNil(phone.library.session("a")?.projectId, "又回到原来的项目里了")
        XCTAssertTrue(phone.library.outbox.isEmpty)
    }

    /// 乙项目是在别的手机上删的：也一样。
    func testAProjectDeletedElsewhereTakesTheRecordOut() async throws {
        let phone = newPhone(), cloud = FakeCloud(maxTurns: 100)
        phone.say("甲", in: "a")
        phone.update { library in
            let first = library.createProject(name: "甲项目", color: 1, sourceLanguage: nil, targetLanguage: nil)!
            library.move("a", to: first.id)
            _ = library.createProject(name: "乙项目", color: 2, sourceLanguage: nil, targetLanguage: nil)
        }
        try await phone.exchange(cloud)
        try await phone.exchange(cloud)
        let new = try XCTUnwrap(phone.library.projects.first { $0.name == "乙项目" }?.id)
        phone.update { library in
            library.move("a", to: new)
            let date = phone.clock
            library.apply(HistoryPage(changes: [HistoryChange(cursor: library.cursor, project: .init(id: new, createdAt: date, updatedAt: date, deletedAt: date))],
                                      nextCursor: library.cursor, hasMore: false), includesProjects: true)
        }
        try await cloud.otherDevice([.deleteProject(new)])
        try await phone.exchange(cloud)
        let sessions = await cloud.sessions
        XCTAssertNil(sessions["a"]?.projectId, "云端还在原来的项目里")
        XCTAssertNil(phone.library.session("a")?.projectId)
        XCTAssertTrue(phone.library.outbox.isEmpty)
    }

    /// 满着的时候每说一句只拉一次，不重推；隔一小时才再试。
    func testWaitingSentencesAreNotRetriedEveryTime() async throws {
        let (phone, cloud) = try await fullPhone()
        phone.say("新0", in: "new")
        try await phone.exchange(cloud)
        let pushes = await cloud.pushes.count, pulls = await cloud.pulls
        for index in 1...10 {
            phone.say("新\(index)", in: "new")
            try await phone.exchange(cloud)
        }
        var count = await cloud.pushes.count
        XCTAssertEqual(count, pushes)
        let pulled = await cloud.pulls
        XCTAssertEqual(pulled, pulls + 10)
        // 上限放宽了，没有哪台设备删过东西。
        await cloud.setMaxTurns(100)
        phone.clock += HistorySync.retryInterval
        try await phone.exchange(cloud)
        count = await cloud.pushes.count
        XCTAssertEqual(count, pushes + 1)
        XCTAssertFalse(phone.library.quotaExceeded)
        XCTAssertEqual(phone.library.unsyncedTurnCount, 0)
    }

    /// 删掉一场从没推上去的：它的句子不推了，别的照常。
    func testDeletingAConversationThatNeverArrived() async throws {
        let (phone, cloud) = try await fullPhone()
        phone.say("不要了", in: "never")
        phone.say("留着", in: "keep")
        try await phone.exchange(cloud)
        phone.update { $0.rename("never", to: "名字", at: phone.clock) }
        phone.update { $0.delete("never") }
        try await phone.exchange(cloud)
        XCTAssertEqual(phone.library.outbox.map(\.sessionId), ["keep"])
        phone.update { $0.delete("old") }
        try await phone.exchange(cloud)
        let texts = await cloud.texts()
        XCTAssertEqual(texts, ["留着"])
        XCTAssertTrue(phone.library.outbox.isEmpty)
    }

    /// 几千句等着：分批推完，顺序不变，一句不多一句不少。
    func testThousandsOfWaitingSentences() async throws {
        let (phone, cloud) = try await fullPhone()
        let total = 3000
        phone.update { library in
            for index in 0..<total {
                library.record(HistoryTurnRecord(id: "n\(index)", sourceLanguage: "zh", targetLanguage: "en", sourceText: "\(index)",
                                                 translatedText: "T", completedAt: phone.clock.addingTimeInterval(Double(index))),
                               sessionId: "s\(index / 50)", kind: .solo, startedAt: phone.clock)
            }
        }
        try await phone.exchange(cloud)
        XCTAssertEqual(phone.library.unsyncedTurnCount, total)
        await cloud.setMaxTurns(10_000)
        phone.update { $0.delete("old") }
        let before = await cloud.pushes.count
        try await phone.exchange(cloud)
        let texts = await cloud.texts(), pushes = await cloud.pushes.count
        XCTAssertEqual(texts, (0..<total).map(String.init))
        XCTAssertLessThanOrEqual(pushes - before, total / 100 + 2)
        XCTAssertEqual(phone.library.unsyncedTurnCount, 0)
        XCTAssertEqual(phone.library.sessions.reduce(0) { $0 + $1.turns.count }, total)
    }

    /// 界面上每说一句都要算一次：等着的句子多四倍，用时也该差不多四倍。
    /// 测试机有快有慢，不看用了多少秒，只看多出来几倍；每种量二十次取最快的，别的活打断了也不要紧。
    func testMoreWaitingSentencesDoNotSlowEachOther() async throws {
        let few = try await waiting(1000), many = try await waiting(4000)
        let growth = Self.quickest { _ = many.nextBatch(includesProjects: true) } / Self.quickest { _ = few.nextBatch(includesProjects: true) }
        XCTAssertLessThan(growth, 8, "句子多四倍，用时多了 \(growth) 倍")
    }

    /// 上面那条量得出毛病：每一句都从头找一遍时，多四倍就慢十几倍。
    func testGrowthCatchesSearchingFromTheStart() {
        func slow(_ count: Int) -> TimeInterval {
            let ids = (0..<count).map { "s\($0)" }
            return Self.quickest(3) { XCTAssertEqual(ids.filter { ids.contains($0) }.count, count) }
        }
        XCTAssertGreaterThan(slow(2000) / slow(500), 8)
    }

    private static func quickest(_ times: Int = 20, _ body: () -> Void) -> TimeInterval {
        (0..<times).map { _ in
            let started = DispatchTime.now().uptimeNanoseconds
            body()
            return TimeInterval(DispatchTime.now().uptimeNanoseconds - started) / 1e9
        }.min() ?? 0
    }

    /// 云端满着，还有 `count` 句等着推。
    private func waiting(_ count: Int) async throws -> HistoryLibrary {
        let (phone, cloud) = try await fullPhone()
        phone.update { library in
            for index in 0..<count {
                library.record(HistoryTurnRecord(id: "n\(index)", sourceLanguage: "zh", targetLanguage: "en", sourceText: "\(index)",
                                                 translatedText: "T", completedAt: phone.clock.addingTimeInterval(Double(index))),
                               sessionId: "s\(index / 50)", kind: .solo, startedAt: phone.clock)
            }
        }
        try await phone.exchange(cloud)
        XCTAssertEqual(phone.library.unsyncedTurnCount, count)
        return phone.library
    }

    /// 旧服务器回 400 不说是哪一句：对半分着找出来，只跳过那一句，别的都上去，顺序不变。
    func testUnnamedRejectionSkipsOnlyThatSentence() async throws {
        for bad in [0, 137, 249] {
            let phone = newPhone(), cloud = FakeCloud(maxTurns: 1000)
            await cloud.setRefusedTexts(["\(bad)"])
            phone.update { library in
                for index in 0..<250 {
                    library.record(HistoryTurnRecord(id: "b\(index)", sourceLanguage: "zh", targetLanguage: "en", sourceText: "\(index)",
                                                     translatedText: "T", completedAt: phone.clock.addingTimeInterval(Double(index))),
                                   sessionId: "s", kind: .solo, startedAt: phone.clock)
                }
            }
            try await phone.exchange(cloud)
            let texts = await cloud.texts(), pushes = await cloud.pushes.count
            XCTAssertEqual(texts, (0..<250).filter { $0 != bad }.map(String.init), "\(bad)")
            XCTAssertLessThanOrEqual(pushes, 40, "\(bad)")
            XCTAssertTrue(phone.library.outbox.isEmpty)
            XCTAssertEqual(phone.library.unsyncedTurnCount, 1)
            XCTAssertEqual(phone.library.session("s")?.turns.count, 250, "本机内容不动")
        }
    }

    /// 什么都不收是服务器的问题：试几次就停，一句都不丢，好了以后全部补上。
    func testRejectingEverythingKeepsTheQueue() async throws {
        for count in [1, 10] {
            let phone = newPhone(), cloud = FakeCloud(maxTurns: 100)
            for index in 0..<count { phone.say("\(index)", in: "s") }
            await cloud.setRefusedTexts(nil)
            do {
                try await phone.exchange(cloud)
                XCTFail("什么都不收")
            } catch { XCTAssertEqual((error as? CloudAPIError)?.statusCode, 400) }
            let pushes = await cloud.pushes.count
            XCTAssertLessThanOrEqual(pushes, 10)
            XCTAssertEqual(phone.library.outbox.count, count)
            await cloud.setRefusedTexts([])
            try await phone.exchange(cloud)
            let texts = await cloud.texts()
            XCTAssertEqual(texts, (0..<count).map(String.init))
            XCTAssertEqual(phone.library.unsyncedTurnCount, 0)
        }
    }

    /// 上传卡住（408）是网络慢，不是哪一句不行：一次就停，一条都不跳过，下次照原样全部补上。
    func testStuckUploadSkipsNothing() async throws {
        let phone = newPhone(), cloud = FakeCloud(maxTurns: 1000)
        for index in 0..<120 { phone.say("\(index)", in: "s") }
        phone.update { $0.rename("s", to: "标题", at: phone.clock) }
        let queue = phone.library.outbox
        await cloud.setStuck(true)
        for _ in 0..<3 {
            do {
                try await phone.exchange(cloud)
                XCTFail("上传卡住")
            } catch { XCTAssertEqual((error as? CloudAPIError)?.statusCode, 408) }
        }
        let pushes = await cloud.pushes.count
        XCTAssertEqual(pushes, 3)
        XCTAssertEqual(phone.library.outbox.map(\.operationId), queue.map(\.operationId))
        await cloud.setStuck(false)
        try await phone.exchange(cloud)
        let texts = await cloud.texts(), title = await cloud.sessions["s"]?.title
        XCTAssertEqual(texts, (0..<120).map(String.init))
        XCTAssertEqual(title, "标题")
        XCTAssertTrue(phone.library.outbox.isEmpty)
        XCTAssertEqual(phone.library.unsyncedTurnCount, 0)
    }

    /// 断网没推上去的也算没同步。
    func testOfflineSentencesCountAsUnsynced() async throws {
        let phone = newPhone(), cloud = FakeCloud(maxTurns: 10)
        await cloud.setOffline(true)
        phone.say("一", in: "s")
        phone.say("二", in: "s")
        do {
            try await phone.exchange(cloud)
            XCTFail("断着网")
        } catch { XCTAssertTrue(error is URLError) }
        XCTAssertEqual(phone.library.unsyncedTurnCount, 2)
        XCTAssertFalse(phone.library.quotaExceeded)
        await cloud.setOffline(false)
        try await phone.exchange(cloud)
        XCTAssertEqual(phone.library.unsyncedTurnCount, 0)
    }

    /// 推到一半换了人：回来的结果作废，不写进新的人的存档。
    func testResultsAreDroppedAfterSigningOut() async throws {
        let (phone, cloud) = try await fullPhone()
        phone.say("新", in: "new")
        await cloud.setMaxTurns(10)
        let before = phone.library
        var checks = 0
        do {
            // 推之前还在，回来时已经退出了。
            try await phone.sync.exchange(with: cloud, host: phone) {
                checks += 1
                return checks < 2
            }
            XCTFail("已经退出了")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(phone.library, before)
        let texts = await cloud.texts()
        XCTAssertTrue(texts.contains("新"))
    }

    /// 点过「去清理」，重开 App 也不再弹；下一次再满才弹。
    // MARK: - 接着翻的那条在别的设备上被删了

    /// 旧的一条传上去了；点回来，新说一句。
    private func continuing(leaves: Bool = false) async throws -> (Phone, FakeCloud) {
        let phone = newPhone(), cloud = FakeCloud(maxTurns: 100, namesOperation: true)
        phone.say("旧1", in: "old")
        phone.say("旧2", in: "old")
        try await phone.exchange(cloud)
        phone.update { $0.keepWriting(to: "old") }
        phone.say("新1", in: "old", isAdded: true)
        if leaves { phone.update { $0.stopWriting() } }
        return (phone, cloud)
    }

    private func texts(_ phone: Phone) -> [[String]] { phone.library.sessions.map { $0.turns.map(\.sourceText) } }

    /// 翻到一半，同步来了删除（推新句子时服务器回 409）：刚说的那句另起一条，再说一句也在，两句都传上去。旧句子不回来。
    func testNewSentencesOutliveADeletionElsewhere() async throws {
        let (phone, cloud) = try await continuing()
        try await cloud.otherDevice([.deleteSession(sessionId: "old")])
        try await phone.exchange(cloud)
        let fresh = phone.library.current("old")
        XCTAssertNotEqual(fresh, "old")
        XCTAssertEqual(texts(phone), [["新1"]])

        phone.say("新2", in: phone.library.current("old"), isAdded: true)
        try await phone.exchange(cloud)
        XCTAssertEqual(texts(phone), [["新1", "新2"]], "同一条，不散成两条")
        XCTAssertEqual(phone.library.sessions.first?.id, fresh)
        XCTAssertEqual(phone.library.unsyncedTurnCount, 0)
        let online = await cloud.texts()
        XCTAssertEqual(online, ["新1", "新2"])
        phone.reopen()
        XCTAssertEqual(texts(phone), [["新1", "新2"]])
    }

    /// 这次说的已经传上去、还在屏幕上接着翻：一样留着。
    func testUploadedSentencesStayWhileStillTalking() async throws {
        let (phone, cloud) = try await continuing()
        try await phone.exchange(cloud)
        try await cloud.otherDevice([.deleteSession(sessionId: "old")])
        try await phone.exchange(cloud)
        XCTAssertEqual(texts(phone), [["新1"]])
        let online = await cloud.texts()
        XCTAssertEqual(online, ["新1"])
    }

    /// 没网时说的，App 关过再开，联网才知道被删了：新句子还在。
    func testOfflineSentencesOutliveADeletionAfterReopening() async throws {
        let (phone, cloud) = try await continuing(leaves: true)
        try await cloud.otherDevice([.deleteSession(sessionId: "old")])
        phone.reopen()
        try await phone.exchange(cloud)
        XCTAssertEqual(texts(phone), [["新1"]])
        let online = await cloud.texts()
        XCTAssertEqual(online, ["新1"])
    }

    /// 都传上去了、也离开了，后来在别处删掉：是真的不要了，不冒回来。
    func testFinishedRecordStaysDeleted() async throws {
        let (phone, cloud) = try await continuing(leaves: true)
        try await phone.exchange(cloud)
        try await cloud.otherDevice([.deleteSession(sessionId: "old")])
        try await phone.exchange(cloud)
        XCTAssertEqual(texts(phone), [])
    }

    /// 在这台手机上自己删的：新句子跟着删，不另起。
    func testDeletingItHereTakesTheNewSentencesToo() async throws {
        let (phone, cloud) = try await continuing()
        phone.update { $0.delete("old") }
        try await phone.exchange(cloud)
        XCTAssertEqual(texts(phone), [])
    }

    /// 同一句后来又存一遍（编号还是原来的），不多出一句；另起的那条又被删，再换一条。
    func testMovedSentenceIsNotSavedTwice() async throws {
        let (phone, cloud) = try await continuing()
        let turn = try XCTUnwrap(phone.library.session("old")?.turns.last)
        try await cloud.otherDevice([.deleteSession(sessionId: "old")])
        try await phone.exchange(cloud)
        let second = phone.library.current("old")
        phone.update { _ = $0.record(turn, sessionId: second, kind: .solo, startedAt: turn.completedAt, isAdded: true) }
        XCTAssertEqual(texts(phone), [["新1"]])
        try await phone.exchange(cloud)
        try await cloud.otherDevice([.deleteSession(sessionId: second)])
        try await phone.exchange(cloud)
        XCTAssertEqual(texts(phone), [["新1"]])
        XCTAssertNotEqual(phone.library.current("old"), second)
        phone.update { _ = $0.record(turn, sessionId: $0.current("old"), kind: .solo, startedAt: turn.completedAt, isAdded: true) }
        XCTAssertEqual(texts(phone), [["新1"]])
    }

    /// 一段对话录过音，前面的已经存了、传了，还在屏幕上接着说：那条在别处被删，这一段说的都留着。
    /// 它不是点回来接着翻的，「最近使用」照旧写第一句。
    func testRecordedTalkOutlivesADeletionElsewhere() async throws {
        let phone = newPhone(), cloud = FakeCloud(maxTurns: 100, namesOperation: true)
        phone.update { $0.keepWriting(to: "talk") }
        phone.say("一", in: "talk", isKept: true)
        try await phone.exchange(cloud)
        try await cloud.otherDevice([.deleteSession(sessionId: "talk")])
        try await phone.exchange(cloud)
        phone.say("二", in: phone.library.current("talk"), isKept: true)
        XCTAssertEqual(texts(phone), [["一", "二"]])
        XCTAssertEqual(phone.library.recentSessions().first?.recentSentence, "一")
        XCTAssertNil(phone.library.sessions.first?.continuedAt)

        phone.update { $0.stopWriting() }
        try await phone.exchange(cloud)
        try await cloud.otherDevice([.deleteSession(sessionId: phone.library.current("talk"))])
        try await phone.exchange(cloud)
        XCTAssertEqual(texts(phone), [], "传完、离开了再删，是真的不要了")
    }

    /// 「最近使用」：接着翻过的提到最前面，写最新的一句和最近的时间；存档里开始的那天不变。
    func testContinuedRecordComesFirst() {
        let phone = newPhone()
        phone.say("甲1", in: "a")
        phone.say("乙1", in: "b")
        phone.say("丙1", in: "c")
        XCTAssertEqual(phone.library.recentSessions().map(\.id), ["c", "b", "a"])
        let started = phone.library.session("a")?.createdAt
        phone.clock += 86_400
        let later = phone.clock
        phone.say("甲2", in: "a", isAdded: true)
        phone.reopen()
        let recents = phone.library.recentSessions()
        XCTAssertEqual(recents.map(\.id), ["a", "c", "b"])
        XCTAssertEqual(recents.map(\.recentSentence), ["甲2", "丙1", "乙1"])
        XCTAssertEqual(recents.first?.usedAt, later)
        XCTAssertEqual(recents.first?.createdAt, started)
        XCTAssertEqual(phone.library.visibleSessions().map(\.id), ["c", "b", "a"], "存档的先后不变")
    }

    func testNoticeStaysDismissedUntilTheNextTime() async throws {
        let (phone, cloud) = try await fullPhone()
        phone.say("新", in: "new")
        try await phone.exchange(cloud)
        phone.update { $0.dismissFullNotice() }
        phone.reopen()
        phone.say("又一句", in: "new")
        try await phone.exchange(cloud)
        XCTAssertTrue(phone.library.quotaExceeded)
        XCTAssertFalse(phone.library.showsFullNotice)
        phone.update { $0.delete("old") }
        try await phone.exchange(cloud)
        XCTAssertFalse(phone.library.quotaExceeded)
        phone.say("三", in: "new")
        phone.say("四", in: "new")
        try await phone.exchange(cloud)
        XCTAssertTrue(phone.library.showsFullNotice)
    }
}

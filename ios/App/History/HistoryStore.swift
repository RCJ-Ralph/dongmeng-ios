import Foundation
import Network
import UIKit
import LiveTransCore

/// 本机翻译记录 + 云端同步。数据和合并规则在 `HistoryLibrary`（LiveTransCore），这里管存盘和联网。
///
/// 存盘：Application Support 里一个 JSON 文件，用 iOS 数据保护加密（设备第一次解锁后可读，
/// 锁屏时后台录音也能写）。安卓端是自己用 Keystore 加密，iOS 用系统的文件保护做同样的事。
/// 云端：服务器没开历史（404）就只存本机，界面照常用。
@MainActor
final class HistoryStore: ObservableObject, HistorySyncHost {
    enum SyncState: Equatable {
        case idle
        case syncing
        case synced
        /// 服务器没开云端历史（接口 404）。
        case unavailable
        /// 云端历史满了：新的只在本机，排着等补传。
        case full
        case failed(String)
    }

    struct ReservedProject: Equatable {
        /// nil 是不放进项目。
        var id: String?
    }

    /// 取走「在此项目新建翻译」定的项目，交给正在收尾的那段对话。
    func reservePendingProject() -> ReservedProject {
        defer { pendingProject = nil }
        return ReservedProject(id: pendingProject)
    }

    /// 手指碰着菜单里的一个项目时，先备好它里面的记录。
    let projectPrep = PagePrep<[ArchiveEntry]>()
    @Published private(set) var library: HistoryLibrary {
        didSet {
            revision += 1
            projectPrep.clear()
            cachedEntries = nil
            cachedArchive = nil
            cachedText = nil
            if showsCloudFull != library.showsFullNotice { showsCloudFull = library.showsFullNotice }
        }
    }
    /// 看得到的记录改过几回。搜索页看它变了就再搜一遍，不用把整份记录比一遍。
    private(set) var revision = 0
    /// 翻译界面要不要提示「云端历史已满」。
    @Published private(set) var showsCloudFull = false
    @Published private(set) var syncState: SyncState = .idle
    /// 有一轮没存进本机（写盘失败）。翻译界面顶部提示「部分文字未能保存到本机」。
    @Published var saveFailed = false

    /// 「在此项目新建翻译」：下一段新开的翻译放进这个项目（建会话时就放进去，之后清掉）。
    @Published var pendingProject: String?

    /// 存档几页共用的一份：记录变了才重排，左右滑的每一帧不再从头算。刚移除、还能撤销的那一条不在里面。
    var archive: ArchiveIndex {
        if let cachedArchive { return cachedArchive }
        let entries = cachedEntries ?? ArchiveData.entries(library), hidden = pendingDeletion?.id
        cachedEntries = entries
        let index = ArchiveIndex(hidden == nil ? entries : entries.filter { $0.id != hidden })
        cachedArchive = index
        return index
    }
    private var cachedEntries: [ArchiveEntry]?
    private var cachedArchive: ArchiveIndex?
    private var cachedText: String?

    /// 「分享全部历史」的文字，同样记录变了才重拼。刚移除、还能撤销的那一条不算。
    var sharedText: String {
        if let cachedText { return cachedText }
        let text = HistoryExport.text(library.visibleSessions().filter { $0.id != pendingDeletion?.id })
        cachedText = text
        return text
    }

    /// 本机一条都没有、云端也还没拉下来：空的那一页要说清楚，不能说成「没有记录」。
    var cloudNote: String? {
        guard library.sessions.isEmpty, library.projects.isEmpty else { return nil }
        switch syncState {
        case .syncing: return "正在取回云端的记录…"
        case .failed(let message): return "还没取回云端的记录。\(message)"
        case .idle, .synced, .unavailable, .full: return nil
        }
    }

    /// 存档里的「今天」。示例数据固定在 2026-12-05，和示例记录同一天。
    var now: Date { previewNow ?? Date() }
    private var previewNow: Date?

    /// 录音文件，只在这台手机上；文件夹建不出来时是 nil。
    let recordings: RecordingFiles?
    /// 正在压缩的录音（文件名），压好才能播。
    @Published private(set) var processing: Set<String> = []
    /// 正在把几段拼成一整段的记录（会话编号）。
    @Published private(set) var joining: Set<String> = []
    private let encoder = DispatchQueue(label: "com.livetrans.ios.recording-encoder", qos: .utility)

    /// 屏幕上还没存的，`TranslationController` 随时给最新的一份。App 被关掉的话，下次打开存进存档，见 `UnsavedTalk`。
    private var live: [UnsavedTalk] = []

    private let api: CloudAPIClient?
    private let file: HistoryFile?
    /// 手机重启后还没解锁过，存档文件暂时读不了：先不写、不同步，能读了再读进来。
    private var isLocked = false
    private var syncTask: Task<Void, Never>?
    /// 换账户清空本机记录时加一；还没回来的那次同步看到变了就作废，不会把上一个人的记录写回来。
    private var epoch = 0
    /// 同步到一半又有新内容要推：这次完了再跑一次。
    private var needsSync = false
    private let network = NWPathMonitor()
    /// 打开 App 时先当作有网，免得一启动就多推一次。
    private var wasOnline = true
    /// 本机的记录是谁的，`AppModel` 写。
    static let ownerKey = "lt.historyOwner"
    private var syncer = HistorySync()

    init(api: CloudAPIClient?, fileURL: URL? = HistoryStore.defaultFileURL,
         recordingsFolder: URL? = RecordingFiles.defaultFolder) {
        self.api = api
        let file = fileURL.map(HistoryFile.init)
        self.file = file
        recordings = RecordingFiles(folder: recordingsFolder)
        switch file?.load() ?? .empty {
        case .library(let saved): library = saved
        case .empty: library = HistoryLibrary()
        case .locked:
            library = HistoryLibrary()
            isLocked = true
        }
        if !isLocked, let file {
            if let saved = file.loadUnsaved() { saveEarlier(saved) } else { isLocked = true }
        }
        showsCloudFull = library.showsFullNotice
        // 过了零点、换了时区：「今天」「昨天」和每条归在哪天都要重算。
        for name in [UIApplication.significantTimeChangeNotification, Notification.Name.NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.cachedEntries = nil
                    self?.cachedArchive = nil
                    self?.cachedText = nil
                    self?.objectWillChange.send()
                }
            }
        }
        guard file != nil else {
            recoverRecordings()
            return
        }
        let center = NotificationCenter.default
        for name in [UIApplication.protectedDataDidBecomeAvailableNotification, UIApplication.didBecomeActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.unlock() }
            }
        }
        // 退到后台后系统随时会关掉 App，排着的先写完。
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.file?.flush() }
        }
        if !isLocked { recoverRecordings() }
        guard api != nil else { return }
        // 断网时没推上去的，连上了自己再推，「网络不可用」也跟着消失。
        network.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(isOnline) }
        }
        network.start(queue: .global(qos: .utility))
    }

    deinit { network.cancel() }

    /// 断过网，刚连上。没取到内容的页面听到了再取一次。
    nonisolated static let cameOnline = Notification.Name("lt.cameOnline")

    private func networkChanged(_ isOnline: Bool) {
        defer { wasOnline = isOnline }
        guard isOnline, !wasOnline else { return }
        scheduleSync()
        NotificationCenter.default.post(name: Self.cameOnline, object: nil)
    }

    private func unlock() {
        guard isLocked, let file else { return }
        let contents = file.load()
        guard contents != .locked, let talks = file.loadUnsaved() else { return }
        if case .library(let saved) = contents { library = saved }
        isLocked = false
        saveEarlier(talks)
        recoverRecordings()
    }

    /// 截图和预览用：内存里的示例记录，不存盘、不联网。
    static func preview() -> HistoryStore {
        // 示例录音放临时文件夹，每次打开都重来，碰不到真的录音。
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("preview-recordings", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let store = HistoryStore(api: nil, fileURL: nil, recordingsFolder: folder)
        // 本地时间 2026-12-05，存档月历和单日时间轴照设计稿那天（20:1445 / 21:17104）摆。
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 5)) ?? Date(timeIntervalSince1970: 1_796_428_800)
        func at(_ hour: Int, _ minute: Int) -> Date { day.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60)) }
        store.previewNow = at(22, 0)
        var isOld = false
        #if DEBUG || PREVIEW_BYPASS
        // 界面测试用 `-LTOldRecords YES`：都当作以前同步来的，不知道是哪种主屏，从菜单点开还是进详情。
        isOld = UserDefaults.standard.bool(forKey: "LTOldRecords")
        #endif
        func add(_ id: String, _ kind: HistorySessionRecord.Kind, start: Date, _ turns: [(String, String, String, String, Date)], title: String?) {
            let place: HistorySessionRecord.Kind = isOld ? .synced : kind
            for turn in turns {
                store.library.record(HistoryTurnRecord(sourceLanguage: turn.0, targetLanguage: turn.1, sourceText: turn.2,
                                                       translatedText: turn.3, completedAt: turn.4),
                                     sessionId: id, kind: place, startedAt: start)
            }
            if let title { store.library.rename(id, to: title, at: start) }
        }
        add("preview-solo", .solo, start: at(8, 0), [
            ("zh", "en", "您好，请问这批货什么时候到港？", "Hello, when will this shipment arrive at the port?", at(8, 1)),
            ("zh", "en", "这批货为什么延迟了？", "Why has this shipment been delayed?", at(8, 12)),
            ("zh", "en", "海关最近查得比较严。", "Customs inspections have been stricter recently.", at(8, 25)),
        ], title: "港口提货")
        var portTurns = [
            ("zh", "en", "船期确认了吗？", "Has the sailing schedule been confirmed?", at(9, 6)),
            ("en", "zh", "The vessel arrives on Thursday morning.", "船周四上午到港。", at(9, 30)),
            ("zh", "en", "那我们周四下午去提柜。", "Then we will pick up the container on Thursday afternoon.", at(9, 50)),
        ]
        #if DEBUG || PREVIEW_BYPASS
        if DemoLibrary.isOn { portTurns = DemoLibrary.port.map { ($0.from, $0.to, $0.source, $0.translation, at(9, 5 + $0.minute)) } }
        #endif
        // 界面测试用 `-LTRecordAt 23:59` 换个钟点。
        let given = (UserDefaults.standard.string(forKey: "LTRecordAt") ?? "").split(separator: ":").compactMap { Int($0) }
        let time = given.count == 2 ? given : [9, 5]
        add("preview-port", .solo, start: at(time[0], time[1]), portTurns, title: "港口到货时间确认")
        add("preview-customs", .solo, start: at(10, 40), [
            ("zh", "ja", "报关单还缺一份原产地证明。", "通関書類には原産地証明書がもう一部必要です。", at(11, 0)),
        ], title: "清关文件准备")
        add("preview-sample", .solo, start: at(10, 50), [
            ("zh", "ko", "样品的颜色和合同不一致。", "샘플 색상이 계약서와 다릅니다.", at(11, 40)),
        ], title: "样品质检反馈")
        add("preview-quote", .solo, start: at(13, 20), [
            ("zh", "vi", "这个报价能再低一点吗？", "Giá này có thể thấp hơn một chút không?", at(14, 35)),
        ], title: "供应商报价沟通")
        add("preview-f2f", .faceToFace, start: at(21, 49), [
            ("zh", "fr", "请问洗手间在哪里？", "Où sont les toilettes, s'il vous plaît ?", at(21, 49)),
            ("fr", "zh", "Au bout du couloir, à gauche.", "走廊尽头左手边。", at(21, 50)),
        ], title: nil)
        // 两个项目，照设计稿（21:14478）：港口三条进「海防港 · 进口」，样品和报价进「样品与质检」，面对面那条不在项目里。
        if let port = store.library.createProject(name: "海防港 · 进口", color: 0xC99A5B, sourceLanguage: "zh", targetLanguage: "en"),
           let sample = store.library.createProject(name: "样品与质检", color: 0xA88DB5, sourceLanguage: "zh", targetLanguage: "ko") {
            for id in ["preview-solo", "preview-port", "preview-customs"] { store.library.move(id, to: port.id) }
            for id in ["preview-sample", "preview-quote"] { store.library.move(id, to: sample.id) }
        }
        #if DEBUG || PREVIEW_BYPASS
        if DemoLibrary.isOn {
            let projects = DemoLibrary.projects.map {
                store.library.createProject(name: $0.name, color: $0.color, sourceLanguage: "zh", targetLanguage: $0.target)?.id
            }
            for (index, talk) in DemoLibrary.talks.enumerated() {
                guard let start = Calendar.current.date(from: DateComponents(year: 2026, month: talk.month, day: talk.day,
                                                                             hour: talk.hour, minute: talk.minute)) else { continue }
                add("demo-\(index)", talk.isFace ? .faceToFace : .solo, start: start, [
                    ("zh", talk.target, talk.source, talk.translation, start.addingTimeInterval(TimeInterval(talk.length * 60))),
                ], title: talk.title)
                if let project = talk.project.flatMap({ projects[$0] }) { store.library.move("demo-\(index)", to: project) }
            }
        }
        #endif
        // 「港口到货时间确认」带一段 12 秒的示例录音。
        let sample = RecordingName(sessionId: "preview-port", kind: .solo, startedAt: at(9, 5))
        if let files = store.recordings {
            let tone = RecordingFiles.sampleTone(seconds: 12)
            if (try? tone.withUnsafeBytes { Data($0) }.write(to: files.raw(sample))) != nil {
                store.saveRecording(sample, seconds: 12)
            }
            #if DEBUG
            // 界面测试用：`-LTTakes YES` 晚上又接着录了 6 秒，这条就有两段。
            let later = RecordingName(sessionId: "preview-port", kind: .solo, startedAt: at(20, 10))
            if UserDefaults.standard.bool(forKey: "LTTakes"),
               (try? RecordingFiles.sampleTone(seconds: 6).withUnsafeBytes { Data($0) }.write(to: files.raw(later))) != nil {
                store.saveRecording(later, seconds: 6)
            }
            // `-LTJoined YES`（和上面那个一起用）：前两段已经拼成了整段，后来又录了 4 秒，等着「更新整段」。
            let newest = RecordingName(sessionId: "preview-port", kind: .solo, startedAt: at(20, 40))
            if UserDefaults.standard.bool(forKey: "LTJoined") {
                store.join("preview-port")
                if (try? RecordingFiles.sampleTone(seconds: 4).withUnsafeBytes { Data($0) }.write(to: files.raw(newest))) != nil {
                    store.saveRecording(newest, seconds: 4)
                }
            }
            #endif
        }
        // 示例都当作已经同步过。
        store.library.acknowledge(store.library.outbox)
        #if DEBUG || PREVIEW_BYPASS
        // 界面测试用：`-LTUnsynced 126` 有这么多句没同步，`-LTCloudFull YES` 云端满着，`-LTNoRecordings YES` 没有录音。
        let options = UserDefaults.standard
        for index in 0..<max(0, options.integer(forKey: "LTUnsynced")) {
            store.library.record(HistoryTurnRecord(sourceLanguage: "zh", targetLanguage: "en", sourceText: "第 \(index + 1) 句",
                                                   translatedText: "Sentence \(index + 1)", completedAt: at(21, 55)),
                                 sessionId: "preview-unsynced", kind: isOld ? .synced : .solo, startedAt: at(21, 54))
        }
        if options.bool(forKey: "LTCloudFull") {
            store.library.markFull()
            store.syncState = .full
        }
        if options.bool(forKey: "LTNoRecordings") { store.library.delete("preview-port") }
        #endif
        return store
    }

    nonisolated static var defaultFileURL: URL? {
        guard let folder = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: true) else { return nil }
        return folder.appendingPathComponent("history.json")
    }

    // MARK: - 写

    /// 翻译会话里一轮定稿了。
    /// `project`：这段对话结束时就定好的项目，迟到的句子用它，不占下一段对话的 `pendingProject`。
    func record(_ turn: HistoryTurnRecord, sessionId: String, kind: HistorySessionRecord.Kind, startedAt: Date,
                project: ReservedProject? = nil) {
        let original = sessionId
        let sessionId = library.current(sessionId)
        let isNew = library.session(sessionId) == nil
        let target = project == nil ? pendingProject : project?.id
        // 正往里存的那条被删了，另起的这条从这一句算起，不挂在原来那天。
        let startedAt = isNew && original != sessionId && kept.contains(original) ? turn.spokenAt ?? turn.completedAt : startedAt
        // 只有删掉的会话会返回 false：是用户自己删的，不提示「未能保存」。
        guard library.record(turn, sessionId: sessionId, kind: kind, startedAt: startedAt,
                             projectId: isNew ? target : nil, isAdded: continued.contains(original), isKept: kept.contains(original)) else { return }
        if isNew, project == nil { pendingProject = nil }
        saveFailed = false
        persist()
        scheduleSync()
    }

    // MARK: - 没保存的句子

    /// 屏幕上还没存的换成这些。每翻好一句、存了、不要了都来一次，马上写进手机。
    func keepUnsaved(_ talks: [UnsavedTalk]) {
        let talks = talks.map { talk in
            var talk = talk
            talk.projectId = pendingProject
            if kept.contains(talk.id) { talk.isWritten = true }
            return talk
        }
        guard talks != live else { return }
        live = talks
        persistUnsaved()
    }

    /// 上次没保存、App 就被关掉的：直接存进存档，不问、不提示。
    private func saveEarlier(_ talks: [UnsavedTalk]) {
        guard !talks.isEmpty || !live.isEmpty else { return }
        // 先写存档，再收留底：中间哪一刻被关掉，下次打开都不会少、也不会存成两份。
        let isNew = library.recover(talks)
        if isNew { persist() }
        persistUnsaved()
        // 登录着的还是记录的主人才推上去；换了人的由 `AppModel` 先问、再清。
        guard isNew, let user = api?.signedInUserID, UserDefaults.standard.string(forKey: Self.ownerKey)?.lowercased() == user.lowercased() else { return }
        scheduleSync()
    }

    private func persistUnsaved() {
        guard let file, !isLocked else { return }
        file.save(unsaved: live)
    }

    /// 点过「去清理」：同一次满不再提醒。
    func dismissCloudFull() { update { $0.dismissFullNotice() } }

    /// 退出登录会丢掉的东西。
    struct Unsynced: Identifiable {
        var id: Int { turns }
        /// 还没到云端的句子。
        var turns: Int
        var hasRecordings: Bool
    }

    /// 还有文字没同步时，退出登录前要说清楚；都同步了是 nil。`onScreen`：主屏上翻好了、还没存进来的句数，也会丢。
    /// 上次没存就关掉的，打开时已经存进来了，不另算。
    func unsynced(onScreen: Int) -> Unsynced? {
        let turns = library.unsyncedTurnCount + onScreen
        return turns > 0 ? Unsynced(turns: turns, hasRecordings: library.hasRecordings || liveRecording != nil) : nil
    }

    /// 换一个人登录会清掉的：没同步的句子、录音、改名和项目这些没推上去的改动。
    /// 存档文件还读不了时当作都有：宁可多问一次。
    func leftovers(onScreen: Int) -> (turns: Int, hasRecordings: Bool, hasChanges: Bool) {
        unlock()
        let hasRecordings = isLocked || library.hasRecordings || liveRecording != nil || recordings?.unfinished().isEmpty == false
        return (library.unsyncedTurnCount + onScreen, hasRecordings, !library.outbox.isEmpty)
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 界面测试看的：留底和存档里各有哪几段，几句、什么时候说的、在哪个项目。
    var talksForTest: String {
        func list(_ talks: [(kind: HistorySessionRecord.Kind, count: Int, start: Date, project: String?)]) -> String {
            talks.map { "\($0.kind.rawValue)\($0.count)句@\(Int($0.start.timeIntervalSince1970.rounded()))#\(library.project($0.project)?.name ?? "无")" }
                .sorted().joined(separator: ",")
        }
        return "留底[\(list(live.map { ($0.kind, $0.turns.count, $0.startedAt, $0.projectId) }))] " +
            "存档[\(list(library.sessions.map { ($0.kind, $0.turns.count, $0.createdAt, $0.projectId) }))]"
    }

    /// 界面测试用：先有这么多句没同步，和一条文字同步过、带录音的。
    func leaveForTest(turns: Int, hasAudio: Bool) {
        let started = Date().addingTimeInterval(-3600)
        func add(_ index: Int, to session: String) {
            library.record(HistoryTurnRecord(sourceLanguage: "zh", targetLanguage: "en", sourceText: "第 \(index) 句",
                                             translatedText: "Sentence \(index)", completedAt: started),
                           sessionId: session, kind: .solo, startedAt: started)
        }
        if hasAudio, let files = recordings {
            let name = RecordingName(sessionId: "test-audio", kind: .solo, startedAt: started)
            add(0, to: name.sessionId)
            library.acknowledge(library.outbox)
            if (try? RecordingFiles.sampleTone(seconds: 2).withUnsafeBytes { Data($0) }.write(to: files.raw(name))) != nil {
                saveRecording(name, seconds: 2)
            }
        }
        for index in 0..<max(0, turns) { add(index + 1, to: "test-unsynced") }
        persist()
    }
    #endif

    // MARK: - 录音

    /// 正在录的那一段：声音还在往文件里写，不能拿去压，也不能删。
    @Published var liveTake: RecordingName?
    /// 它存进哪一条（会话编号）。
    var liveRecording: String? { liveTake?.sessionId }
    /// 点回来接着翻过的几条（会话编号）。离开以后也记着：最后一句可能还在翻。
    private var continued: Set<String> = []
    /// 上面那几条，加上录过音、前面已经存了的：删掉以后再说的另起一条。
    private var kept: Set<String> = []

    /// 这一条正在录音，停下以后才能删。
    func isRecording(_ sessionId: String) -> Bool {
        guard let liveRecording else { return false }
        return sessionId == library.current(liveRecording)
    }

    /// 点回一条旧记录：从现在起，新句子都存进它。
    func continueWriting(to sessionId: String) {
        library.keepWriting(to: sessionId)
        continued.insert(sessionId)
        kept.insert(sessionId)
    }

    /// 这一段还没结束就先存了一部分（开始录音）：后面说的都存进同一条。
    func keepWriting(to sessionId: String) {
        guard kept.insert(sessionId).inserted else { return }
        library.keepWriting(to: sessionId)
    }

    /// 这一段结束了。
    func stopWriting() { if library.isWriting { library.stopWriting() } }

    /// 正在录的、正往里存的那一条被删了：从那时起另开一条，录音和后面的话都存进新的。
    private func renewLiveRecording() {
        for id in kept.union([liveRecording].compactMap { $0 }) where library.tombstones.contains(library.current(id)) {
            library.renew(id)
        }
        // 声音文件马上跟着改名：新旧编号不存盘，这时 App 被关掉，下次打开还认旧名字的话，会当成删掉的录音清掉。
        guard let take = liveTake else { return }
        var name = take
        name.sessionId = library.current(take.sessionId)
        if name != take, recordings?.rename(take, to: name) == true { liveTake = name }
    }

    /// 录音停了：记进存档，再在后台压小。录的时候这一条被删掉了就不存，返回 false。
    @discardableResult
    func saveRecording(_ recorded: RecordingName, seconds: Double) -> Bool {
        var name = recorded
        let current = library.current(recorded.sessionId)
        if current != recorded.sessionId {
            name.sessionId = current
            recordings?.rename(recorded, to: name)
        }
        let isNew = library.session(name.sessionId) == nil
        guard library.addRecording(sessionId: name.sessionId, kind: name.kind, startedAt: name.startedAt, seconds: seconds,
                                   projectId: isNew ? pendingProject : nil) else {
            // 录的时候这条已经被删掉了。
            recordings?.delete(name.sessionId)
            return false
        }
        if isNew { pendingProject = nil }
        persist()
        encode(name)
        return true
    }

    /// 能播的声音文件（`RecordingTake.fileName`、`RecordingName.joined`）；没有、还没压好时是 nil。
    func audio(_ fileName: String) -> URL? {
        guard let recordings, recordings.hasAudio(fileName) else { return nil }
        return recordings.audio(fileName)
    }

    /// 上次没压成的，打开这条记录时再试一次。正在录的那一段不碰。
    func prepareAudio(_ sessionId: String) {
        for name in recordings?.unfinished() ?? [] where name.sessionId == sessionId && !isLive(name) { encode(name) }
    }

    /// 文件名里的时间只到毫秒，按文件名认。
    private func isLive(_ name: RecordingName) -> Bool { name.text == liveTake?.text }

    /// 把现在有的几段拼成一整段，已经有一整段就换成新的。分段都留着；拼不成，原来的整段也还在。
    func join(_ sessionId: String) {
        guard let recordings, let takes = library.session(sessionId)?.recordings, takes.count > 1,
              joining.insert(sessionId).inserted else { return }
        let output = RecordingName.joined(sessionId)
        encoder.async {
            #if DEBUG
            // 界面测试用：`-LTJoinStall 12` 拼得慢，当作录音很长。
            Thread.sleep(forTimeInterval: max(0, UserDefaults.standard.double(forKey: "LTJoinStall")))
            #endif
            let seconds = try? recordings.join(takes.map(\.fileName), as: output)
            Task { @MainActor [weak self] in
                guard let self else { return }
                joining.remove(sessionId)
                guard let seconds else { return }
                if library.setJoined(sessionId, count: takes.count, seconds: seconds) {
                    persist()
                } else {
                    // 拼的时候这条被删了。
                    recordings.removeAudio(output)
                }
            }
        }
    }

    /// 只删整段，分段留着。
    func removeJoined(_ sessionId: String) {
        library.removeJoined(sessionId)
        recordings?.removeAudio(RecordingName.joined(sessionId))
        persist()
    }

    /// 上次录到一半、压到一半 App 就关了：放回存档，接着压。
    private func recoverRecordings() {
        guard let recordings else { return }
        // 和压录音排同一个队，不会碰到正在写的。
        encoder.async { recordings.removeHalves() }
        for name in recordings.unfinished() where !isLive(name) {
            let seconds = recordings.seconds(ofRaw: name)
            if seconds < 1 { recordings.discard(name) } else { saveRecording(name, seconds: seconds) }
        }
    }

    private func encode(_ name: RecordingName) {
        guard let recordings, processing.insert(name.take).inserted else { return }
        encoder.async {
            try? recordings.encode(name)
            Task { @MainActor [weak self] in
                guard let self else { return }
                processing.remove(name.take)
                // 压的时候这条被删了，把刚压好的也清掉。
                if library.session(name.sessionId) == nil { recordings.delete(name.sessionId) }
            }
        }
    }

    func rename(_ sessionId: String, to title: String) {
        library.rename(sessionId, to: title, at: Date())
        persist()
        scheduleSync()
    }

    func delete(_ sessionId: String) {
        guard !isRecording(sessionId) else { return }
        library.delete(sessionId)
        renewLiveRecording()
        recordings?.delete(sessionId)
        persist()
        scheduleSync()
    }

    /// 刚从「历史」列表里拿掉、还能撤销的那一条。放在这里：这几秒里点开别的记录看，不算放弃撤销。
    @Published private(set) var pendingDeletion: HistorySessionRecord? {
        didSet {
            guard pendingDeletion?.id != oldValue?.id else { return }
            revision += 1
            cachedArchive = nil
            cachedText = nil
        }
    }
    private var deletionTask: Task<Void, Never>?

    /// 先从列表里拿掉，过几秒真删。再删别的会话时，上一条立刻删掉。
    func scheduleDeletion(_ session: HistorySessionRecord, after seconds: Int) {
        // 同一条连点了两下：还是等着，不能把第一下当真删掉。
        guard session.id != pendingDeletion?.id else { return }
        commitDeletion()
        guard !isRecording(session.id) else { return }
        pendingDeletion = session
        deletionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.commitDeletion()
        }
    }

    func undoDeletion() {
        deletionTask?.cancel()
        deletionTask = nil
        pendingDeletion = nil
    }

    func commitDeletion() {
        guard let session = pendingDeletion else { return }
        undoDeletion()
        delete(session.id)
    }

    // MARK: - 项目

    @discardableResult
    func createProject(name: String, color: Int, sourceLanguage: String?, targetLanguage: String?) -> HistoryProject? {
        let project = library.createProject(name: name, color: color, sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
        if project != nil { changed() }
        return project
    }

    func updateProject(_ project: HistoryProject) {
        library.updateProject(project)
        changed()
    }

    func deleteProject(_ projectId: String) {
        library.deleteProject(projectId)
        if pendingProject == projectId { pendingProject = nil }
        changed()
    }

    func move(_ sessionId: String, to projectId: String?) {
        library.move(sessionId, to: projectId)
        changed()
    }

    private func changed() {
        persist()
        scheduleSync()
    }

    func deleteAll() {
        library.deleteAll(except: liveRecording.map(library.current))
        renewLiveRecording()
        recordings?.delete { $0 != liveRecording }
        persist()
        scheduleSync()
    }

    /// 退出登录，清掉本机之前：还没推上去的删除和改动交出来，用旧令牌送（`CloudAPIClient.revoke`）。还在等「撤销」的那条当真删掉。
    func farewell() -> [HistoryOperation] {
        commitDeletion()
        return library.farewell
    }

    /// 退出登录、注销账户：本机记录全部清掉（安卓端 `discardUser`），不往云端推删除。
    func discardLocal() {
        syncTask?.cancel()
        epoch += 1
        needsSync = false
        undoDeletion()
        continued = []
        kept = []
        syncer = HistorySync()
        pendingProject = nil
        library = HistoryLibrary()
        syncState = .idle
        saveFailed = false
        recordings?.deleteAll()
        live = []
        file?.remove()
        isLocked = false
    }

    // MARK: - 同步

    /// 先推再拉，拉到没有更多为止。打开历史页、写入新记录后各触发一次。
    /// 放在自己的任务里跑：离开打开它的那一页，不会把推到一半的打断。
    func sync() async {
        await Task { await run() }.value
    }

    private func run() async {
        guard let api, !isLocked else { return }
        guard syncState != .syncing else {
            needsSync = true
            return
        }
        // 刚换人登录、上一个人的记录还没清完：不能用新令牌推旧记录。
        let owner = UserDefaults.standard.string(forKey: Self.ownerKey)
        if let owner, let user = api.signedInUserID, owner.lowercased() != user { return }
        let epoch = self.epoch
        syncState = .syncing
        let state = await exchange(api, owner: owner, epoch: epoch)
        guard epoch == self.epoch else { return }
        syncState = state
        if needsSync {
            needsSync = false
            scheduleSync()
        }
    }

    /// `owner`：开始时本机的记录是谁的。这一趟只替那时的登录收发，中途换了人、重新登录了就停（`SignedInHistory`）。
    private func exchange(_ api: CloudAPIClient, owner: String?, epoch: Int) async -> SyncState {
        defer {
            // 在别的设备上删掉的，这里的录音也删。
            if epoch == self.epoch, !library.tombstones.isEmpty {
                let deleted = library.tombstones
                recordings?.delete { deleted.contains($0) && $0 != liveRecording }
            }
        }
        // 看完上面那一眼到这里，别人可能刚好登录进来：记录还没清，一条都不能送。
        guard let cloud = await api.history(ownedBy: owner), epoch == self.epoch else { return .idle }
        do {
            try await syncer.exchange(with: cloud, host: self) { epoch == self.epoch }
            return library.quotaExceeded ? .full : .synced
        } catch let error as CloudAPIError where error == .signInChanged {
            // 重新登录的是同一个人：剩下的再来一趟。换了人的，清记录时会把这一趟取消。
            if epoch == self.epoch { needsSync = true }
            return .idle
        } catch let error as CloudAPIError where error.statusCode == 404 {
            return .unavailable
        } catch {
            return .failed(Self.syncMessage(error))
        }
    }

    func update(_ change: (inout HistoryLibrary) -> Void) {
        var next = library
        change(&next)
        // 没变化就不通知、不写盘；上次没写成的趁这次补上。
        guard next != library || saveFailed else { return }
        library = next
        renewLiveRecording()
        persist()
    }

    private func scheduleSync() {
        guard api != nil else { return }
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            // 连续几轮写入时合成一次推送。
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            // 只能取消等着的，已经在推的让它推完；这期间的新内容由 `needsSync` 接着推。
            self?.syncTask = nil
            await self?.sync()
        }
    }

    static func syncMessage(_ error: Error) -> String {
        if (error as? URLError) != nil { return "网络不可用，可稍后重试" }
        if let error = error as? CloudAPIError, error.code == "account_disabled" { return error.userMessage }
        if let error = error as? CloudAPIError, error.requiresLogin { return "登录状态已失效，请重新登录" }
        return "云端服务暂不可用，可稍后重试"
    }

    // MARK: - 存盘

    private func persist() {
        guard let file else { return }
        guard !isLocked else {
            saveFailed = true
            return
        }
        file.save(library) {
            Task { @MainActor [weak self] in self?.saveFailed = true }
        }
    }
}

/// 导出成纯文本（分享用），格式照安卓端。
enum HistoryExport {
    static func text(_ session: HistorySessionRecord) -> String {
        var lines = [session.displayTitle,
                     "时间：\(AccountFormat.shortDate(session.createdAt))",
                     "记录数：\(session.turns.count)"]
        for (index, turn) in session.turns.enumerated() {
            lines.append("")
            lines.append("第\(index + 1)条 · \(HistoryFormat.language(turn.sourceLanguage)) → \(HistoryFormat.language(turn.targetLanguage))")
            lines.append("原文：\(turn.sourceText)")
            lines.append("译文：\(turn.translatedText)")
        }
        return lines.joined(separator: "\n")
    }

    static func text(_ sessions: [HistorySessionRecord]) -> String {
        sessions.map(text).joined(separator: "\n\n————\n\n")
    }
}

extension HistoryStore {
    func prepareProject(_ id: String) {
        let library = self.library
        projectPrep.start(id) { ArchiveData.records(inProject: id, of: library) }
    }
}

enum HistoryFormat {
    /// 语言代码 → 当前界面语言下的名字（转盘上的叫法）。认不出就原样显示。
    static func language(_ code: String) -> String {
        DialLanguage.all.first { $0.id == code }?.displayName ?? code
    }

    /// 删除一条记录前说明会删掉什么。
    static func deletionNote(_ session: HistorySessionRecord) -> String {
        session.audioSeconds == nil ? "本机和云端的这条记录都会删除。" : "本机和云端的这条记录都会删除，这台手机上的录音也会删除。"
    }

    /// 列表里写的名字：起过名用名字；没起名写对方的语言（「法语」），模式由前面的图标说。
    /// 只有录音、看不出语言的，还是「面对面翻译」「同传翻译」。
    static func listTitle(_ session: HistorySessionRecord) -> String {
        if let title = session.title, !title.isEmpty { return title }
        let others = session.otherLanguages(home: DialLanguage.prefersEnglish ? "en" : "zh")
        return others.isEmpty ? session.displayTitle : others.map(language).joined(separator: "、")
    }

    /// 旁白读的模式。以前同步下来、不知道模式的记录是 nil，也不放图标。
    static func mode(_ kind: HistorySessionRecord.Kind) -> String? {
        switch kind {
        case .faceToFace: return "面对面"
        case .solo: return "单向播报"
        case .synced: return nil
        }
    }

    /// 旁白读的「中文译成英语」，不念箭头。
    static func spokenPair(_ turn: HistoryTurnRecord) -> String {
        "\(language(turn.sourceLanguage))译成\(language(turn.targetLanguage))"
    }

    /// 「中文 → English、中文 → Français」；没有时「语言待识别」。
    static func pairs(_ session: HistorySessionRecord) -> String {
        let pairs = session.languagePairs
        guard !pairs.isEmpty else { return session.turns.isEmpty && session.audioSeconds != nil ? "只有录音" : "语言待识别" }
        return pairs.map { "\(language($0.source)) → \(language($0.target))" }.joined(separator: "、")
    }
}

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
final class HistoryStore: ObservableObject {
    enum SyncState: Equatable {
        case idle
        case syncing
        case synced
        /// 服务器没开云端历史（接口 404）。
        case unavailable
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

    @Published private(set) var library: HistoryLibrary
    @Published private(set) var syncState: SyncState = .idle
    /// 有一轮没存进本机（写盘失败或云端满了）。翻译界面顶部提示「部分文字未能保存到本机」。
    @Published var saveFailed = false

    /// 「在此项目新建翻译」：下一段新开的翻译放进这个项目（建会话时就放进去，之后清掉）。
    @Published var pendingProject: String?

    /// 存档里的「今天」。示例数据固定在 2026-12-05，和示例记录同一天。
    var now: Date { previewNow ?? Date() }
    private var previewNow: Date?

    /// 录音文件，只在这台手机上；文件夹建不出来时是 nil。
    let recordings: RecordingFiles?
    /// 正在压缩的录音（会话编号），压好才能播。
    @Published private(set) var processing: Set<String> = []
    private let encoder = DispatchQueue(label: "com.livetrans.ios.recording-encoder", qos: .utility)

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
    /// 服务器有没有部署项目（迁移 000020）：nil 还不知道，带 projects=1 拉取成功才算有。
    /// 没有时项目只存本机，项目操作留在待上传队列里，等服务器支持了再推。
    private var projectsSupported: Bool?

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

    private func networkChanged(_ isOnline: Bool) {
        defer { wasOnline = isOnline }
        guard isOnline, !wasOnline else { return }
        scheduleSync()
    }

    private func unlock() {
        guard isLocked, let file else { return }
        switch file.load() {
        case .locked: return
        case .library(let saved): library = saved
        case .empty: break
        }
        isLocked = false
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
        func add(_ id: String, _ kind: HistorySessionRecord.Kind, start: Date, _ turns: [(String, String, String, String, Date)], title: String?) {
            for turn in turns {
                store.library.record(HistoryTurnRecord(sourceLanguage: turn.0, targetLanguage: turn.1, sourceText: turn.2,
                                                       translatedText: turn.3, completedAt: turn.4),
                                     sessionId: id, kind: kind, startedAt: start)
            }
            if let title { store.library.rename(id, to: title, at: start) }
        }
        add("preview-solo", .solo, start: at(8, 0), [
            ("zh", "en", "您好，请问这批货什么时候到港？", "Hello, when will this shipment arrive at the port?", at(8, 1)),
            ("zh", "en", "这批货为什么延迟了？", "Why has this shipment been delayed?", at(8, 12)),
            ("zh", "en", "海关最近查得比较严。", "Customs inspections have been stricter recently.", at(8, 25)),
        ], title: "港口提货")
        add("preview-port", .solo, start: at(9, 5), [
            ("zh", "en", "船期确认了吗？", "Has the sailing schedule been confirmed?", at(9, 6)),
            ("en", "zh", "The vessel arrives on Thursday morning.", "船周四上午到港。", at(9, 30)),
            ("zh", "en", "那我们周四下午去提柜。", "Then we will pick up the container on Thursday afternoon.", at(9, 50)),
        ], title: "港口到货时间确认")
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
        // 「港口到货时间确认」带一段 12 秒的示例录音。
        let sample = RecordingName(sessionId: "preview-port", kind: .solo, startedAt: at(9, 5))
        if let files = store.recordings {
            let tone = RecordingFiles.sampleTone(seconds: 12)
            if (try? tone.withUnsafeBytes { Data($0) }.write(to: files.raw(sample))) != nil {
                store.saveRecording(sample, seconds: 12)
            }
        }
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
        let isNew = library.session(sessionId) == nil
        let target = project == nil ? pendingProject : project?.id
        guard library.record(turn, sessionId: sessionId, kind: kind, startedAt: startedAt,
                             projectId: isNew ? target : nil) else {
            saveFailed = true
            return
        }
        if isNew, project == nil { pendingProject = nil }
        saveFailed = false
        persist()
        scheduleSync()
    }

    /// 云端满了：新的不再写，删掉一些旧记录后恢复。
    var isCloudFull: Bool { library.quotaExceeded }

    // MARK: - 录音

    /// 正在录的那一段（会话编号）：声音还在往文件里写，不能拿去压，清空记录时也不删它。
    var liveRecording: String?

    /// 录音停了：记进存档，再在后台压小。录的时候这一条被删掉了就不存，返回 false。
    @discardableResult
    func saveRecording(_ name: RecordingName, seconds: Double) -> Bool {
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

    /// 能播的声音文件；没有录音、还没压好时是 nil。
    func audio(_ sessionId: String) -> URL? {
        guard let recordings, recordings.hasAudio(sessionId) else { return nil }
        return recordings.audio(sessionId)
    }

    /// 上次没压成的，打开这条记录时再试一次。
    func prepareAudio(_ sessionId: String) {
        guard let recordings, sessionId != liveRecording, !recordings.hasAudio(sessionId),
              let name = recordings.unfinished().first(where: { $0.sessionId == sessionId }) else { return }
        encode(name)
    }

    /// 上次录到一半、压到一半 App 就关了：放回存档，接着压。
    private func recoverRecordings() {
        guard let recordings else { return }
        for name in recordings.unfinished() {
            let seconds = recordings.seconds(ofRaw: name)
            if seconds < 1 { recordings.discard(name) } else { saveRecording(name, seconds: seconds) }
        }
    }

    private func encode(_ name: RecordingName) {
        guard let recordings, processing.insert(name.sessionId).inserted else { return }
        encoder.async {
            try? recordings.encode(name)
            Task { @MainActor [weak self] in
                guard let self else { return }
                processing.remove(name.sessionId)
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
        library.delete(sessionId)
        recordings?.delete(sessionId)
        persist()
        scheduleSync()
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
        library.deleteAll()
        recordings?.delete { $0 != liveRecording }
        persist()
        scheduleSync()
    }

    /// 退出登录、注销账户：本机记录全部清掉（安卓端 `discardUser`），不往云端推删除。
    func discardLocal() {
        syncTask?.cancel()
        epoch += 1
        needsSync = false
        pendingProject = nil
        library = HistoryLibrary()
        syncState = .idle
        saveFailed = false
        recordings?.deleteAll()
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
        if let owner = UserDefaults.standard.string(forKey: Self.ownerKey), let user = api.signedInUserID,
           owner.lowercased() != user { return }
        let epoch = self.epoch
        syncState = .syncing
        let state = await exchange(api, epoch: epoch)
        guard epoch == self.epoch else { return }
        syncState = state
        if needsSync {
            needsSync = false
            scheduleSync()
        }
    }

    private func check(_ epoch: Int) throws {
        guard epoch == self.epoch else { throw CancellationError() }
    }

    private func exchange(_ api: CloudAPIClient, epoch: Int) async -> SyncState {
        do {
            library.dropDeleted()
            do {
                try await push(api, epoch: epoch)
            } catch let error as CloudAPIError where error.statusCode == 409 || error.rejectedOperation != nil {
                // 改的是别的设备上已经删掉的：先拉下来知道删了，再推剩下的。还是不行的那一条跳过，别的照常。
                try await pull(api, epoch: epoch)
                try await push(api, epoch: epoch, skipsRejected: true)
            }
            try await pull(api, epoch: epoch)
            // 第一次拉取才知道服务器支持项目：这时再把排着的项目操作推上去。
            if projectsSupported == true, library.outbox.contains(where: \.kind.isProject) {
                try await push(api, epoch: epoch, skipsRejected: true)
                try await pull(api, epoch: epoch)
            }
            return .synced
        } catch let error as CloudAPIError where error.statusCode == 404 {
            return .unavailable
        } catch let error as CloudAPIError where error.code == "history_limit_exceeded" {
            return .failed("云端历史已满，请删除一些记录后再继续翻译")
        } catch {
            return .failed(Self.syncMessage(error))
        }
    }

    /// 推待上传队列。服务器还没确认支持项目时，项目操作先留着（老服务器不认，会整批 400）。
    private func push(_ api: CloudAPIClient, epoch: Int, skipsRejected: Bool = false) async throws {
        try check(epoch)
        let sendsProjects = projectsSupported == true
        while true {
            let pending = library.outbox.filter { sendsProjects || !$0.kind.isProject }
            guard !pending.isEmpty else { return }
            // 删除先推：云端满了的时候，删掉的要先腾出地方，后面的新内容才推得上去。
            let deletions = pending.filter { $0.kind == .sessionDelete }
            let batch = Array((deletions.isEmpty ? pending : deletions).prefix(100))
            do {
                try await api.pushHistory(batch)
                try check(epoch)
            } catch let error as CloudAPIError where error.code == "history_limit_exceeded" {
                // 满了：这批里的新内容推不上去。标记满，不再写新记录。
                try check(epoch)
                library.quotaExceeded = true
                persist()
                throw error
            } catch let error as CloudAPIError where skipsRejected && error.rejectedOperation != nil {
                try check(epoch)
                guard let id = error.rejectedOperation, library.skip(id) else { throw error }
                persist()
                continue
            }
            library.acknowledge(batch)
            persist()
        }
    }

    /// 拉到没有更多为止。先带 projects=1；老服务器回 400 就记下不支持，这次和以后都不带。
    private func pull(_ api: CloudAPIClient, epoch: Int) async throws {
        try check(epoch)
        while true {
            let withProjects = projectsSupported != false
            let page: HistoryPage
            do {
                page = try await api.pullHistory(after: library.cursor, includeProjects: withProjects)
                try check(epoch)
                if withProjects { projectsSupported = true }
            } catch let error as CloudAPIError where error.statusCode == 400 && withProjects && projectsSupported == nil {
                projectsSupported = false
                continue
            }
            library.apply(page, includesProjects: withProjects)
            // 在别的设备上删掉的，这里的录音也删。
            let deleted = library.tombstones
            if !deleted.isEmpty { recordings?.delete { deleted.contains($0) } }
            persist()
            if !page.hasMore { return }
        }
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

enum HistoryFormat {
    /// 语言代码 → 当前界面语言下的名字（转盘上的叫法）。认不出就原样显示。
    static func language(_ code: String) -> String {
        DialLanguage.all.first { $0.id == code }?.displayName ?? code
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

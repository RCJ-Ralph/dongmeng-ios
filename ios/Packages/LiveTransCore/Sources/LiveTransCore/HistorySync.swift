import Foundation

/// 云端历史的两个接口。App 里是 `CloudAPIClient`，测试里是一个假的云端。
public protocol HistoryCloud: Sendable {
    @discardableResult
    func pushHistory(_ operations: [HistoryOperation]) async throws -> [Int64]
    func pullHistory(after cursor: Int64, includeProjects: Bool) async throws -> HistoryPage
}

extension CloudAPIClient: HistoryCloud {}

/// 拿着本机存档的那一方：改动从 `update` 走，改完由它存盘。
@MainActor
public protocol HistorySyncHost: AnyObject {
    var library: HistoryLibrary { get }
    func update(_ change: (inout HistoryLibrary) -> Void)
}

/// 和云端对一次：先推再拉。
///
/// 云端满了不算出错：新句子留在队列里，已经在云端的那些的改名、移项目、删除照样推，拉也照常拉。
/// 知道腾出地方了（本机删的推上去了、别的设备删了）才再推新句子；一直没消息就隔 `retryInterval` 试一次。
@MainActor
public final class HistorySync {
    public nonisolated static let retryInterval: TimeInterval = 3600

    private let now: () -> Date
    /// 服务器有没有部署项目（迁移 000020）：nil 还不知道，带 projects=1 拉取成功才算有。
    /// 没有时项目只存本机，项目操作留在待上传队列里，等服务器支持了再推。
    private var projectsSupported: Bool?
    /// 上次说放不下是什么时候。不存盘：重开 App 会再试一次。
    private var refusedAt: Date?

    public init(now: @escaping () -> Date = { Date() }) { self.now = now }

    /// `isCurrent`：中途换了账户就是 false，回来的结果作废，抛 `CancellationError`。
    public func exchange(with cloud: some HistoryCloud, host: some HistorySyncHost, isCurrent: () -> Bool) async throws {
        host.update { $0.dropDeleted() }
        do {
            try await push(cloud, host, isCurrent)
        } catch let error as CloudAPIError where error.statusCode == 409 || error.rejectedOperation != nil {
            // 改的是别的设备上已经删掉的：先拉下来知道删了，再推剩下的。还是不行的那一条跳过，别的照常。
            try await pull(cloud, host, isCurrent)
            try await push(cloud, host, isCurrent, skipsRejected: true)
        }
        try await pull(cloud, host, isCurrent)
        // 拉了才知道的：别的设备腾出了地方，或者服务器支持项目。这时把还能推的再推上去。
        if !nextBatch(host.library).isEmpty {
            try await push(cloud, host, isCurrent, skipsRejected: true)
            try await pull(cloud, host, isCurrent)
        }
    }

    private func nextBatch(_ library: HistoryLibrary) -> [HistoryOperation] {
        let isDue = refusedAt.map { now().timeIntervalSince($0) >= Self.retryInterval } ?? true
        return library.nextBatch(includesProjects: projectsSupported == true, retriesFull: isDue)
    }

    private func push(_ cloud: some HistoryCloud, _ host: some HistorySyncHost, _ isCurrent: () -> Bool,
                      skipsRejected: Bool = false) async throws {
        try check(isCurrent)
        while true {
            let batch = nextBatch(host.library)
            guard !batch.isEmpty else { return }
            do {
                try await cloud.pushHistory(batch)
                try check(isCurrent)
            } catch let error as CloudAPIError where error.code == "history_limit_exceeded" {
                try check(isCurrent)
                if let id = error.operationId, batch.contains(where: { $0.operationId == id && $0.kind == .projectUpsert }) {
                    // 满的是项目，不是句子：这个项目只留在本机。
                    host.update { _ = $0.skip(id) }
                } else if batch.contains(where: { $0.kind == .turnUpsert }) {
                    // 这一批里排在前面的可能已经收下了：不在这里猜，接着拉下来看到了才算（`HistoryLibrary.apply`）。
                    refusedAt = now()
                    host.update { $0.markFull() }
                } else {
                    throw error
                }
                continue
            } catch let error as CloudAPIError where skipsRejected && error.rejectedOperation != nil {
                try check(isCurrent)
                var skipped = false
                host.update { skipped = $0.skip(error.rejectedOperation ?? "") }
                guard skipped else { throw error }
                continue
            }
            if batch.contains(where: { $0.kind == .turnUpsert }) { refusedAt = nil }
            host.update { $0.acknowledge(batch) }
        }
    }

    /// 拉到没有更多为止。先带 projects=1；老服务器回 400 就记下不支持，这次和以后都不带。
    private func pull(_ cloud: some HistoryCloud, _ host: some HistorySyncHost, _ isCurrent: () -> Bool) async throws {
        try check(isCurrent)
        while true {
            let withProjects = projectsSupported != false
            let page: HistoryPage
            do {
                page = try await cloud.pullHistory(after: host.library.cursor, includeProjects: withProjects)
                try check(isCurrent)
                if withProjects { projectsSupported = true }
            } catch let error as CloudAPIError where error.statusCode == 400 && withProjects && projectsSupported == nil {
                projectsSupported = false
                continue
            }
            host.update { $0.apply(page, includesProjects: withProjects) }
            if !page.hasMore { return }
        }
    }

    private func check(_ isCurrent: () -> Bool) throws {
        guard isCurrent() else { throw CancellationError() }
    }
}

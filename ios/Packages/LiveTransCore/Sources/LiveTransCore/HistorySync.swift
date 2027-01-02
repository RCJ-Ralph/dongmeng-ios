import Foundation

/// 云端历史的两个接口。App 里是 `SignedInHistory`，测试里是一个假的云端。
public protocol HistoryCloud: Sendable {
    @discardableResult
    func pushHistory(_ operations: [HistoryOperation]) async throws -> [Int64]
    func pullHistory(after cursor: Int64, includeProjects: Bool) async throws -> HistoryPage
}

/// 只替一次登录收发的云端历史，从 `CloudAPIClient.history(ownedBy:)` 拿。
/// 中途换了人、重新登录了，再用它都抛 `CloudAPIError.signInChanged`：一条也不送，收到的也不算，上一个人的句子进不了别人的账户。
/// `CloudAPIClient` 自己不是 `HistoryCloud`，同步时漏拿这一次就编不过。
public struct SignedInHistory: HistoryCloud {
    let api: CloudAPIClient
    let signIn: Int

    @discardableResult
    public func pushHistory(_ operations: [HistoryOperation]) async throws -> [Int64] {
        try await api.pushHistory(operations, during: signIn)
    }

    public func pullHistory(after cursor: Int64, includeProjects: Bool) async throws -> HistoryPage {
        try await api.pullHistory(after: cursor, includeProjects: includeProjects, during: signIn)
    }
}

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
    /// 接口一次最多收这么多条。
    private nonisolated static let batchLimit = 100
    private nonisolated static let suspectLimit = 3

    private let now: () -> Date
    /// 服务器有没有部署项目（迁移 000021）：nil 还不知道，带 projects=1 拉取成功才算有。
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
        // 旧服务器回 400 不说是哪一条：一次少推一半，直到只剩那一条。
        var limit = Self.batchLimit
        var hasAccepted = false
        // 单独推也被拒绝的。别的还一条都没收，分不清是这一条不行还是服务器不行，先放一边。
        var suspects: [String] = []
        var refusal: CloudAPIError?
        while true {
            let batch = Array(nextBatch(host.library).filter { !suspects.contains($0.operationId) }.prefix(limit))
            guard !batch.isEmpty else {
                if let refusal { throw refusal }
                return
            }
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
            } catch let error as CloudAPIError where error.statusCode == 400 && error.operationId == nil {
                try check(isCurrent)
                if batch.count > 1 {
                    limit = batch.count / 2
                    continue
                }
                let id = batch[0].operationId
                if hasAccepted {
                    host.update { _ = $0.skip(id) }
                } else {
                    suspects.append(id)
                    refusal = error
                    // 接连几条都不收，是服务器的问题：都留在队列里，下次再推。
                    if suspects.count >= Self.suspectLimit { throw error }
                }
                continue
            }
            // 收了别的，那几条就确实是自己不行：跳过。
            hasAccepted = true
            limit = min(limit * 2, Self.batchLimit)
            for id in suspects { host.update { _ = $0.skip(id) } }
            suspects = []
            refusal = nil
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

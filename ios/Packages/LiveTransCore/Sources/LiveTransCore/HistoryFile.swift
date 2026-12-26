import Foundation

/// 存档在手机里的那个文件。编码和写盘都排在后台，记录多了也不卡界面；连着改几次只写最后一份。
///
/// 读不出来时绝不拿空的去盖：手机重启后还没解锁过，文件是读不了的，等能读了再来；内容坏了就先挪到一边。
public final class HistoryFile: @unchecked Sendable {
    public enum Contents: Equatable, Sendable {
        case library(HistoryLibrary)
        /// 还没有文件，或者内容坏了、已经挪开。
        case empty
        /// 文件在，但现在读不了。这时不能写。
        case locked
    }

    private let url: URL
    private let queue = DispatchQueue(label: "com.livetrans.ios.history-file", qos: .userInitiated)
    private let lock = NSLock()
    /// 等着写的最新一份；`lock` 管。
    private var pending: (library: HistoryLibrary, failed: @Sendable () -> Void)?

    public init(url: URL) { self.url = url }

    /// 内容坏了的那一份挪到这里，只留最近一次。
    public var asideURL: URL { url.deletingPathExtension().appendingPathExtension("unreadable.json") }

    public func load() -> Contents {
        queue.sync {
            guard FileManager.default.fileExists(atPath: url.path) else { return .empty }
            guard let data = try? Data(contentsOf: url) else { return .locked }
            if let library = try? JSONDecoder().decode(HistoryLibrary.self, from: data) { return .library(library) }
            try? FileManager.default.removeItem(at: asideURL)
            do { try FileManager.default.moveItem(at: url, to: asideURL) } catch { return .locked }
            return .empty
        }
    }

    /// `failed` 在后台线程上叫。
    public func save(_ library: HistoryLibrary, failed: @escaping @Sendable () -> Void) {
        let isQueued = lock.withLock {
            defer { pending = (library, failed) }
            return pending != nil
        }
        if !isQueued { queue.async { self.write() } }
    }

    /// 等排着的都写完。App 退到后台时用：系统随时可能把它关掉。
    public func flush() { queue.sync { write() } }

    /// 换账户、退出登录：连同还没写的、挪开的一起删掉。返回时已经删完。
    public func remove() {
        lock.withLock { pending = nil }
        queue.sync {
            // 上面清掉之后、轮到这里之前，不会再有别的写进来：`save` 和 `remove` 都在主线程叫。
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: asideURL)
        }
    }

    private func write() {
        guard let next = lock.withLock({ () -> (library: HistoryLibrary, failed: @Sendable () -> Void)? in
            defer { pending = nil }
            return pending
        }) else { return }
        do {
            let data = try JSONEncoder().encode(next.library)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            next.failed()
        }
    }
}

import Foundation

/// 存档在手机里的那个文件。编码和写盘都排在后台，记录多了也不卡界面；连着改几次只写最后一份。
///
/// 读不出来时绝不拿空的去盖：手机重启后还没解锁过，文件是读不了的，等能读了再来；内容坏了就先挪到一边。
///
/// 旁边另有一份留底（`UnsavedTalk`），每翻好一句就写，所以不和存档放在一起。两份排着写，存档在前：
/// 句子从留底搬进存档时，App 哪一刻被关掉都至少有一份。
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
    /// 等着写的留底；`lock` 管。
    private var pendingUnsaved: [UnsavedTalk]?
    /// 已经排了一次写；`lock` 管。
    private var isQueued = false
    /// 存档上一次没写成；只在 `queue` 里用。
    private var hasFailed = false

    public init(url: URL) { self.url = url }

    /// 内容坏了的那一份挪到这里，只留最近一次。
    public var asideURL: URL { Self.aside(url) }

    private static func aside(_ url: URL) -> URL { url.deletingPathExtension().appendingPathExtension("unreadable.json") }

    private var unsavedURL: URL { url.deletingLastPathComponent().appendingPathComponent("unsaved.json") }

    public func load() -> Contents {
        queue.sync {
            switch Self.read(HistoryLibrary.self, at: url) {
            case .value(let library): .library(library)
            case .none: .empty
            case .locked: .locked
            }
        }
    }

    /// 上次留下的；nil 是文件在、现在读不了，这时不能写。
    public func loadUnsaved() -> [UnsavedTalk]? {
        queue.sync {
            switch Self.read([UnsavedTalk].self, at: unsavedURL) {
            case .value(let talks): talks
            case .none: []
            case .locked: nil
            }
        }
    }

    private enum Reading<Value> { case value(Value), none, locked }

    private static func read<Value: Decodable>(_ type: Value.Type, at url: URL) -> Reading<Value> {
        guard FileManager.default.fileExists(atPath: url.path) else { return .none }
        guard let data = try? Data(contentsOf: url) else { return .locked }
        if let value = try? JSONDecoder().decode(type, from: data) { return .value(value) }
        try? FileManager.default.removeItem(at: aside(url))
        do { try FileManager.default.moveItem(at: url, to: aside(url)) } catch { return .locked }
        return .none
    }

    /// `failed` 在后台线程上叫。
    public func save(_ library: HistoryLibrary, failed: @escaping @Sendable () -> Void) {
        lock.withLock { pending = (library, failed) }
        schedule()
    }

    /// 留底整份换成这些，空的就是都有着落了。句子搬进存档时，先叫上面那个，再叫这个。
    public func save(unsaved talks: [UnsavedTalk]) {
        lock.withLock { pendingUnsaved = talks }
        schedule()
    }

    private func schedule() {
        let wasQueued = lock.withLock {
            defer { isQueued = true }
            return isQueued
        }
        if !wasQueued { queue.async { self.write() } }
    }

    /// 等排着的都写完。App 退到后台时用：系统随时可能把它关掉。
    public func flush() { queue.sync { write() } }

    /// 换账户、退出登录：连同还没写的、挪开的一起删掉。返回时已经删完。
    public func remove() {
        lock.withLock {
            pending = nil
            pendingUnsaved = nil
        }
        queue.sync {
            // 上面清掉之后、轮到这里之前，不会再有别的写进来：`save` 和 `remove` 都在主线程叫。
            for url in [url, unsavedURL] {
                try? FileManager.default.removeItem(at: url)
                try? FileManager.default.removeItem(at: Self.aside(url))
            }
            hasFailed = false
        }
    }

    private func write() {
        let (next, talks) = lock.withLock {
            defer {
                pending = nil
                pendingUnsaved = nil
                isQueued = false
            }
            return (pending, pendingUnsaved)
        }
        if let next {
            do {
                try Self.write(next.library, to: url)
                hasFailed = false
            } catch {
                hasFailed = true
                next.failed()
            }
        }
        guard let talks else { return }
        // 存档没写成：留底先不动，刚搬过去的那几句只在这里有。等存档写成了再一起换。
        if !hasFailed, (try? writeUnsaved(talks)) != nil { return }
        lock.withLock { if pendingUnsaved == nil { pendingUnsaved = talks } }
    }

    private func writeUnsaved(_ talks: [UnsavedTalk]) throws {
        if !talks.isEmpty { return try Self.write(talks, to: unsavedURL) }
        if FileManager.default.fileExists(atPath: unsavedURL.path) { try FileManager.default.removeItem(at: unsavedURL) }
    }

    private static func write(_ value: some Encodable, to url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

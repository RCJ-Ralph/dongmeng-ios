import Foundation

/// 存档搜索要看的一行：列表里写的名字、出现过的语言代号。次序就是存档的次序。
public struct HistorySearchRow: Equatable, Sendable {
    public let id: String
    public let title: String
    public let codes: [String]

    public init(id: String, title: String, codes: [String]) {
        self.id = id
        self.title = title
        self.codes = codes
    }
}

/// 搜完一次的结果，跟着搜的那个词走。
public struct HistoryFindings: Equatable, Sendable {
    public let query: String
    public let ids: [String]
    /// 名字里看不到搜的词、是对话里的一句搜到的，带出那一句。
    public let hits: [String: HistorySearchHit]

    /// 真的搜完了、一条也没有。
    public var foundNothing: Bool { ids.isEmpty }

    /// 搜到的里面现在还在的：搜的时候删掉了、换了账户的不算。次序照现在的列表。
    public func kept<Row: Identifiable>(_ rows: [Row]) -> [Row] where Row.ID == String {
        let found = Set(ids)
        return rows.filter { found.contains($0.id) }
    }
}

extension HistoryLibrary {
    /// 存档搜索：标题、原文、译文、语言都搜。记录多时要几十毫秒，在后台做；`isStopped` 说停就停，停了是 nil。
    /// `language`：这个代号（CHN）的语言对不对得上搜的词。
    public func search(_ query: String, in rows: [HistorySearchRow], language: (_ code: String, _ needle: String) -> Bool,
                       isStopped: () -> Bool = { false }) -> HistoryFindings? {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return HistoryFindings(query: needle, ids: [], hits: [:]) }
        let byId = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var spoken: [String: Bool] = [:]
        var ids: [String] = []
        var hits: [String: HistorySearchHit] = [:]
        for row in rows {
            if isStopped() { return nil }
            let session = byId[row.id]
            var isFound = session.map { $0.hasContent && $0.mentions(needle) } ?? false
            for code in row.codes where !isFound {
                let matches = spoken[code] ?? language(code, needle)
                spoken[code] = matches
                isFound = matches
            }
            guard isFound else { continue }
            ids.append(row.id)
            if !SearchText.contains(row.title, needle) { hits[row.id] = session?.searchHit(needle) }
        }
        return HistoryFindings(query: needle, ids: ids, hits: hits)
    }
}

/// 搜索页上打字和搜索谁先谁后：又打了字，上一次就不要了；没搜完之前留着原来的样子；清空马上回到没搜的样子。
/// 只管先后，真正去搜由页面做。
public struct SearchDesk: Equatable, Sendable {
    public struct Job: Equatable, Sendable {
        fileprivate let number: Int
        public let query: String
        /// 记录改到第几回时要搜的。
        public let revision: Int
    }

    public enum Change: Equatable, Sendable {
        /// 手上的照旧。
        case keep
        /// 不用搜了，手上的停掉。
        case stop
        /// 手上的停掉，搜这个。
        case start(Job)
    }

    /// 现在该显示的结果。nil 是没在搜，或者第一个字还没搜完。
    public private(set) var shown: HistoryFindings?
    private var wanted: Job?
    private var running: Job?
    private var count = 0

    public init() {}

    /// 框里的字或者记录变了。只是记录变了的，等手上这次搜完再搜，不然边翻译边搜会一直重来。
    public mutating func want(_ text: String, revision: Int) -> Change {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            (shown, wanted, running) = (nil, nil, nil)
            return .stop
        }
        if let wanted, wanted.query == query, wanted.revision == revision { return .keep }
        count += 1
        let job = Job(number: count, query: query, revision: revision)
        wanted = job
        if let running, running.query == query { return .keep }
        running = job
        return .start(job)
    }

    /// 搜完了一次。不是手上那次的不算。返回接着要搜的。
    @discardableResult
    public mutating func finish(_ job: Job, _ findings: HistoryFindings) -> Job? {
        guard running == job else { return nil }
        shown = findings
        running = wanted == job ? nil : wanted
        return running
    }
}

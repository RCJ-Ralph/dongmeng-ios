import Foundation

// 翻译记录（存档）。规则照师兄安卓端 `history/LocalHistoryRepository.kt`、`LocalHistorySaveController.kt`：
// - 一轮原文、译文都定稿才存，半句不存；
// - 本机先存，再推到云端（`history/sync/push`），然后拉云端变更（`history/sync/pull`）；
// - 本机删除永远优先（删掉的会话不会被旧的上传或拉取复活）；标题按 `title_updated_at` 新的为准；
// - 云端历史满了（409 history_limit_exceeded），新的照常写进本机、排着队，腾出地方再补传（2026-12-27 Ralph 定，和安卓端不同）。
// 这里只放纯数据和合并规则，存盘和联网在 App 的 `HistoryStore`。

/// 一轮：一句原文和它的译文。
public struct HistoryTurnRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var sourceLanguage: String
    public var targetLanguage: String
    public var sourceText: String
    public var translatedText: String
    public var completedAt: Date
    /// 什么时候开口说的。以前存的、单向翻译的、安卓端的没有。
    public var spokenAt: Date?
    /// 面对面里是不是对方说的。以前存的、单向翻译的、安卓端的没有。
    public var isFar: Bool?

    public init(id: String = UUID().uuidString.lowercased(), sourceLanguage: String, targetLanguage: String,
                sourceText: String, translatedText: String, completedAt: Date, spokenAt: Date? = nil, isFar: Bool? = nil) {
        self.id = id
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.completedAt = completedAt
        self.spokenAt = spokenAt
        self.isFar = isFar
    }

    /// 排先后用的时刻：先开口的在前面，不看译文谁先完成（2026-12-29 Ralph 要的）。
    var order: Date { spokenAt ?? completedAt }

    /// 放到该在的位置；同一刻开口的，照出来的先后。
    func place(in turns: inout [HistoryTurnRecord]) {
        turns.insert(self, at: (turns.lastIndex { $0.order <= order }).map { $0 + 1 } ?? 0)
    }

    /// 上传的 payload：和安卓端同一格式的 JSON（snake_case，时间是毫秒）。
    /// 另外两个可选字段是 iOS 加的：`session_kind`（face_to_face / solo，和安卓端会话的 kind 同值）、
    /// `session_started_at_millis`（会话开始时间）。服务器只存加密后的整段 payload，不看里面的字段；
    /// 安卓端用 JSONObject 按名字取值，多出来的字段不影响它。云端会话本身只有服务器收到第一轮的时间，
    /// 换设备拉下来时靠这两个字段还原会话的真实开始时间和类型（存档日历按开始时间排）。
    private struct Payload: Codable {
        var sourceLanguage: String
        var targetLanguage: String
        var sourceText: String
        var translatedText: String
        var completedAtMillis: Int64
        var sessionKind: String?
        var sessionStartedAtMillis: Int64?
        /// 这两个也是 iOS 加的，可选。
        var spokenAtMillis: Int64?
        var isFar: Bool?
    }

    /// 会话信息：从别的设备拉下来的一轮里带的会话类型和开始时间（老版本、安卓端上传的没有）。
    public struct SessionContext: Equatable, Sendable {
        public var kind: String?
        public var startedAt: Date?
    }

    public func payload(sessionKind: String? = nil, sessionStartedAt: Date? = nil) -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys]
        let body = Payload(sourceLanguage: sourceLanguage, targetLanguage: targetLanguage, sourceText: sourceText,
                           translatedText: translatedText, completedAtMillis: Self.millis(completedAt),
                           sessionKind: sessionKind, sessionStartedAtMillis: sessionStartedAt.map(Self.millis),
                           spokenAtMillis: spokenAt.map(Self.millis), isFar: isFar)
        return (try? encoder.encode(body)) ?? Data()
    }

    public static func sessionContext(payload: Data) -> SessionContext? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let body = try? decoder.decode(Payload.self, from: payload) else { return nil }
        return SessionContext(kind: body.sessionKind,
                              startedAt: body.sessionStartedAtMillis.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) })
    }

    private static func millis(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    public init?(id: String, payload: Data) {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let body = try? decoder.decode(Payload.self, from: payload) else { return nil }
        self.init(id: id, sourceLanguage: body.sourceLanguage, targetLanguage: body.targetLanguage,
                  sourceText: body.sourceText, translatedText: body.translatedText,
                  completedAt: Date(timeIntervalSince1970: TimeInterval(body.completedAtMillis) / 1000),
                  spokenAt: body.spokenAtMillis.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }, isFar: body.isFar)
    }
}

/// 一条记录里的一段录音。只在这台手机上，不上传。
public struct RecordingTake: Codable, Equatable, Sendable {
    public var startedAt: Date
    public var seconds: Double
    /// 压好的声音文件叫什么，不带扩展名。
    public var fileName: String

    public init(startedAt: Date, seconds: Double, fileName: String) {
        self.startedAt = startedAt
        self.seconds = seconds
        self.fileName = fileName
    }
}

/// 几段拼成的一整段：额外的一条，分段都还在，能单独删。
public struct JoinedRecording: Codable, Equatable, Sendable {
    /// 拼的是前几段。后来又录了，就比段数少。
    public var count: Int
    public var seconds: Double

    public init(count: Int, seconds: Double) {
        self.count = count
        self.seconds = seconds
    }
}

/// 一次会话（一次开始到结束，后来点回来接着翻的也算同一条）。
public struct HistorySessionRecord: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case faceToFace = "face_to_face"
        case solo
        /// 从云端拉下来、本机不知道是哪种。
        case synced
    }

    public var id: String
    public var kind: Kind
    public var createdAt: Date
    public var title: String?
    public var titleUpdatedAt: Date?
    public var turns: [HistoryTurnRecord]
    /// 所在项目（`HistoryProject.id`）；nil 是不在项目里。
    public var projectId: String?
    /// 这台手机上存着的录音有多长（秒），各段加起来；nil 是没有录音。只在本机，不上传。
    public var audioSeconds: Double?
    /// 一段一段的录音，先录的在前。以前存的没有这一项，看 `recordings`。
    public internal(set) var takes: [RecordingTake]?
    /// 拼好的一整段。
    public internal(set) var joined: JoinedRecording?
    /// 点回来接着翻，最近一句是什么时候。只在本机，不上传。
    public internal(set) var continuedAt: Date?

    public init(id: String = UUID().uuidString.lowercased(), kind: Kind, createdAt: Date, title: String? = nil,
                titleUpdatedAt: Date? = nil, turns: [HistoryTurnRecord] = [], projectId: String? = nil,
                audioSeconds: Double? = nil) {
        self.id = id
        self.kind = kind
        self.createdAt = createdAt
        self.title = title
        self.titleUpdatedAt = titleUpdatedAt
        self.turns = turns
        self.projectId = projectId
        self.audioSeconds = audioSeconds
    }

    /// 每一段录音。以前一条只有一段，声音存在 `<编号>.m4a`。
    public var recordings: [RecordingTake] {
        takes ?? audioSeconds.map { [RecordingTake(startedAt: createdAt, seconds: $0, fileName: id)] } ?? []
    }

    /// 「最近使用」按这个排、写这个时间：接着翻过的算最近那一次。
    public var usedAt: Date { max(createdAt, continuedAt ?? createdAt) }

    /// 「最近使用」那一行里的话：平时是第一句，接着翻过就是最新的一句。
    public var recentSentence: String? { (continuedAt == nil ? turns.first : turns.last)?.sourceText }

    /// 拼好整段以后，又录了几段。
    public var newerTakes: Int { joined.map { max(0, recordings.count - $0.count) } ?? 0 }

    /// 到什么时候为止：最后一句，或者最后一段录音停下的时候。录音可能比最后一句话长。
    public var endedAt: Date {
        let ends = turns.map(\.completedAt) + recordings.map { $0.startedAt.addingTimeInterval($0.seconds) }
        return max(createdAt, ends.max() ?? createdAt)
    }

    /// 存档日历按开始那天放：那一次到什么时候为止。隔天又点回来接着翻的不算；一口气说过了午夜的算。
    public func firstEnd(_ calendar: Calendar) -> Date {
        let spans: [(Date, Date)] = turns.map { ($0.order, $0.completedAt) } + recordings.map { ($0.startedAt, $0.startedAt.addingTimeInterval($0.seconds)) }
        var end = createdAt
        for (from, to) in spans.sorted(by: { $0.0 < $1.0 }) {
            guard from.timeIntervalSince(end) < 3_600 || calendar.isDate(from, inSameDayAs: createdAt) else { break }
            end = max(end, to)
        }
        return end
    }

    /// 有一句翻译，或者有录音，才在存档里显示。
    public var hasContent: Bool { !turns.isEmpty || audioSeconds != nil }

    /// 只有录音、还没有一句翻译的会话，服务器上没有（会话由第一轮建出来），改名、移动、删除都不用推。
    var isLocalOnly: Bool { turns.isEmpty && audioSeconds != nil && kind != .synced }

    /// 没起标题时：面对面「面对面翻译」，其他「同传翻译」。
    public var displayTitle: String {
        if let title, !title.isEmpty { return title }
        return kind == .faceToFace ? "面对面翻译" : "同传翻译"
    }

    /// 出现过的语言对（按第一次出现的顺序，不重复），元素是 (源, 目标) 代码。
    public var languagePairs: [LanguagePair] {
        var seen: [LanguagePair] = []
        for turn in turns {
            let pair = LanguagePair(source: turn.sourceLanguage, target: turn.targetLanguage)
            if !seen.contains(pair) { seen.append(pair) }
        }
        return seen
    }

    /// 除了 `home`（用户自己的语言）以外出现过的语言，按出现顺序。全是 `home` 或没有译文时是空的。
    public func otherLanguages(home: String) -> [String] {
        var seen: [String] = []
        for pair in languagePairs {
            for id in [pair.source, pair.target] where !id.isEmpty && id != home && !seen.contains(id) { seen.append(id) }
        }
        return seen
    }

    public struct LanguagePair: Equatable, Sendable {
        public var source: String
        public var target: String
    }

    /// 标题、原文、译文、语言代码里有没有 `needle`。
    func mentions(_ needle: String) -> Bool {
        if SearchText.contains(displayTitle, needle) { return true }
        return turns.contains { turn in
            [turn.sourceText, turn.translatedText, turn.sourceLanguage, turn.targetLanguage].contains { SearchText.contains($0, needle) }
        }
    }

    /// 对话里第一处写着 `query` 的那句（先看原文，再看译文）。对话里没有就是 nil：可能是标题或语言搜到的。
    public func searchHit(_ query: String) -> HistorySearchHit? {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        for turn in turns {
            for text in [turn.sourceText, turn.translatedText] {
                if let hit = HistorySearchHit(text, matching: needle) { return hit }
            }
        }
        return nil
    }
}

/// 搜索结果里带出来的那一句，拆成搜的词和它前后的字。只有一行：搜的词前面太长就从中间截起，保证看得到搜的词。
public struct HistorySearchHit: Equatable, Sendable {
    public var before: String
    /// 句子里原来的写法（大小写、重音、全角半角可能和搜的不一样）。
    public var match: String
    public var after: String

    public var text: String { before + match + after }

    init?(_ text: String, matching needle: String) {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard let range = SearchText.range(of: needle, in: line) else { return nil }
        before = Self.shortened(String(line[..<range.lowerBound]))
        match = String(line[range])
        after = String(line[range.upperBound...])
    }

    /// 按半个汉字宽算：一行约 54。前面超过 32 就只留最后 20，前面加「…」；不从一个用空格分开的词、一个数中间截开。
    /// 词后面没有空格（网址）就从后面第一个标点断开；连标点也没有，才照样留最后 20。
    private static func shortened(_ before: String) -> String {
        func width(_ character: Character) -> Int { character.isASCII ? 1 : 2 }
        guard before.reduce(0, { $0 + width($1) }) > 32 else { return before }
        var used = 0
        var start = before.endIndex
        while start > before.startIndex {
            let previous = before.index(before: start)
            used += width(before[previous])
            if used > 20 { break }
            start = previous
        }
        if start > before.startIndex, start < before.endIndex {
            let rest = before.indices[start...]
            if isInsideNumber(before, at: start) {
                // 中文里数字后面没有空格：跳过这个数剩下的几位。
                if let end = rest.first(where: { !isInsideNumber(before, at: $0) }) { start = end }
            } else if isSpaced(before[before.index(before: start)]), isSpaced(before[start]) {
                let space = rest.first { before[$0].isWhitespace && !isInsideNumber(before, at: $0) }
                let mark = rest.first { !isSpaced(before[$0]) && !isInsideNumber(before, at: $0) }
                start = space ?? mark ?? start
            }
        }
        while start < before.endIndex, before[start].isWhitespace || before[start].isPunctuation, !isSign(before, at: start) {
            start = before.index(after: start)
        }
        return "…" + before[start...]
    }

    /// 在这里断开会不会把一个数切成两半。1,250、3.14、2026-12-31、0412 345 678、-5 都整个算一个数。
    private static func isInsideNumber(_ text: String, at index: String.Index) -> Bool {
        guard index > text.startIndex, index < text.endIndex else { return false }
        let before = text.index(before: index)
        if isDigit(text[index]) {
            if isDigit(text[before]) || isSign(text, at: before) { return true }
            return joinsDigits(text[before]) && before > text.startIndex && isDigit(text[text.index(before: before)])
        }
        let after = text.index(after: index)
        return isDigit(text[before]) && joinsDigits(text[index]) && after < text.endIndex && isDigit(text[after])
    }

    private static func joinsDigits(_ character: Character) -> Bool {
        character.isWhitespace || ".,:/-–'’٫٬".contains(character)
    }

    /// 数前面的正负号。「PO-2026」里的短横不是。
    private static func isSign(_ text: String, at index: String.Index) -> Bool {
        guard "-−+".contains(text[index]) else { return false }
        let after = text.index(after: index)
        guard after < text.endIndex, isDigit(text[after]) else { return false }
        return index == text.startIndex || !isSpaced(text[text.index(before: index)])
    }

    private static func isDigit(_ character: Character) -> Bool {
        character.unicodeScalars.first?.properties.numericType == .decimal
    }

    /// 词和词之间用空格分开的文字。汉字、假名、泰语、老挝语、缅甸语、高棉语不空格，哪里都能断。
    private static func isSpaced(_ character: Character) -> Bool {
        guard character.isLetter || isDigit(character), let scalar = character.unicodeScalars.first?.value else { return false }
        return !unspaced.contains { $0.contains(scalar) }
    }

    private static let unspaced: [ClosedRange<UInt32>] = [
        0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x2E80...0x312F, 0x31A0...0x9FFF, 0xF900...0xFAFF, 0xFF66...0xFF9F, 0x20000...0x3FFFF
    ]
}

public struct HistoryLibrary: Codable, Equatable, Sendable {
    /// 新的在前。
    public private(set) var sessions: [HistorySessionRecord] = []
    /// 还没推上去的操作，按发生顺序。
    public private(set) var outbox: [HistoryOperation] = []
    /// 本机删过的会话。云端再推来的同一会话一律不要。
    public private(set) var tombstones: Set<String> = []
    /// 云端拉取游标，原样存。
    public private(set) var cursor: Int64 = 0
    /// 云端历史满了，还有句子没推上去。排着的都推完（或者删掉）才算过去。
    public private(set) var quotaExceeded = false
    /// 满了以后知道云端腾出了地方：可以再推新句子了。
    private var hasFreedSpace = false
    /// 这一次满，用户已经点过「去清理」。
    private var isFullNoticeDismissed = false
    /// 服务器不收、不再推的句子：只在这台手机上。
    private var refusedTurns: Set<String> = []
    /// 项目，按建立先后。
    public private(set) var projects: [HistoryProject] = []
    /// 删过的项目。云端再推来的同一项目一律不要。
    public private(set) var projectTombstones: Set<String> = []

    /// 点回来接着翻的、先录了音又接着说的几条里，这次说的是哪几句。那条在别的设备上被删了，这几句另起一条，不跟着没了，见 `rescue`。
    private var added: [String: Set<String>] = [:]
    /// 屏幕上这一段正往里存的那条。不存盘。
    private var writing: String?
    public var isWriting: Bool { writing != nil }
    /// 删掉以后另起的那条。旧编号 → 新编号。不存盘。
    private var renewed: [String: String] = [:]
    /// 搬过去的句子换了编号：云端一句话的编号只能用一次。不存盘。
    private var renewedTurns: [String: String] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case sessions, outbox, tombstones, cursor, quotaExceeded, projects, projectTombstones
        case hasFreedSpace, isFullNoticeDismissed, refusedTurns, added
    }

    /// 老版本存的文件没有后来加的字段，按空的读。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessions = try container.decodeIfPresent([HistorySessionRecord].self, forKey: .sessions) ?? []
        outbox = try container.decodeIfPresent([HistoryOperation].self, forKey: .outbox) ?? []
        tombstones = try container.decodeIfPresent(Set<String>.self, forKey: .tombstones) ?? []
        cursor = try container.decodeIfPresent(Int64.self, forKey: .cursor) ?? 0
        quotaExceeded = try container.decodeIfPresent(Bool.self, forKey: .quotaExceeded) ?? false
        projects = try container.decodeIfPresent([HistoryProject].self, forKey: .projects) ?? []
        projectTombstones = try container.decodeIfPresent(Set<String>.self, forKey: .projectTombstones) ?? []
        hasFreedSpace = try container.decodeIfPresent(Bool.self, forKey: .hasFreedSpace) ?? false
        isFullNoticeDismissed = try container.decodeIfPresent(Bool.self, forKey: .isFullNoticeDismissed) ?? false
        refusedTurns = try container.decodeIfPresent(Set<String>.self, forKey: .refusedTurns) ?? []
        added = try container.decodeIfPresent([String: Set<String>].self, forKey: .added) ?? [:]
        settleFull()
    }

    public static let maxTitleLength = 80

    /// 标题校验，文案照安卓端。返回 nil 表示可以。
    public static func titleError(_ title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "标题不能为空" }
        if trimmed.contains(where: \.isNewline) { return "标题不能包含换行" }
        if trimmed.count > maxTitleLength { return "标题最多 \(maxTitleLength) 个字符" }
        return nil
    }

    public func session(_ id: String) -> HistorySessionRecord? {
        sessions.first { $0.id == id }
    }

    /// 记下一轮。会话第一次有定稿的一轮时才建（安卓端也是这样）。删掉的会话返回 false。
    /// `projectId`：「在此项目新建翻译」开的会话，建会话时放进这个项目。`isAdded`：点回来接着翻的新句子。
    /// `isKept`：这一段还没结束，这条在别处被删了，这一句也要留，见 `rescue`。
    @discardableResult
    public mutating func record(_ turn: HistoryTurnRecord, sessionId: String, kind: HistorySessionRecord.Kind, startedAt: Date,
                                projectId: String? = nil, isAdded: Bool = false, isKept: Bool = false) -> Bool {
        guard !tombstones.contains(sessionId) else { return false }
        var turn = turn
        if let moved = renewedTurns[turn.id] { turn.id = moved }
        var createdInProject: String?
        var earlierTitle: String?
        if let index = sessions.firstIndex(where: { $0.id == sessionId }) {
            if sessions[index].isLocalOnly {
                // 先有录音、后有第一句：之前没推的项目和标题跟在这一轮后面补上。
                createdInProject = sessions[index].projectId
                earlierTitle = sessions[index].title
            }
            if let existing = sessions[index].turns.firstIndex(where: { $0.id == turn.id }) {
                sessions[index].turns[existing] = turn
            } else {
                // 没有开口时刻的照旧接在后面。
                if turn.spokenAt == nil { sessions[index].turns.append(turn) } else { turn.place(in: &sessions[index].turns) }
            }
        } else {
            createdInProject = projectId.flatMap { id in projects.contains { $0.id == id } ? id : nil }
            insert(HistorySessionRecord(id: sessionId, kind: kind, createdAt: startedAt, turns: [turn], projectId: createdInProject))
        }
        if isAdded || isKept { added[sessionId, default: []].insert(turn.id) }
        if isAdded, let index = sessions.firstIndex(where: { $0.id == sessionId }) {
            sessions[index].continuedAt = max(sessions[index].continuedAt ?? turn.completedAt, turn.completedAt)
        }
        let session = sessions.first { $0.id == sessionId }
        let sessionKind = (session?.kind ?? kind) == .synced ? nil : (session?.kind ?? kind).rawValue
        outbox.append(.upsertTurn(sessionId: sessionId, turnId: turn.id,
                                  plaintext: turn.payload(sessionKind: sessionKind, sessionStartedAt: session?.createdAt ?? startedAt)))
        // 移入要排在第一轮后面：服务器上会话由第一轮建出来。
        if let createdInProject { outbox.append(.moveSession(sessionId, to: createdInProject)) }
        if let earlierTitle { outbox.append(.patchTitle(sessionId: sessionId, title: earlierTitle)) }
        return true
    }

    // MARK: - 接着翻

    /// 这一条现在存在哪个编号下：没被删过就是它自己。
    public func current(_ sessionId: String) -> String { renewed[sessionId] ?? sessionId }

    /// 从现在起接着往这一条里存：点回来接着翻的，或者这一段已经存了一部分。
    public mutating func keepWriting(to sessionId: String) {
        renewed[sessionId] = nil
        writing = sessionId
        trimAdded()
    }

    /// 离开了接着翻的那条。以后它在别的设备上被删，只留还没传上去的新句子。
    public mutating func stopWriting() {
        writing = nil
        trimAdded()
    }

    /// 这一条被删了、后面还要往里存：换一个编号另起。已经另起过的不再换。
    public mutating func renew(_ sessionId: String) {
        let now = current(sessionId)
        guard tombstones.contains(now) else { return }
        replace(now, with: UUID().uuidString.lowercased())
    }

    private mutating func replace(_ old: String, with fresh: String) {
        for (key, value) in renewed where value == old { renewed[key] = fresh }
        renewed[old] = fresh
        if writing == old { writing = fresh }
    }

    /// 传上去了、也不在屏幕上接着翻的，不用再记：以后在别处删掉就是真的不要了。
    private mutating func trimAdded() {
        guard !added.isEmpty else { return }
        let waiting = localTurns
        for (id, turns) in added where id != writing {
            let rest = turns.intersection(waiting)
            added[id] = rest.isEmpty ? nil : rest
        }
    }

    /// 接着翻的那条在别的设备上被删了：旧句子跟着没了，新说的另起一条。
    /// 还在屏幕上的，这次说的都留；已经离开的，只留云端还没收到的。
    private mutating func rescue(_ session: HistorySessionRecord) {
        guard let mine = added.removeValue(forKey: session.id) else { return }
        let waiting = localTurns
        let turns = session.turns.filter { mine.contains($0.id) && (writing == session.id || waiting.contains($0.id)) }
        guard let startedAt = turns.map(\.order).min() else { return }
        let fresh = UUID().uuidString.lowercased()
        replace(session.id, with: fresh)
        for old in turns {
            var turn = old
            turn.id = UUID().uuidString.lowercased()
            for (key, value) in renewedTurns where value == old.id { renewedTurns[key] = turn.id }
            renewedTurns[old.id] = turn.id
            record(turn, sessionId: fresh, kind: session.kind, startedAt: startedAt, isAdded: session.continuedAt != nil, isKept: true)
        }
    }

    /// 记下这次会话在本机有一段录音，接着翻的排在前几段后面。一句翻译都没有时也建会话，否则录音没地方听。删掉的会话返回 false。
    @discardableResult
    public mutating func addRecording(sessionId: String, kind: HistorySessionRecord.Kind, startedAt: Date, seconds: Double,
                                      projectId: String? = nil) -> Bool {
        guard !tombstones.contains(sessionId) else { return false }
        if !sessions.contains(where: { $0.id == sessionId }) {
            insert(HistorySessionRecord(id: sessionId, kind: kind, createdAt: startedAt,
                                        projectId: projectId.flatMap { id in projects.contains { $0.id == id } ? id : nil }))
        }
        guard let index = sessions.firstIndex(where: { $0.id == sessionId }) else { return false }
        let name = RecordingName(sessionId: sessionId, kind: kind, startedAt: startedAt)
        let take = RecordingTake(startedAt: startedAt, seconds: seconds, fileName: name.take)
        var takes = sessions[index].recordings
        // 同一段又存了一次（压到一半 App 关了，下次打开接着压）：换掉，不多出一段。
        if let same = takes.firstIndex(where: { RecordingName(sessionId: sessionId, kind: kind, startedAt: $0.startedAt).take == name.take }) {
            takes[same] = take
        } else {
            let place = (takes.lastIndex { $0.startedAt <= startedAt }).map { $0 + 1 } ?? 0
            takes.insert(take, at: place)
            // 插到了拼好的那几段中间：整段对不上了。
            if let joined = sessions[index].joined, place < joined.count { sessions[index].joined = nil }
        }
        sessions[index].takes = takes
        sessions[index].audioSeconds = takes.reduce(0) { $0 + $1.seconds }
        return true
    }

    /// 前 `count` 段拼成了一整段。一段没什么可拼的；拼的时候这条被删了，返回 false。
    @discardableResult
    public mutating func setJoined(_ sessionId: String, count: Int, seconds: Double) -> Bool {
        guard count > 1, let index = sessions.firstIndex(where: { $0.id == sessionId }),
              count <= sessions[index].recordings.count else { return false }
        sessions[index].joined = JoinedRecording(count: count, seconds: seconds)
        return true
    }

    /// 只删整段，分段留着。
    public mutating func removeJoined(_ sessionId: String) {
        guard let index = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        sessions[index].joined = nil
    }

    public mutating func rename(_ sessionId: String, to title: String, at date: Date) {
        guard let index = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        sessions[index].title = trimmed
        sessions[index].titleUpdatedAt = date
        if !sessions[index].isLocalOnly { outbox.append(.patchTitle(sessionId: sessionId, title: trimmed)) }
    }

    public mutating func delete(_ sessionId: String) {
        let isLocalOnly = session(sessionId)?.isLocalOnly == true
        sessions.removeAll { $0.id == sessionId }
        tombstones.insert(sessionId)
        added[sessionId] = nil
        // 这个会话还没推上去的内容不用再推了，只推删除。
        outbox.removeAll { $0.sessionId == sessionId }
        // 从没推上去的也推：正在路上的那一批可能已经收下了。服务器没见过的会话也收删除。
        if !isLocalOnly { outbox.append(.deleteSession(sessionId: sessionId)) }
        settleFull()
    }

    /// `kept`：正在录音的那一条留着。
    public mutating func deleteAll(except kept: String? = nil) {
        for session in sessions where session.id != kept { delete(session.id) }
    }

    /// 推送成功后，把推上去的这几条从队列里拿掉。
    public mutating func acknowledge(_ sent: [HistoryOperation]) {
        let ids = Set(sent.map(\.operationId))
        outbox.removeAll { ids.contains($0.operationId) }
        if sent.contains(where: { $0.kind == .sessionDelete }) { hasFreedSpace = quotaExceeded }
        trimAdded()
        settleFull()
    }

    /// 服务器认定这一条不行：只不再推它，本机的内容不动。队列里没有这一条时返回 false。
    public mutating func skip(_ operationId: String) -> Bool {
        guard let index = outbox.firstIndex(where: { $0.operationId == operationId }) else { return false }
        let operation = outbox.remove(at: index)
        if operation.kind == .turnUpsert, let turn = operation.turnId { refusedTurns.insert(turn) }
        settleFull()
        return true
    }

    // MARK: - 云端满了

    /// 推了新句子，云端说放不下。
    public mutating func markFull() {
        hasFreedSpace = false
        quotaExceeded = true
        settleFull()
    }

    /// 没有等着推的句子，就不算满着。
    private mutating func settleFull() {
        guard quotaExceeded, !outbox.contains(where: { $0.kind == .turnUpsert }) else { return }
        quotaExceeded = false
        hasFreedSpace = false
        isFullNoticeDismissed = false
    }

    /// 要不要提醒「云端历史已满」。点过「去清理」，同一次满就不再提醒。
    public var showsFullNotice: Bool { quotaExceeded && !isFullNoticeDismissed }

    public mutating func dismissFullNotice() { isFullNoticeDismissed = quotaExceeded }

    /// 排着没推上去的，和服务器不收的。
    private var localTurns: Set<String> {
        refusedTurns.union(outbox.lazy.filter { $0.kind == .turnUpsert }.compactMap(\.turnId))
    }

    /// 只在这台手机上、还没到云端的句子有多少。
    public var unsyncedTurnCount: Int {
        let waiting = localTurns
        guard !waiting.isEmpty else { return 0 }
        return sessions.reduce(0) { total, session in total + session.turns.reduce(0) { $0 + (waiting.contains($1.id) ? 1 : 0) } }
    }

    public var hasRecordings: Bool { sessions.contains { $0.audioSeconds != nil } }

    /// 接下来推哪些，按发生的先后；空的就是没有能推的了。
    /// `includesProjects`：服务器还没确认支持项目时，项目操作先留着（老服务器不认，会整批 400）。
    /// `retriesFull`：满着也再试一次新句子。
    public func nextBatch(includesProjects: Bool, retriesFull: Bool = false, limit: Int = 100) -> [HistoryOperation] {
        let pending = outbox.lazy.filter { includesProjects || !$0.kind.isProject }
        // 删除先推：云端满了的时候，删掉的要先腾出地方，后面的新内容才推得上去。
        let deletions = Array(pending.filter { $0.kind == .sessionDelete }.prefix(limit))
        guard deletions.isEmpty else { return deletions }
        guard quotaExceeded, !hasFreedSpace, !retriesFull else { return Array(pending.prefix(limit)) }
        // 满着：不占地方的才推。会话由第一轮建出来，一句都没推上去的，它的标题和项目跟着一起等。
        let edits = pending.filter { $0.kind != .turnUpsert }
        let unseen = unseenSessions(among: Set(edits.compactMap(\.sessionId)))
        return Array(edits.filter { operation in operation.sessionId.map { !unseen.contains($0) } ?? true }.prefix(limit))
    }

    /// 退出登录时交给云端的最后一批：还没推上去的删除、改名和项目，删除在前。没传上去的句子不在里面，退出前已经问过。
    /// 云端还没见过的那几场，改名和移项目也不用带：句子都不在，推了会被拒绝。
    public var farewell: [HistoryOperation] {
        let edits = outbox.filter { $0.kind != .turnUpsert && $0.kind != .sessionDelete }
        let unseen = unseenSessions(among: Set(edits.compactMap(\.sessionId)))
        let kept = edits.filter { operation in operation.sessionId.map { !unseen.contains($0) } ?? true }
        return outbox.filter { $0.kind == .sessionDelete } + kept
    }

    /// 这些会话里，云端还一句都没有的。
    private func unseenSessions(among ids: Set<String>) -> Set<String> {
        guard !ids.isEmpty else { return [] }
        let waiting = localTurns
        return Set(sessions.lazy.filter { session in
            ids.contains(session.id) && session.kind != .synced && !session.turns.contains { !waiting.contains($0.id) }
        }.map(\.id))
    }

    /// 应用一页云端变更，再把游标挪到这一页的 `next_cursor`。
    /// `includesProjects`：这一页是带 `projects=1` 拉的（会话的 `project_id` 可信）；不带时不动本机的项目归属。
    public mutating func apply(_ page: HistoryPage, includesProjects: Bool = false) {
        for change in page.changes { apply(change, includesProjects: includesProjects) }
        // 拉得到就是已经在云端了：一批推到一半说满了，前面收下的那几句不用再推。
        let arrived = Set(page.changes.compactMap { $0.turn.flatMap { $0.deletedAt == nil ? $0.id : nil } })
        if !arrived.isEmpty {
            outbox.removeAll { $0.kind == .turnUpsert && $0.turnId.map(arrived.contains) == true }
            refusedTurns.subtract(arrived)
            trimAdded()
        }
        dropDeleted()
        cursor = page.nextCursor
    }

    /// 已经删掉的会话和项目，还没推上去的修改都不要了：服务器会拒绝，整个队列跟着卡住。
    public mutating func dropDeleted() {
        outbox.removeAll { operation in
            if operation.kind != .sessionDelete, let id = operation.sessionId, tombstones.contains(id) { return true }
            if operation.kind == .projectUpsert, let id = operation.projectId, projectTombstones.contains(id) { return true }
            return false
        }
        takeOut(of: projectTombstones)
        settleFull()
    }

    private mutating func apply(_ change: HistoryChange, includesProjects: Bool) {
        if let project = change.project { apply(project) }
        guard let remote = change.session else { return }
        let sessionId = remote.id
        if remote.deletedAt != nil {
            let deleted = session(sessionId)
            sessions.removeAll { $0.id == sessionId }
            // 别的设备删的，云端腾出了地方。本机删的推上去时已经算过。
            if tombstones.insert(sessionId).inserted { hasFreedSpace = quotaExceeded }
            if let deleted { rescue(deleted) }
            return
        }
        if tombstones.contains(sessionId) { return }
        if !sessions.contains(where: { $0.id == sessionId }) {
            insert(HistorySessionRecord(id: sessionId, kind: .synced, createdAt: remote.createdAt))
        }
        guard let index = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        // 本机还有没推上去的移动时以本机为准（推上去后下次拉取就一致了）。
        if includesProjects, !outbox.contains(where: { $0.kind == .sessionProject && $0.sessionId == sessionId }) {
            sessions[index].projectId = remote.projectId.flatMap { projectTombstones.contains($0) ? nil : $0 }
        }
        // 标题也一样。不比两边的时间：手机的钟快几分钟，别处刚改的就一直不显示。
        if let title = remote.title, let updated = remote.titleUpdatedAt,
           !outbox.contains(where: { $0.kind == .titlePatch && $0.sessionId == sessionId }) {
            sessions[index].title = title
            sessions[index].titleUpdatedAt = updated
        }
        guard let turn = change.turn else { return }
        if turn.deletedAt != nil {
            sessions[index].turns.removeAll { $0.id == turn.id }
            hasFreedSpace = quotaExceeded
        } else if let plaintext = turn.plaintext, let record = HistoryTurnRecord(id: turn.id, payload: plaintext) {
            if let existing = sessions[index].turns.firstIndex(where: { $0.id == record.id }) {
                sessions[index].turns[existing] = record
            } else {
                sessions[index].turns.append(record)
                sessions[index].turns.sort { $0.order < $1.order }
            }
            if sessions[index].kind == .synced {
                restoreSessionContext(at: index, from: HistoryTurnRecord.sessionContext(payload: plaintext), turn: record)
            }
        }
    }

    /// 云端拉下来的会话，`created_at` 是服务器收到第一轮的时间，比真实开始晚（离线时会晚很多）。
    /// 这一轮带了会话开始时间和类型就用它；没带（安卓端、老版本上传的）至少不晚于最早的一轮。
    private mutating func restoreSessionContext(at index: Int, from context: HistoryTurnRecord.SessionContext?, turn: HistoryTurnRecord) {
        var session = sessions[index]
        if let raw = context?.kind, let kind = HistorySessionRecord.Kind(rawValue: raw), kind != .synced {
            session.kind = kind
        }
        let started = context?.startedAt ?? turn.completedAt
        guard started < session.createdAt || session.kind != sessions[index].kind else { return }
        session.createdAt = min(session.createdAt, started)
        sessions.remove(at: index)
        insert(session)
    }

    private mutating func apply(_ remote: HistoryChange.Project) {
        let projectId = remote.id
        if remote.deletedAt != nil {
            removeProject(projectId)
            return
        }
        // 本机删了的不复活；本机还有没推上去的修改时以本机为准。
        if projectTombstones.contains(projectId)
            || outbox.contains(where: { $0.kind == .projectUpsert && $0.projectId == projectId }) { return }
        guard let document = remote.document, let project = HistoryProject(id: projectId, document: document) else { return }
        if let index = projects.firstIndex(where: { $0.id == projectId }) {
            projects[index] = project
        } else {
            projects.append(project)
        }
    }

    // MARK: - 项目

    public func project(_ id: String?) -> HistoryProject? {
        guard let id else { return nil }
        return projects.first { $0.id == id }
    }

    /// 项目里有内容的记录，新的在前。
    public func sessions(inProject projectId: String) -> [HistorySessionRecord] {
        sessions.filter { $0.projectId == projectId && $0.hasContent }
    }

    /// 建一个项目。名称不合规或满了返回 nil。
    @discardableResult
    public mutating func createProject(name: String, color: Int, sourceLanguage: String?, targetLanguage: String?) -> HistoryProject? {
        guard HistoryProject.nameError(name) == nil, projects.count < HistoryProject.maxCount else { return nil }
        let project = HistoryProject(name: name.trimmingCharacters(in: .whitespaces), color: color,
                                     sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
        projects.append(project)
        outbox.append(.upsertProject(project))
        return project
    }

    /// 改名、改颜色、改默认语言。整份覆盖（服务器按收到的先后，后到的为准）。
    public mutating func updateProject(_ project: HistoryProject) {
        guard HistoryProject.nameError(project.name) == nil,
              let index = projects.firstIndex(where: { $0.id == project.id }) else { return }
        var updated = project
        updated.name = project.name.trimmingCharacters(in: .whitespaces)
        projects[index] = updated
        // 同一项目还没推上去的旧版本就地换成新的：不能挪到队尾，
        // 否则排在它后面的「移到这个项目」会先到服务器，那时项目还不存在。
        if let pending = outbox.lastIndex(where: { $0.kind == .projectUpsert && $0.projectId == project.id }) {
            outbox[pending] = .upsertProject(updated)
        } else {
            outbox.append(.upsertProject(updated))
        }
    }

    /// 删项目：里面的记录不删，回到「最近使用」。
    public mutating func deleteProject(_ projectId: String) {
        guard projects.contains(where: { $0.id == projectId }) else { return }
        removeProject(projectId)
        // 还没推上去的修改和移入都不用推了（移入一个服务器没见过的项目会被拒）。
        outbox.removeAll { $0.kind == .projectUpsert && $0.projectId == projectId }
        takeOut(of: [projectId])
        outbox.append(.deleteProject(projectId))
    }

    /// 正要移进去的项目没了。云端可能还把这一条算在原来的项目里，改成移出来；云端还没见过的那几条不用说。
    private mutating func takeOut(of gone: Set<String>) {
        let moves = outbox.indices.filter { outbox[$0].kind == .sessionProject && outbox[$0].projectId.map(gone.contains) == true }
        guard !moves.isEmpty else { return }
        let unseen = unseenSessions(among: Set(moves.compactMap { outbox[$0].sessionId }))
        for index in moves.reversed() {
            if let id = outbox[index].sessionId, !unseen.contains(id) {
                outbox[index] = .moveSession(id, to: nil)
            } else {
                outbox.remove(at: index)
            }
        }
    }

    /// 把记录移进项目；`projectId` 为 nil 是移出。
    public mutating func move(_ sessionId: String, to projectId: String?) {
        guard let index = sessions.firstIndex(where: { $0.id == sessionId }),
              projectId.map({ id in projects.contains { $0.id == id } }) ?? true,
              sessions[index].projectId != projectId else { return }
        sessions[index].projectId = projectId
        outbox.removeAll { $0.kind == .sessionProject && $0.sessionId == sessionId }
        if !sessions[index].isLocalOnly { outbox.append(.moveSession(sessionId, to: projectId)) }
    }

    private mutating func removeProject(_ projectId: String) {
        projects.removeAll { $0.id == projectId }
        projectTombstones.insert(projectId)
        for index in sessions.indices where sessions[index].projectId == projectId {
            sessions[index].projectId = nil
        }
    }

    private mutating func insert(_ session: HistorySessionRecord) {
        let index = sessions.firstIndex { $0.createdAt < session.createdAt } ?? sessions.endIndex
        sessions.insert(session, at: index)
    }

    /// 菜单「最近使用」的先后：接着翻过的提到前面，其余照旧按开始时间。
    public func recentSessions() -> [HistorySessionRecord] {
        let visible = visibleSessions()
        guard visible.contains(where: { $0.continuedAt != nil }) else { return visible }
        return visible.enumerated().sorted { ($0.element.usedAt, $1.offset) > ($1.element.usedAt, $0.offset) }.map(\.element)
    }

    /// 列表里显示的会话：有内容的，按搜索词过滤（标题、原文、译文、语言代码，规则见 `SearchText`）。
    public func visibleSessions(matching query: String = "") -> [HistorySessionRecord] {
        let withContent = sessions.filter(\.hasContent)
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return withContent }
        return withContent.filter { $0.mentions(needle) }
    }
}

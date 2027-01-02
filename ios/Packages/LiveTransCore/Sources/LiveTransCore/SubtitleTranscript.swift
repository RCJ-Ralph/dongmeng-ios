import Foundation

/// Live subtitle snapshots and completed lines for one conversation.
public struct SubtitleTranscript: Sendable {
    public enum Side: Equatable, Sendable {
        case near, far
    }

    public struct Line: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let side: Side
        public let segmentId: Int64?
        public fileprivate(set) var source: String
        public fileprivate(set) var translation: String
        public fileprivate(set) var isSourceFinal: Bool
        /// Time the translation was finalized, if it has finished.
        public fileprivate(set) var completedAt: Date?
        /// 这一轮还没结束，空着的原文或译文可能还会来。只在 `ConversationTimeline.shown` 里为真。
        public internal(set) var isOpen = false

        public init(id: UUID = UUID(), side: Side = .near, segmentId: Int64? = nil, source: String = "", translation: String = "",
                    completedAt: Date? = nil) {
            self.id = id
            self.side = side
            self.segmentId = segmentId
            self.source = source
            self.translation = translation
            self.isSourceFinal = completedAt != nil
            self.completedAt = completedAt
        }
    }

    public struct Update: Sendable {
        public let line: Line
        public let characterDelta: Int
    }

    public private(set) var lines: [Line]
    private var numberedLines: [Int64: Int] = [:]
    private var sourceIndex: Int
    private var translationIndex: Int
    private var sessionStart: Int
    /// 第一句用这个编号，和等待时先占位的那一句是同一句，文字来了不会换一行。
    private var firstLineID: UUID?
    /// 下一句新的用这个编号；单向翻译听到有人开口时先占了一行。
    public var nextLineID: UUID?

    public init(lines: [Line] = []) {
        self.lines = lines
        sourceIndex = lines.count
        translationIndex = lines.count
        sessionStart = lines.count
    }

    init(firstLineID: UUID) {
        self.init()
        self.firstLineID = firstLineID
    }

    /// A new socket can reuse segment numbers, including when the speaker switches.
    public mutating func beginSession() {
        // 占着的那一行是上一段的最后一句的，它晚到时还要用：两句不能共一个编号。
        nextLineID = nil
        numberedLines.removeAll()
        sourceIndex = lines.count
        translationIndex = lines.count
        sessionStart = lines.count
    }

    /// 断线后换了一条新连接，没译完的句子会重新来一遍：先撤掉这次会话里还没定稿的。
    /// `keepsText`：断得太久，那句的声音已经不在了，不会再来：有字的留着，当作说完，交回去存。
    @discardableResult
    public mutating func restartSession(keepsText: Bool = false) -> [Line] {
        var kept: [Line] = []
        if keepsText {
            for index in lines.indices.dropFirst(sessionStart)
            where lines[index].completedAt == nil && !(lines[index].source + lines[index].translation).isEmpty {
                lines[index].isSourceFinal = true
                lines[index].completedAt = Date()
                kept.append(lines[index])
            }
        }
        lines = lines.enumerated().filter { $0.offset < sessionStart || $0.element.completedAt != nil }.map(\.element)
        // 换了连接，接着说的还是那一句。
        let place = nextLineID
        beginSession()
        nextLineID = place
        return kept
    }

    /// 上一段的最后一句晚到了，屏幕上可能已经是新的一段：有它就补完，没有就插在它前面那句（`previous`）后头，不动新说的。
    public mutating func settle(_ line: Line, after previous: UUID?) {
        if let index = lines.firstIndex(where: { $0.id == line.id }) {
            lines[index] = line
            return
        }
        let index = previous.flatMap { id in lines.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
        lines.insert(line, at: index)
        numberedLines = numberedLines.mapValues { $0 >= index ? $0 + 1 : $0 }
        if sourceIndex >= index { sourceIndex += 1 }
        if translationIndex >= index { translationIndex += 1 }
        if sessionStart >= index { sessionStart += 1 }
    }

    /// 同上。`order`：这几句本来的先后；排在它前面、屏幕上还有的里头，接在最近的那句后面。
    public mutating func settle(_ line: Line, in order: [UUID]) {
        let shown = Set(lines.map(\.id))
        settle(line, after: order.prefix { $0 != line.id }.last(where: shown.contains))
    }

    @discardableResult
    public mutating func apply(kind: SubtitleKind, text: String, segmentId: Int64?, side: Side,
                               at now: Date = Date()) -> Update? {
        let index: Int?
        if let segmentId {
            index = numberedLines[segmentId]
        } else {
            index = unnumberedLine(isSource: kind.isSource)
        }

        let previous = index.map { lines[$0] } ?? Line(id: (lines.isEmpty ? firstLineID : nil) ?? nextLineID ?? UUID(), side: side, segmentId: segmentId)
        var line = previous
        var characterDelta = 0
        if kind.isSource {
            guard kind.isFinal || !line.isSourceFinal else { return nil }
            line.source = text
            line.isSourceFinal = kind.isFinal
        } else {
            guard kind.isFinal || line.completedAt == nil else { return nil }
            if kind.isFinal {
                characterDelta = text.count - (line.completedAt == nil ? 0 : line.translation.count)
                line.completedAt = line.completedAt ?? now
            }
            line.translation = text
        }
        guard line != previous else { return nil }

        if let index {
            lines[index] = line
        } else {
            if let segmentId { numberedLines[segmentId] = lines.count }
            lines.append(line)
            nextLineID = nil
        }
        return Update(line: line, characterDelta: characterDelta)
    }

    /// Unnumbered subtitles are ordered within each stream. Either stream can finish first.
    private mutating func unnumberedLine(isSource: Bool) -> Int? {
        var index = isSource ? sourceIndex : translationIndex
        while index < lines.count {
            let line = lines[index]
            let isFinal = isSource ? line.isSourceFinal : line.completedAt != nil
            if line.segmentId == nil && !isFinal { break }
            index += 1
        }
        if isSource { sourceIndex = index } else { translationIndex = index }
        return index < lines.count ? index : nil
    }
}

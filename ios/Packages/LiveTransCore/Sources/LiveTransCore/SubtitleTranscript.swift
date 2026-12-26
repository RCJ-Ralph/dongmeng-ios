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
        numberedLines.removeAll()
        sourceIndex = lines.count
        translationIndex = lines.count
        sessionStart = lines.count
    }

    /// 断线后换了一条新连接，没译完的句子会重新来一遍：先撤掉这次会话里还没定稿的。
    public mutating func restartSession() {
        lines = lines.enumerated().filter { $0.offset < sessionStart || $0.element.completedAt != nil }.map(\.element)
        beginSession()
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

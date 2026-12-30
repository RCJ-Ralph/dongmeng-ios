import Foundation

/// Each turn owns its socket's segment numbers. Display and playback follow press order.
public struct ConversationTimeline: Sendable {
    /// `line`：念的是哪一句。`turn`：是哪一轮说的。
    public typealias Playback = (side: SubtitleTranscript.Side, data: Data, line: UUID, turn: UUID)

    private struct Turn: Sendable {
        let id: UUID
        let side: SubtitleTranscript.Side
        var transcript: SubtitleTranscript
        var audio: [Data] = []
        /// 译文已经开始念了。
        var spoken = false
        /// 念到一半被打断，后面传来的声音不要了。
        var silenced = false
        var finished = false
        /// 按住够久，不是误碰，先占一句的位置。
        var revealed = false

        init(id: UUID, side: SubtitleTranscript.Side) {
            self.id = id
            self.side = side
            transcript = SubtitleTranscript(firstLineID: id)
        }

        var lines: [SubtitleTranscript.Line] {
            transcript.lines.filter { !$0.source.isEmpty || !$0.translation.isEmpty }
        }

        /// 译音不带句号，念的就算这一轮最新的那句。
        var voiced: UUID { lines.last?.id ?? id }
    }

    private var history: [SubtitleTranscript.Line] = []
    private var turns: [Turn] = []

    public init() {}

    public var lines: [SubtitleTranscript.Line] {
        history + turns.flatMap(\.lines)
    }

    /// 屏幕上显示的句子：比 `lines` 多一句还没有文字、正在等的（两边先显示三个点）。
    public var shown: [SubtitleTranscript.Line] {
        history + turns.flatMap { turn -> [SubtitleTranscript.Line] in
            var lines = turn.lines
            guard !turn.finished else { return lines }
            if lines.isEmpty, turn.revealed { lines = [SubtitleTranscript.Line(id: turn.id, side: turn.side)] }
            for index in lines.indices { lines[index].isOpen = true }
            return lines
        }
    }

    public mutating func reveal(_ id: UUID) {
        guard let index = activeIndex(id) else { return }
        turns[index].revealed = true
    }

    public mutating func begin(_ id: UUID, side: SubtitleTranscript.Side) {
        guard !turns.contains(where: { $0.id == id }) else { return }
        turns.append(Turn(id: id, side: side))
    }

    /// 这一轮换了连接，从头再翻：之前只出到一半的文字不要了，占的位置和先后不变。
    public mutating func restart(_ id: UUID) {
        guard let index = activeIndex(id) else { return }
        turns[index].transcript = SubtitleTranscript(firstLineID: id)
        turns[index].audio = []
    }

    private func activeIndex(_ id: UUID) -> Int? {
        turns.firstIndex { $0.id == id && !$0.finished }
    }

    @discardableResult
    public mutating func apply(_ id: UUID, kind: SubtitleKind, text: String, segmentId: Int64?) -> SubtitleTranscript.Update? {
        guard let index = activeIndex(id) else { return nil }
        let side = turns[index].side
        return turns[index].transcript.apply(kind: kind, text: text, segmentId: segmentId, side: side)
    }

    public mutating func audio(_ id: UUID, data: Data) -> [Playback] {
        guard !data.isEmpty, let index = activeIndex(id) else { return [] }
        if turns[index].silenced { return [] }
        if index == 0 {
            turns[index].spoken = true
            return [(turns[index].side, data, turns[index].voiced, id)]
        }
        turns[index].audio.append(data)
        return []
    }

    /// The player queues these chunks behind any audio it is still playing.
    public mutating func finish(_ id: UUID) -> [Playback] {
        guard let index = activeIndex(id) else { return [] }
        turns[index].finished = true
        var ready: [Playback] = []
        while turns.first?.finished == true {
            history.append(contentsOf: turns.removeFirst().lines)
            guard let next = turns.first else { break }
            ready.append(contentsOf: next.audio.map { (next.side, $0, next.voiced, next.id) })
            if !next.audio.isEmpty { turns[0].spoken = true }
            turns[0].audio.removeAll()
        }
        return ready
    }

    /// 有人按下话筒：正在念的那句不再出声，文字照常。还没开始念的句子不受影响。
    /// `playing`：喇叭里正念着哪一轮。声音比念得快，那一轮可能早就收完了，排在最前面的是下一句，不能算在它头上。
    public mutating func silence(_ playing: UUID? = nil) {
        if let playing { return silence(turns: [playing]) }
        guard turns.first?.spoken == true else { return }
        turns[0].silenced = true
    }

    /// 这几轮后面再传来的声音都不要了，文字照常。
    public mutating func silence(turns ids: Set<UUID>) {
        for index in turns.indices where ids.contains(turns[index].id) { turns[index].silenced = true }
    }
}

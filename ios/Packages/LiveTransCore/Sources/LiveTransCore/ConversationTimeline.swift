import Foundation

/// Each turn owns its socket's segment numbers. Display and playback follow press order.
public struct ConversationTimeline: Sendable {
    public typealias Playback = (side: SubtitleTranscript.Side, data: Data)

    private struct Turn: Sendable {
        let id: UUID
        let side: SubtitleTranscript.Side
        var transcript: SubtitleTranscript
        var audio: [Data] = []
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
        if index == 0 { return [(turns[index].side, data)] }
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
            ready.append(contentsOf: next.audio.map { (next.side, $0) })
            turns[0].audio.removeAll()
        }
        return ready
    }
}

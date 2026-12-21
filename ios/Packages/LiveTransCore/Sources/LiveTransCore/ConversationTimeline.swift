import Foundation

/// Each turn owns its socket's segment numbers. Display and playback follow press order.
public struct ConversationTimeline: Sendable {
    public typealias Playback = (side: SubtitleTranscript.Side, data: Data)

    private struct Turn: Sendable {
        let id: UUID
        let side: SubtitleTranscript.Side
        var transcript = SubtitleTranscript()
        var audio: [Data] = []
        var finished = false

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

    public mutating func begin(_ id: UUID, side: SubtitleTranscript.Side) {
        guard !turns.contains(where: { $0.id == id }) else { return }
        turns.append(Turn(id: id, side: side))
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

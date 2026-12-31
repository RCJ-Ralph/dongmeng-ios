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
        /// 这一轮整个不出声。
        var silenced = false
        /// 念到一半被打断过，见 `SpeechCut`。
        var cut = SpeechCut()
        var finished = false
        /// 按住够久，不是误碰，先占一句的位置。
        var revealed = false
        /// 说完了，没听到有人说话，见 `unheard(_:)`。
        var unheard = false
        /// 出过字。
        var worded = false

        /// 没听到人说话，也还没等来字和声音：不占位置，也不挡后面的。
        var isBlank: Bool { unheard && !worded && !spoken && audio.isEmpty }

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

        /// 断在这里：排着的、后面才传来的旧声音都不要，之后新出的句子照常念。
        mutating func cutSpeech() {
            let lines = transcript.lines
            let hasText = lines.contains { !$0.translation.isEmpty }
            cut.mark(lines, speaking: hasText ? nil : voiced)
            audio = []
            spoken = false
        }
    }

    private var history: [SubtitleTranscript.Line] = []
    private var turns: [Turn] = []
    /// 一人一只耳机：每一方说的只排在他自己前面那几轮后面，两边互不等，见 `split`。
    private var isSplit = false

    public init() {}

    public var lines: [SubtitleTranscript.Line] {
        history + turns.flatMap(\.lines)
    }

    /// 屏幕上显示的句子：比 `lines` 多一句还没有文字、正在等的（两边先显示三个点）。
    public var shown: [SubtitleTranscript.Line] {
        history + turns.flatMap { turn -> [SubtitleTranscript.Line] in
            var lines = turn.lines
            guard !turn.finished else { return lines }
            if lines.isEmpty, turn.revealed, !turn.unheard || turn.worded { lines = [SubtitleTranscript.Line(id: turn.id, side: turn.side)] }
            for index in lines.indices { lines[index].isOpen = true }
            return lines
        }
    }

    public mutating func reveal(_ id: UUID) {
        guard let index = activeIndex(id) else { return }
        turns[index].revealed = true
    }

    /// 说完了，没听到有人说话：占的位置先收掉，后面几轮的声音也不等它。说得很轻的可能没听出来，所以这一轮照样等结果：
    /// 出了字，按开口的先后回到原来的位置；声音等正在念的那一轮念完再念。返回因此轮到了的。
    public mutating func unheard(_ id: UUID) -> [Playback] {
        guard let index = activeIndex(id) else { return [] }
        turns[index].unheard = true
        return ready()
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
        let update = turns[index].transcript.apply(kind: kind, text: text, segmentId: segmentId, side: side)
        if !turns[index].lines.isEmpty { turns[index].worded = true }
        return update
    }

    public mutating func audio(_ id: UUID, data: Data) -> [Playback] {
        guard !data.isEmpty, let index = activeIndex(id) else { return [] }
        if turns[index].silenced || !turns[index].cut.passes(turns[index].transcript.lines) { return [] }
        turns[index].audio.append(data)
        return isUp(index) ? take(index) : []
    }

    /// 轮到这一轮念了：排在它前面的都收完了；已经念开头的接着念完。
    private func isUp(_ index: Int) -> Bool {
        if turns[index].spoken { return true }
        let side = turns[index].side
        func isApart(_ other: Turn) -> Bool { isSplit && other.side != side }
        guard turns[..<index].allSatisfy({ $0.finished || $0.isBlank || isApart($0) }) else { return false }
        // 没听到人说话的那一轮，声音晚到时后面的可能已经念开头了：等它念完，两句不穿插。
        return !turns[index].unheard || !turns[(index + 1)...].contains { $0.spoken && !$0.finished && !isApart($0) }
    }

    private mutating func take(_ index: Int) -> [Playback] {
        let turn = turns[index]
        guard !turn.audio.isEmpty else { return [] }
        turns[index].audio = []
        turns[index].spoken = true
        return turn.audio.map { (turn.side, $0, turn.voiced, turn.id) }
    }

    /// 换了戴法。返回因此轮到了的。
    public mutating func split(_ wanted: Bool) -> [Playback] {
        guard isSplit != wanted else { return [] }
        isSplit = wanted
        return ready()
    }

    private mutating func ready() -> [Playback] {
        var ready: [Playback] = []
        for index in turns.indices where isUp(index) { ready += take(index) }
        return ready
    }

    /// The player queues these chunks behind any audio it is still playing.
    public mutating func finish(_ id: UUID) -> [Playback] {
        guard let index = activeIndex(id) else { return [] }
        turns[index].finished = true
        let ready = self.ready()
        // 收完了、声音还在等后面那一轮念完的，先留着。
        while let first = turns.first, first.finished, first.audio.isEmpty { history.append(contentsOf: turns.removeFirst().lines) }
        return ready
    }

    /// 有人按下话筒：正在念的那句不再出声，文字照常。还没开始念的句子不受影响，同一轮里之后新出的也照常念。
    /// `playing`：喇叭里正念着哪一轮。声音比念得快，那一轮可能早就收完了，排在最前面的是下一句，不能算在它头上。
    public mutating func silence(_ playing: UUID? = nil) {
        if let playing { return cutSpeech(turns: [playing]) }
        // 没听到人说话的那一轮不挡后面的，正在念的可能排在它后面。
        guard let index = turns.firstIndex(where: { !$0.finished && ($0.spoken || !$0.unheard) }), turns[index].spoken else { return }
        turns[index].cutSpeech()
    }

    /// 这几轮念到一半断了，文字照常。
    public mutating func cutSpeech(turns ids: Set<UUID>) {
        for index in turns.indices where ids.contains(turns[index].id) { turns[index].cutSpeech() }
    }

    /// 这几轮后面再传来的声音都不要了，文字照常。
    public mutating func silence(turns ids: Set<UUID>) {
        for index in turns.indices where ids.contains(turns[index].id) { turns[index].silenced = true }
    }

    /// 来电话、恢复时各调一次：已经有声音的这几轮，念到一半的、排着的、后面才传来的都不念，文字照常。
    /// 声音还没来的不算，翻好了照常念。
    public mutating func cutSpeech() {
        for index in turns.indices where turns[index].spoken || !turns[index].audio.isEmpty || turns[index].cut.isOn {
            turns[index].cutSpeech()
        }
    }
}

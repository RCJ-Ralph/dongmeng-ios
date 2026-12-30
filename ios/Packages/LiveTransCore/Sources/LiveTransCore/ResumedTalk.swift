import Foundation

/// 点「最近使用」里的一条：回到那条的主屏，语言相同，停在上次最后一句，新句子存进同一条（2026-12-30 Ralph 看过小样定的）。
public struct ResumedTalk: Equatable, Sendable {
    /// 记录的编号和开始时间：接着存的用它，不另起一条。
    public let id: String
    public let kind: HistorySessionRecord.Kind
    public let startedAt: Date
    /// 我方的语言，和对方（译文）的。
    public let source: String
    public let target: String
    /// 上次的每一句，编号照旧，再存也不会多一份。
    public let lines: [SubtitleTranscript.Line]
    /// 上次最后一句翻完的时候。
    public let lastAt: Date

    /// 不知道是单向还是面对面的（安卓端、老版本同步来的）、只有录音没有字的，返回 nil：照旧打开详情。
    /// `mine`：我方可能用哪种语言，最像的排前面（屏幕上现在的、翻译卡里的）。只有以前没记谁说的面对面才用得上。
    public init?(_ session: HistorySessionRecord, mine: [String]) {
        guard session.kind != .synced, let last = session.turns.last else { return nil }
        id = session.id
        kind = session.kind
        startedAt = session.createdAt
        lastAt = session.turns.map(\.completedAt).max() ?? last.completedAt
        let pair = [last.sourceLanguage, last.targetLanguage]
        let near: String
        switch (session.kind, last.isFar) {
        case (.faceToFace, true?): near = last.targetLanguage
        case (.faceToFace, nil):
            // 第一句是我说的，除非屏幕上、翻译卡里看得出我方用另一种。
            near = mine.first(where: pair.contains)
                ?? session.turns.first { pair.contains($0.sourceLanguage) && pair.contains($0.targetLanguage) }?.sourceLanguage
                ?? last.sourceLanguage
        default: near = last.sourceLanguage
        }
        source = near
        target = near == last.sourceLanguage ? last.targetLanguage : last.sourceLanguage
        let isFace = session.kind == .faceToFace
        lines = session.turns.map { turn in
            let isFar = isFace && (turn.isFar ?? (turn.sourceLanguage != near && turn.targetLanguage == near))
            return SubtitleTranscript.Line(id: UUID(uuidString: turn.id) ?? UUID(), side: isFar ? .far : .near, source: turn.sourceText,
                                           translation: turn.translatedText, completedAt: turn.completedAt)
        }
    }
}

/// 上次停的地方那条波浪线和中间的「New」。新翻满三句就收走。
public struct NewMark: Equatable, Sendable {
    /// 新翻满几句就不用再提醒了。
    public static let stay = 3
    /// 离开不到这么久又点回来，不出现。
    public static let away: TimeInterval = 5 * 60

    /// 上次的句子。
    private let old: Set<UUID>
    /// 新的已经够了：等回到最底下再淡掉。
    public private(set) var isDone = false

    public init(after lines: [SubtitleTranscript.Line]) { old = Set(lines.map(\.id)) }

    /// 点回来时要不要出现。`leftAt`：什么时候离开这条的；App 关过就不知道了，按最后一句的时间算。
    public static func shows(leftAt: Date?, lastAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(max(leftAt ?? lastAt, lastAt)) >= away
    }

    /// 屏幕上的句子变了。
    public mutating func update(_ lines: [SubtitleTranscript.Line]) {
        guard !isDone else { return }
        let old = self.old
        isDone = lines.lazy.filter { $0.completedAt != nil && !old.contains($0.id) }.prefix(Self.stay).count == Self.stay
    }

    /// 画在第几句前面；一句新的都没有就在最后一句后面。上次的句子都不在屏幕上了是 nil。
    public func index(in lines: [SubtitleTranscript.Line]) -> Int? {
        lines.lastIndex { old.contains($0.id) }.map { $0 + 1 }
    }
}

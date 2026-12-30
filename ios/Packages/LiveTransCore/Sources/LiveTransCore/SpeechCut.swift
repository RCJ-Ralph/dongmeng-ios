import Foundation

/// 念译文被打断以后：断掉的不补念，直接跟上最新的（2026-12-30 Ralph 定）。来电话、按话筒、插拔耳机都是这一条。
/// 声音不带是哪一句，只能看文字：那时已经有译文的句子算旧的，它们剩下的声音后来才到也不念；
/// 屏幕上出现了新一句的译文，从那时起传来的才念。
public struct SpeechCut: Sendable {
    private var old: Set<UUID>?

    /// 断过，还没等到新的一句。
    public var isOn: Bool { old != nil }

    public init() {}

    /// 断的时候、恢复的时候各记一次。`speaking`：正念着、但译文还没出来的那一句。
    public mutating func mark(_ lines: [SubtitleTranscript.Line], speaking: UUID? = nil) {
        var ids = old ?? []
        for line in lines where !line.translation.isEmpty { ids.insert(line.id) }
        if let speaking { ids.insert(speaking) }
        old = ids
    }

    /// 刚传来的这一块念不念。
    public mutating func passes(_ lines: [SubtitleTranscript.Line]) -> Bool {
        guard let old else { return true }
        guard lines.contains(where: { !$0.translation.isEmpty && !old.contains($0.id) }) else { return false }
        self.old = nil
        return true
    }
}

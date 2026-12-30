import Foundation

/// 翻好了、没跟着录音存、这一段也还没结束的那几句。App 被关掉以后还在，下次打开直接存进存档，不问（2026-12-30 Ralph：「不弹窗，自动存」）。
/// 存进去之前不算存档：不进列表、不上传，跟着这台手机上的账户走。
public struct UnsavedTalk: Codable, Equatable, Identifiable, Sendable {
    /// 存进存档时就是那一条的编号，存两遍也只有一条。
    public var id: String
    public var kind: HistorySessionRecord.Kind
    public var startedAt: Date
    public var turns: [HistoryTurnRecord]
    /// 「在此项目新建翻译」定好的项目。
    public var projectId: String?
    /// 点回一条旧记录接着翻的：编号是那条旧记录的。
    public var isContinued: Bool?
    /// 这一段录过音，前面的已经在存档里了，这几句是后来说的。
    public var isWritten: Bool?

    public init(id: String, kind: HistorySessionRecord.Kind, startedAt: Date, turns: [HistoryTurnRecord], projectId: String? = nil,
                isContinued: Bool? = nil, isWritten: Bool? = nil) {
        self.id = id
        self.kind = kind
        self.startedAt = startedAt
        self.turns = turns
        self.projectId = projectId
        self.isContinued = isContinued
        self.isWritten = isWritten
    }
}

extension HistoryLibrary {
    /// 这几段里存档还没有的。刚存进存档、留底还没来得及收掉 App 就关了的，不算第二遍；存过又删掉的也不要。
    /// 接着翻的、已经存了一部分的那条在别的设备上被删了：旧句子跟着没了，新说的这几句另起一条，不丢。
    public func missing(_ talks: [UnsavedTalk]) -> [UnsavedTalk] {
        guard !talks.isEmpty else { return [] }
        let known = Set(sessions.lazy.flatMap(\.turns).map(\.id))
        return talks.compactMap { talk in
            var rest = talk
            rest.turns.removeAll { known.contains($0.id) }
            guard let first = rest.turns.map(\.order).min() else { return nil }
            guard tombstones.contains(talk.id) else { return rest }
            guard talk.isContinued == true || talk.isWritten == true else { return nil }
            rest.id = UUID().uuidString.lowercased()
            rest.startedAt = first
            rest.isContinued = nil
            rest.isWritten = nil
            return rest
        }
    }

    /// 下次打开：存档里还没有的按原来那几段存进去，和当时正常结束一样。没有要存的返回 false。
    public mutating func recover(_ talks: [UnsavedTalk]) -> Bool {
        let rest = missing(talks)
        for talk in rest { record(talk) }
        return !rest.isEmpty
    }

    public mutating func record(_ talk: UnsavedTalk) {
        for turn in talk.turns {
            record(turn, sessionId: talk.id, kind: talk.kind, startedAt: talk.startedAt, projectId: talk.projectId,
                   isAdded: talk.isContinued == true)
        }
    }
}

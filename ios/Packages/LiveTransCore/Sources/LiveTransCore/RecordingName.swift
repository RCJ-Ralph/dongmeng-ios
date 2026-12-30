import Foundation

/// 录音文件的名字：`<会话编号>.<类型>.<开始时间毫秒>`。
/// 会话是什么、什么时候开始都写在名字里，录到一半 App 被关掉，下次打开也能把它放回存档。
public struct RecordingName: Equatable, Sendable {
    public var sessionId: String
    public var kind: HistorySessionRecord.Kind
    public var startedAt: Date

    public init(sessionId: String, kind: HistorySessionRecord.Kind, startedAt: Date) {
        self.sessionId = sessionId
        self.kind = kind
        self.startedAt = startedAt
    }

    /// 不带扩展名。
    public var text: String {
        "\(sessionId).\(kind.rawValue).\(Int64((startedAt.timeIntervalSince1970 * 1000).rounded()))"
    }

    /// 压好以后叫什么：`<会话编号>.<开始时间毫秒>`。一条记录可以有好几段，名字不能只用会话编号。
    public var take: String { "\(sessionId).\(Int64((startedAt.timeIntervalSince1970 * 1000).rounded()))" }

    /// 几段拼成的一整段。
    public static func joined(_ sessionId: String) -> String { sessionId + ".all" }

    public init?(text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, !parts[0].isEmpty, let kind = HistorySessionRecord.Kind(rawValue: parts[1]),
              let millis = Int64(parts[2]) else { return nil }
        self.init(sessionId: parts[0], kind: kind, startedAt: Date(timeIntervalSince1970: TimeInterval(millis) / 1000))
    }

    /// 播放器上的时间，照设计稿 `0:00`、`11:15`；满一小时 `1:02:03`。
    /// 旁白读的时长：「3分12秒」。写成 3:12 会被读成几点几分。
    public static func spoken(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return (h > 0 ? "\(h)小时" : "") + (h > 0 || m > 0 ? "\(m)分" : "") + "\(s)秒"
    }

    public static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

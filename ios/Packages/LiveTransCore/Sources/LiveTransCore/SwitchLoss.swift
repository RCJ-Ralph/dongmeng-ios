import Foundation

/// 换一个账户登录，会从这台手机上永久删掉的东西（画板「换账户登录前的提示」，2026-12-30 Ralph：「照画的做」）。
/// 是 nil 就不用问：还是同一个人，或者都同步了、也没有录音。
public struct SwitchLoss: Equatable, Sendable {
    /// 还没到云端的句子。
    public let turns: Int
    public let hasRecordings: Bool

    /// `owner`：本机的记录是谁的；`user`：正要登录的。`hasChanges`：还有改名、项目、删除这些没同步。
    public init?(owner: String?, user: String, turns: Int, hasRecordings: Bool, hasChanges: Bool) {
        guard let owner, owner.lowercased() != user.lowercased() else { return nil }
        guard turns > 0 || hasRecordings || hasChanges else { return nil }
        self.turns = max(0, turns)
        self.hasRecordings = hasRecordings
    }

    /// 标题里数字用另一种字体，所以和后面的字分开给。
    public var title: String {
        if turns > 0 { return "\(turns) 句翻译尚未同步" }
        return hasRecordings ? "录音只存在这台手机里" : "有改动尚未同步"
    }

    /// 没有录音就不提录音，和退出登录那句一样。
    public var message: String {
        let lost = turns > 0 ? (hasRecordings ? "这些翻译和录音" : "这些翻译") : hasRecordings ? "录音" : "这些改动"
        return "换账户登录将永久删除上一个账户的\(lost)。"
    }
}

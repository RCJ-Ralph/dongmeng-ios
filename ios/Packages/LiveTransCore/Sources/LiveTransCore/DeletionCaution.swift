/// 删除账户前要不要提醒「Apple 订阅不会跟着取消」（2026-12-30 Jason：按合理的做）。
/// 删了账户就再也进不来这一页，不说清楚，人会以为钱也停了。
public enum DeletionCaution: Equatable, Sendable {
    /// 没有订阅，或者已经关了续订：不会再扣钱，不提。
    case none
    /// 还会接着扣。
    case renews
    /// 查不到：说「如果订阅过」。
    case maybe

    /// `renews`：这台手机的 Apple 账户里每一笔有效的订阅会不会续，说不准的是 nil，当成会续。
    /// `plan`：后端说的方案，没查到是 nil。换了 Apple 账户的，手机上看不到那笔订阅，靠它。
    public init(renews: [Bool?], plan: CloudSubscription.Plan?) {
        if renews.contains(where: { $0 != false }) {
            self = .renews
        } else if !renews.isEmpty {
            self = .none
        } else if let plan {
            self = plan == .free ? .none : .renews
        } else {
            self = .maybe
        }
    }
}

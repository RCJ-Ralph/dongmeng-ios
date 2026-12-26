import Foundation

/// 套餐或试用快到期了：最后一天提醒。App Store 自动续费的不算，由调用方排除。
public struct PlanEnding: Equatable, Sendable {
    public var isTrial: Bool
    public var expiresAt: Date

    /// 还没到期、剩不到 24 小时才有。
    public init?(_ entitlement: AccountOverview.Entitlement, at now: Date) {
        guard entitlement.active, let expiresAt = entitlement.expiresAt else { return nil }
        let left = expiresAt.timeIntervalSince(now)
        guard left > 0, left < 86_400 else { return nil }
        isTrial = entitlement.kind == "trial"
        self.expiresAt = expiresAt
    }

    /// 过了到期时间就没有了：下一次开始翻译，服务器会回「套餐已到期」。
    public func notice(at now: Date, calendar: Calendar = .current) -> CapsuleNotice? {
        guard expiresAt > now else { return nil }
        let day = calendar.isDate(expiresAt, inSameDayAs: now) ? "今天" : "明天"
        let time = calendar.dateComponents([.hour, .minute], from: expiresAt)
        let clock = String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
        return CapsuleNotice(text: isTrial ? "试用即将到期" : "套餐即将到期", icon: .planEnding, tone: .warning,
                             action: .showUsage, actionTitle: "查看", explanation: "\(day) \(clock) 到期。")
    }
}

import Foundation

/// 面对面按住说一句的时长（2026-12-25 Ralph 定）。
public enum TalkTurn {
    /// 一句最长多少秒，到时自动收住。
    public static let limit: TimeInterval = 25
    /// 最后几秒蓝边慢慢收短，提醒快到时间了。
    public static let warning: TimeInterval = 5
    /// 按住不到这么久算误碰，不出句子，也不送去翻译。
    public static let minimum: TimeInterval = 0.2

    /// 蓝边收短了多少，0 是整圈，1 是收完。`elapsed`：开始提醒后过了几秒。
    public static func gone(after elapsed: TimeInterval) -> Double {
        guard elapsed.isFinite else { return 0 }
        return min(max(0, elapsed / warning), 1)
    }
}

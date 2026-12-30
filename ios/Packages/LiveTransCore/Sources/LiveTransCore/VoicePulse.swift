import Foundation

/// 正在念的那句译文泛的蓝光：从看不见开始，1.1 秒到最亮，再 1.1 秒退回去，两头慢中间快。
/// 曲线就是系统的 easeInOut（控制点 0.42、0 和 0.58、1），自己算是为了能定每秒画几次。
public enum VoicePulse {
    public static let half: Double = 1.1
    /// 慢慢明暗，每秒 30 次看不出跳。
    public static let step: Double = 1.0 / 30

    /// `elapsed`：亮起来以后过了多少秒。
    public static func opacity(at elapsed: Double) -> Double {
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        let along = (elapsed / half).truncatingRemainder(dividingBy: 2)
        return ease(along <= 1 ? along : 2 - along)
    }

    private static func ease(_ x: Double) -> Double {
        var low = 0.0, high = 1.0
        for _ in 0..<30 {
            let t = (low + high) / 2
            if 3 * (1 - t) * (1 - t) * t * 0.42 + 3 * (1 - t) * t * t * 0.58 + t * t * t < x { low = t } else { high = t }
        }
        let t = (low + high) / 2
        return t * t * (3 - 2 * t)
    }
}

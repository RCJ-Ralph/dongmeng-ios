import UIKit

/// 做完一件事的那一下。做完页面往往就关了，`.sensoryFeedback` 跟着页面一起没了、震不出来，所以这几下直接发。
/// 轻重和别处一致：删掉一样东西是中等的一下（同「自定义」里删卡），存好、移好是系统的「成功」。
@MainActor enum Feel {
    /// 一直留着同一个：临时造的那种，第一下常常来得晚。
    private static let impact = UIImpactFeedbackGenerator(style: .medium)
    private static let notice = UINotificationFeedbackGenerator()

    /// 问「要删吗」的时候先叫醒，点下去就震。
    static func readyToDelete() { impact.prepare() }
    static func deleted() { impact.impactOccurred() }
    static func saved() { notice.notificationOccurred(.success) }
}

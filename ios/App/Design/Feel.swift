import SwiftUI
import UIKit

/// 做完一件事的那一下。做完页面往往就关了，`.sensoryFeedback` 跟着页面一起没了、震不出来，所以这几下直接发。
/// 轻重和别处一致：删掉一样东西是重的一下（同「自定义」里删卡），存好、移好是系统的「成功」。
@MainActor enum Feel {
    /// 一直留着同一个：临时造的那种，第一下常常来得晚。
    private static let impact = UIImpactFeedbackGenerator(style: .heavy)
    private static let notice = UINotificationFeedbackGenerator()

    /// 问「要删吗」的时候先叫醒，点下去就震。
    static func readyToDelete() { impact.prepare() }
    static func deleted() { impact.impactOccurred() }
    static func saved() { notice.notificationOccurred(.success) }
}

/// 全 App 震动的轻重都在这里调（2026-12-28 Ralph：「震动有，但是不是特别明显」，整体加大一档）。
/// 系统的「成功」「警告」力度由苹果定，调不了。
enum FeelLevel {
    /// 刻度：转盘、刻度条每过一格，换一天。原来是系统的「选择」，最轻的一种，不能调力度。
    static let tick: CGFloat = 0.6
    /// 轻：点模式键、停下、展开。原来是 light。
    static let light: CGFloat = 0.9
    /// 问候语打字，每个字一下：和登录页第一句一样重。
    static let typing = launch(0.3)
    /// 登录页、开场的力度写在时间表里（0.3–1）：最轻的从 0.58 起，1 还是 1。
    static func launch(_ strength: Double) -> CGFloat { 0.4 + 0.6 * strength }
}

extension SensoryFeedback {
    static var ltTick: SensoryFeedback { .impact(flexibility: .rigid, intensity: FeelLevel.tick) }
    static var ltLight: SensoryFeedback { .impact(weight: .medium, intensity: FeelLevel.light) }
    /// 重：开始说话、开始录、拿起一张卡、删掉。原来是 medium。
    static var ltStrong: SensoryFeedback { .impact(weight: .heavy) }
    /// 软：进出专注。原来力度 0.7。
    static var ltSoft: SensoryFeedback { .impact(flexibility: .soft, intensity: 1) }
}

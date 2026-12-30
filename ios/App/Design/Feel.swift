import Foundation
import LiveTransCore

/// 做完一件事的那一下：删掉一样东西是重的一下，存好、移好是系统的「成功」。
@MainActor enum Feel {
    /// 问「要删吗」的时候先叫醒，点下去就震。
    static func readyToDelete() { Hand.ready() }
    static func deleted() { Hand.play(.deleted) }
    static func saved() { Hand.play(.saved) }
}

/// 跟着时间表走的那些：开场、登录、问候语打字。别的都在 `HandFeel`。
enum FeelLevel {
    /// 问候语打字，每个字一下：和登录页第一句一样重。
    static let typing = launch(0.3)
    /// 登录页、开场的力度写在时间表里（0.3–1）：最轻的从 0.58 起，1 还是 1。
    static func launch(_ strength: Double) -> Double { 0.4 + 0.6 * strength }
}

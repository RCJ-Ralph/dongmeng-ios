import Foundation

extension StartMessage {
    /// 要后端送回什么。
    public enum Mode: String, Equatable, Sendable {
        /// 字幕和译音。
        case speech = "s2s"
        /// 只要字幕，不做译音。
        case subtitles = "s2t"
    }
}

extension AgentProtocol {
    /// 后端不认这条 `start` 消息。
    public static let invalidStart = "INVALID_START"
}

/// 单向翻译关了「念出译文」就只要字幕，不让后端白做声音、白传一遍（2026-12-29）。
/// 还没更新的后端不认，会回 `INVALID_START`：马上改回原来的要法，这次打开 App 期间不再试。
public struct SubtitlesOnly: Equatable, Sendable {
    public private(set) var isUnsupported = false

    public init() {}

    public func mode(speaks: Bool) -> StartMessage.Mode {
        speaks || isUnsupported ? .speech : .subtitles
    }

    /// 被拒绝的是不是「只要字幕」这一条。是就记住，换回原来的再连一次；原来的也被拒绝就照旧报错，不来回试。
    public mutating func fallsBack(from mode: StartMessage.Mode, code: String) -> Bool {
        guard mode == .subtitles, code == AgentProtocol.invalidStart else { return false }
        isUnsupported = true
        return true
    }

    /// 只要字幕的连接永远不会有声音：听着的时候打开「念出译文」，要换一条。关掉不用换，收到不放就行。
    public static func mustRelink(linked: StartMessage.Mode, speaks: Bool) -> Bool {
        linked == .subtitles && speaks
    }
}

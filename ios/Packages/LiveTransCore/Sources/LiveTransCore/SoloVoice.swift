import Foundation

/// 单向翻译要不要念出译文。设置里的开关，先只存在这台手机（2026-12-29 Ralph 定：放设置里，默认打开）。
public enum SoloVoice {
    public static let key = "lt.solo.speaks"

    /// 没选过就是开着。
    public static func isOn(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    /// 这一块译音放不放：只管单向翻译（`speaker` 是 nil），面对面照旧会念。
    public static func plays(speaker: SubtitleTranscript.Side?, isOn: Bool) -> Bool {
        speaker != nil || isOn
    }
}

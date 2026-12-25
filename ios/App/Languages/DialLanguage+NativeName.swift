import SwiftUI
import UIKit
import LiveTransCore

extension DialLanguage {
    /// 这种语言自己的叫法，面对面没开始时写在两边问候语底下，看这半页的人才认得。除中、英外都待母语者确认。
    var nativeName: String { Self.nativeNames[id] ?? displayName }

    private static let nativeNames: [String: String] = [
        "ar": "العربية", "pl": "Polski", "de": "Deutsch", "ru": "Русский", "fr": "Français",
        "fil": "Filipino", "km": "ភាសាខ្មែរ", "ko": "한국어", "nl": "Nederlands", "cs": "Čeština",
        "lo": "ລາວ", "ms": "Bahasa Melayu", "my": "မြန်မာ", "pt": "Português", "ja": "日本語",
        "sv": "Svenska", "th": "ไทย", "tr": "Türkçe", "uk": "Українська", "es": "Español",
        "el": "Ελληνικά", "it": "Italiano", "hi": "हिन्दी", "id": "Bahasa Indonesia", "en": "English",
        "vi": "Tiếng Việt", "zh": "中文",
    ]

    /// 问候语的字体：Literata 只有拉丁字母，中文用打包的思源宋体（只含问候语用到的字），其余用系统的衬线体。
    func greetingFont(_ size: CGFloat) -> UIFont {
        let name: String? = switch id {
        case "zh": "NotoSerifSC-Regular"
        case "ja": "HiraMinProN-W3"
        case "en", "nl", "fr", "de", "es", "pt", "it", "sv", "id", "ms", "fil": "Literata-Regular"
        default: nil
        }
        if let name, let font = UIFont(name: name, size: size) { return font }
        let system = UIFont.systemFont(ofSize: size)
        return system.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? system
    }

    /// 语言名的字体：Sora 里没有的文字用系统的。
    func nativeNameFont(_ size: CGFloat) -> Font {
        switch id {
        case "zh": LTFont.hanFixed(size, .bold)
        case "ar", "ru", "km", "ko", "lo", "my", "ja", "th", "uk", "el", "hi", "vi": .system(size: size, weight: .semibold)
        default: LTFont.soraFixed(size, .semibold)
        }
    }
}

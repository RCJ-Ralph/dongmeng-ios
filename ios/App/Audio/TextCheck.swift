#if DEBUG || PREVIEW_BYPASS
import SwiftUI
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall text`，正式包里没有）：每种语言的字幕，一行实际多高，和算位置时用的差多少。
/// 泰语、印地语、阿拉伯语这些我们的字体里没有，用的是系统补的字，行高可能更大。只量不判；很长的网址要折行、不能超出去。
@MainActor @Observable
final class TextCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []
    private static let width: CGFloat = 328

    func run() async {
        for language in DialLanguage.all {
            // 面对面大字、小字。用换行隔开三行，不管折在哪。
            let word = Self.samples[language.id] ?? language.talkHint
            let sizes = [true, false].map { isLarge -> String in
                let line = SubtitleStyle.lineHeight(text: word, isLarge: isLarge)
                let one = height(word, isLarge: isLarge, language), three = height("\(word)\n\(word)\n\(word)", isLarge: isLarge, language)
                return String(format: "%.1f/%.0f %.1f/%.0f", one, line, three, line * 3)
            }
            lines.append("行高 \(language.id) \(sizes.joined(separator: " "))")
        }
        let address = "https://example.com/tracking/" + String(repeating: "ABC123456789", count: 8)
        for (name, text) in [("网址", address), ("中文里的网址", "看这里" + address + "就行"), ("一个长词", String(repeating: "Donaudampfschifffahrt", count: 5))] {
            let size = measure(text, isLarge: false, .english)
            lines.append("\(name)：折行不超宽 \(size.width <= Self.width + 0.5 && size.height > 21 * 1.5 ? "对" : "错")")
        }
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func height(_ text: String, isLarge: Bool, _ language: DialLanguage) -> CGFloat { measure(text, isLarge: isLarge, language).height }

    private func measure(_ text: String, isLarge: Bool, _ language: DialLanguage) -> CGSize {
        let host = UIHostingController(rootView: Text(text).modifier(SubtitleStyle(text: text, isLarge: isLarge, language: language)))
        return host.sizeThatFits(in: CGSize(width: Self.width, height: 10_000))
    }

    /// 短的一个词，一行放得下。没有的用英文，等于没量到，所以四种没有提示语的语言都写上。
    private static let samples = ["zh": "海关放行", "en": "Customs", "ar": "الميناء", "km": "កំពង់ផែ", "lo": "ທ່າເຮືອ", "my": "ဆိပ်ကမ်းသို့",
                                  "th": "ที่ท่าเรือนี้", "hi": "बंदरगाह", "ko": "항구에서", "ja": "港に着く", "vi": "Hải Phòng", "ru": "Контейнер", "uk": "Їжак",
                                  "el": "Λιμάνι", "fil": "Daungan", "pl": "Źródło", "cs": "Příliš", "tr": "İstanbul"]
}
#endif

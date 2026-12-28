import CoreText
import LiveTransCore
import UIKit

/// 问候语换一种文字，第一次要从闪存里读那套字体和分词数据，读完之前画面不动。趁没事先在后台读好，换语言那一下不顿。
/// 字体文件是映射进来的，系统要内存时会自己收回。
@MainActor enum GreetingWarm {
    private static var ready: Set<String> = []
    /// 拿着不放，字体才一直留在缓存里。
    private static var fonts: [UIFont] = []

    static func up(_ languages: [DialLanguage]) {
        let time = GreetingTime(date: Date())
        let words = languages.filter { ready.insert($0.id).inserted }.map { ($0, GreetingLibrary.phrases(for: $0.id, at: time).first ?? "") }
        guard !words.isEmpty else { return }
        Task.detached(priority: .utility) {
            for (language, text) in words where !text.isEmpty {
                let font = language.greetingFont(GreetingLayout.size)
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
                _ = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                _ = TypingRhythm(text)
                await keep(font)
            }
        }
    }

    private static func keep(_ font: UIFont) { fonts.append(font) }
}

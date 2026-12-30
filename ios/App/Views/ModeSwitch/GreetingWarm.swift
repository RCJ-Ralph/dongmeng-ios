import CoreText
import LiveTransCore
import UIKit

/// 问候语换一种文字，第一次要从闪存里读字体和分词数据，读完之前画面不动。趁没事先在后台读好，换语言那一下不顿。
/// 字体文件是映射进来的，系统要内存时会自己收回。
@MainActor enum GreetingWarm {
    private static var ready: Set<String> = []
    /// 拿着不放，字体才一直留在缓存里。
    private static var kept: [UIFont] = []

    /// 一打开就先读分词数据：第一句问候语马上要用，和第一帧并着走，能早一点是一点。
    nonisolated static func begin() {
        Task.detached(priority: .userInitiated) { _ = TypingRhythm("你好") }
    }

    /// 当场要用的节奏。`-LTWordsWait N`：在主线程上分词就停 N 秒，像闪存慢的时候读词典那样。
    nonisolated static func rhythm(_ text: String) -> TypingRhythm {
        #if DEBUG
        let wait = UserDefaults.standard.double(forKey: "LTWordsWait")
        if wait > 0, Thread.isMainThread { Thread.sleep(forTimeInterval: wait) }
        #endif
        return TypingRhythm(text)
    }

    static func up(_ languages: [DialLanguage]) {
        let time = GreetingTime(date: Date())
        let words = languages.filter { ready.insert($0.id).inserted }.map { ($0, GreetingLibrary.phrases(for: $0.id, at: time).first ?? "") }
        guard !words.isEmpty else { return }
        Task.detached(priority: .utility) {
            for (language, text) in words {
                let greeting = language.greetingFont(GreetingLayout.size)
                measure(text, greeting)
                let name = readName(of: language)
                _ = TypingRhythm(text)
                await keep(greeting, name)
            }
        }
    }

    /// 底下那行语言名是系统半粗体，中日韩、阿拉伯这些字要另找后备字体，也得先读。
    @discardableResult nonisolated static func readName(of language: DialLanguage) -> UIFont {
        let name = UIFont.systemFont(ofSize: 15, weight: .semibold)
        measure(language.nativeName, name)
        return name
    }

    /// 排一行、量一次笔画：字体和后备字体都会真的读进来。
    private nonisolated static func measure(_ text: String, _ font: UIFont) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        _ = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    }

    private static func keep(_ fonts: UIFont...) { kept += fonts }
}

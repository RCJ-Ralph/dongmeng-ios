import SwiftUI
import UIKit
import LiveTransCore

/// 翻译卡的画面：每种语言一张问候语海报，底色、图案、字都从画板「自定义」原样烤成图（2026-12-27 做进 App）。
/// 大卡只差一行语言名，由界面写上去；小卡是主页胶囊里那一枚。
enum CardArt {
    struct Palette {
        let paper: UInt32
        let ink: UInt32
    }

    /// 卡片按「译成什么」配图：中文 → 日语就是日语那张。
    static func language(of pair: CardPair) -> String { pair.targetLanguage }

    static func palette(_ language: String) -> Palette { palettes[language] ?? Palette(paper: 0x3A3A3A, ink: 0xF9F9F7) }

    static func full(_ language: String) -> UIImage? { image("card-\(language)") }
    /// 还没写字的底：字重新写一遍的那半秒垫在下面。
    static func blank(_ language: String) -> UIImage? { image("card-blank-\(language)") }
    static func mini(_ language: String) -> UIImage? { image("card-mini-\(language)") }
    /// 胶囊里叠在后面、探出一截的那张：问候语缩小，放在露出来的上面一条。
    static func back(_ language: String) -> UIImage? { image("card-back-\(language)") }

    /// 解好码的图留着，滑动时不现解；内存紧张时系统会自己清。
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 48 << 20
        return cache
    }()

    /// 已经解好的才给，不现解。
    static func ready(_ language: String) -> UIImage? { cache.object(forKey: "card-\(language)" as NSString) }

    #if DEBUG || PREVIEW_BYPASS
    /// 测试用：当作系统清了缓存。
    static func forgetForTest() { cache.removeAllObjects() }
    #endif

    /// 哪个线程都能调。
    private static func image(_ name: String) -> UIImage? {
        if let kept = cache.object(forKey: name as NSString) { return kept }
        guard let path = Bundle.main.path(forResource: name, ofType: "webp"), let raw = UIImage(contentsOfFile: path) else { return nil }
        let image = raw.preparingForDisplay() ?? raw
        cache.setObject(image, forKey: name as NSString, cost: Int(raw.size.width * raw.size.height * raw.scale * raw.scale) * 4)
        return image
    }

    private static let palettes: [String: Palette] = [
        "zh": .init(paper: 0xC80F29, ink: 0xFFE6AB), "en": .init(paper: 0xF1E6C8, ink: 0x1C3FC4),
        "hi": .init(paper: 0xF9B9D0, ink: 0x86125F), "es": .init(paper: 0xFFC72E, ink: 0xA80F24),
        "ar": .init(paper: 0x0C6B4C, ink: 0xFBE3A0), "fr": .init(paper: 0x2444D6, ink: 0xFFC4D3),
        "pt": .init(paper: 0x0A714D, ink: 0xFFE769), "ru": .init(paper: 0xD3DFF0, ink: 0xB3142C),
        "id": .init(paper: 0xBD1430, ink: 0xFFF0DC), "de": .init(paper: 0x262628, ink: 0xFFCF33),
        "ja": .init(paper: 0xFBCDD3, ink: 0xB90D31), "vi": .init(paper: 0x930F26, ink: 0xFFDB63),
        "tr": .init(paper: 0xB5EBEE, ink: 0xB01032), "ko": .init(paper: 0x8FE0C6, ink: 0x173AA0),
        "it": .init(paper: 0xDCEFB9, ink: 0x0D6640), "th": .init(paper: 0x5A30B0, ink: 0xFFD98F),
        "fil": .init(paper: 0xB0CEFF, ink: 0xA60E2D), "ms": .init(paper: 0x0F35A0, ink: 0xFFDB4A),
        "pl": .init(paper: 0xFDE0DE, ink: 0xC20F36), "uk": .init(paper: 0xFFDF3D, ink: 0x0F47AC),
        "my": .init(paper: 0xF1DA83, ink: 0x0C6440), "nl": .init(paper: 0xCFE2FF, ink: 0x143DA4),
        "km": .init(paper: 0x1E2D85, ink: 0xFFCF99), "el": .init(paper: 0xF8F4E4, ink: 0x0A5AB8),
        "cs": .init(paper: 0xB0D4FF, ink: 0x9C0F34), "sv": .init(paper: 0x0B57AC, ink: 0xFFDD4D),
        "lo": .init(paper: 0xFFB9AA, ink: 0x3A20A0),
    ]
}

extension DialLanguage {
    static func named(_ code: String) -> DialLanguage? { all.first { $0.id == code } }
}

extension CardPair {
    init(_ source: DialLanguage, _ target: DialLanguage) { self.init(source.id, target.id) }

    /// 两边都认得，才画得出来；新版本存下的语言，旧版本先不显示。
    var languages: (source: DialLanguage, target: DialLanguage)? {
        guard let source = DialLanguage.named(sourceLanguage), let target = DialLanguage.named(targetLanguage) else { return nil }
        return (source, target)
    }
}

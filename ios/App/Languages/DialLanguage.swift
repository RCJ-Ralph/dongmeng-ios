import Foundation
import LiveTransCore

/// 语言转盘上的一种语言。`all` 是设计稿拨盘的环形顺序
/// （`00_tokens-and-motion.md` 的 27 语列表，从阿拉伯语起到中文，再绕回）。
/// `letter` 是设计稿上中文名的拼音首字母，只在规则算不出字母时兜底。
///
/// 转盘的名字、顺序、字母环都按一条规则跟着「App 当前显示的界面语言」走，见 `LanguageCollation`：
/// 名字用这种界面语言的叫法，顺序用这种语言的系统排序，字母取名字转写后的首字母。
/// 中文界面排出来就是设计稿；英文界面是 A–Z；以后加别的界面语言不用再写分支。
struct DialLanguage: Identifiable, Hashable {
    let id: String
    let code: String
    let name: String
    let letter: Character

    var bcp47: String { id }

    /// 当前界面上这个语言占的字母。
    var ringLetter: Character { Self.ringLetters[id] ?? letter }

    var letterIndex: Int { Int(ringLetter.asciiValue ?? 65) - 65 }

    /// 外圈和胶囊上的名字：中文、英文用设计稿定的叫法，其他界面语言用系统的语言名。
    var displayName: String { Self.displayNames[id] ?? name }

    /// App 支持的界面语言（和 project.yml 的 `CFBundleLocalizations` 一致）。第一个是缺省。
    static let supportedUILanguages = ["zh-Hans", "en"]

    /// App 实际显示的界面语言。按系统的规则从用户的语言偏好里挑：
    /// 例如手机是「日语、英语」，App 显示英文，转盘也跟着英文，不会出现一半中文一半英文。
    /// 换系统语言时 iOS 会重启 App，所以启动时算一次就够。
    static let uiLanguage: String =
        Bundle.preferredLocalizations(from: supportedUILanguages, forPreferences: Locale.preferredLanguages).first
            ?? supportedUILanguages[0]

    static let uiLocale = Locale(identifier: uiLanguage)

    static var prefersEnglish: Bool { uiLanguage.hasPrefix("en") }

    private static let displayNames: [String: String] = Dictionary(uniqueKeysWithValues: all.map { language in
        let shown: String
        switch uiLanguage {
        case "zh-Hans": shown = language.name
        case "en": shown = englishNames[language.id] ?? language.name
        default:
            shown = uiLocale.localizedString(forLanguageCode: language.id)?.capitalized(with: uiLocale)
                ?? englishNames[language.id] ?? language.name
        }
        return (language.id, shown)
    })

    private static let ringLetters: [String: Character] = Dictionary(uniqueKeysWithValues: all.compactMap { language in
        let shown = displayNames[language.id] ?? language.name
        return LanguageCollation.indexLetter(of: shown, locale: uiLocale).map { (language.id, $0) }
    })

    private static let englishNames: [String: String] = [
        "ar": "Arabic", "pl": "Polish", "de": "German", "ru": "Russian",
        "fr": "French", "fil": "Filipino", "km": "Khmer", "ko": "Korean",
        "nl": "Dutch", "cs": "Czech", "lo": "Lao", "ms": "Malay",
        "my": "Burmese", "pt": "Portuguese", "ja": "Japanese", "sv": "Swedish",
        "th": "Thai", "tr": "Turkish", "uk": "Ukrainian", "es": "Spanish",
        "el": "Greek", "it": "Italian", "hi": "Hindi", "id": "Indonesian",
        "en": "English", "vi": "Vietnamese", "zh": "Chinese",
    ]

    static let chinese = DialLanguage(id: "zh", code: "CHN", name: "中文", letter: "Z")
    static let english = DialLanguage(id: "en", code: "USA", name: "英语", letter: "Y")

    static let all: [DialLanguage] = [
        DialLanguage(id: "ar", code: "ARB", name: "阿拉伯语", letter: "A"),
        DialLanguage(id: "pl", code: "POL", name: "波兰语", letter: "B"),
        DialLanguage(id: "de", code: "DEU", name: "德语", letter: "D"),
        DialLanguage(id: "ru", code: "RUS", name: "俄语", letter: "E"),
        DialLanguage(id: "fr", code: "FRA", name: "法语", letter: "F"),
        DialLanguage(id: "fil", code: "PHL", name: "菲律宾语", letter: "F"),
        DialLanguage(id: "km", code: "KHM", name: "高棉语", letter: "G"),
        DialLanguage(id: "ko", code: "KOR", name: "韩语", letter: "H"),
        DialLanguage(id: "nl", code: "NLD", name: "荷兰语", letter: "H"),
        DialLanguage(id: "cs", code: "CZE", name: "捷克语", letter: "J"),
        DialLanguage(id: "lo", code: "LAO", name: "老挝语", letter: "L"),
        DialLanguage(id: "ms", code: "MYS", name: "马来语", letter: "M"),
        DialLanguage(id: "my", code: "MMR", name: "缅甸语", letter: "M"),
        DialLanguage(id: "pt", code: "PRT", name: "葡萄牙语", letter: "P"),
        DialLanguage(id: "ja", code: "JPN", name: "日语", letter: "R"),
        DialLanguage(id: "sv", code: "SWE", name: "瑞典语", letter: "R"),
        DialLanguage(id: "th", code: "THA", name: "泰语", letter: "T"),
        DialLanguage(id: "tr", code: "TUR", name: "土耳其语", letter: "T"),
        DialLanguage(id: "uk", code: "UKR", name: "乌克兰语", letter: "W"),
        DialLanguage(id: "es", code: "ESP", name: "西班牙语", letter: "X"),
        DialLanguage(id: "el", code: "GRC", name: "希腊语", letter: "X"),
        DialLanguage(id: "it", code: "ITA", name: "意大利语", letter: "Y"),
        DialLanguage(id: "hi", code: "IND", name: "印地语", letter: "Y"),
        DialLanguage(id: "id", code: "IDN", name: "印尼语", letter: "Y"),
        english,
        DialLanguage(id: "vi", code: "VNM", name: "越南语", letter: "Y"),
        chinese,
    ]

    /// 拨盘顺序：名字按当前界面语言的系统排序。启动时排一次，拖动时每帧要调很多次。
    static let dialOrder: [DialLanguage] = {
        let names = all.map(\.displayName)
        return LanguageCollation.sortedIndices(of: names, locale: uiLocale).map { all[$0] }
    }()

    static func index(of language: DialLanguage) -> Int {
        dialOrder.firstIndex(of: language) ?? 0
    }

    static func at(_ index: Int) -> DialLanguage {
        let order = dialOrder
        let count = order.count
        let wrapped = ((index % count) + count) % count
        return order[wrapped]
    }

    /// 转盘上全部 27 种的代码。只用来认出后端名单里的代码，不代表开通。
    static let knownCodes: Set<String> = Set(all.map(\.id))

    /// 后端开通了实时语音翻译才可选。开通名单来自 `SupportedLanguagesStore`
    /// （进主界面取一次，失败用缓存，没有缓存只开中、英、法、越四种）。
    func isEnabled(in enabled: Set<String>) -> Bool {
        enabled.contains(id)
    }

    /// 点中这个字母时选中的语言。只在已开通的语言里找。
    /// 该字母下有几种已开通的语言时，取当前排序里的第一种：中文界面按拼音顺序，
    /// 英文界面按英文名顺序（所以 S 先是西班牙语，然后才是瑞典语）。
    /// 这个字母没有已开通的语言时，取字母环上最近的、有已开通语言的字母；左右一样近则取后面那个。
    /// 空字母落到的就是 `current` 所在的字母时保持不动（DECISIONS「空字母规则」），
    /// 不改成那个字母下的第一种：例如中文界面选着越南语（Y）点 U，仍是越南语，不会变成意大利语。
    /// 直接点有语言的字母，照常选该字母下的第一种。
    static func first(startingAt letter: Character, enabled: Set<String>, current: DialLanguage? = nil) -> DialLanguage {
        let target = Int(letter.uppercased().first?.asciiValue ?? 65) - 65
        let order = dialOrder
        let usable = order.filter { $0.isEnabled(in: enabled) }
        guard !usable.isEmpty else { return order.first { $0 == .english } ?? order[0] }
        let present = Set(usable.map(\.letterIndex))
        let resolved = nearestLetterIndex(to: target, among: present)
        if resolved != target, let current, current.isEnabled(in: enabled), current.letterIndex == resolved {
            return current
        }
        return usable.first { $0.letterIndex == resolved } ?? usable[0]
    }

    /// 从 `index`（可以超出 0..<27，按环取）开始，朝 `direction` 方向找第一个已开通的语言，
    /// 返回它的（不折回的）下标。`index` 本身已开通就原样返回。全都没开通返回 nil。
    static func enabledIndex(from index: Int, direction: Int, enabled: Set<String>) -> Int? {
        let step = direction < 0 ? -1 : 1
        let count = dialOrder.count
        for offset in 0..<count {
            let candidate = index + offset * step
            if at(candidate).isEnabled(in: enabled) { return candidate }
        }
        return nil
    }

    /// 面对面刻度尺不绕环：在 0...last 范围里朝 `direction` 找下一个已开通的语言，找不到返回 nil。
    static func enabledIndexClamped(after index: Int, direction: Int, enabled: Set<String>) -> Int? {
        let step = direction < 0 ? -1 : 1
        let order = dialOrder
        var candidate = index + step
        while candidate >= 0 && candidate < order.count {
            if order[candidate].isEnabled(in: enabled) { return candidate }
            candidate += step
        }
        return nil
    }

    /// 字母环上离 `target` 最近、且有语言的字母。距离相同取后面的一个。
    /// 字母环两头不接（设计稿：A、Z 拖过头回弹），所以按直线距离算，Y、Z 不会绕到 A。
    static func nearestLetterIndex(to target: Int, among present: Set<Int>) -> Int {
        present.min { a, b in
            let da = abs(a - target)
            let db = abs(b - target)
            return da != db ? da < db : a > b
        } ?? target
    }

    /// 语言下标（可以是小数）对应的字母环位置，0 是 A，26 绕回 A。
    /// 同一字母的几种语言之间字母不动；跨字母时顺着拨盘方向走，不抄近路倒转。
    static func letterPosition(at languageIndex: CGFloat) -> CGFloat {
        let order = dialOrder
        let count = CGFloat(order.count)
        var index = languageIndex.truncatingRemainder(dividingBy: count)
        if index < 0 { index += count }
        let base = Int(floor(index)) % order.count
        let next = (base + 1) % order.count
        let fraction = index - floor(index)
        let start = CGFloat(order[base].letterIndex)
        let end = CGFloat(order[next].letterIndex)
        var delta = end - start
        if delta < -13 { delta += 26 }
        if delta > 13 { delta -= 26 }
        var position = start + fraction * delta
        position = position.truncatingRemainder(dividingBy: 26)
        if position < 0 { position += 26 }
        return position
    }
}

/// 正在改源语言还是目标语言。转盘收起时为 nil。
enum DialSide: Hashable {
    case source, target
}

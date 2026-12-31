import Foundation

/// 登录页正中那句「听懂每个人」，27 种语言各一句，和 App 的语言表一致（画板「登录页（27 种语言轮播）」，2026-12-27 Ralph 定）。
/// 除了中文、英语，译文还没有找母语的人核对过。
public struct LoginPhrase: Equatable, Sendable {
    /// 和语言转盘的编号一样。
    public let language: String
    /// 一行或两行。
    public let rows: [String]
    /// 整句：两行中间补上空格，日文不补。
    public let text: String
    public let rhythm: TypingRhythm
    /// 第二行从整句的第几个字开始。
    public let secondRow: Int

    init(_ language: String, _ rows: String..., rhythm: TypingRhythm? = nil) {
        self.init(language, rows: rows, rhythm: rhythm)
    }

    init(_ language: String, rows: [String], rhythm: TypingRhythm?) {
        self.language = language
        self.rows = rows
        let glue = language == "ja" ? "" : " "
        text = rows.joined(separator: glue)
        secondRow = rows[0].count + glue.count
        self.rhythm = rhythm ?? TypingRhythm(text)
    }

    /// 按使用人数从多到少。
    public static let bySpeakers: [LoginPhrase] = [
        .init("en", "Understand", "everyone"), .init("zh", "听懂每个人"), .init("hi", "सबको समझें"), .init("es", "Entiende a todos"),
        .init("ar", "افهم الجميع"), .init("fr", "Comprendre", "chacun"), .init("pt", "Entenda todos"), .init("id", "Pahami", "semua orang"),
        .init("ru", "Понимать", "каждого"), .init("de", "Alle verstehen"), .init("ja", "みんなの言葉が", "わかる"), .init("vi", "Hiểu mọi người"),
        .init("tr", "Herkesi anla"), .init("ms", "Fahami", "semua orang"), .init("fil", "Unawain", "ang lahat"), .init("ko", "모두의 말을", "알아듣다"),
        .init("th", "เข้าใจทุกคน"), .init("it", "Capire tutti"), .init("pl", "Rozumiej każdego"), .init("my", "လူတိုင်းကို နားလည်ပါ"),
        .init("uk", "Розуміти", "кожного"), .init("nl", "Begrijp iedereen"), .init("km", "យល់គ្រប់គ្នា"), .init("el", "Κατάλαβε", "τους πάντες"),
        .init("sv", "Förstå alla"), .init("cs", "Rozumět", "každému"), .init("lo", "ເຂົ້າໃຈທຸກຄົນ"),
    ]

    /// 登录着打开时用的：开场不打字，用不着那 27 句，也就不用给它们分词。
    public static let unused: [LoginPhrase] = [.init("en", "Understand", "everyone", rhythm: TypingRhythm(unsplit: "Understand everyone"))]

    /// 播放顺序：手机的语言、英语、中文，再按人数往下排。`phone` 是系统语言，例如 `pt-BR`。
    public static func order(phone: String) -> [LoginPhrase] { order(phone: phone, in: bySpeakers) }

    static func order(phone: String, in all: [LoginPhrase]) -> [LoginPhrase] {
        let code = phone.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { $0.lowercased() } ?? "en"
        // 印尼语、菲律宾语在系统里还有另一个写法。
        let own = ["in": "id", "tl": "fil"][code] ?? code
        var first: [LoginPhrase] = []
        for id in [own, "en", "zh"] {
            guard let phrase = all.first(where: { $0.language == id }), !first.contains(phrase) else { continue }
            first.append(phrase)
        }
        return first + all.filter { !first.contains($0) }
    }
}

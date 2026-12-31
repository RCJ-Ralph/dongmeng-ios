import Foundation

/// 选好「一人一只」后，在对方那只耳机里念的那一句，用对方的语言（2026-12-30 Ralph 定）。
public struct HeadphoneGreeting: Equatable, Sendable {
    /// 用哪个地方的声音。
    public let voice: String
    public let text: String

    /// 没有把握写对的语言（高棉语、老挝语、缅甸语、菲律宾语）不在里面：不念。
    private static let all: [String: HeadphoneGreeting] = [
        "zh": .init(voice: "zh-CN", text: "译文会从这里念给您听。"),
        "en": .init(voice: "en-US", text: "You will hear the translation here."),
        "fr": .init(voice: "fr-FR", text: "Vous entendrez la traduction ici."),
        "de": .init(voice: "de-DE", text: "Hier hören Sie die Übersetzung."),
        "es": .init(voice: "es-ES", text: "Aquí escuchará la traducción."),
        "it": .init(voice: "it-IT", text: "Qui sentirà la traduzione."),
        "pt": .init(voice: "pt-PT", text: "Vai ouvir a tradução aqui."),
        "nl": .init(voice: "nl-NL", text: "U hoort de vertaling hier."),
        "sv": .init(voice: "sv-SE", text: "Du hör översättningen här."),
        "pl": .init(voice: "pl-PL", text: "Tłumaczenie będzie odczytywane tutaj."),
        "cs": .init(voice: "cs-CZ", text: "Překlad uslyšíte zde."),
        "ru": .init(voice: "ru-RU", text: "Здесь вы будете слышать перевод."),
        "uk": .init(voice: "uk-UA", text: "Тут ви чутимете переклад."),
        "el": .init(voice: "el-GR", text: "Εδώ θα ακούτε τη μετάφραση."),
        "tr": .init(voice: "tr-TR", text: "Çeviriyi buradan duyacaksınız."),
        "ar": .init(voice: "ar-SA", text: "ستسمع الترجمة هنا."),
        "hi": .init(voice: "hi-IN", text: "आपको अनुवाद यहाँ सुनाई देगा।"),
        "ja": .init(voice: "ja-JP", text: "翻訳はこちらから聞こえます。"),
        "ko": .init(voice: "ko-KR", text: "번역은 여기에서 들려 드립니다."),
        "th": .init(voice: "th-TH", text: "คุณจะได้ยินคำแปลจากที่นี่"),
        "vi": .init(voice: "vi-VN", text: "Quý vị sẽ nghe bản dịch ở đây."),
        "id": .init(voice: "id-ID", text: "Anda akan mendengar terjemahannya di sini."),
        "ms": .init(voice: "ms-MY", text: "Anda akan mendengar terjemahannya di sini."),
    ]

    /// 语言没选好、不在里面的是 nil。
    public static func line(for language: String?) -> HeadphoneGreeting? {
        language.flatMap { all[code($0)] }
    }

    /// `en-US`、`en_US` 都是 `en`。
    public static func code(_ language: String) -> String {
        String(language.lowercased().prefix { $0 != "-" && $0 != "_" })
    }
}

import Foundation

extension DialLanguage {
    /// 从右往左写，面对面的字靠右排。
    var isRightToLeft: Bool { id == "ar" }

    /// 面对面刚开始、还没有句子时，每一半用自己的语言提示怎么开口。
    /// 高棉语、老挝语、缅甸语、菲律宾语还没有译文，先用英文。除中、英外都待母语者确认。
    var talkHint: String { Self.talkHints[id] ?? "Hold the mic to speak" }

    private static let talkHints: [String: String] = [
        "zh": "按住话筒说话",
        "ar": "اضغط مطولاً على الميكروفون للتحدث",
        "pl": "Przytrzymaj mikrofon, aby mówić",
        "de": "Zum Sprechen Mikrofon gedrückt halten",
        "ru": "Удерживайте микрофон, чтобы говорить",
        "fr": "Maintenez le micro pour parler",
        "ko": "마이크를 누른 채 말하세요",
        "nl": "Houd de microfoon ingedrukt om te praten",
        "cs": "Podržte mikrofon a mluvte",
        "ms": "Tekan dan tahan mikrofon untuk bercakap",
        "pt": "Mantenha o microfone premido para falar",
        "ja": "マイクを押したまま話してください",
        "sv": "Håll in mikrofonen för att tala",
        "th": "กดไมค์ค้างไว้เพื่อพูด",
        "tr": "Konuşmak için mikrofonu basılı tutun",
        "uk": "Утримуйте мікрофон, щоб говорити",
        "es": "Mantén pulsado el micrófono para hablar",
        "el": "Κρατήστε πατημένο το μικρόφωνο για να μιλήσετε",
        "it": "Tieni premuto il microfono per parlare",
        "hi": "बोलने के लिए माइक दबाए रखें",
        "id": "Tekan dan tahan mikrofon untuk berbicara",
        "vi": "Giữ micro để nói",
    ]
}

import Foundation

extension DialLanguage {
    /// 从右往左写，面对面的字靠右排。
    var isRightToLeft: Bool { id == "ar" }

    /// 面对面刚开始、还没有句子时，每一半用自己的语言提示怎么开口。
    /// 高棉语、老挝语、缅甸语、菲律宾语还没有译文，先用英文。除中、英外都待母语者确认。
    var talkHint: String { Self.talkHints[id] ?? "Hold the mic to speak" }

    /// 短频快：话筒都在我手里，对方不用按。只有中文、英文，别的语言先用原来那句（我方）或英文（对方）。
    func duoHint(isMine: Bool, isLeft: Bool) -> String {
        switch (id, isMine) {
        case ("zh", true): isLeft ? "按住说话，往右滑换对方说" : "按住说话，往左滑换对方说"
        case ("en", true): isLeft ? "Hold to speak, slide right for the other person" : "Hold to speak, slide left for the other person"
        case ("zh", false): "轮到你时直接说"
        case (_, true): talkHint
        case (_, false): "Just talk when it’s your turn"
        }
    }

    /// 上面这几句提示写的是哪种语言：没有译文的是英文。
    func hintLanguage(_ text: String) -> String {
        id == "zh" || text == Self.talkHints[id] || text == Self.speakHints[id] ? id : "en"
    }

    /// 单向翻译的麦克风开着、还没有句子时，用我方语言提示可以说了。没有译文的先用英文；除中、英外都待母语者确认。
    var speakHint: String { Self.speakHints[id] ?? "Speak now" }

    private static let speakHints: [String: String] = [
        "zh": "请说话",
        "ar": "تحدث الآن",
        "pl": "Możesz mówić",
        "de": "Bitte sprechen",
        "ru": "Говорите",
        "fr": "Parlez maintenant",
        "ko": "말씀하세요",
        "nl": "Spreek maar",
        "cs": "Mluvte",
        "ms": "Sila bercakap",
        "pt": "Pode falar",
        "ja": "お話しください",
        "sv": "Tala nu",
        "th": "พูดได้เลย",
        "tr": "Konuşabilirsiniz",
        "uk": "Говоріть",
        "es": "Puede hablar",
        "el": "Μιλήστε",
        "it": "Parli pure",
        "hi": "बोलिए",
        "id": "Silakan berbicara",
        "vi": "Mời nói",
    ]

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

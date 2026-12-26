import SwiftUI

extension View {
    /// 旁白用这种语言的声音读这句话；画面上的字不变。
    func spoken(_ text: String, in language: String) -> some View {
        var spoken = AttributedString(text)
        spoken.languageIdentifier = language
        return accessibilityLabel(Text(spoken))
    }
}

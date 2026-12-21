import SwiftUI

/// 设计稿字体。文件在 `App/Fonts/`，授权是 SIL OFL（见同目录的 OFL-*.txt）。
///
/// - Sora：语言代码、字母环、拉丁字幕。
/// - Noto Sans SC：思源黑体的 Google 发行版，中文界面和中文字幕。
/// - Literata：问候语。转盘、问候语不跟随系统字号放大（设计稿约定）。
enum LTFont {
    static func subtitle(_ size: CGFloat, for language: DialLanguage) -> Font {
        language == .chinese ? han(size, .bold) : sora(size, .semibold)
    }

    static func sora(_ size: CGFloat, _ weight: SoraWeight = .regular) -> Font {
        .custom(weight.name, size: size)
    }

    static func han(_ size: CGFloat, _ weight: HanWeight = .regular, relativeTo style: Font.TextStyle? = nil) -> Font {
        if let style {
            return .custom(weight.name, size: size, relativeTo: style)
        }
        return .custom(weight.name, size: size)
    }

    /// 固定字号，不跟着系统「更大字体」放大。转盘、刻度尺这类按量好的宽度和角度摆放的文字用这两个，
    /// 否则字变大了、框和间距没变，就会挤出去、压到旁边。
    static func soraFixed(_ size: CGFloat, _ weight: SoraWeight = .regular) -> Font {
        .custom(weight.name, fixedSize: size)
    }

    static func hanFixed(_ size: CGFloat, _ weight: HanWeight = .regular) -> Font {
        .custom(weight.name, fixedSize: size)
    }

    static func literata(_ size: CGFloat) -> Font {
        .custom("Literata-Regular", size: size)
    }

    enum SoraWeight {
        case regular, semibold, bold
        var name: String {
            switch self {
            case .regular: "Sora-Regular"
            case .semibold: "Sora-SemiBold"
            case .bold: "Sora-Bold"
            }
        }
    }

    enum HanWeight {
        case regular, medium, bold
        var name: String {
            switch self {
            case .regular: "NotoSansSC-Regular"
            case .medium: "NotoSansSC-Medium"
            case .bold: "NotoSansSC-Bold"
            }
        }
    }
}

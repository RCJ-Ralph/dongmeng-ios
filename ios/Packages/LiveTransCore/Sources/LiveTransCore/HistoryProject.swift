import Foundation

/// 项目（Figma「项目」21:14478 等）：把翻译记录分组，带颜色和默认语言。
///
/// 云端（迁移 000020）只存加密后的整段 JSON（`document()`），不看里面的字段。
/// 颜色存 "#RRGGBB"，取自设计稿的 project/01..12；默认语言是 `DialLanguage.id`（zh、en …）。
public struct HistoryProject: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// 0xRRGGBB。
    public var color: Int
    /// 「我说」。
    public var sourceLanguage: String?
    /// 「对方说」。
    public var targetLanguage: String?

    public init(id: String = UUID().uuidString.lowercased(), name: String, color: Int,
                sourceLanguage: String? = nil, targetLanguage: String? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
    }

    /// 设计稿 project/01..12（91:26831 颜色选择）。
    public static let palette: [Int] = [0xC77A6B, 0xD08A5E, 0xC99A5B, 0xBFB063, 0x9AA86E, 0x86A57C,
                                        0x6FA89A, 0x7FA8B5, 0x7F95BA, 0x8C86C0, 0xA88DB5, 0xC27E9C]

    public static let maxNameLength = 40
    /// 和服务器 `HistoryMaxLiveProjects` 一样。
    public static let maxCount = 200

    /// 名称校验。返回 nil 表示可以。
    public static func nameError(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "项目名称不能为空" }
        if trimmed.contains(where: \.isNewline) { return "项目名称不能包含换行" }
        if trimmed.count > maxNameLength { return "项目名称最多 \(maxNameLength) 个字符" }
        return nil
    }

    private struct Document: Codable {
        var name: String
        var color: String
        var sourceLanguage: String?
        var targetLanguage: String?
    }

    /// 上传的 JSON：snake_case，颜色 "#RRGGBB"。
    public func document() -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys]
        let body = Document(name: name, color: String(format: "#%06X", color & 0xFFFFFF),
                            sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
        return (try? encoder.encode(body)) ?? Data()
    }

    /// 从云端拉下来的 JSON 还原。认不出的颜色用第一个色，名字不能是空的。
    public init?(id: String, document: Data) {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let body = try? decoder.decode(Document.self, from: document),
              !body.name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let hex = body.color.hasPrefix("#") ? String(body.color.dropFirst()) : body.color
        self.init(id: id, name: body.name, color: Int(hex, radix: 16) ?? Self.palette[0],
                  sourceLanguage: body.sourceLanguage, targetLanguage: body.targetLanguage)
    }
}

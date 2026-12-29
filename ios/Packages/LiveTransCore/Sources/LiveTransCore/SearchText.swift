import Foundation

/// 存档搜索、「历史」列表、侧边菜单筛选共用的匹配：大小写、重音符号（cafe / café、co / có）、全角半角都不分。
public enum SearchText {
    public static func range(of needle: String, in text: String) -> Range<String.Index>? {
        text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    public static func contains(_ text: String, _ needle: String) -> Bool { range(of: needle, in: text) != nil }
}

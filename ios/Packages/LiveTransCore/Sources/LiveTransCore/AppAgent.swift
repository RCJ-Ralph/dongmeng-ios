import Foundation

/// 请求里自报的「哪个 App、哪个版本」（User-Agent），线上日志靠它分得出是哪个安装包。
/// 例如 `LiveTrans/0.1.0+ba9a8ec (iOS 26.1)`。只有这三样，不带机型、手机名字、账户。
public enum AppAgent {
    /// 后端只认字母、数字和 . + _ -，最长这么多个字符。
    static let longest = 32

    public static func value(version: String?, commit: String?, system: String) -> String {
        let number = kept(version ?? "", also: ".+_-")
        // 后端要求第一个是字母或数字。
        let plain = String(number.drop { !$0.isLetter && !$0.isNumber }.prefix(longest))
        var name = plain.isEmpty ? "0" : plain
        // 短号不像短号，或者加上就太长，就只写版本。
        if let commit, (7...12).contains(commit.count), kept(commit, also: "") == commit, name.count + 1 + commit.count <= longest {
            name += "+" + commit
        }
        let digits = system.filter { $0.isASCII && (("0"..."9").contains($0) || $0 == ".") }
        return "LiveTrans/\(name) (\(digits.isEmpty ? "iOS" : "iOS " + digits))"
    }

    private static func kept(_ text: String, also marks: String) -> String {
        text.filter { $0.isASCII && (("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || marks.contains($0)) }
    }
}

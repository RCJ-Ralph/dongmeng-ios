import Foundation

/// 把一句失败文案拆成顶栏胶囊放得下的短标题，和点开后才看的说明、错误代码。
///
/// 认得三种写法：「标题\n代码」（`AgentProtocol.errorText`）、「标题（代码）」（`AppModel.describe`）、「标题，怎么办」。
public struct FailureNotice: Equatable, Sendable {
    public let title: String
    public let detail: String?
    public let code: String?

    public init(message: String) {
        var head = message.trimmingCharacters(in: .whitespacesAndNewlines)
        var detail: String?
        var code: String?
        if let newline = head.firstIndex(of: "\n") {
            let tail = head[head.index(after: newline)...].trimmingCharacters(in: .whitespacesAndNewlines)
            head = head[..<newline].trimmingCharacters(in: .whitespacesAndNewlines)
            if Self.isCode(tail) { code = tail } else if !tail.isEmpty { detail = tail }
        } else if head.hasSuffix("）"), let open = head.lastIndex(of: "（"), open > head.startIndex {
            let inner = String(head[head.index(after: open)...].dropLast())
            if Self.isCode(inner) {
                code = inner
                head = String(head[..<open])
            }
        }
        if detail == nil, let comma = head.firstIndex(of: "，"), comma > head.startIndex {
            let rest = String(head[head.index(after: comma)...])
            if !rest.isEmpty {
                detail = rest
                head = String(head[..<comma])
            }
        }
        title = head
        self.detail = detail
        self.code = code
    }

    /// 弹窗正文：说明一行、错误代码一行；都没有就是 nil。
    public var explanation: String? {
        let lines = [detail, code.map { "错误代码：\($0)" }].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// 买了套餐就能好的失败。
    public enum PlanProblem: Equatable, Sendable { case expired, usedUp }

    /// 别的失败是 nil：买了套餐也不能跟着收掉。
    public var planProblem: PlanProblem? {
        switch title {
        case "套餐已到期": return .expired
        case "当前账户没有可用时长": return .usedUp
        default: return nil
        }
    }

    private static func isCode(_ text: String) -> Bool {
        (1...64).contains(text.utf8.count)
            && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
    }
}

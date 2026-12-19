import Foundation

/// 翻译服务（dongmeng 仓库 agent/）的 WebSocket 协议。
/// 与安卓端 `protocol/AgentProtocol.kt` 一一对应：文本帧是 JSON 事件，二进制帧是 TTS PCM。
public struct StartMessage: Equatable, Sendable {
    public var sessionId: String
    public var sourceLanguage: String
    public var targetLanguage: String
    public var userId: String?
    public var installId: String?

    public init(sessionId: String, sourceLanguage: String, targetLanguage: String, userId: String? = nil, installId: String? = nil) {
        self.sessionId = sessionId
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.userId = userId
        self.installId = installId
    }

    /// 序列化为 `start` 消息。键顺序不影响服务端，测试里按字典比较。
    public func jsonString() -> String {
        var object: [String: Any] = [
            "type": "start",
            "sessionId": sessionId,
            "mode": "s2s",
            "sourceLanguage": sourceLanguage,
            "targetLanguage": targetLanguage,
            "targetAudioFormat": "pcm",
            "targetAudioRate": AudioFormat.sampleRate,
        ]
        if let userId { object["userId"] = userId }
        if let installId { object["installId"] = installId }
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }
}

public enum TranslationSessionEndReason: Equatable, Sendable {
    /// 同一账户在另一台设备开始了翻译。
    case replaced
    /// 服务端结束了本次会话。
    case ended
}

public enum SubtitleKind: Equatable, Sendable {
    case sourcePartial, sourceFinal, translationPartial, translationFinal

    public var isSource: Bool { self == .sourcePartial || self == .sourceFinal }
    public var isFinal: Bool { self == .sourceFinal || self == .translationFinal }
}

public enum AgentEvent: Equatable, Sendable {
    case ready
    case finished
    case detectedLanguage(language: String, segmentId: Int64?, targetLanguage: String?)
    /// 紧随其后的二进制帧属于这个片段；`startsPlayback` 为真时表示马上要播报，收音应暂停。
    case ttsSegment(segmentId: Int64, targetLanguage: String, startsPlayback: Bool)
    case subtitle(kind: SubtitleKind, text: String, segmentId: Int64?, targetLanguage: String?)
    case sessionTerminated(TranslationSessionEndReason)
    case error(code: String, message: String)
}

public struct AgentProtocolError: Error, Equatable, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

public enum AgentProtocol {
    public static let finishMessage = #"{"type":"finish"}"#

    /// 网关启动上游失败时总是返回同一句英文，具体原因只在 code 里。
    public static func errorText(code: String, message: String) -> String {
        guard message == "translation service is unavailable" else { return message }
        let title = "翻译服务启动失败"
        guard code != "UNKNOWN", (1...64).contains(code.utf8.count),
              code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) })
        else { return title }
        return "\(title)\n\(code)"
    }

    /// WebSocket 子协议：版本 + 会话令牌。令牌只出现在握手里。
    public static func subprotocols(token: String) -> [String] {
        ["translation.v1", "translation.jwt.\(token)"]
    }

    public static func parse(_ text: String) throws -> AgentEvent {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AgentProtocolError("消息不是有效 JSON。")
        }
        let type = json["type"] as? String ?? ""
        switch type {
        case "ready": return .ready
        case "finished": return .finished
        case "detected_language":
            let language = (json["language"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            guard !language.isEmpty else { throw AgentProtocolError("检测语言事件缺少 language。") }
            let binding = try segmentBinding(json)
            return .detectedLanguage(language: language, segmentId: binding?.0, targetLanguage: binding?.1)
        case "tts_start", "tts":
            let segmentId = try requiredSegmentId(json)
            guard let target = targetLanguage(json) else { throw AgentProtocolError("TTS 片段缺少 targetLanguage。") }
            return .ttsSegment(segmentId: segmentId, targetLanguage: target, startsPlayback: type == "tts_start")
        case "source_partial": return try subtitle(json, .sourcePartial)
        case "source_final": return try subtitle(json, .sourceFinal)
        case "translation_partial": return try subtitle(json, .translationPartial)
        case "translation_final": return try subtitle(json, .translationFinal)
        case "error":
            // 终止态只认精确的错误码，不采用服务端给的文案，避免冒充产品文案。
            let code = json["code"] as? String ?? "UNKNOWN"
            switch code {
            case "TRANSLATION_SESSION_REPLACED": return .sessionTerminated(.replaced)
            case "TRANSLATION_SESSION_ENDED": return .sessionTerminated(.ended)
            default:
                let message = (json["message"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "翻译服务错误。"
                return .error(code: code, message: message)
            }
        default:
            throw AgentProtocolError("不支持的 Agent 事件：\(type)")
        }
    }

    private static func subtitle(_ json: [String: Any], _ kind: SubtitleKind) throws -> AgentEvent {
        let message = (json["message"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !message.isEmpty else { throw AgentProtocolError("字幕事件缺少 message。") }
        let binding = try segmentBinding(json)
        return .subtitle(kind: kind, text: message, segmentId: binding?.0, targetLanguage: binding?.1)
    }

    /// 片段信息要么都有要么都没有，避免二进制 TTS 帧被路由错。
    private static func segmentBinding(_ json: [String: Any]) throws -> (Int64, String)? {
        let hasSegment = json["segmentId"] != nil
        let target = targetLanguage(json)
        if !hasSegment && target == nil { return nil }
        guard hasSegment, let target else { throw AgentProtocolError("片段事件必须同时包含 segmentId 和 targetLanguage。") }
        return (try requiredSegmentId(json), target)
    }

    private static func requiredSegmentId(_ json: [String: Any]) throws -> Int64 {
        let value = (json["segmentId"] as? NSNumber)?.int64Value ?? 0
        guard value > 0 else { throw AgentProtocolError("片段事件缺少有效 segmentId。") }
        return value
    }

    private static func targetLanguage(_ json: [String: Any]) -> String? {
        let value = (json["targetLanguage"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}

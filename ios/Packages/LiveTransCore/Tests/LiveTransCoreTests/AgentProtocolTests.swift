import XCTest
@testable import LiveTransCore

final class AgentProtocolTests: XCTestCase {
    func testStartMessageMatchesAndroidContract() throws {
        let message = StartMessage(sessionId: "s1", sourceLanguage: "zh", targetLanguage: "en", userId: "u1", installId: "i1")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(message.jsonString().utf8)) as? [String: Any])
        XCTAssertEqual(json["type"] as? String, "start")
        XCTAssertEqual(json["mode"] as? String, "s2s")
        XCTAssertEqual(json["sessionId"] as? String, "s1")
        XCTAssertEqual(json["sourceLanguage"] as? String, "zh")
        XCTAssertEqual(json["targetLanguage"] as? String, "en")
        XCTAssertEqual(json["targetAudioFormat"] as? String, "pcm")
        XCTAssertEqual(json["targetAudioRate"] as? Int, 16_000)
        XCTAssertEqual(json["userId"] as? String, "u1")
        XCTAssertEqual(json["installId"] as? String, "i1")
    }

    func testStartMessageOmitsMissingIdentity() throws {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(StartMessage(sessionId: "s", sourceLanguage: "zh", targetLanguage: "en").jsonString().utf8)) as? [String: Any])
        XCTAssertNil(json["userId"])
        XCTAssertNil(json["installId"])
    }

    func testSubprotocolsCarryToken() {
        XCTAssertEqual(AgentProtocol.subprotocols(token: "abc"), ["translation.v1", "translation.jwt.abc"])
    }

    func testParsesLifecycleEvents() throws {
        XCTAssertEqual(try AgentProtocol.parse(#"{"type":"ready"}"#), .ready)
        XCTAssertEqual(try AgentProtocol.parse(#"{"type":"finished"}"#), .finished)
    }

    func testParsesSubtitlesWithAndWithoutSegment() throws {
        XCTAssertEqual(try AgentProtocol.parse(#"{"type":"source_partial","message":" 你好 "}"#),
                       .subtitle(kind: .sourcePartial, text: "你好", segmentId: nil, targetLanguage: nil))
        XCTAssertEqual(try AgentProtocol.parse(#"{"type":"translation_final","message":"Hello","segmentId":3,"targetLanguage":"en"}"#),
                       .subtitle(kind: .translationFinal, text: "Hello", segmentId: 3, targetLanguage: "en"))
    }

    func testRejectsHalfSegmentBinding() {
        XCTAssertThrowsError(try AgentProtocol.parse(#"{"type":"source_final","message":"x","segmentId":3}"#))
        XCTAssertThrowsError(try AgentProtocol.parse(#"{"type":"source_final","message":"x","targetLanguage":"en"}"#))
    }

    func testParsesTTS() throws {
        XCTAssertEqual(try AgentProtocol.parse(#"{"type":"tts_start","segmentId":7,"targetLanguage":"en"}"#),
                       .ttsSegment(segmentId: 7, targetLanguage: "en", startsPlayback: true))
        XCTAssertEqual(try AgentProtocol.parse(#"{"type":"tts","segmentId":7,"targetLanguage":"en"}"#),
                       .ttsSegment(segmentId: 7, targetLanguage: "en", startsPlayback: false))
        XCTAssertThrowsError(try AgentProtocol.parse(#"{"type":"tts","segmentId":0,"targetLanguage":"en"}"#))
    }

    func testTerminalErrorsUseTypedCodesOnly() throws {
        XCTAssertEqual(try AgentProtocol.parse(#"{"type":"error","code":"TRANSLATION_SESSION_REPLACED","message":"ignored"}"#), .sessionTerminated(.replaced))
        XCTAssertEqual(try AgentProtocol.parse(#"{"type":"error","code":"TRANSLATION_SESSION_ENDED"}"#), .sessionTerminated(.ended))
        XCTAssertEqual(try AgentProtocol.parse(#"{"type":"error","code":"X"}"#), .error(code: "X", message: "翻译服务错误。"))
    }

    func testStartupErrorShowsTheGatewayCodeInsteadOfClippedEnglish() throws {
        for code in ["QWEN_CONNECT_FAILED", "QWEN_CONFIGURATION_MISSING", "AccessDenied"] {
            let event = try AgentProtocol.parse(#"{"type":"error","code":"\#(code)","message":"translation service is unavailable"}"#)
            guard case let .error(received, message) = event else { return XCTFail("Expected an error event") }
            XCTAssertEqual(AgentProtocol.errorText(code: received, message: message), "翻译服务启动失败\n\(code)")
        }
        XCTAssertEqual(AgentProtocol.errorText(code: "UNKNOWN", message: "translation service is unavailable"), "翻译服务启动失败")
        XCTAssertEqual(AgentProtocol.errorText(code: "OTHER", message: "请稍后重试"), "请稍后重试")
    }

    func testRejectsUnknownAndInvalid() {
        XCTAssertThrowsError(try AgentProtocol.parse("not json"))
        XCTAssertThrowsError(try AgentProtocol.parse(#"{"type":"mystery"}"#))
        XCTAssertThrowsError(try AgentProtocol.parse(#"{"type":"source_final","message":"  "}"#))
    }
}

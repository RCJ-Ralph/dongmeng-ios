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

    /// 上游中途断开的几种：文案和「翻译途中出错」一样，而且可以先自己接回来。
    func testUpstreamDropsShareOneMessageAndCanReconnect() {
        let drops = [("QWEN_CONNECTION_CLOSED", "translation connection closed before completion"),
                     ("QWEN_RESPONSE_FAILED", "translation response did not complete"),
                     ("QWEN_INVALID_AUDIO", "translation returned invalid audio"),
                     ("QWEN_INVALID_AUDIO", "translation returned truncated audio"),
                     ("QWEN_INVALID_AUDIO", "translation ended before audio completion"),
                     ("QWEN_EVENT_LIMIT", "translation event exceeded safe bounds"),
                     ("QWEN_FINISH_TIMEOUT", "translation session did not finish in time"),
                     ("QWEN_SESSION_LIMIT", "translation session reached its time limit"),
                     ("QWEN_UPSTREAM_ERROR", "translation session failed")]
        for (code, message) in drops {
            XCTAssertEqual(AgentProtocol.errorText(code: code, message: message), "服务暂时不可用\n\(code)")
            XCTAssertTrue(AgentProtocol.isUpstreamDrop(code: code, message: message))
            // 换了码、或者换了说明，也认得出。
            XCTAssertEqual(AgentProtocol.errorText(code: "UNKNOWN", message: message), "服务暂时不可用")
            XCTAssertTrue(AgentProtocol.isUpstreamDrop(code: code, message: "something new"))
        }
        // 再接也一样的：配置、鉴权、额度、参数不对。
        for (code, message) in [("QWEN_CONFIGURATION_MISSING", "translation service is unavailable"), ("QWEN_SESSION_REJECTED", "translation service is unavailable"),
                                ("QWEN_SESSION_FORMAT_MISMATCH", "translation service is unavailable"),
                                ("INVALID_START", "invalid start"), ("UNKNOWN", "翻译服务错误。")] {
            XCTAssertFalse(AgentProtocol.isUpstreamDrop(code: code, message: message), code)
        }
    }

    /// 一条连接用满 1 小时：服务端发来的这句认得出是「断了接回来就行」，不当成要停下的错误。
    func testSessionLimitFromTheServerReconnects() throws {
        let event = try AgentProtocol.parse(#"{"type":"error","code":"QWEN_SESSION_LIMIT","message":"translation session reached its time limit"}"#)
        guard case let .error(code, message) = event else { return XCTFail("Expected an error event") }
        XCTAssertTrue(AgentProtocol.isUpstreamDrop(code: code, message: message))
    }

    private let unavailable = "translation service is unavailable"

    /// 翻译服务连翻译引擎时网络闪了一下：声音留着，马上再试一次就好。
    func testConnectFailureIsTriedOnceMore() {
        XCTAssertTrue(AgentProtocol.isUpstreamDrop(code: "QWEN_CONNECT_FAILED", message: unavailable))
        var retry = TurnRetry()
        XCTAssertEqual(TurnRetry.cause(code: "QWEN_CONNECT_FAILED", message: unavailable).flatMap { retry.next($0, at: Date()) }, 0.4)
    }

    /// 刚连上就被断开，也一样。
    func testSessionUpdateFailureIsTriedOnceMore() {
        XCTAssertTrue(AgentProtocol.isUpstreamDrop(code: "QWEN_SESSION_UPDATE_FAILED", message: unavailable))
        var retry = TurnRetry()
        XCTAssertEqual(TurnRetry.cause(code: "QWEN_SESSION_UPDATE_FAILED", message: unavailable).flatMap { retry.next($0, at: Date()) }, 0.4)
    }

    /// 第二次还不行就不试了，提示的字和以前一样。
    func testSecondConnectFailureIsShownAsBefore() throws {
        for (first, second) in [("QWEN_CONNECT_FAILED", "QWEN_CONNECT_FAILED"), ("QWEN_SESSION_UPDATE_FAILED", "QWEN_CONNECT_FAILED"),
                                ("QWEN_CONNECT_FAILED", "QWEN_SESSION_UPDATE_FAILED")] {
            var retry = TurnRetry()
            XCTAssertNotNil(retry.next(try XCTUnwrap(TurnRetry.cause(code: first, message: unavailable)), at: Date()))
            XCTAssertNil(retry.next(try XCTUnwrap(TurnRetry.cause(code: second, message: unavailable)), at: Date()))
            XCTAssertEqual(AgentProtocol.errorText(code: second, message: unavailable), "翻译服务启动失败\n\(second)")
            XCTAssertEqual(AgentProtocol.errorText(code: second, message: "something new"), "出错了，请重试\n\(second)")
        }
    }

    /// 被拒绝、没配好、格式不对：再试也一样，直接提示。
    func testRejectedSessionIsNotTriedAgain() {
        for code in ["QWEN_SESSION_REJECTED", "QWEN_CONFIGURATION_MISSING", "QWEN_SESSION_FORMAT_MISMATCH"] {
            XCTAssertNil(TurnRetry.cause(code: code, message: unavailable), code)
            XCTAssertEqual(AgentProtocol.errorText(code: code, message: unavailable), "翻译服务启动失败\n\(code)")
        }
    }

    /// 别的码该算哪一种，和以前一样。
    func testRetryCauses() {
        XCTAssertEqual(TurnRetry.cause(code: "SERVER_BUSY"), .busy)
        XCTAssertEqual(TurnRetry.cause(code: "QWEN_RATE_LIMITED"), .busy)
        XCTAssertEqual(TurnRetry.cause(code: AgentProtocol.serviceRestarting), .startingUp)
        XCTAssertEqual(TurnRetry.cause(code: AgentProtocol.authorizationUnavailable), .startingUp)
        XCTAssertEqual(TurnRetry.cause(code: AgentProtocol.invalidAuthorization), .dropped)
        XCTAssertEqual(TurnRetry.cause(code: "QWEN_CONNECTION_CLOSED"), .dropped)
        XCTAssertNil(TurnRetry.cause(code: "INVALID_START", message: "invalid start"))
    }

    /// 服务重启算上游断开，换了说明也认得；人太多是另一回事，过几秒再试。
    func testRestartIsADropAndBusyIsNot() {
        let restarting = AgentProtocol.serviceRestarting
        XCTAssertTrue(AgentProtocol.isUpstreamDrop(code: restarting, message: "translation connection closed before completion"))
        XCTAssertTrue(AgentProtocol.isUpstreamDrop(code: restarting, message: "something new"))
        XCTAssertFalse(AgentProtocol.isBusy(code: restarting))
        for code in ["SERVER_BUSY", "QWEN_RATE_LIMITED"] {
            XCTAssertTrue(AgentProtocol.isBusy(code: code))
            XCTAssertFalse(AgentProtocol.isUpstreamDrop(code: code, message: "使用的人太多，请稍后再试"))
            XCTAssertEqual(AgentProtocol.errorText(code: code, message: "使用的人太多，请稍后再试"), "使用的人太多，请稍后再试")
        }
        XCTAssertFalse(AgentProtocol.isUpstreamDrop(code: AgentProtocol.invalidAuthorization, message: "translation session authorization failed"))
    }

    /// 说话途中 Cloud 停了几秒：和重启一样接回去，接不上时的提示不变。
    func testCloudOutageReconnectsLikeARestart() throws {
        let code = AgentProtocol.authorizationUnavailable
        for message in ["", "x", "translation session authorization is unavailable"] {
            XCTAssertTrue(AgentProtocol.isUpstreamDrop(code: code, message: message))
            XCTAssertEqual(AgentProtocol.errorText(code: code, message: message), "服务暂时不可用\nTRANSLATION_AUTH_UNAVAILABLE")
        }
        XCTAssertTrue(AgentProtocol.isStartingUp(code: code))
        XCTAssertTrue(AgentProtocol.isStartingUp(code: AgentProtocol.serviceRestarting))
        XCTAssertFalse(AgentProtocol.isStartingUp(code: "QWEN_CONNECTION_CLOSED"))
        XCTAssertFalse(AgentProtocol.isBusy(code: code))
    }

    func testRejectsUnknownAndInvalid() {
        XCTAssertThrowsError(try AgentProtocol.parse("not json"))
        XCTAssertThrowsError(try AgentProtocol.parse(#"{"type":"mystery"}"#))
        XCTAssertThrowsError(try AgentProtocol.parse(#"{"type":"source_final","message":"  "}"#))
    }
}

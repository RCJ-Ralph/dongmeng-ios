import XCTest
@testable import LiveTransCore

/// 单向翻译关了「念出译文」就只要字幕。
final class SubtitlesOnlyTests: XCTestCase {
    private func sent(_ mode: StartMessage.Mode) -> String {
        StartMessage(sessionId: "s1", sourceLanguage: "zh", targetLanguage: "en", userId: "u1", installId: "i1", mode: mode).jsonString()
    }

    func testSpeechOffAsksForSubtitlesOnly() throws {
        let mode = SubtitlesOnly().mode(speaks: false)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(sent(mode).utf8)) as? [String: Any])
        XCTAssertEqual(json["mode"] as? String, "s2t")
        XCTAssertEqual(sent(mode).replacingOccurrences(of: "s2t", with: "s2s"), sent(.speech), "别的字段一个都不能变")
    }

    func testSpeechOnSendsExactlyWhatItAlwaysDid() {
        let old = #"{"installId":"i1","mode":"s2s","sessionId":"s1","sourceLanguage":"zh","targetAudioFormat":"pcm","targetAudioRate":16000,"targetLanguage":"en","type":"start","userId":"u1"}"#
        XCTAssertEqual(sent(SubtitlesOnly().mode(speaks: true)), old)
        // 面对面不传 mode，也和原来一字不差。
        XCTAssertEqual(StartMessage(sessionId: "s1", sourceLanguage: "zh", targetLanguage: "en", userId: "u1", installId: "i1").jsonString(), old)
    }

    func testAnOldBackendIsAskedOnlyOnce() {
        var link = SubtitlesOnly()
        let first = link.mode(speaks: false)
        XCTAssertTrue(link.fallsBack(from: first, code: "INVALID_START"), "第一次被拒绝：换回原来的再连")
        let second = link.mode(speaks: false)
        XCTAssertEqual(second, .speech)
        XCTAssertFalse(link.fallsBack(from: second, code: "INVALID_START"), "原来的也被拒绝：照旧报错，不来回试")
        XCTAssertEqual(link.mode(speaks: false), .speech, "这次打开 App 期间不再试")
    }

    func testOtherErrorsDoNotTurnItOff() {
        var link = SubtitlesOnly()
        for code in ["QWEN_CONNECT_FAILED", "TRANSLATION_AUTH_INVALID", "UNKNOWN"] {
            XCTAssertFalse(link.fallsBack(from: .subtitles, code: code), code)
        }
        XCTAssertEqual(link.mode(speaks: false), .subtitles)
        XCTAssertFalse(link.fallsBack(from: .speech, code: "INVALID_START"))
        XCTAssertFalse(link.isUnsupported, "本来就要声音的被拒绝，和只要字幕无关")
    }

    func testTurningSpeechOnNeedsANewLinkOnlyWhenTheLinkIsSilent() {
        XCTAssertTrue(SubtitlesOnly.mustRelink(linked: .subtitles, speaks: true))
        XCTAssertFalse(SubtitlesOnly.mustRelink(linked: .subtitles, speaks: false))
        XCTAssertFalse(SubtitlesOnly.mustRelink(linked: .speech, speaks: true))
        XCTAssertFalse(SubtitlesOnly.mustRelink(linked: .speech, speaks: false))
    }
}

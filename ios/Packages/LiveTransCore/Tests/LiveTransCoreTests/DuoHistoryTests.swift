import XCTest
@testable import LiveTransCore

/// 记录按说话的先后排，不按译文谁先完成。
final class DuoHistoryTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_000_000)

    private func turn(_ id: String, spoken: TimeInterval?, done: TimeInterval) -> HistoryTurnRecord {
        HistoryTurnRecord(id: id, sourceLanguage: "zh", targetLanguage: "en", sourceText: id, translatedText: id,
                          completedAt: start.addingTimeInterval(done), spokenAt: spoken.map { start.addingTimeInterval($0) })
    }

    func testAShortReplyDoesNotJumpAheadOfALongSentence() {
        var turns: [HistoryTurnRecord] = []
        // 我说得长，10 秒才翻完；对方插了一句，4 秒就好了。
        turn("短", spoken: 3, done: 4).place(in: &turns)
        turn("长", spoken: 0, done: 10).place(in: &turns)
        turn("后", spoken: 6, done: 12).place(in: &turns)
        XCTAssertEqual(turns.map(\.id), ["长", "短", "后"])
    }

    /// 一次说话翻成好几句，开口时刻一样，照出来的先后。
    func testSentencesOfOneTurnKeepTheirOrder() {
        var turns: [HistoryTurnRecord] = []
        for (id, done) in [("一", 2.0), ("二", 5.0), ("三", 9.0)] { turn(id, spoken: 0, done: done).place(in: &turns) }
        XCTAssertEqual(turns.map(\.id), ["一", "二", "三"])
    }

    /// 以前存的没有开口时刻，照旧按完成先后；新旧混在一起也不乱。
    func testOlderRecordsStillWork() throws {
        var turns = [turn("旧一", spoken: nil, done: 1), turn("旧二", spoken: nil, done: 8)]
        turn("新", spoken: 9, done: 20).place(in: &turns)
        XCTAssertEqual(turns.map(\.id), ["旧一", "旧二", "新"])
        let old = Data(#"{"id":"a","sourceLanguage":"zh","targetLanguage":"en","sourceText":"好","translatedText":"OK","completedAt":0}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(HistoryTurnRecord.self, from: old).spokenAt)
    }

    /// 传到云端再拉回来，开口时刻还在；没有的那种，上传的内容和以前一字不差。
    func testSpokenTimeSurvivesTheCloud() throws {
        let sent = turn("a", spoken: 2, done: 7)
        let back = try XCTUnwrap(HistoryTurnRecord(id: "a", payload: sent.payload()))
        XCTAssertEqual(back, sent)
        let plain = String(decoding: turn("b", spoken: nil, done: 7).payload(), as: UTF8.self)
        XCTAssertFalse(plain.contains("spoken"))
    }
}

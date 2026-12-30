import XCTest
@testable import LiveTransCore

/// 点「最近使用」里的一条，回到那条的主屏接着翻（2026-12-30 Ralph 看过小样定的）。
final class ResumedTalkTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_000_000)

    private func turn(_ index: Int, _ source: String, _ target: String, isFar: Bool? = nil) -> HistoryTurnRecord {
        HistoryTurnRecord(id: UUID().uuidString.lowercased(), sourceLanguage: source, targetLanguage: target, sourceText: "原文\(index)",
                          translatedText: "译文\(index)", completedAt: start.addingTimeInterval(Double(index) * 10), isFar: isFar)
    }

    private func session(_ kind: HistorySessionRecord.Kind, _ turns: [HistoryTurnRecord], audio: Double? = nil) -> HistorySessionRecord {
        HistorySessionRecord(id: "s", kind: kind, createdAt: start, turns: turns, audioSeconds: audio)
    }

    func testSoloGoesBackToItsLanguagesAndLines() throws {
        let turns = [turn(0, "vi", "zh"), turn(1, "vi", "zh")]
        let talk = try XCTUnwrap(ResumedTalk(session(.solo, turns), mine: ["zh"]))
        XCTAssertEqual(talk.id, "s")
        XCTAssertEqual(talk.kind, .solo)
        XCTAssertEqual(talk.startedAt, start)
        XCTAssertEqual([talk.source, talk.target], ["vi", "zh"])
        XCTAssertEqual(talk.lines.map(\.source), ["原文0", "原文1"])
        XCTAssertEqual(talk.lines.map(\.translation), ["译文0", "译文1"])
        // 用原来的编号，再存也不会多一份。
        XCTAssertEqual(talk.lines.map { $0.id.uuidString.lowercased() }, turns.map(\.id))
        XCTAssertTrue(talk.lines.allSatisfy { $0.isSourceFinal && $0.completedAt != nil && $0.side == .near })
        XCTAssertEqual(talk.lastAt, turns[1].completedAt)
    }

    /// 中间换过语言的，按最后一句。
    func testLastLanguagesWin() throws {
        let talk = try XCTUnwrap(ResumedTalk(session(.solo, [turn(0, "zh", "en"), turn(1, "zh", "vi")]), mine: []))
        XCTAssertEqual([talk.source, talk.target], ["zh", "vi"])
        XCTAssertEqual(talk.lines.count, 2)
    }

    /// 最后一句是对方说的：我方还是我方，不能左右对调。
    func testFaceToFaceKeepsMySide() throws {
        let turns = [turn(0, "zh", "vi", isFar: false), turn(1, "vi", "zh", isFar: true)]
        let talk = try XCTUnwrap(ResumedTalk(session(.faceToFace, turns), mine: ["vi"]))
        XCTAssertEqual([talk.source, talk.target], ["zh", "vi"])
        XCTAssertEqual(talk.lines.map(\.side), [.near, .far])
    }

    /// 以前存的没记是谁说的：先看屏幕上和翻译卡里我方用哪种，都对不上就当第一句是我说的。
    func testOldFaceToFaceGuessesMySide() throws {
        let turns = [turn(0, "vi", "zh"), turn(1, "zh", "vi")]
        let known = try XCTUnwrap(ResumedTalk(session(.faceToFace, turns), mine: ["fr", "zh"]))
        XCTAssertEqual([known.source, known.target], ["zh", "vi"])
        XCTAssertEqual(known.lines.map(\.side), [.far, .near])
        let unknown = try XCTUnwrap(ResumedTalk(session(.faceToFace, turns), mine: ["fr"]))
        XCTAssertEqual([unknown.source, unknown.target], ["vi", "zh"])
        XCTAssertEqual(unknown.lines.map(\.side), [.near, .far])
    }

    /// 不知道是哪种主屏的、一句字都没有的，照旧打开详情。
    func testSomeRecordsOnlyOpenDetails() {
        XCTAssertNil(ResumedTalk(session(.synced, [turn(0, "zh", "en")]), mine: ["zh"]))
        XCTAssertNil(ResumedTalk(session(.solo, [], audio: 12), mine: ["zh"]))
    }

    /// 谁说的跟着这一句上传，换手机也知道；没记的（以前的、单向的）不多出这一项。
    func testSpeakerTravelsWithTheTurn() throws {
        let far = turn(0, "vi", "zh", isFar: true)
        XCTAssertEqual(HistoryTurnRecord(id: far.id, payload: far.payload())?.isFar, true)
        let old = turn(1, "vi", "zh")
        XCTAssertFalse(String(decoding: old.payload(), as: UTF8.self).contains("is_far"))
        XCTAssertNil(HistoryTurnRecord(id: old.id, payload: old.payload())?.isFar)
    }

    // MARK: - New

    func testMarkOnlyAfterFiveMinutes() {
        let last = start
        XCTAssertFalse(NewMark.shows(leftAt: nil, lastAt: last, now: last.addingTimeInterval(299)))
        XCTAssertTrue(NewMark.shows(leftAt: nil, lastAt: last, now: last.addingTimeInterval(300)))
        // 很久以前说的，刚刚才离开。
        XCTAssertFalse(NewMark.shows(leftAt: last.addingTimeInterval(3_600), lastAt: last, now: last.addingTimeInterval(3_700)))
        XCTAssertTrue(NewMark.shows(leftAt: last.addingTimeInterval(3_600), lastAt: last, now: last.addingTimeInterval(3_900)))
    }

    func testMarkLeavesAfterThreeNewSentences() {
        let old = [SubtitleTranscript.Line(source: "一", translation: "1", completedAt: start)]
        var mark = NewMark(after: old)
        func line(_ text: String, isDone: Bool) -> SubtitleTranscript.Line {
            SubtitleTranscript.Line(source: text, translation: text, completedAt: isDone ? start : nil)
        }
        var lines = old + [line("二", isDone: true), line("三", isDone: true), line("四", isDone: false)]
        mark.update(lines)
        XCTAssertEqual(mark.index(in: lines), 1)
        XCTAssertFalse(mark.isDone)
        lines[3] = line("四", isDone: true)
        mark.update(lines)
        XCTAssertTrue(mark.isDone)
        // 到第三句以后，断线重来把句子撤掉也不倒回去。
        mark.update(old)
        XCTAssertTrue(mark.isDone)
    }

    /// 一句新的都没有时，New 在最底下。
    func testMarkSitsAtTheEndAtFirst() {
        let old = [SubtitleTranscript.Line(source: "一", translation: "1", completedAt: start)]
        XCTAssertEqual(NewMark(after: old).index(in: old), 1)
        XCTAssertNil(NewMark(after: old).index(in: []))
    }

    // MARK: - 留底

    private func talk(isContinued: Bool?) -> UnsavedTalk {
        UnsavedTalk(id: "s", kind: .solo, startedAt: start, turns: [turn(5, "zh", "en")], isContinued: isContinued)
    }

    /// App 被关掉再打开：新句子回到原来那一条。
    func testUnsavedLinesReturnToTheirRecord() {
        var library = HistoryLibrary()
        library.record(turn(0, "zh", "en"), sessionId: "s", kind: .solo, startedAt: start)
        XCTAssertTrue(library.recover([talk(isContinued: true)]))
        XCTAssertEqual(library.sessions.map(\.id), ["s"])
        XCTAssertEqual(library.session("s")?.turns.count, 2)
    }

    /// 接着翻的那条在别的设备上被删了：另起一条，新句子不丢；再打开一次也不会多出来。
    func testDeletedRecordGetsANewOne() throws {
        var library = HistoryLibrary()
        library.record(turn(0, "zh", "en"), sessionId: "s", kind: .solo, startedAt: start)
        library.delete("s")
        let talk = self.talk(isContinued: true)
        XCTAssertTrue(library.recover([talk]))
        let session = try XCTUnwrap(library.sessions.first)
        XCTAssertNotEqual(session.id, "s")
        XCTAssertEqual(session.turns.map(\.id), talk.turns.map(\.id))
        // 新的一条从新句子说的时候算起，不挂在原来那天。
        XCTAssertEqual(session.createdAt, talk.turns[0].completedAt)
        XCTAssertFalse(library.recover([talk]))
        XCTAssertEqual(library.sessions.count, 1)
    }

    /// 录过音、前面的已经存了，后来说的还没存：那条删了，后来说的另起一条。
    func testLaterLinesOfARecordedTalkAreKept() throws {
        var library = HistoryLibrary()
        library.record(turn(0, "zh", "en"), sessionId: "s", kind: .solo, startedAt: start)
        library.delete("s")
        var talk = self.talk(isContinued: nil)
        talk.isWritten = true
        XCTAssertTrue(library.recover([talk]))
        let session = try XCTUnwrap(library.sessions.first)
        XCTAssertEqual(session.turns.map(\.id), talk.turns.map(\.id))
        XCTAssertNil(session.continuedAt)
    }

    /// 不是接着翻的，删了就是删了。
    func testDeletedTalkStaysDeleted() {
        var library = HistoryLibrary()
        library.record(turn(0, "zh", "en"), sessionId: "s", kind: .solo, startedAt: start)
        library.delete("s")
        XCTAssertFalse(library.recover([talk(isContinued: nil)]))
        XCTAssertTrue(library.sessions.isEmpty)
    }
}

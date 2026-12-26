import XCTest
@testable import LiveTransCore

final class RecordingTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_000_000.25)

    private func turn(_ id: String = "t1") -> HistoryTurnRecord {
        HistoryTurnRecord(id: id, sourceLanguage: "zh", targetLanguage: "en", sourceText: "你好", translatedText: "Hello", completedAt: start)
    }

    func testNameRoundTrips() {
        for kind in [HistorySessionRecord.Kind.faceToFace, .solo] {
            let name = RecordingName(sessionId: "5f0c-aa", kind: kind, startedAt: start)
            XCTAssertEqual(RecordingName(text: name.text), name)
        }
        for bad in ["", "a.b", "a.other.1", ".solo.1", "a.solo.x", "a.solo.1.2"] { XCTAssertNil(RecordingName(text: bad), bad) }
    }

    func testClock() {
        XCTAssertEqual(RecordingName.clock(0), "0:00")
        XCTAssertEqual(RecordingName.clock(675.9), "11:15")
        XCTAssertEqual(RecordingName.clock(3_723), "1:02:03")
        XCTAssertEqual(RecordingName.clock(-1), "0:00")
        XCTAssertEqual(RecordingName.spoken(7), "7秒")
        XCTAssertEqual(RecordingName.spoken(192), "3分12秒")
        XCTAssertEqual(RecordingName.spoken(3_605), "1小时0分5秒")
        XCTAssertEqual(RecordingName.spoken(-1), "0秒")
    }

    /// 只录了音、一句都没翻译：存档里要有，但不能往服务器推它没见过的会话。
    func testRecordingWithoutTurnsStaysOnThePhone() {
        var library = HistoryLibrary()
        XCTAssertTrue(library.addRecording(sessionId: "s", kind: .faceToFace, startedAt: start, seconds: 12))
        library.rename("s", to: "早会", at: start)
        XCTAssertEqual(library.visibleSessions().map(\.id), ["s"])
        XCTAssertEqual(library.session("s")?.audioSeconds, 12)
        XCTAssertTrue(library.outbox.isEmpty)
        library.delete("s")
        XCTAssertTrue(library.outbox.isEmpty)
        XCTAssertFalse(library.addRecording(sessionId: "s", kind: .faceToFace, startedAt: start, seconds: 12))
        XCTAssertTrue(library.visibleSessions().isEmpty)
    }

    /// 停止录音后第一句才翻完：标题和项目跟在这一轮后面补推。
    func testFirstTurnAfterRecordingPushesTitleAndProject() throws {
        var library = HistoryLibrary()
        let project = try XCTUnwrap(library.createProject(name: "海防港", color: 0xC99A5B, sourceLanguage: nil, targetLanguage: nil))
        library.addRecording(sessionId: "s", kind: .faceToFace, startedAt: start, seconds: 5, projectId: project.id)
        library.rename("s", to: "早会", at: start)
        XCTAssertEqual(library.outbox.map(\.kind), [.projectUpsert])
        XCTAssertTrue(library.record(turn(), sessionId: "s", kind: .faceToFace, startedAt: start))
        XCTAssertEqual(library.outbox.dropFirst().map(\.sessionId), ["s", "s", "s"])
        library.record(turn("t2"), sessionId: "s", kind: .faceToFace, startedAt: start)
        XCTAssertEqual(library.outbox.count, 5)
        XCTAssertEqual(library.session("s")?.audioSeconds, 5)
        library.delete("s")
        XCTAssertEqual(library.outbox.filter { $0.sessionId == "s" }.count, 1)
    }

    /// 老版本存的文件没有录音字段，照样读得出来。
    func testOldFilesStillDecode() throws {
        var library = HistoryLibrary()
        library.record(turn(), sessionId: "s", kind: .solo, startedAt: start)
        let data = try JSONEncoder().encode(library)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("audioSeconds"))
        XCTAssertNil(try JSONDecoder().decode(HistoryLibrary.self, from: data).session("s")?.audioSeconds)
    }
}

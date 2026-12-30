import XCTest
@testable import LiveTransCore

/// 接着翻同一条记录时，录音一段一段都留着；另外可以合成一整段（2026-12-30 Ralph 看过小样定的）。
final class RecordingTakesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_000_000.25)
    private var later: Date { start.addingTimeInterval(86_400) }

    private func library(_ takes: [(Date, Double)]) -> HistoryLibrary {
        var library = HistoryLibrary()
        for (date, seconds) in takes { library.addRecording(sessionId: "s", kind: .solo, startedAt: date, seconds: seconds) }
        return library
    }

    func testEveryTakeIsKept() {
        let library = self.library([(start, 42), (later, 8)])
        XCTAssertEqual(library.sessions.count, 1)
        XCTAssertEqual(library.session("s")?.recordings.map(\.seconds), [42, 8])
        XCTAssertEqual(library.session("s")?.audioSeconds, 50)
        // 存档按第一次开始的那天放，不因为接着录就挪走。
        XCTAssertEqual(library.session("s")?.createdAt, start)
    }

    /// 同一段存两遍（停下时存过一次、压到一半 App 关了，下次打开又存一次）还是一段。文件名里的时间只到毫秒。
    func testSavingTheSameTakeAgainIsNotAnotherOne() throws {
        let precise = Date(timeIntervalSince1970: 1_798_000_000.123_456)
        var library = self.library([(precise, 42)])
        let name = try XCTUnwrap(RecordingName(text: RecordingName(sessionId: "s", kind: .solo, startedAt: precise).text))
        XCTAssertNotEqual(name.startedAt, precise)
        library.addRecording(sessionId: "s", kind: .solo, startedAt: name.startedAt, seconds: 41)
        XCTAssertEqual(library.session("s")?.recordings.map(\.seconds), [41])
    }

    /// 以前存的只有总时长，声音在 `<编号>.m4a`：当成第一段，接着录的排在后面。
    func testOldRecordingIsTheFirstTake() throws {
        let old = HistorySessionRecord(id: "s", kind: .solo, createdAt: start, audioSeconds: 42)
        XCTAssertEqual(old.recordings.map(\.fileName), ["s"])
        let json = #"{"sessions":[{"id":"s","kind":"solo","createdAt":0,"turns":[],"audioSeconds":42}]}"#
        var library = try JSONDecoder().decode(HistoryLibrary.self, from: Data(json.utf8))
        library.addRecording(sessionId: "s", kind: .solo, startedAt: later, seconds: 8)
        let takes = try XCTUnwrap(library.session("s")?.recordings)
        XCTAssertEqual(takes.map(\.seconds), [42, 8])
        XCTAssertEqual(takes.first?.fileName, "s")
        XCTAssertEqual(takes.last?.fileName, RecordingName(sessionId: "s", kind: .solo, startedAt: later).take)
        XCTAssertEqual(library.session("s")?.audioSeconds, 50)
    }

    /// 每个文件名都以会话编号加点开头：删一条记录时一起删掉。各段互不重名，也认不成没压的。
    func testFileNames() {
        let name = RecordingName(sessionId: "5f0c-aa", kind: .solo, startedAt: start)
        let names = [name.take, RecordingName(sessionId: "5f0c-aa", kind: .solo, startedAt: later).take, RecordingName.joined("5f0c-aa")]
        XCTAssertEqual(Set(names).count, 3)
        for text in names {
            XCTAssertTrue(text.hasPrefix("5f0c-aa."), text)
            XCTAssertNil(RecordingName(text: text), text)
        }
    }

    func testJoinedIsExtraAndCanBeRemovedAlone() {
        var library = self.library([(start, 42)])
        // 一段没什么可合的。
        XCTAssertFalse(library.setJoined("s", count: 1, seconds: 42))
        library.addRecording(sessionId: "s", kind: .solo, startedAt: later, seconds: 8)
        XCTAssertTrue(library.setJoined("s", count: 2, seconds: 50))
        XCTAssertEqual(library.session("s")?.joined, JoinedRecording(count: 2, seconds: 50))
        XCTAssertEqual(library.session("s")?.recordings.count, 2)
        // 总时长只算各段，不把整段再算一遍。
        XCTAssertEqual(library.session("s")?.audioSeconds, 50)
        library.removeJoined("s")
        XCTAssertNil(library.session("s")?.joined)
        XCTAssertEqual(library.session("s")?.recordings.count, 2)
    }

    /// 合好以后又录了一段：整段还在，只是旧了，按钮变成「更新整段」。
    func testNewTakeMakesJoinedOld() {
        var library = self.library([(start, 42), (later, 8)])
        library.setJoined("s", count: 2, seconds: 50)
        XCTAssertEqual(library.session("s")?.newerTakes, 0)
        library.addRecording(sessionId: "s", kind: .solo, startedAt: later.addingTimeInterval(60), seconds: 5)
        XCTAssertEqual(library.session("s")?.joined?.count, 2)
        XCTAssertEqual(library.session("s")?.newerTakes, 1)
    }

    /// 合的时候这条被删了，或者段数对不上：不记。
    func testJoinedNeedsItsTakes() {
        var library = self.library([(start, 42), (later, 8)])
        XCTAssertFalse(library.setJoined("s", count: 3, seconds: 50))
        library.delete("s")
        XCTAssertFalse(library.setJoined("s", count: 2, seconds: 50))
    }

    /// 各段和整段都只在这台手机上，不上传。
    func testNothingAboutTakesIsUploaded() throws {
        var library = self.library([(start, 42), (later, 8)])
        library.setJoined("s", count: 2, seconds: 50)
        XCTAssertTrue(library.outbox.isEmpty)
        let data = try JSONEncoder().encode(library)
        XCTAssertEqual(try JSONDecoder().decode(HistoryLibrary.self, from: data), library)
    }

    /// 这条记录到什么时候为止：隔了一天又录的，按那一段的结尾算，不是从第一天往后加总时长。
    func testRecordEndsWithItsLastTake() {
        XCTAssertEqual(library([(start, 42), (later, 8)]).session("s")?.endedAt, later.addingTimeInterval(8))
        XCTAssertEqual(library([(start, 42)]).session("s")?.endedAt, start.addingTimeInterval(42))
    }

    /// 日历上按开始那天放，只画那一次：隔天接着翻的不能从那天一直画到半夜。
    func testCalendarShowsOnlyTheFirstDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let night = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 23, minute: 50)))
        func session(_ minutes: [Double]) -> HistorySessionRecord {
            HistorySessionRecord(id: "s", kind: .solo, createdAt: night, turns: minutes.map {
                HistoryTurnRecord(sourceLanguage: "zh", targetLanguage: "en", sourceText: "好", translatedText: "OK",
                                  completedAt: night.addingTimeInterval($0 * 60))
            })
        }
        // 第二天下午又接着翻。
        XCTAssertEqual(session([1, 5, 900]).firstEnd(calendar), night.addingTimeInterval(300))
        // 一口气说过了午夜，还是同一次。
        XCTAssertEqual(session([1, 5, 40]).firstEnd(calendar), night.addingTimeInterval(2_400))
        // 同一天隔很久又说，和以前一样算到最后一句。
        let noon = night.addingTimeInterval(-12 * 3_600)
        var sameDay = session([1])
        sameDay.createdAt = noon
        XCTAssertEqual(sameDay.firstEnd(calendar), night.addingTimeInterval(60))
    }
}

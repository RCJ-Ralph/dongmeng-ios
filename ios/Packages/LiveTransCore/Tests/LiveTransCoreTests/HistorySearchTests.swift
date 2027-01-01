import XCTest
@testable import LiveTransCore

/// 存档搜索挪到后台以后：搜到的、次序、带出的那一句和以前一样；打字快时只出最后一次；没搜完不说「没有找到」（2027-01-02）。
final class HistorySearchTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_796_515_200)

    private struct Row: Identifiable, Equatable {
        let id: String
    }

    /// App 里的语言代号和叫法，挑几个。
    private let languages: [String: [String]] = ["CHN": ["中文", "Chinese", "zh"], "USA": ["英语", "English", "en"], "KOR": ["韩语", "Korean", "ko"],
                                                 "VNM": ["越南语", "Vietnamese", "vi"]]

    private func speaks(_ code: String, _ needle: String) -> Bool {
        guard let names = languages[code] else { return SearchText.contains(code, needle) }
        return ([code] + names).contains { SearchText.range(of: needle, in: $0)?.lowerBound == $0.startIndex }
    }

    /// 存档列表给搜索的每一行，次序就是存档的次序。
    private func list(_ library: HistoryLibrary) -> [HistorySearchRow] {
        let codes = ["zh": "CHN", "en": "USA", "ko": "KOR", "vi": "VNM"]
        return library.visibleSessions().map { session in
            var seen: [String] = []
            for pair in session.languagePairs {
                for id in [pair.source, pair.target] {
                    let code = codes[id] ?? id.uppercased()
                    if !seen.contains(code) { seen.append(code) }
                }
            }
            let named = session.title.map { !$0.isEmpty } ?? false
            return HistorySearchRow(id: session.id, title: named ? session.displayTitle : seen.joined(separator: "、"), codes: seen)
        }
    }

    /// 挪到后台以前的搜法，原样抄在这里（`ArchiveSearchView` 的 `matches` 和 `hit`，`HistoryLibrary` 的 `visibleSessions(matching:)`）。别跟着新的一起改。
    private func before(_ query: String, _ library: HistoryLibrary, _ rows: [HistorySearchRow]) -> (ids: [String], hits: [String: HistorySearchHit]) {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return ([], [:]) }
        let found: [HistorySessionRecord] = library.sessions.filter(\.hasContent).filter { session in
            if SearchText.contains(session.displayTitle, needle) { return true }
            return session.turns.contains { turn in
                [turn.sourceText, turn.translatedText, turn.sourceLanguage, turn.targetLanguage].contains { SearchText.contains($0, needle) }
            }
        }
        let texts = Set(found.map(\.id))
        let kept: [HistorySearchRow] = rows.filter { row in
            texts.contains(row.id) || row.codes.contains { speaks($0, needle) }
        }
        var hits: [String: HistorySearchHit] = [:]
        for row in kept where !SearchText.contains(row.title, needle) {
            hits[row.id] = library.sessions.first { $0.id == row.id }?.searchHit(needle)
        }
        return (kept.map(\.id), hits)
    }

    /// 60 条：起过名的、没起名的、只有录音的、几种语言混着的；开始的先后故意打乱。
    private func archive() -> HistoryLibrary {
        let talks: [(String, String, String, String)] = [
            ("zh", "en", "这批货什么时候能到港？", "When will this shipment arrive at the port?"), ("en", "zh", "The café near the harbour", "港口旁边那家咖啡店"),
            ("zh", "ko", "样品质检没过，\n请重新寄一份。", "샘플 검사를 통과하지 못했습니다"), ("vi", "zh", "Hải Phòng hôm nay mưa", "海防今天下雨"),
            ("zh", "ar", "订单号是4032187765091234，已经到海关了", "وصل الطلب إلى الجمارك"), ("th", "zh", "ตู้คอนเทนเนอร์มาถึงท่าเรือแล้ว", "集装箱到码头了"),
            ("en", "zh", "Please remember to tell the truck driver that the container is late", "请记得告诉司机，集装箱要晚到"), ("zh", "en", "ＡＢＣ 仓库 👍🏽", "Warehouse ABC")
        ]
        let titles = ["港口提货", "Café 见面", "", "KOR 样品", "  早会 ", "清关文件"]
        var library = HistoryLibrary()
        for index in 0..<60 {
            let id = "talk-\(index)", start = t0.addingTimeInterval(Double((index * 37) % 60) * 3_600)
            if index % 15 == 7 {
                library.addRecording(sessionId: id, kind: .faceToFace, startedAt: start, seconds: 12)
            } else {
                for step in 0...(index % 4) {
                    let talk = talks[(index * 3 + step * 5) % talks.count]
                    library.record(HistoryTurnRecord(id: "\(id)-\(step)", sourceLanguage: talk.0, targetLanguage: talk.1, sourceText: talk.2, translatedText: talk.3,
                                                     completedAt: start.addingTimeInterval(Double(step) * 10)),
                                   sessionId: id, kind: index % 2 == 0 ? .solo : .faceToFace, startedAt: start)
                }
            }
            if index % 3 != 0 { library.rename(id, to: titles[index % titles.count], at: start) }
        }
        return library
    }

    /// 同一批记录、几十个词，新旧两种搜法逐条对：哪几条、先后、带出的那一句都一样。
    func testFindsExactlyWhatItUsedTo() {
        let library = archive(), rows = list(library)
        XCTAssertEqual(rows.count, 60)
        var some = 0, none = 0, lines = 0
        for word in ["港", "港口", " 港口 ", "口", "cafe", "CAFÉ", "Café", "hai phong", "Hải", "abc", "ＡＢＣ", "ABC 仓库", "海关", "4032187765091234", "1234", "container",
                     "the", "The ", "e", "en", "EN", "English", "英语", "中文", "chinese", "zh", "KOR", "korean", "韩语", "VNM", "vi", "ar", "AR", "th", "TH", "样品", "清关",
                     "早会", "同传翻译", "面对面", "面对面翻译", "ท่าเรือ", "الجمارك", "검사", "👍🏽", "没过， 请", "没过，\n请", "？", ".", "、", "没有这个词", "zzz", "", "  ", "\n"] {
            let old = before(word, library, rows), new = library.search(word, in: rows, language: speaks)
            XCTAssertEqual(new?.ids, old.ids, "「\(word)」搜到的和次序")
            XCTAssertEqual(new?.hits, old.hits, "「\(word)」带出的那一句")
            if old.ids.isEmpty { none += 1 } else { some += 1 }
            lines += old.hits.count
        }
        // 词要挑得够杂，不然对上了也说明不了什么。
        XCTAssertGreaterThan(some, 35)
        XCTAssertGreaterThan(none, 3)
        XCTAssertGreaterThan(lines, 100)
    }

    /// 中途叫停：不给半截的结果。
    func testAStoppedSearchGivesNothing() {
        let library = archive(), rows = list(library)
        var asked = 0
        XCTAssertNil(library.search("港", in: rows, language: speaks) { asked += 1; return asked > 5 })
        XCTAssertLessThan(asked, 10, "叫停了就不再往下搜")
        XCTAssertNil(library.search("没有这个词", in: rows, language: speaks) { true })
    }

    private func findings(_ job: SearchDesk.Job, _ ids: [String] = ["a"]) -> HistoryFindings {
        HistoryFindings(query: job.query, ids: ids, hits: [:])
    }

    private func started(_ change: SearchDesk.Change, file: StaticString = #filePath, line: UInt = #line) throws -> SearchDesk.Job {
        guard case .start(let job) = change else {
            XCTFail("该开始搜：\(change)", file: file, line: line)
            throw CancellationError()
        }
        return job
    }

    /// 连着打几个字：只出最后一次，前面几次就算搜完了也不用。
    func testOnlyTheLastWordShows() throws {
        var desk = SearchDesk()
        let first = try started(desk.want("港", revision: 1)), second = try started(desk.want("港口", revision: 1)), third = try started(desk.want("港口提", revision: 1))
        XCTAssertNil(desk.finish(first, findings(first)))
        XCTAssertNil(desk.shown, "第一个字的结果不出来")
        XCTAssertNil(desk.finish(second, findings(second)))
        XCTAssertNil(desk.shown)
        XCTAssertNil(desk.finish(third, findings(third, ["c"])))
        XCTAssertEqual(desk.shown, HistoryFindings(query: "港口提", ids: ["c"], hits: [:]))
        // 先后倒过来到也一样。
        XCTAssertNil(desk.finish(first, findings(first)))
        XCTAssertEqual(desk.shown?.query, "港口提")
        // 打回原来的字，是新的一次：以前那次晚到的不算。
        let again = try started(desk.want("港", revision: 1))
        XCTAssertNil(desk.finish(first, findings(first, ["old"])))
        XCTAssertEqual(desk.shown?.query, "港口提")
        XCTAssertNil(desk.finish(again, findings(again, ["new"])))
        XCTAssertEqual(desk.shown?.ids, ["new"])
    }

    /// 没搜完时留着原来的样子：第一个字还是月历，再打一个字还是上一次的结果。「没有找到」只在真搜完以后出。
    func testNothingChangesUntilItIsDone() throws {
        var desk = SearchDesk()
        let first = try started(desk.want("没", revision: 1))
        XCTAssertNil(desk.shown, "还是月历")
        desk.finish(first, findings(first, ["a", "b"]))
        let second = try started(desk.want("没有", revision: 1))
        XCTAssertEqual(desk.shown?.query, "没")
        XCTAssertEqual(desk.shown?.ids, ["a", "b"])
        XCTAssertEqual(desk.shown?.foundNothing, false)
        desk.finish(second, findings(second, []))
        XCTAssertEqual(desk.shown?.query, "没有", "写出来的词是搜的那个词")
        XCTAssertEqual(desk.shown?.foundNothing, true)
    }

    /// 清空马上回到原样，晚到的结果不冒出来。只打空格和没打一样。
    func testClearingGoesBackAtOnce() throws {
        for empty in ["", "  ", "\n"] {
            var desk = SearchDesk()
            let first = try started(desk.want("港", revision: 1))
            desk.finish(first, findings(first))
            let second = try started(desk.want("港口", revision: 1))
            XCTAssertEqual(desk.want(empty, revision: 1), .stop)
            XCTAssertNil(desk.shown, "马上回到月历")
            XCTAssertNil(desk.finish(second, findings(second)))
            XCTAssertNil(desk.shown, "晚到的不冒出来")
            XCTAssertEqual(desk.want(empty, revision: 2), .stop)
            _ = try started(desk.want("港口", revision: 2))
            XCTAssertNil(desk.shown, "再打字，没搜完还是月历")
        }
    }

    /// 词前后多了空格、这一页又重画了一次：不重新搜。
    func testTheSameWordIsSearchedOnce() throws {
        var desk = SearchDesk()
        let job = try started(desk.want("港口", revision: 1))
        XCTAssertEqual(desk.want("港口 ", revision: 1), .keep)
        XCTAssertEqual(job.query, "港口")
        desk.finish(job, findings(job))
        XCTAssertEqual(desk.want(" 港口", revision: 1), .keep)
        XCTAssertNotNil(desk.shown)
    }

    /// 搜的时候记录一直在变（一边翻译、一边同步）：这一次照样搜完、出结果，再按最新的搜一遍；不会一直重来、永远出不来。
    func testNewRecordsDoNotStartItOver() throws {
        var desk = SearchDesk()
        let job = try started(desk.want("港口", revision: 1))
        for revision in 2...5 { XCTAssertEqual(desk.want("港口", revision: revision), .keep) }
        let next = try XCTUnwrap(desk.finish(job, findings(job, ["a"])))
        XCTAssertEqual(desk.shown?.ids, ["a"])
        XCTAssertEqual(next.query, "港口")
        XCTAssertEqual(next.revision, 5)
        XCTAssertNil(desk.finish(next, findings(next, ["b", "a"])))
        XCTAssertEqual(desk.shown?.ids, ["b", "a"])
        // 搜完以后记录才变：照样再搜。
        _ = try started(desk.want("港口", revision: 6))
        XCTAssertEqual(desk.shown?.ids, ["b", "a"], "没搜完先留着")
    }

    /// 搜的时候删了一条、换了账户：已经没有的不显示；也不能因此说「没有找到」，要等重新搜完。
    func testRecordsThatAreGoneDoNotShow() {
        let found = HistoryFindings(query: "港口", ids: ["c", "a"], hits: [:])
        XCTAssertEqual(found.kept([Row(id: "c"), Row(id: "b"), Row(id: "a")]).map(\.id), ["c", "a"])
        XCTAssertEqual(found.kept([Row(id: "b"), Row(id: "a")]).map(\.id), ["a"], "删掉的那条不在")
        XCTAssertEqual(found.kept([Row]()), [], "换了账户，一条都不剩")
        XCTAssertFalse(found.foundNothing)
        XCTAssertTrue(HistoryFindings(query: "港口", ids: [], hits: [:]).foundNothing)
    }
}

import XCTest
@testable import LiveTransCore

/// 记录很多、一段说很久的时候，存档这几步各要多久（真机清单第 210、90 条）。
/// 平时只用很小的一份，只查结果对不对；设了 `LT_SCALE=1000,5000,20000`（一共几句）才按那么多句量，把毫秒数打印出来。
/// 时间只打印、不判：机器快慢差很多，写死了会时好时坏。
final class HistoryScaleTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_796_515_200)
    private let perTalk = 20

    private var sizes: [Int] {
        let given = (ProcessInfo.processInfo.environment["LT_SCALE"] ?? "").split(separator: ",").compactMap { Int($0) }
        return given.isEmpty ? [60] : given
    }

    private func turn(_ index: Int, at date: Date) -> HistoryTurnRecord {
        HistoryTurnRecord(sourceLanguage: index % 2 == 0 ? "zh" : "en", targetLanguage: index % 2 == 0 ? "en" : "zh",
                          sourceText: "第 \(index) 句，请问这批货什么时候能到港，我们要提前安排车去提柜。",
                          translatedText: "Sentence \(index): when will this shipment arrive at the port, so we can arrange the truck in advance?",
                          completedAt: date)
    }

    /// 每段 20 句，一共 `count` 句，都同步过了。
    private func made(_ count: Int) -> HistoryLibrary {
        var library = HistoryLibrary()
        for index in 0..<count {
            let talk = index / perTalk, start = t0.addingTimeInterval(Double(talk) * 3_600)
            library.record(turn(index, at: start.addingTimeInterval(Double(index % perTalk) * 10)), sessionId: "talk-\(talk)", kind: .solo, startedAt: start)
        }
        library.acknowledge(library.outbox)
        return library
    }

    /// 做几遍，打印中间那一遍和最慢那一遍用了几毫秒。每一遍都从 `setUp` 给的那份重新开始，准备的时间不算。
    private func spend<Value>(_ name: String, _ count: Int, times: Int = 7, setUp: () -> Value, _ work: (inout Value) -> Void) {
        var spent: [Double] = []
        for _ in 0..<times {
            var value = setUp()
            let start = DispatchTime.now().uptimeNanoseconds
            work(&value)
            spent.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        }
        spent.sort()
        print("SCALE \(count) 句 \(name) 中间 \(String(format: "%.2f", spent[times / 2])) 最慢 \(String(format: "%.2f", spent[times - 1])) 毫秒")
    }

    func testManyRecords() throws {
        for count in sizes {
            let library = made(count), talks = (count + perTalk - 1) / perTalk
            XCTAssertEqual(library.sessions.count, talks)
            XCTAssertEqual(library.sessions.reduce(0) { $0 + $1.turns.count }, count)

            // 打开 App：在主线程上读整份。
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let url = folder.appendingPathComponent("history.json"), file = HistoryFile(url: url)
            spend("存一遍整份（后台）", count, setUp: { library }) { file.save($0) { XCTFail("没写成") }; file.flush() }
            let size = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
            print("SCALE \(count) 句 文件 \(size / 1024) KB")
            var read = HistoryFile.Contents.empty
            spend("打开时读整份（主线程）", count, setUp: { HistoryFile(url: url) }) { read = $0.load() }
            XCTAssertEqual(read, .library(library))

            // 每说一句：存档等着写的那份还拿在手里，和 App 里一样。
            spend("记一句（主线程）", count, setUp: { (held: library, now: library) }) {
                $0.now.record(self.turn(count, at: self.t0.addingTimeInterval(1e7)), sessionId: "fresh", kind: .solo, startedAt: self.t0.addingTimeInterval(1e7))
                XCTAssertEqual($0.now.sessions.first?.id, "fresh")
            }

            // 打开菜单、退出登录前数一数。
            var recents = 0
            spend("排最近使用（主线程）", count, setUp: { library }) { recents = $0.recentSessions().count }
            XCTAssertEqual(recents, talks)
            spend("数没同步的（主线程）", count, setUp: { library }) { XCTAssertEqual($0.unsyncedTurnCount, 0) }

            // 搜索：每打一个字从头搜一遍。搜不到的要把每一句都看完，最慢。
            var found = -1
            spend("搜不到（主线程）", count, setUp: { library }) { found = $0.visibleSessions(matching: "gangk").count }
            XCTAssertEqual(found, 0)
            spend("每段都搜得到（主线程）", count, setUp: { library }) { found = $0.visibleSessions(matching: "提柜").count }
            XCTAssertEqual(found, talks)

            // 换手机第一次拉：一页 100 句，都是最早的 5 段。
            let changes: [HistoryChange] = (0..<100).map { index in
                let id = "cloud-\(index / 20)", start = t0.addingTimeInterval(-3_600 * Double(1 + index / 20)), record = turn(index, at: start)
                let payload = record.payload(sessionKind: "solo", sessionStartedAt: start).base64EncodedString()
                return HistoryChange(cursor: Int64(index + 1), session: .init(id: id, createdAt: start.addingTimeInterval(60)),
                                     turn: .init(id: record.id, sessionId: id, createdAt: start, payload: payload))
            }
            let page = HistoryPage(changes: changes, nextCursor: 100, hasMore: true)
            spend("收一页云端的（主线程）", count, setUp: { (held: library, now: library) }) {
                $0.now.apply(page, includesProjects: true)
                XCTAssertEqual($0.now.sessions.count, talks + 5)
            }

            spend("清空全部（主线程）", count, times: 3, setUp: { (held: library, now: library) }) {
                $0.now.deleteAll()
                XCTAssertTrue($0.now.sessions.isEmpty)
            }
        }
    }

    /// 一段一直说下去，都还没存：每翻好一句，留底整份重写一遍。
    func testOneLongTalk() throws {
        for count in sizes {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = HistoryFile(url: folder.appendingPathComponent("history.json"))
            let turns = (0..<count).map { turn($0, at: t0.addingTimeInterval(Double($0) * 5)) }
            let talks = [UnsavedTalk(id: "long", kind: .solo, startedAt: t0, turns: turns)]
            spend("一段长的，写一遍留底（后台）", count, setUp: { talks }) { file.save(unsaved: $0); file.flush() }
            XCTAssertEqual(file.loadUnsaved()?.first?.turns.count, count)

            var transcript = SubtitleTranscript()
            for index in 0..<count {
                transcript.apply(kind: .sourceFinal, text: turns[index].sourceText, segmentId: nil, side: .near)
                transcript.apply(kind: .translationFinal, text: turns[index].translatedText, segmentId: nil, side: .near)
            }
            spend("一段长的，来几个字（主线程）", count, setUp: { (held: transcript, now: transcript) }) {
                $0.now.apply(kind: .sourcePartial, text: "新", segmentId: nil, side: .near)
                XCTAssertEqual($0.now.lines.count, count + 1)
            }
        }
    }

    /// 单向连着说很久（听课）：说到第几句时，这几步各要多久（2027-01-02）。`LT_SCALE=100,500,2000`。
    /// 前两步和 `TranslationController.keepUnsaved`、`SoloSubtitles` 里做的一样，那两处在 App 里，核心包测不到，照着写一份。
    func testAnHourOfListening() throws {
        for count in sizes {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let lines = (0..<count).map { index in
                SubtitleTranscript.Line(source: turn(index, at: t0).sourceText, translation: turn(index, at: t0).translatedText,
                                        completedAt: t0.addingTimeInterval(Double(index) * 4))
            }
            func records(_ lines: [SubtitleTranscript.Line]) -> [HistoryTurnRecord] {
                lines.compactMap { line in
                    guard let completedAt = line.completedAt, !line.source.isEmpty, !line.translation.isEmpty else { return nil }
                    return HistoryTurnRecord(id: line.id.uuidString.lowercased(), sourceLanguage: "zh", targetLanguage: "en",
                                             sourceText: line.source, translatedText: line.translation, completedAt: completedAt)
                }
            }

            // 每翻好一句一次：把没存的重新理一遍，和上一份比。
            let before = [UnsavedTalk(id: "long", kind: .solo, startedAt: t0, turns: records(Array(lines.dropLast())))]
            spend("听课，翻好一句理一遍没存的（主线程）", count, setUp: { lines }) {
                XCTAssertTrue([UnsavedTalk(id: "long", kind: .solo, startedAt: self.t0, turns: records($0))] != before)
            }

            // 屏幕每重画一次：倒过来排，再算一个看有没有变的数。
            var stamp = 0
            spend("听课，屏幕倒着排一遍（主线程）", count, setUp: { lines }) { lines in
                let rows = Array(lines.reversed())
                var hasher = Hasher()
                for row in rows {
                    hasher.combine(row.id)
                    hasher.combine(row.translation.count)
                }
                stamp = hasher.finalize()
                XCTAssertEqual(rows.first?.id, lines.last?.id)
            }
            XCTAssertNotEqual(stamp, 0)

            // 留底每句整份重写：从第一句说到这一句，一共写了多少。
            let file = HistoryFile(url: folder.appendingPathComponent("history.json"))
            file.save(unsaved: [UnsavedTalk(id: "long", kind: .solo, startedAt: t0, turns: records(lines))])
            file.flush()
            let path = folder.appendingPathComponent("unsaved.json").path
            let size = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: path)[.size] as? Int)
            print("SCALE \(count) 句 听课，留底一份 \(size / 1024) KB，从头说到这里一共写 \(size * (count + 1) / 2 / 1_048_576) MB（按每句写一遍算）")
            XCTAssertEqual(file.loadUnsaved()?.first?.turns.count, count)
        }
    }
}

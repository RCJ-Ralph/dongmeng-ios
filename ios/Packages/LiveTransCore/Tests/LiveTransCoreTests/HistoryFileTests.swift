import XCTest
@testable import LiveTransCore

final class HistoryFileTests: XCTestCase {
    private var folder: URL!
    private var url: URL { folder.appendingPathComponent("history.json") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func library(_ count: Int) -> HistoryLibrary {
        var library = HistoryLibrary()
        for index in 0..<count {
            library.record(HistoryTurnRecord(id: "t\(index)", sourceLanguage: "zh", targetLanguage: "en", sourceText: "句\(index)",
                                             translatedText: "T\(index)", completedAt: Date(timeIntervalSince1970: 1_796_515_200)),
                           sessionId: "s", kind: .solo, startedAt: Date(timeIntervalSince1970: 1_796_515_200))
        }
        return library
    }

    func testSavesTheLatestAndReadsItBack() {
        let file = HistoryFile(url: url)
        XCTAssertEqual(file.load(), .empty)
        for count in 1...20 { file.save(library(count)) { XCTFail("写不进去") } }
        file.flush()
        guard case .library(let saved) = HistoryFile(url: url).load() else { return XCTFail("读不回来") }
        XCTAssertEqual(saved.sessions.first?.turns.count, 20)
    }

    func testBrokenContentsAreSetAsideInsteadOfOverwritten() throws {
        let broken = Data("{\"sessions\":[{\"id\":".utf8)
        try broken.write(to: url)
        let file = HistoryFile(url: url)
        XCTAssertEqual(file.load(), .empty)
        file.save(library(1)) { XCTFail("写不进去") }
        file.flush()
        XCTAssertEqual(try Data(contentsOf: file.asideURL), broken)
        guard case .library = file.load() else { return XCTFail("新的没存上") }
    }

    /// 手机重启后还没解锁时文件读不了。拿一个同名文件夹代替：在，但读不出来。
    func testUnreadableFileIsNotTreatedAsEmpty() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertEqual(HistoryFile(url: url).load(), .locked)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testRemoveDropsWhatIsStillWaiting() throws {
        try Data("坏的".utf8).write(to: url)
        let file = HistoryFile(url: url)
        XCTAssertEqual(file.load(), .empty)
        file.save(library(3)) {}
        file.remove()
        file.flush()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    func testReportsWhenItCannotWrite() {
        let failed = expectation(description: "写不进去要说")
        let file = HistoryFile(url: folder.appendingPathComponent("missing/history.json"))
        file.save(library(1)) { failed.fulfill() }
        wait(for: [failed], timeout: 5)
    }
}

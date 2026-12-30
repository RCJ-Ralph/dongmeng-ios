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

    // MARK: - 没保存就关掉的句子

    private func talk(_ count: Int, id: String = "s", from start: Int = 0) -> UnsavedTalk {
        UnsavedTalk(id: id, kind: .solo, startedAt: Date(timeIntervalSince1970: 1_796_515_200),
                    turns: Array(library(start + count).sessions[0].turns.suffix(count)))
    }

    func testUnsavedTalksSurviveClosingTheApp() {
        let file = HistoryFile(url: url)
        XCTAssertEqual(file.loadUnsaved(), [])
        for count in 1...20 { file.save(unsaved: [talk(count)]) }
        file.flush()
        XCTAssertEqual(HistoryFile(url: url).loadUnsaved(), [talk(20)])
        XCTAssertEqual(HistoryFile(url: url).load(), .empty, "没点保存，不进存档")
        file.save(unsaved: [])
        file.flush()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [], "有着落了就不留")
    }

    /// 搬进存档的时候存档没写成：留底还在。写成以后才收掉。
    func testUnsavedTalksStayUntilTheArchiveIsWritten() throws {
        let place = folder.appendingPathComponent("later", isDirectory: true)
        let url = place.appendingPathComponent("history.json")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false)
        let file = HistoryFile(url: url)
        file.save(unsaved: [talk(2)])
        file.flush()
        // 同名文件夹占着，存档写不进去。
        try FileManager.default.createDirectory(at: url.appendingPathComponent("x"), withIntermediateDirectories: true)
        let failed = expectation(description: "存档没写成")
        file.save(library(2)) { failed.fulfill() }
        file.save(unsaved: [])
        file.flush()
        wait(for: [failed], timeout: 5)
        XCTAssertEqual(HistoryFile(url: url).loadUnsaved(), [talk(2)])
        try FileManager.default.removeItem(at: url)
        let saved = library(2)
        file.save(saved) { XCTFail("写不进去") }
        file.flush()
        XCTAssertEqual(HistoryFile(url: url).loadUnsaved(), [])
        XCTAssertEqual(HistoryFile(url: url).load(), .library(saved))
    }

    func testBrokenUnsavedTalksAreSetAside() throws {
        let broken = Data("[{\"id\":".utf8)
        let place = folder.appendingPathComponent("unsaved.json")
        try broken.write(to: place)
        let file = HistoryFile(url: url)
        XCTAssertEqual(file.loadUnsaved(), [])
        file.save(unsaved: [talk(1)])
        file.flush()
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("unsaved.unreadable.json")), broken)
        XCTAssertEqual(file.loadUnsaved(), [talk(1)])
    }

    /// 还没解锁：读不了，不能当成没有。
    func testUnreadableUnsavedTalksAreNotTreatedAsEmpty() throws {
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("unsaved.json"), withIntermediateDirectories: false)
        XCTAssertNil(HistoryFile(url: url).loadUnsaved())
    }

    /// 换账户、退出登录：跟着存档一起清。
    func testRemoveTakesUnsavedTalksToo() throws {
        let file = HistoryFile(url: url)
        file.save(unsaved: [talk(1)])
        file.flush()
        file.save(unsaved: [talk(2)])
        file.remove()
        file.flush()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    /// 已经进了存档的不算第二遍，删掉的不再问。
    func testTalksAlreadyInTheArchiveAreNotCountedTwice() {
        var library = self.library(2)
        XCTAssertEqual(library.missing([talk(3)]), [talk(1, from: 2)])
        XCTAssertEqual(library.missing([talk(2)]), [])
        library.delete("s")
        XCTAssertEqual(library.missing([talk(3)]), [])
    }

    func testSavingATalkIsLikePressingSave() {
        var library = HistoryLibrary()
        let project = library.createProject(name: "港口", color: 1, sourceLanguage: nil, targetLanguage: nil)
        var talk = self.talk(3)
        talk.projectId = project?.id
        library.record(talk)
        library.record(talk)
        XCTAssertEqual(library.sessions.map(\.id), ["s"])
        XCTAssertEqual(library.sessions[0].turns, talk.turns)
        XCTAssertEqual(library.sessions[0].createdAt, talk.startedAt)
        XCTAssertEqual(library.sessions[0].projectId, project?.id)
        XCTAssertEqual(library.unsyncedTurnCount, 3)
        XCTAssertEqual(library.missing([talk]), [])
    }

    /// 下次打开直接存：还是原来那一段，不和别的混；存过的、存到一半的都只有一份。
    func testRecoveringKeepsEachTalkOnce() {
        var library = HistoryLibrary()
        let first = talk(3), second = UnsavedTalk(id: "t", kind: .faceToFace, startedAt: first.startedAt.addingTimeInterval(60),
                                                  turns: [HistoryTurnRecord(sourceLanguage: "fr", targetLanguage: "zh", sourceText: "Oui",
                                                                            translatedText: "是", completedAt: first.startedAt)])
        // 存到一半 App 又被关掉：前两句已经在存档里。
        for turn in first.turns.prefix(2) { library.record(turn, sessionId: first.id, kind: .solo, startedAt: first.startedAt) }
        XCTAssertTrue(library.recover([first, second]))
        XCTAssertEqual(library.sessions.count, 2)
        for talk in [first, second] {
            XCTAssertEqual(library.session(talk.id)?.turns, talk.turns)
            XCTAssertEqual(library.session(talk.id)?.createdAt, talk.startedAt)
            XCTAssertEqual(library.session(talk.id)?.kind, talk.kind)
        }
        XCTAssertEqual(library.unsyncedTurnCount, 4)
        let once = library
        XCTAssertFalse(library.recover([first, second]))
        XCTAssertEqual(library, once)
    }

    /// 存档写成了、留底还没收掉 App 就关了：下次打开不多一份。
    func testClosingBetweenTheTwoWritesLosesNothing() {
        let file = HistoryFile(url: url)
        // 每造一份，里面待推的操作编号都是新的，要和存进去的那一份比。
        let archived = self.library(3)
        file.save(unsaved: [talk(3)])
        file.save(archived) { XCTFail("写不进去") }
        file.flush()
        let next = HistoryFile(url: url)
        guard case .library(var library) = next.load() else { return XCTFail("读不出来") }
        XCTAssertFalse(library.recover(next.loadUnsaved() ?? []))
        XCTAssertEqual(library, archived)
    }

    /// 那几句原来定好的项目已经删了：照样存，不在项目里。
    func testRecoveringWithoutTheProject() {
        var library = HistoryLibrary(), talk = self.talk(1)
        talk.projectId = "gone"
        XCTAssertTrue(library.recover([talk]))
        XCTAssertEqual(library.sessions.map(\.projectId), [nil])
    }
}

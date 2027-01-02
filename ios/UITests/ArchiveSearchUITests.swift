import XCTest

/// 存档搜索在后台搜（2027-01-02）。`-LTSearchStall 12`：每次搜之前先等 12 秒，看没搜完的时候画面上是什么。
final class ArchiveSearchUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.textFields["archive.search.field"] }
    private var count: XCUIElement { app.descendants(matching: .any)["archive.search.count"] }
    private var empty: XCUIElement { app.descendants(matching: .any)["archive.search.empty"] }
    /// 没输入时那个月历下面的一条，搜「港口」搜不到它。
    private var month: XCUIElement { app.buttons["供应商报价沟通"] }

    private func wait(_ name: String, _ seconds: TimeInterval = 40, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTFail("等不到：\(name)")
    }

    private func found(_ number: Int) -> Bool { count.exists && count.label == "找到 \(number) 条记录" }

    private func erase(_ letters: Int) {
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: letters))
    }

    private func open() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-LTSearchStall", "12", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let search = app.buttons["archive.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        XCTAssertTrue(month.waitForExistence(timeout: 20))
        field.tap()
    }

    /// 打第一个字、还没搜完：月历还在，不空一下，也不说「没有找到」。搜完了真没有才说，写的是搜的那个词。
    func testTheMonthStaysUntilTheSearchIsDone() {
        open()
        field.typeText("没有这个词")
        XCTAssertTrue(month.exists, "没搜完：月历还在")
        XCTAssertFalse(empty.exists, "没搜完：不说没有找到")
        wait("搜完说没有找到") { empty.exists }
        XCTAssertEqual(empty.label, "没有找到与「没有这个词」相关的记录")
        XCTAssertFalse(month.exists)
    }

    /// 有了结果再打字：没搜完先留着上一次的。清空马上回到月历，晚到的结果不冒出来。
    func testClearingGoesBackAtOnce() {
        open()
        field.typeText("港口")
        wait("搜到两条") { found(2) }
        field.typeText("提")
        XCTAssertTrue(found(2), "没搜完：留着上一次的")
        erase(3)
        wait("清空马上回到月历", 3) { month.exists && !count.exists }
        Thread.sleep(forTimeInterval: 15)
        XCTAssertTrue(month.exists, "晚到的结果没冒出来")
        XCTAssertFalse(count.exists, "晚到的结果没冒出来")
    }

    /// 在「历史」里刚删、还能撤销的一条：搜索页的月历和搜索结果里都不该有。撤销以后又搜得到。
    func testARecordWaitingToBeDeletedIsNotFound() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-LTUndoSeconds", "240", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let list = app.buttons["archive.list"]
        XCTAssertTrue(list.waitForExistence(timeout: 30))
        list.tap()
        let row = app.buttons.matching(identifier: "history.row").matching(NSPredicate(format: "label == %@", "港口提货")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.swipeLeft()
        XCTAssertTrue(app.buttons["删除会话"].waitForExistence(timeout: 20))
        app.buttons["删除会话"].tap()
        let undo = app.buttons["history.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 20))
        wait("列表里没有了", 10) { !row.exists }

        app.buttons["archive.search"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        XCTAssertTrue(month.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["港口提货"].exists, "还在等着删：搜索页的月历里没有")
        field.tap()
        field.typeText("港口")
        wait("只搜到另外一条", 20) { found(1) }
        XCTAssertFalse(app.buttons["港口提货"].exists, "还在等着删：搜不到")
        XCTAssertTrue(app.buttons["港口到货时间确认"].exists)

        app.buttons["archive.search.close"].tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 20), "看一眼搜索不算放弃撤销")
        wait("撤销能点") { undo.isHittable }
        undo.tap()
        wait("撤销后列表里马上回来", 10) { row.exists }
        app.buttons["archive.search"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("港口")
        wait("撤销后又搜得到两条", 20) { found(2) }
        XCTAssertTrue(app.buttons["港口提货"].exists)
    }

    /// 从结果点进一条、删掉它，回来时它就不在了，不等重新搜完。
    func testADeletedRecordIsGoneAtOnce() {
        open()
        field.typeText("港口")
        wait("搜到两条") { found(2) }
        app.buttons["港口提货"].tap()
        let more = app.buttons["archive.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 20))
        wait("详情能点") { more.isHittable }
        more.tap()
        XCTAssertTrue(app.buttons["删除会话"].waitForExistence(timeout: 20))
        app.buttons["删除会话"].tap()
        XCTAssertTrue(app.staticTexts["删除“港口提货”？"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["删除会话"].firstMatch.tap()
        wait("删掉后回到搜索页", 5) { found(1) }
        XCTAssertFalse(app.buttons["港口提货"].exists, "删掉的那条不在")
        XCTAssertTrue(app.buttons["港口到货时间确认"].exists)
        Thread.sleep(forTimeInterval: 15)
        XCTAssertTrue(found(1), "重新搜完还是一条")
        XCTAssertFalse(app.buttons["港口提货"].exists)
    }
}

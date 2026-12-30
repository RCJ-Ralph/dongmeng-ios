import XCTest

/// 从菜单点开的记录、项目，返回一次就回到打开的菜单（2026-12-29 Ralph：「最后还是回到主界面，而不是打开的菜单界面」）。
/// 2026-12-30 起，知道是哪种主屏的记录点了是接着翻，只有以前同步来的还进详情：这里用的都是那种（`-LTOldRecords`）。
/// 每一处返回键和从屏幕左边右滑各走一遍，每次都看菜单开着、那一行还在原处。
final class MenuBackTests: XCTestCase {
    private enum Way: String, CaseIterable { case key = "返回键", swipe = "右滑" }

    private func open(_ screen: String, _ args: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-LTOldRecords", "YES"] + args + ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(part(app, "menu.panel").waitForExistence(timeout: 30))
        settle()
        return app
    }

    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func settle() { Thread.sleep(forTimeInterval: 1.5) }

    private func shoot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func swipeBack(_ app: XCUIApplication, by share: CGFloat = 0.8, holds: Bool = false) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.55)).withOffset(CGVector(dx: 1, dy: 0))
        let to = from.withOffset(CGVector(dx: app.frame.width * share, dy: 0))
        if holds { from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.5) } else { from.press(forDuration: 0.05, thenDragTo: to) }
    }

    /// 点开 `row`，返回，看看是不是一次就回到菜单、那一行没挪地方。
    private func roundTrip(_ app: XCUIApplication, _ row: XCUIElement, page: String, way: Way, _ name: String) {
        XCTAssertTrue(row.isHittable, "\(name)：点得到")
        let place = row.frame, back = app.buttons[page]
        row.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 10), "\(name)：打开了")
        settle()
        XCTAssertEqual(back.frame.width, 44, accuracy: 1, "\(name)：返回键只有箭头")
        if way == .key { back.tap() } else { swipeBack(app) }
        XCTAssertTrue(back.waitForNonExistence(timeout: 10), "\(name)，\(way.rawValue)：关掉了")
        settle()
        for id in ["archive.month", "projects.close"] { XCTAssertFalse(part(app, id).exists, "\(name)，\(way.rawValue)：不经过 \(id)") }
        XCTAssertTrue(part(app, "menu.close").isHittable, "\(name)，\(way.rawValue)：菜单开着")
        XCTAssertTrue(row.isHittable, "\(name)，\(way.rawValue)：那一行还在")
        XCTAssertEqual(row.frame.minY, place.minY, accuracy: 1, "\(name)，\(way.rawValue)：滚到的地方不变")
        XCTAssertEqual(row.frame.minX, place.minX, accuracy: 1, "\(name)，\(way.rawValue)：没有错开")
    }

    /// 「最近使用」里的一条、展开的项目下面的一条。原来折着的项目展开以后，回来还展开着。
    func testRecordsGoBackToMenu() {
        let app = open("side-menu"), records = app.buttons.matching(identifier: "menu.recent")
        app.buttons["展开海防港 · 进口"].tap()
        settle()
        for name in ["法语", "港口提货"] {
            let row = records.matching(NSPredicate(format: "label == %@", name)).firstMatch
            for way in Way.allCases { roundTrip(app, row, page: "archive.record.back", way: way, name) }
            XCTAssertTrue(app.buttons["收起海防港 · 进口"].exists, "展开的还展开着")
        }
        shoot("menu-back-records")
    }

    /// 搜出来的一条：回来搜索词和结果都还在。
    func testSearchResultGoesBackToSearch() {
        let app = open("side-menu-search")
        let row = app.buttons.matching(identifier: "menu.recent").matching(NSPredicate(format: "label == '港口提货'")).firstMatch
        let field = app.textFields["menu.search.field"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let words = field.value as? String
        for way in Way.allCases {
            let place = row.frame, back = app.buttons["archive.record.back"]
            row.tap()
            XCTAssertTrue(back.waitForExistence(timeout: 10))
            settle()
            if way == .key { back.tap() } else { swipeBack(app) }
            XCTAssertTrue(back.waitForNonExistence(timeout: 10), way.rawValue)
            settle()
            XCTAssertTrue(field.exists && row.isHittable, "\(way.rawValue)：还在搜索")
            XCTAssertEqual(field.value as? String, words, "\(way.rawValue)：搜索词还在")
            XCTAssertEqual(row.frame.minY, place.minY, accuracy: 1, way.rawValue)
        }
        shoot("menu-back-search")
    }

    /// 项目：一次就回菜单。在项目里再点一条记录，先回项目，再回菜单。
    func testProjectGoesBackToMenu() {
        let app = open("side-menu"), row = app.buttons["menu.projectHeader"].firstMatch
        for way in Way.allCases { roundTrip(app, row, page: "project.back", way: way, "项目") }
        let project = app.buttons["project.back"], record = app.buttons["archive.record.back"]
        for way in Way.allCases {
            row.tap()
            XCTAssertTrue(project.waitForExistence(timeout: 10))
            settle()
            app.buttons.matching(identifier: "project.record").firstMatch.tap()
            XCTAssertTrue(record.waitForExistence(timeout: 10))
            settle()
            if way == .key { record.tap() } else { swipeBack(app) }
            XCTAssertTrue(record.waitForNonExistence(timeout: 10), way.rawValue)
            settle()
            XCTAssertTrue(project.isHittable, "\(way.rawValue)：先回项目")
            if way == .key { project.tap() } else { swipeBack(app) }
            XCTAssertTrue(project.waitForNonExistence(timeout: 10), way.rawValue)
            settle()
            XCTAssertFalse(part(app, "projects.close").exists, "\(way.rawValue)：不经过项目列表")
            XCTAssertTrue(part(app, "menu.close").isHittable, "\(way.rawValue)：再回菜单")
        }
    }

    /// 右滑到一半：整页跟着手指，底下是菜单；没到一半松手弹回去，还在这一页。
    func testHalfSwipeComesBack() {
        let app = open("side-menu"), back = app.buttons["archive.record.back"]
        app.buttons.matching(identifier: "menu.recent").firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        settle()
        let place = back.frame
        swipeBack(app, by: 0.3, holds: true)
        settle()
        XCTAssertTrue(back.isHittable, "没到一半，还在这一页")
        XCTAssertEqual(back.frame.minX, place.minX, accuracy: 1, "弹回原处")
        shoot("menu-back-half")
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 10))
    }

    /// 在这一页删掉它：直接回菜单，菜单里也没有了。
    func testDeletingGoesBackToMenu() {
        let app = open("side-menu")
        let row = app.buttons.matching(identifier: "menu.recent").matching(NSPredicate(format: "label == '法语'")).firstMatch
        row.tap()
        let back = app.buttons["archive.record.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        settle()
        app.buttons["archive.more"].tap()
        XCTAssertTrue(app.buttons["删除会话"].waitForExistence(timeout: 10))
        settle()
        app.buttons["删除会话"].tap()
        settle()
        app.buttons["删除会话"].firstMatch.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 10), "删掉就关")
        settle()
        XCTAssertFalse(part(app, "archive.month").exists, "不落到月历上")
        XCTAssertTrue(part(app, "menu.close").isHittable, "回到菜单")
        XCTAssertFalse(row.exists, "菜单里没有了")
    }

    /// 从单日、月历进去的照旧：返回键写着那天的日期，回到的就是那天。
    func testRecordsFromTheCalendarStillGoBackThere() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let month = part(app, "archive.month"), back = app.buttons["archive.record.back"]
        XCTAssertTrue(month.waitForExistence(timeout: 30))
        settle()
        for way in Way.allCases {
            app.buttons["港口提货"].tap()
            XCTAssertTrue(back.waitForExistence(timeout: 10))
            settle()
            XCTAssertGreaterThan(back.frame.width, 60, "写着日期")
            if way == .key { back.tap() } else { swipeBack(app) }
            XCTAssertTrue(back.waitForNonExistence(timeout: 10), way.rawValue)
            settle()
            XCTAssertEqual(month.label, "2026年12月", way.rawValue)
            XCTAssertTrue(app.buttons["archive.date.5"].isSelected, "\(way.rawValue)：选中那天")
        }
        app.buttons["archive.date.5"].tap()
        let event = app.buttons["archive.event.preview-port"]
        for way in Way.allCases {
            XCTAssertTrue(event.waitForExistence(timeout: 10))
            settle()
            event.tap()
            XCTAssertTrue(back.waitForExistence(timeout: 10))
            settle()
            if way == .key { back.tap() } else { swipeBack(app) }
            XCTAssertTrue(back.waitForNonExistence(timeout: 10), way.rawValue)
            settle()
            XCTAssertTrue(app.staticTexts["星期六 2026年12月5日"].exists, "\(way.rawValue)：回到那天")
        }
    }
}

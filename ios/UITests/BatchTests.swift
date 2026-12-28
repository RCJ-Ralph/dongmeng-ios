import XCTest

/// 2026-12-28 晚上 Ralph 真机反馈的几条。
final class BatchTests: XCTestCase {
    private func open(_ args: [String], english: Bool = false) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = args + (english ? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] : ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"])
        app.launch()
        return app
    }

    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func shoot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// 点底栏空白处展开：两边代码都不亮；点一边亮一边。
    func testStripOpensWithNoSideLit() {
        for screen in ["main", "main-f2f"] {
            let app = open(["-LTScreen", screen, "-LTPanelIdle", "120", "-LTSpeechLanguages", "all"])
            XCTAssertTrue(part(app, "f2f.targetCode").waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 2)
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 196, dy: 735)).tap()
            XCTAssertTrue(part(app, "dial.selectedLanguage").waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 1.5)
            let left = part(app, "dial.sourceCode"), right = part(app, "dial.targetCode")
            shoot("side-\(screen)-none")
            XCTAssertFalse(left.isSelected || right.isSelected, "\(screen)：没点哪一边就都不亮")
            left.tap()
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(left.isSelected && !right.isSelected, "\(screen)：点左边亮左边")
            app.terminate()
        }
    }

    /// 没点哪一边就转：改的是右边，右边亮起来，左边不变。
    func testTurningPicksTheRightSide() {
        let app = open(["-LTScreen", "main", "-LTPanelIdle", "120", "-LTSpeechLanguages", "all"])
        XCTAssertTrue(part(app, "f2f.targetCode").waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 196, dy: 735)).tap()
        let name = part(app, "dial.selectedLanguage")
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        let left = part(app, "dial.sourceCode"), right = part(app, "dial.targetCode")
        let was = (left: left.label, right: right.label), from = app.coordinate(withNormalizedOffset: .zero)
        func spot(_ degrees: CGFloat) -> XCUICoordinate {
            let radians = degrees * .pi / 180
            return from.withOffset(CGVector(dx: 196.5 + 266 * sin(radians), dy: 822 - 266 * cos(radians)))
        }
        spot(18).press(forDuration: 0.1, thenDragTo: spot(-18))
        Thread.sleep(forTimeInterval: 2)
        shoot("side-turned")
        XCTAssertTrue(right.isSelected && !left.isSelected)
        XCTAssertNotEqual(right.label, was.right)
        XCTAssertEqual(left.label, was.left)
    }

    /// 快到半夜的记录：时间块不掉出卡片，不压住「翻译记录」。
    func testLateRecordStaysInItsCard() {
        for time in ["23:59", "14:50"] {
            let app = open(["-LTScreen", "archive-record", "-LTRecordAt", time])
            let block = part(app, "record.event"), next = app.staticTexts["翻译记录"].firstMatch
            XCTAssertTrue(block.waitForExistence(timeout: 30))
            XCTAssertTrue(next.waitForExistence(timeout: 10))
            shoot("record-\(time.prefix(2))")
            XCTAssertLessThan(block.frame.maxY, next.frame.minY, time)
            app.terminate()
        }
    }

    /// 「自定义」整页打开，不是弹窗：✕ 在安全区下面，点它回设置；添加翻译卡还是从小窗长上来。
    func testCustomOpensFullScreen() {
        let app = open(["-skipLogin", "-LTCards", "4", "-LTPanelIdle", "120", "-LTSpeechLanguages", "all"])
        let menu = part(app, "solo.menu")
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        menu.tap()
        for id in ["menu.account", "settings.custom"] {
            let row = part(app, id)
            XCTAssertTrue(row.waitForExistence(timeout: 10), id)
            Thread.sleep(forTimeInterval: 1.2)
            row.tap()
        }
        let small = part(app, "custom.add")
        XCTAssertTrue(small.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        shoot("custom-page")
        let frames = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'custom.card.'"))
        XCTAssertGreaterThan(frames.count, 0)
        small.tap()
        let save = part(app, "custom.save")
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        shoot("custom-window")
        part(app, "custom.cancel").tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        shoot("custom-back")
    }

    /// 历史列表、月历下面的记录条、长按和左滑。只拍图，人来看；行为在 InteractionTests 里查。
    func testArchivePictures() {
        for screen in ["history", "archive-list", "archive-year", "archive-search"] {
            let app = open(["-LTScreen", screen, "-LTRich", "YES"])
            Thread.sleep(forTimeInterval: 5)
            shoot("list-\(screen)")
            if screen == "archive-list" {
                let row = app.buttons.matching(identifier: "history.row").element(boundBy: 1)
                XCTAssertTrue(row.waitForExistence(timeout: 10))
                row.swipeLeft()
                Thread.sleep(forTimeInterval: 1)
                shoot("list-swiped")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
                Thread.sleep(forTimeInterval: 1)
                row.press(forDuration: 1.2)
                Thread.sleep(forTimeInterval: 1.5)
                shoot("list-held")
            }
            app.terminate()
        }
    }

    /// 单向和面对面来回切两遍，录像看商标键长出来、胶囊化开。
    func testSwitchForVideo() {
        let app = open(["-skipLogin", "-LTCards", "8", "-LTPanelIdle", "2", "-LTSpeechLanguages", "all"], english: true)
        let face = part(app, "dial.mode.facetoface"), solo = part(app, "f2f.mode.broadcast")
        XCTAssertTrue(face.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 6)
        for _ in 0..<2 {
            face.tap()
            Thread.sleep(forTimeInterval: 4)
            XCTAssertTrue(app.buttons["f2f.more"].exists)
            solo.tap()
            Thread.sleep(forTimeInterval: 4)
        }
    }
}

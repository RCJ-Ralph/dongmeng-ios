import XCTest

/// 商标键：快快点一下总要展开，手机正忙也一样。
final class KeyTapUITests: XCTestCase {
    private func tapped(_ extra: [String], times: Int) {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-7", "-LTKeyIdle", "60", "-LTPanelIdle", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        let more = app.buttons["f2f.more"], menu = app.buttons["f2f.key.menu"]
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        for turn in 1...times {
            more.tap()
            XCTAssertTrue(menu.waitForExistence(timeout: 5), "第 \(turn) 次点开")
            Thread.sleep(forTimeInterval: 1)
            more.tap()
            XCTAssertTrue(menu.waitForNonExistence(timeout: 5), "第 \(turn) 次收起")
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// 按下后 App 卡 0.6 秒才处理到松手，仍算点一下。
    func testTapCountsWhenThePhoneIsBusy() { tapped(["-LTKeyStall", "0.6"], times: 3) }

    /// 转盘展开着，点一下标志键：转盘收起，小键同时展开，不用再点一次。
    func testOneTapFromTheDial() {
        for extra in [[], ["-LTKeyStall", "0.6"]] {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", "main-f2f", "-LTKeyIdle", "60", "-LTPanelIdle", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
            app.launch()
            XCTAssertTrue(app.buttons["f2f.more"].waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 1.5)
            for turn in 1...3 {
                app.buttons["f2f.near.language"].tap()
                XCTAssertTrue(app.descendants(matching: .any)["dial.selectedLanguage"].waitForExistence(timeout: 5), "第 \(turn) 次展开转盘")
                Thread.sleep(forTimeInterval: 1.2)
                app.buttons["f2f.more"].tap()
                XCTAssertTrue(app.buttons["f2f.key.menu"].waitForExistence(timeout: 5), "第 \(turn) 次，点一下就展开")
                Thread.sleep(forTimeInterval: 1)
                XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "转盘收起了")
                app.buttons["f2f.more"].tap()
                XCTAssertTrue(app.buttons["f2f.key.menu"].waitForNonExistence(timeout: 5))
                Thread.sleep(forTimeInterval: 0.8)
            }
            app.terminate()
        }
    }

    /// 开在面对面，转盘展开着。`isDuo`：先换到短频快。
    private func openTheDial(isDuo: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main-f2f", "-LTKeyIdle", "60", "-LTPanelIdle", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let more = app.buttons["f2f.more"], change = app.buttons["f2f.key.switch"]
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        if isDuo {
            more.tap()
            XCTAssertTrue(change.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1)
            change.tap()
            XCTAssertTrue(change.waitForNonExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1.5)
        }
        app.buttons["f2f.near.language"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["dial.selectedLanguage"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.2)
        return app
    }

    /// 转盘开着时轻点标志键：转盘收起、小键展开；不进专注，也不开始录音。讨论、短频快都一样。
    func testTappingFromTheDialOnlyOpensTheKeys() {
        for isDuo in [false, true] {
            let app = openTheDial(isDuo: isDuo), name = isDuo ? "短频快" : "讨论"
            let record = app.buttons[isDuo ? "f2f.key.record" : "f2f.record"]
            app.buttons["f2f.more"].tap()
            XCTAssertTrue(app.buttons["f2f.key.switch"].waitForExistence(timeout: 5), "\(name)：小键展开")
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "\(name)：转盘收起了")
            XCTAssertTrue(app.buttons["f2f.key.switch"].isHittable, "\(name)：展开着，没有又收回去")
            XCTAssertTrue(app.buttons["f2f.mode.broadcast"].isHittable, "\(name)：没进专注，底栏还在")
            XCTAssertEqual(record.label, "开始录音", "\(name)：没有自己录起来")
            app.terminate()
        }
    }

    /// 转盘开着时按住标志键、手指只挪一点点：没去碰哪个键，讨论里不进专注，短频快里不开始录音。
    func testHoldingFromTheDialPicksNothing() {
        for isDuo in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", "main-f2f", "-LTKeyIdle", "60", "-LTPanelIdle", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let more = app.buttons["f2f.more"], change = app.buttons["f2f.key.switch"], record = app.buttons["f2f.key.record"]
            XCTAssertTrue(more.waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 1.5)
            if isDuo {
                more.tap()
                XCTAssertTrue(change.waitForExistence(timeout: 5))
                Thread.sleep(forTimeInterval: 1)
                change.tap()
                XCTAssertTrue(change.waitForNonExistence(timeout: 5))
                Thread.sleep(forTimeInterval: 1.5)
            }
            app.buttons["f2f.near.language"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["dial.selectedLanguage"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1.2)
            let finger = more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            finger.press(forDuration: 0.7, thenDragTo: finger.withOffset(CGVector(dx: 2, dy: 1)))
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "转盘收起了")
            // 按住是全部展开，松手留着给人点。
            XCTAssertTrue(app.buttons["f2f.key.menu"].exists)
            if isDuo {
                XCTAssertTrue(record.exists)
                XCTAssertEqual(record.label, "开始录音", "没去碰它，不能自己录起来")
            } else {
                XCTAssertTrue(change.isHittable, "还是讨论，没换用法")
                XCTAssertTrue(app.buttons["f2f.record"].isHittable, "没进专注，底栏还在")
            }
            app.terminate()
        }
    }

    /// 按下后 App 卡 2 秒，滑到菜单键、松手都在这中间：照样打开菜单。
    func testSlideCountsWhenThePhoneIsBusy() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main-f2f", "-LTKeyIdle", "60", "-LTPanelIdle", "120", "-LTKeyStall", "2", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let more = app.buttons["f2f.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        let start = more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.5, thenDragTo: start.withOffset(CGVector(dx: -56, dy: 0)), withVelocity: 200, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.descendants(matching: .any)["menu.panel"].waitForExistence(timeout: 8), "滑到菜单键松手就开")
    }

    func testTapOpensAndCloses() { tapped([], times: 5) }

    /// 真按住 0.7 秒再松手：全部展开，留着给人点；没碰到哪个就什么都没选。
    func testHoldingKeepsTheKeysOpen() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-7", "-LTKeyIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let more = app.buttons["f2f.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        more.press(forDuration: 0.7)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(app.buttons["f2f.key.menu"].isHittable)
        XCTAssertTrue(app.buttons["f2f.key.switch"].isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["menu.panel"].exists)
        XCTAssertTrue(app.buttons["f2f.record"].isHittable, "没进专注，底栏还在")
    }
}

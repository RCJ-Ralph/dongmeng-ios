import XCTest

/// 商标键：快快点一下总要展开，手机正忙也一样。
final class KeyTapUITests: XCTestCase {
    private func tapped(_ extra: [String], times: Int) {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-7", "-LTKeyIdle", "60", "-LTPanelIdle", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        let more = app.buttons["f2f.more"], zoom = app.buttons["f2f.key.zoom"]
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        for turn in 1...times {
            more.tap()
            XCTAssertTrue(zoom.waitForExistence(timeout: 5), "第 \(turn) 次点开")
            Thread.sleep(forTimeInterval: 1)
            more.tap()
            XCTAssertTrue(zoom.waitForNonExistence(timeout: 5), "第 \(turn) 次收起")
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
                XCTAssertTrue(app.buttons["f2f.key.zoom"].waitForExistence(timeout: 5), "第 \(turn) 次，点一下就展开")
                Thread.sleep(forTimeInterval: 1)
                XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "转盘收起了")
                app.buttons["f2f.more"].tap()
                XCTAssertTrue(app.buttons["f2f.key.zoom"].waitForNonExistence(timeout: 5))
                Thread.sleep(forTimeInterval: 0.8)
            }
            app.terminate()
        }
    }

    func testTapOpensAndCloses() { tapped([], times: 5) }

    /// 真按住 0.7 秒再松手：长出来又收回去，不会留在展开的样子。
    func testHoldingDoesNotCountAsATap() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-7", "-LTKeyIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let more = app.buttons["f2f.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        more.press(forDuration: 0.7)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(app.buttons["f2f.key.zoom"].exists)
        XCTAssertFalse(app.buttons["f2f.key.menu"].exists)
    }
}

import XCTest

/// 没网时打开的几页：去把网打开再回来，自己取好，不用退出去再进（2027-01-02）。
/// 假服务器 `-LTAccount away`：离开过 App 以前，账户那几个接口都当作没网。
final class ComeBackUITests: XCTestCase {
    private var app: XCUIApplication!

    private func part(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func wait(_ name: String, _ seconds: TimeInterval = 20, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTFail("等不到：\(name)")
    }

    /// 打开设置里的一行。
    private func open(_ row: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTOwned", "free",
                               "-LTAccount", "away", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let menu = app.buttons["solo.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 40))
        wait("主屏能点") { menu.isHittable }
        menu.tap()
        XCTAssertTrue(part("menu.account").waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1.5)
        part("menu.account").tap()
        XCTAssertTrue(part(row).waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1.5)
        part(row).tap()
    }

    /// 按回主页，过一会儿再回来。
    private func leaveAndReturn() {
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended, "没离开：\(app.state.rawValue)")
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
    }

    private var email: XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'tester@example.com'")).firstMatch }

    func testProfileFillsInAfterComingBack() {
        open("settings.profile")
        XCTAssertTrue(app.navigationBars["个人资料"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(email.exists, "没网时取不到")
        leaveAndReturn()
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回来以后自己取好")
    }

    func testStatsFillInAfterComingBack() {
        open("settings.usage")
        XCTAssertTrue(part("usage.failed").waitForExistence(timeout: 20), "没网时取不到")
        part("usage.details").tap()
        let headline = part("stats.headline")
        XCTAssertTrue(headline.waitForExistence(timeout: 15))
        wait("统计页取不到") { headline.label.contains("—") }
        leaveAndReturn()
        wait("统计页回来以后自己取好") { headline.label.contains("Credits") }
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(part("usage.details").waitForExistence(timeout: 10))
        wait("用量页也取好了") { !self.part("usage.failed").exists }
    }
}

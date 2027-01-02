import XCTest

/// 删掉一条记录，网很慢、还没推上去就退出登录：退出时要把这次删除送到云端，不然再登录它又回来了。
/// 连的是假服务器，删除、同步、退出登录走的都是真的；云端收到几条删除看 debug.history。
final class LeaveUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func part(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var pushed: String { part("debug.history").exists ? part("debug.history").label : "没有" }

    private func wait(_ name: String, _ seconds: TimeInterval = 30, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTFail("等不到：\(name)；云端：\(pushed)")
    }

    func testSigningOutStillDeletesFromTheCloud() {
        app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTHistory", "stuck", "-LTLeavesAudio", "YES", "-LTStartMode", "solo",
                               "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let menu = app.buttons["solo.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 40), "进主屏")
        wait("主屏能点", 40) { menu.isHittable }
        menu.tap()
        let row = app.buttons.matching(identifier: "menu.recent").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "菜单里有一条")
        wait("菜单开好") { row.isHittable && self.part("menu.account").isHittable }
        XCTAssertEqual(pushed, "推0 删掉0", "这一条早就同步过")
        // 刚打开的 App 头一次碰会卡一下，按久一点，和 InteractionTests 一样。
        row.press(forDuration: 3)
        XCTAssertTrue(app.buttons["删除会话"].waitForExistence(timeout: 20), "长按弹出菜单")
        app.buttons["删除会话"].tap()
        XCTAssertTrue(app.staticTexts["删除会话？"].waitForExistence(timeout: 10), "再问一次")
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["删除会话"].firstMatch.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 10), "从菜单里消失")
        // 平常那次推送已经发出去，卡在路上。
        wait("平常那次推送发出去了") { self.pushed == "推1 删掉0" }

        let account = part("menu.account")
        wait("气泡收走") { !self.app.staticTexts["删除会话？"].exists && account.isHittable }
        account.tap()
        let leave = part("settings.logout")
        XCTAssertTrue(leave.waitForExistence(timeout: 10))
        for _ in 0..<3 where !leave.isHittable { app.swipeUp() }
        Thread.sleep(forTimeInterval: 1.2)
        leave.tap()
        let alert = app.alerts["确认退出登录"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        alert.buttons["退出登录"].tap()
        XCTAssertTrue(app.buttons["通过邮箱继续"].waitForExistence(timeout: 20), "回到登录页")
        wait("云端收到这次删除", 20) { self.pushed == "推2 删掉1" }
    }
}

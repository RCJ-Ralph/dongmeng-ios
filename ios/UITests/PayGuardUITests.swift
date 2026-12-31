import XCTest

/// 跟花钱有关的两处（2026-12-30 Jason：按合理的做）：方案查不到时不当成免费版、不让买；删除账户前说清楚 Apple 订阅还会扣钱。
/// 连的是假服务器：`-LTOwned pro` 早就买过，`lost` 查不到方案。
final class PayGuardUITests: XCTestCase {
    private var app: XCUIApplication!

    private func part(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func wait(_ name: String, _ seconds: TimeInterval = 30, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTFail("等不到：\(name)")
    }

    private func says(_ text: String) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
    }

    /// 打开设置里的一行。
    private func open(_ row: String, owned: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTOwned", owned,
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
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

    func testUnknownPlanIsNotFreeAndCannotBuy() {
        open("settings.subscription", owned: "lost")
        let buy = app.buttons["选择 Pro"]
        XCTAssertTrue(buy.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 2)
        buy.tap()
        wait("说明没有购买") { app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS '这次没有购买'")).firstMatch.exists }
        app.alerts.buttons["好"].tap()
        XCTAssertTrue(buy.waitForExistence(timeout: 5), "没有买成")
        XCTAssertFalse(app.buttons["当前方案"].exists)
        part("plan.card.pro").swipeRight()
        let check = app.buttons["重新查询当前方案"]
        XCTAssertTrue(check.waitForExistence(timeout: 10), "免费版那张不说是当前方案")
        XCTAssertFalse(app.staticTexts["当前方案"].exists, "卡上也不写")
        check.tap()
        wait("说明查不到") { app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS '暂时查不到你的当前方案'")).firstMatch.exists }
    }

    func testOwnedPlanIsShown() {
        open("settings.subscription", owned: "pro")
        XCTAssertTrue(app.buttons["当前方案"].waitForExistence(timeout: 20), "买过的写着当前方案")
        XCTAssertFalse(app.buttons["选择 Pro"].exists)
    }

    func testDeletingMentionsTheSubscription() {
        open("settings.profile", owned: "pro")
        XCTAssertTrue(part("account.subscription").waitForExistence(timeout: 20), "给一条路去取消")
        XCTAssertTrue(says("Apple 会继续扣款，请先取消订阅"))
        let delete = part("account.delete")
        wait("能点删除") { delete.exists && delete.isEnabled }
        delete.tap()
        XCTAssertTrue(app.alerts["确认删除账户"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS '会继续扣款'")).firstMatch.exists)
        app.alerts.buttons["取消"].tap()
    }

    func testDeletingWithUnknownPlanStillMentionsIt() {
        open("settings.profile", owned: "lost")
        XCTAssertTrue(part("account.subscription").waitForExistence(timeout: 20))
        XCTAssertTrue(says("如果你订阅过，请先取消"))
    }

    func testFreeAccountIsNotBothered() {
        open("settings.profile", owned: "free")
        let delete = part("account.delete")
        wait("能点删除") { delete.exists && delete.isEnabled }
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(part("account.subscription").exists)
        XCTAssertFalse(says("Apple"))
        XCTAssertTrue(says("无法恢复"))
    }
}

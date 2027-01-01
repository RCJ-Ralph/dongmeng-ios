import XCTest

/// 用量那几页开着的时候过了零点、换了时区（2027-01-02）。
/// 从基里巴斯（+14）飞到帕果帕果（−11），差 25 小时，不管几点跑，日子一定变；过零点走的是同一条路。
/// 假服务器 `-LTAccount days`：每天用 10 分钟，都是中文翻英语。
final class ZoneUITests: XCTestCase {
    private var app: XCUIApplication!
    private let from = TimeZone(identifier: "Pacific/Kiritimati")!
    private let to = TimeZone(identifier: "Pacific/Pago_Pago")!

    private func part(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func wait(_ name: String, _ seconds: TimeInterval = 20, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTFail("等不到：\(name)")
    }

    /// 那个时区里，今天往前 `back` 天是几月几日。
    private func day(in zone: TimeZone, back: Int = 0) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let date = calendar.date(byAdding: .day, value: -back, to: Date())!
        return "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日"
    }

    private func openUsage() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTOwned", "free",
                               "-LTAccount", "days", "-LTZone", from.identifier, "-LTZoneThen", to.identifier,
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let menu = app.buttons["solo.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 40))
        wait("主屏能点") { menu.isHittable }
        menu.tap()
        XCTAssertTrue(part("menu.account").waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1.5)
        part("menu.account").tap()
        XCTAssertTrue(part("settings.usage").waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1.5)
        part("settings.usage").tap()
        XCTAssertTrue(part("usage.details").waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1.5)
    }

    private func openStats(byDay: Bool) {
        part("usage.details").tap()
        XCTAssertTrue(part("stats.headline").waitForExistence(timeout: 15))
        wait("统计取到了") { part("stats.headline").label.contains("Credits") }
        if byDay { part("stats.mode.day").tap() }
        Thread.sleep(forTimeInterval: 1)
    }

    /// 点「中文 → 英语」进详情。
    private func openPair() {
        let row = part("stats.lang.zh-en")
        for _ in 0..<4 where !(row.exists && row.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(row.exists, "没有这一行")
        row.tap()
        XCTAssertTrue(app.navigationBars.element.waitForExistence(timeout: 10))
        let title = part("stats.navTitle")
        wait("进了详情") { !(title.exists && title.isHittable) && part("stats.headline").exists }
        Thread.sleep(forTimeInterval: 1.5)
    }

    private func land() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("com.livetrans.test.zone" as CFString), nil, nil, true)
        Thread.sleep(forTimeInterval: 1)
    }

    /// 按回主页，过一会儿再回来。
    private func leaveAndReturn() {
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended, "没离开：\(app.state.rawValue)")
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        Thread.sleep(forTimeInterval: 2)
    }

    /// 详情页最上面那行，后一页的在最后。
    private var headline: String {
        app.descendants(matching: .any).matching(identifier: "stats.headline").allElementsBoundByIndex.last { $0.isHittable }?.label ?? ""
    }

    func testStatsPageMovesToTheNewToday() {
        openUsage()
        openStats(byDay: true)
        XCTAssertEqual(part("stats.navTitle").label, "今天，" + day(in: from))
        land()
        wait("统计页换到新的今天，现在写的是「\(part("stats.navTitle").label)」") {
            part("stats.navTitle").label == "今天，" + day(in: to)
        }
        wait("按新的日子重新取到了") { part("stats.headline").label.contains("Credits") }
    }

    func testStatsOpenedAfterwardsStartFromTheNewToday() {
        openUsage()
        land()
        openStats(byDay: true)
        XCTAssertEqual(part("stats.navTitle").label, "今天，" + day(in: to), "用量页一直开着，换了日子再点进统计")
    }

    func testAPickedDayStaysThatDay() {
        openUsage()
        openStats(byDay: true)
        for _ in 0..<5 {
            app.buttons["前一天"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 0.8)
        }
        let picked = day(in: from, back: 5)
        XCTAssertTrue(part("stats.navTitle").label.contains(picked), part("stats.navTitle").label)
        openPair()
        XCTAssertTrue(headline.contains(picked), headline)
        land()
        leaveAndReturn()
        wait("取到了") { headline.contains("Credits") }
        XCTAssertTrue(headline.contains(picked), "在看 \(picked)，换了时区变成「\(headline)」")
    }

    func testThisWeekStaysThisWeek() {
        openUsage()
        openStats(byDay: false)
        openPair()
        XCTAssertTrue(headline.contains("本周"), headline)
        land()
        leaveAndReturn()
        wait("取到了") { headline.contains("Credits") }
        XCTAssertTrue(headline.contains("本周"), "在看本周，换了时区变成「\(headline)」")
    }
}

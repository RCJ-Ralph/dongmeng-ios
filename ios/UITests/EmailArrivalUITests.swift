import XCTest

/// 用邮箱登录成功以后：表单让开，橙点落到话筒，主页接上（2026-12-29 Ralph：「接上」）。
/// 连的是假服务器，走的是真的登录；放到哪了看 debug.arrive，不是只看结果。
final class EmailArrivalUITests: XCTestCase {
    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func wait(_ name: String, _ seconds: TimeInterval = 30, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTFail("等不到：\(name)")
    }

    private func trace(_ app: XCUIApplication) -> String { part(app, "debug.arrive").value as? String ?? "" }

    /// 登录过期 → 重新登录 → 登录页。
    private func loginPage(_ args: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60",
                               "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + args
        app.launch()
        let action = app.buttons["capsule.notice.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 40))
        wait("胶囊能点") { action.isHittable }
        Thread.sleep(forTimeInterval: 1)
        action.tap()
        let email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回到登录页")
        wait("登录页能点") { email.isHittable }
        return app
    }

    /// 从登录页进邮箱页，填好，按键盘上的「前往」。
    private func signIn(_ args: [String] = []) -> XCUIApplication {
        let app = loginPage(args)
        app.buttons["通过邮箱继续"].tap()
        let name = app.textFields.firstMatch, password = app.secureTextFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("tester")
        password.tap()
        password.typeText("not-a-real-one\n")
        return app
    }

    /// 系统可能问要不要存密码。
    private func dismissSave(_ app: XCUIApplication) {
        for place in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            for title in ["以后", "Not Now"] where place.buttons[title].exists { place.buttons[title].tap() }
        }
    }

    private func checkHome(_ app: XCUIApplication) {
        dismissSave(app)
        let mic = app.buttons["solo.mic"], menu = app.buttons["solo.menu"]
        XCTAssertTrue(mic.waitForExistence(timeout: 40), "到主页")
        wait("话筒和菜单键能点") { mic.isHittable && menu.isHittable }
        XCTAssertFalse(app.buttons["通过邮箱继续"].exists, "登录页不在了")
        XCTAssertFalse(app.secureTextFields.firstMatch.exists, "表单不在了")
        XCTAssertEqual(app.keyboards.count, 0, "键盘收起来了")
    }

    private func order(_ text: String) -> [String] {
        text.split(separator: " ").map { String($0.prefix { !$0.isASCII }) }
    }

    /// 从头放到尾：弹出、收成一点、主页垫上、落下，一步不少；到主页话筒能点，菜单打得开。
    func testLandsOnTheMicrophone() {
        let app = signIn()
        checkHome(app)
        wait("放完") { self.trace(app).contains("完") }
        print("ARRIVE \(trace(app))")
        XCTAssertEqual(order(trace(app)), ["弹出", "成一点", "主页", "落下", "完"])
        app.buttons["solo.menu"].tap()
        XCTAssertTrue(part(app, "menu.panel").waitForExistence(timeout: 10), "菜单打得开")
        part(app, "menu.close").tap()
        XCTAssertTrue(part(app, "menu.panel").waitForNonExistence(timeout: 10))
        let mic = app.buttons["solo.mic"], label = mic.label, value = mic.value as? String
        wait("话筒能点") { mic.isHittable }
        mic.tap()
        wait("话筒有反应") {
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            return mic.label != label || mic.value as? String != value || springboard.alerts.count > 0 || self.part(app, "capsule.notice.text").exists
        }
    }

    /// 放到一半点一下：快进到主页。没出来之前，底下的键点不到。
    func testTapSkips() {
        let app = signIn(["-LTArriveSlow", "20"])
        wait("开始放") { self.trace(app).contains("弹出") }
        dismissSave(app)
        let mic = app.buttons["solo.mic"]
        XCTAssertFalse(mic.exists, "主页还没出来，话筒读不到")
        // 正点在话筒的位置上。
        app.coordinate(withNormalizedOffset: CGVector(dx: 343.5 / 393, dy: 798.9 / 852)).tap()
        wait("快进", 10) { self.trace(app).contains("快进") }
        wait("落下", 40) { self.trace(app).contains("落下") }
        print("ARRIVE \(trace(app))")
        let steps = order(trace(app))
        XCTAssertLessThan(steps.firstIndex(of: "快进") ?? 99, steps.firstIndex(of: "落下") ?? -1, "点的时候还在放")
        checkHome(app)
        XCTAssertEqual(mic.label, "开始翻译", "那一下没有点到话筒")
        XCTAssertFalse(app.buttons["停止翻译"].exists)
    }

    /// 放到一半回桌面，再打开：就在主页，不卡住，也不接着放。
    func testBackgroundStopsAtHome() {
        let app = signIn(["-LTArriveSlow", "30"])
        wait("开始放") { self.trace(app).contains("弹出") }
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        checkHome(app)
        print("ARRIVE \(trace(app))")
        XCTAssertTrue(trace(app).contains("停下"))
        XCTAssertTrue(trace(app).contains("完"))
    }

    /// 密码不对：不放动画，留在表单上说原因，还能再点。
    func testFailureStaysOnTheForm() {
        let app = signIn(["-LTLogin", "fail"])
        XCTAssertTrue(app.staticTexts["账户或密码不对"].waitForExistence(timeout: 20))
        XCTAssertEqual(trace(app), "", "没放动画")
        let key = app.buttons["登录"]
        XCTAssertTrue(key.exists)
        XCTAssertTrue(key.isEnabled, "还能再点")
        XCTAssertEqual(key.value as? String ?? "", "")
        XCTAssertFalse(app.buttons["solo.mic"].exists)
    }

    /// 点返回：键盘马上开始落，和这一页淡出一起走，不等它淡完（2026-12-30 Jason：「键盘会延迟落下」）。
    /// 量的是键盘开始落的那一刻，看 debug.keyboard；两格各来一次。
    func testKeyboardDropsAsThePageLeaves() {
        let app = loginPage(["-LTKeyboardLog", "YES"])
        continueAfterFailure = true
        for box in ["邮箱", "密码"] {
            app.buttons["通过邮箱继续"].tap()
            let name = app.textFields.firstMatch
            XCTAssertTrue(name.waitForExistence(timeout: 10))
            wait("\(box)：键盘弹出来") { app.keyboards.firstMatch.exists }
            if box == "密码" { app.secureTextFields.firstMatch.tap() }
            Thread.sleep(forTimeInterval: 1.5)
            app.buttons["返回"].firstMatch.tap()
            XCTAssertTrue(name.waitForNonExistence(timeout: 10), "\(box)：回到登录页")
            wait("\(box)：登录页能点") { app.buttons["通过邮箱继续"].isHittable }
            Thread.sleep(forTimeInterval: 1.5)

            let all = (part(app, "debug.keyboard").value as? String ?? "").split(separator: " ").map { $0.split(separator: "@").map(String.init) }
            guard let back = all.lastIndex(where: { $0[0] == "返回" }) else { return XCTFail("\(box)：没记到返回") }
            let from = Int(all[back][1]) ?? 0, after = all[(back + 1)...]
            func first(_ what: String) -> Int? { after.first { $0[0] == what }.flatMap { Int($0[1]) }.map { $0 - from } }
            print("KEYS \(box)：\(all.suffix(10).map { "\($0[0])\((Int($0[1]) ?? 0) - from)" }.joined(separator: " "))")
            XCTAssertGreaterThan(all[..<back].last { $0[0] == "弹" }.flatMap { Int($0[2]) } ?? 0, 200, "\(box)：点返回时键盘真的在")
            guard let fall = first("落"), let gone = first("没") else { XCTFail("\(box)：没记到键盘落或这一页拿掉"); continue }
            XCTAssertGreaterThan(gone, 200, "\(box)：这一页是淡出去的，不是一下没了")
            XCTAssertLessThan(fall, 100, "\(box)：键盘马上开始落")
            XCTAssertNil(first("弹"), "\(box)：落了就不再弹")
            XCTAssertEqual(app.keyboards.count, 0, "\(box)：最后收干净了")
        }
    }

    /// 等服务器的时候：旁白知道正在登录，返回键先不能点。
    func testWaitingSaysSo() {
        let app = signIn(["-LTLogin", "slow"])
        let key = app.buttons["登录"]
        wait("正在登录", 10) { key.value as? String == "正在登录" }
        XCTAssertFalse(app.buttons["返回"].isEnabled)
        checkHome(app)
    }
}

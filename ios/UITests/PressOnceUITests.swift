import XCTest

/// 「登录」那枚大键，一次触摸只震一下（53243783872 的 login2：点了一次，记到两下 key）。
/// 键有两处报「按下」：手指碰到时，和松手后键的动作里。手机卡的时候动作可能先到，碰到的那一处后到，以前就会再震一下。
final class PressOnceUITests: XCTestCase {
    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func wait(_ name: String, _ seconds: TimeInterval = 30, line: UInt = #line, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTAssertTrue(isDone(), "等不到：\(name)", line: line)
    }

    /// 一笔一笔的记录，空格隔开，每笔是「名字@毫秒…」。
    private func notes(_ app: XCUIApplication, _ id: String) -> [String] {
        let spot = part(app, id)
        guard spot.exists, let text = spot.value as? String else { return [] }
        return text.split(separator: " ").map(String.init)
    }

    private func kind(_ note: String) -> String { note.split(separator: "@").first.map(String.init) ?? "" }

    /// 走到「用密码登录」那屏，两格填好，等「登录」能点。没网：报错以后还停在这一屏，能再点。
    private func filled(_ args: [String]) -> (app: XCUIApplication, key: XCUIElement) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTPageProbe", "YES",
                               "-LTHandLog", "YES", "-LTPressLog", "YES", "-LTLogin", "offline",
                               "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + args
        app.launch()
        let notice = app.buttons["capsule.notice.action"]
        XCTAssertTrue(notice.waitForExistence(timeout: 40))
        waitForCapsule(app, notice, 30, looksOnceMore: true)
        Thread.sleep(forTimeInterval: 1)
        notice.tap()
        let email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回到登录页")
        guard loginPageIsReady(app, email, limit: 20) else {
            backByFinger(app)
            return filled(args)
        }
        openEmailPage(app)
        let (account, password) = openPasswordPage(app), key = app.buttons["登录"]
        Thread.sleep(forTimeInterval: 1.5)
        account.tap()
        account.typeText("tester")
        password.tap()
        password.typeText("not-a-real-one")
        wait("「登录」能点") { key.isEnabled && key.isHittable }
        XCTAssertTrue(part(app, "debug.press").waitForExistence(timeout: 10), "登录页上读得到先后")
        return (app, key)
    }

    /// 点一下，等动作和（`waitsForDown`）碰到都记下、报错也出来，回这一下的先后和震了几下。
    private func tap(_ app: XCUIApplication, _ key: XCUIElement, _ title: String, waitsForDown: Bool) -> (order: [String], felt: Int) {
        let felt = notes(app, "debug.hand").count, seen = notes(app, "debug.press").count
        key.tap()
        wait("\(title)：动作做了") {
            let new = self.notes(app, "debug.press").dropFirst(seen).map(self.kind)
            return new.contains("动作") && (!waitsForDown || new.contains("碰到"))
        }
        wait("\(title)：报错出来，还能再点") {
            self.notes(app, "debug.hand").dropFirst(felt).contains { self.kind($0) == "refused" } && key.isEnabled && key.value as? String != "正在登录"
        }
        Thread.sleep(forTimeInterval: 2)
        let order = Array(notes(app, "debug.press").dropFirst(seen)), all = Array(notes(app, "debug.hand").dropFirst(felt))
        print("PRESS \(title) 先后 \(order.joined(separator: " ")) 震动 \(all.joined(separator: " "))")
        return (order.map(kind), all.filter { kind($0) == "key" }.count)
    }

    /// 让动作先到、碰到后到：还是一下。报错以后再点，是新的一次，照样一下。
    func testActionFirstIsStillFeltOnce() {
        let (app, key) = filled(["-LTPressLate", "YES"])
        for turn in 1...2 {
            let (order, felt) = tap(app, key, "动作先到\(turn)", waitsForDown: true)
            XCTAssertEqual(order, ["动作", "碰到"], "没换成动作先到，这条就没测着")
            XCTAssertEqual(felt, 1, "一次触摸只震一下")
        }
    }

    /// 手指刚碰到 App 就卡 1.5 秒，按下和松手挤在一起送到，先后不管它，看真的会怎样。每次都只震一下。
    func testAJammedTapIsFeltOnce() {
        let (app, key) = filled(["-LTPressStall", "1.5"])
        var felt: [Int] = []
        for turn in 1...6 { felt.append(tap(app, key, "挤在一起\(turn)", waitsForDown: false).felt) }
        XCTAssertEqual(felt, [1, 1, 1, 1, 1, 1], "一次触摸只震一下")
    }
}

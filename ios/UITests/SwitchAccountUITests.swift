import XCTest

/// 换一个账户登录，会丢掉上一个人的东西时先问（2026-12-30 Ralph：「照画的做」）。
/// 连的是假服务器，登录、换归属、清记录走的都是真的；记录归谁、还剩什么看 debug.ledger。
final class SwitchAccountUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func part(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var ledger: String { part("debug.ledger").label }
    private var dialog: XCUIElement { part("login.switch") }

    private func wait(_ name: String, _ seconds: TimeInterval = 30, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTFail("等不到：\(name)；\(ledger)")
    }

    private func says(_ text: String) -> Bool {
        dialog.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
    }

    private func launch(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTLedger", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + args
        app.launch()
    }

    /// 登录过期 → 重新登录 → 登录页。
    private func openLogin(_ args: [String]) {
        launch(["-LTFailure", "登录已过期，请重新登录"] + args)
        let action = app.buttons["capsule.notice.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 40))
        wait("胶囊能点") { action.isHittable }
        Thread.sleep(forTimeInterval: 1)
        action.tap()
        let email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回到登录页")
        wait("登录页能点") { email.isHittable }
    }

    private func signIn(byEmail: Bool) {
        guard byEmail else { return app.buttons["通过 Apple 继续"].tap() }
        app.buttons["通过邮箱继续"].tap()
        let name = app.textFields.firstMatch, password = app.secureTextFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("second")
        password.tap()
        password.typeText("not-a-real-one\n")
    }

    private func answer(_ title: String) {
        let key = dialog.buttons[title]
        XCTAssertTrue(key.exists)
        wait("\(title)能点") { key.isHittable }
        key.tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 10))
    }

    private func checkHome() {
        for place in [app!, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            for title in ["以后", "Not Now"] where place.buttons[title].exists { place.buttons[title].tap() }
        }
        let mic = app.buttons["solo.mic"]
        XCTAssertTrue(mic.waitForExistence(timeout: 40), "到主页")
        wait("主页能点") { mic.isHittable }
    }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// 取消：不登录，什么都没少；再来一次还会问，点「仍然登录」才换、才删。
    private func checkCancelThenAgree(byEmail: Bool) {
        openLogin(["-LTLogin", "other", "-LTLeaves", "3", "-LTLeavesAudio", "YES"])
        let before = "归甲 登录甲 没同步3 录音有 文件有"
        XCTAssertEqual(ledger, before)
        signIn(byEmail: byEmail)
        XCTAssertTrue(dialog.waitForExistence(timeout: 20), "先问")
        XCTAssertTrue(says("3 句翻译尚未同步"))
        XCTAssertTrue(says("换账户登录将永久删除上一个账户的这些翻译和录音。"))
        Thread.sleep(forTimeInterval: 1)
        keep(byEmail ? "换账户-邮箱" : "换账户-Apple")
        XCTAssertEqual(ledger, before, "没回答之前什么都没动")
        // 切到后台再回来：还在问，不算同意。
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(dialog.waitForExistence(timeout: 10))
        XCTAssertEqual(ledger, before)
        answer("取消")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(ledger, before, "取消：文字、录音、归属都在")
        XCTAssertFalse(app.buttons["solo.mic"].exists, "没有登录进去")
        XCTAssertEqual(app.alerts.count, 0, "取消不是出错")
        if byEmail {
            let key = app.buttons["登录"]
            XCTAssertTrue(key.isEnabled && key.value as? String != "正在登录", "填好的还在，能再点")
            key.tap()
        } else {
            let key = app.buttons["通过 Apple 继续"]
            wait("登录页又能点了") { key.exists && key.isEnabled && key.isHittable }
            key.tap()
        }
        XCTAssertTrue(dialog.waitForExistence(timeout: 20), "再登录还是先问")
        answer("仍然登录")
        checkHome()
        wait("换了人，清掉了") { self.ledger == "归乙 登录乙 没同步0 录音无 文件无" }
    }

    func testEmailAsksBeforeDeleting() { checkCancelThenAgree(byEmail: true) }

    func testAppleAsksBeforeDeleting() { checkCancelThenAgree(byEmail: false) }

    /// 还是原来那个人：不问，什么都不少。
    func testSameAccountIsNotAsked() {
        for byEmail in [true, false] {
            openLogin(["-LTLeaves", "3", "-LTLeavesAudio", "YES"])
            signIn(byEmail: byEmail)
            checkHome()
            XCTAssertFalse(dialog.exists)
            XCTAssertEqual(ledger, "归甲 登录甲 没同步3 录音有 文件有")
            app.terminate()
        }
    }

    /// 换了人，但没有东西会丢：不问。
    func testNothingToLoseIsNotAsked() {
        for byEmail in [true, false] {
            openLogin(["-LTLogin", "other"])
            signIn(byEmail: byEmail)
            checkHome()
            XCTAssertFalse(dialog.exists)
            XCTAssertEqual(ledger, "归乙 登录乙 没同步0 录音无 文件无")
            app.terminate()
        }
    }

    /// 几种该说什么：只有录音；没有录音就不提；屏幕上还没存的句子也算进去；只有改动。
    func testWordsMatchWhatIsLost() {
        let cases: [(name: String, args: [String], title: String, message: String)] = [
            ("只有录音", ["-LTLeavesAudio", "YES"], "录音只存在这台手机里", "换账户登录将永久删除上一个账户的录音。"),
            ("只有文字", ["-LTLeaves", "2"], "2 句翻译尚未同步", "换账户登录将永久删除上一个账户的这些翻译。"),
            ("屏幕上还有两句", ["-LTLeaves", "3", "-LTLeftover", "solo"], "5 句翻译尚未同步", "换账户登录将永久删除上一个账户的这些翻译。"),
            ("只有一个没同步的项目", ["-LTLeftoverProject", "empty"], "有改动尚未同步", "换账户登录将永久删除上一个账户的这些改动。"),
        ]
        for one in cases {
            openLogin(["-LTLogin", "other"] + one.args)
            let before = ledger
            signIn(byEmail: false)
            XCTAssertTrue(dialog.waitForExistence(timeout: 20), one.name)
            XCTAssertTrue(says(one.title), one.name)
            XCTAssertTrue(says(one.message), one.name)
            Thread.sleep(forTimeInterval: 1)
            keep("换账户-\(one.name)")
            answer("取消")
            XCTAssertEqual(ledger, before, one.name)
            app.terminate()
        }
    }

    /// 令牌里读不出是谁：问服务器，一样先问人。
    func testUnreadableTokenStillAsks() {
        openLogin(["-LTLogin", "opaque", "-LTLeaves", "3"])
        signIn(byEmail: false)
        XCTAssertTrue(dialog.waitForExistence(timeout: 20))
        XCTAssertTrue(says("3 句翻译尚未同步"))
        answer("取消")
        XCTAssertEqual(ledger, "归甲 登录甲 没同步3 录音无 文件无")
    }

    /// 问到一半 App 被关掉：再打开不算同意，还是原来的人，东西都在。
    func testClosingTheAppIsNotAgreeing() {
        openLogin(["-LTKeeps", "new", "-LTLogin", "other", "-LTLeaves", "3", "-LTLeavesAudio", "YES"])
        signIn(byEmail: true)
        XCTAssertTrue(dialog.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2)
        app.terminate()
        launch(["-LTKeeps", "again"])
        checkHome()
        XCTAssertFalse(dialog.exists)
        XCTAssertEqual(ledger, "归甲 登录甲 没同步3 录音有 文件有")
    }

    /// 令牌已经是另一个人的，记录还没清（旧版登录到一半被关掉）：不直接删，回登录页；再登录时会问。
    func testHalfDoneSwitchKeepsEverything() {
        launch(["-LTKeeps", "half", "-LTLogin", "other", "-LTLeaves", "3", "-LTLeavesAudio", "YES"])
        let apple = app.buttons["通过 Apple 继续"]
        XCTAssertTrue(apple.waitForExistence(timeout: 40), "没有带着上一个人的记录进去")
        XCTAssertEqual(ledger, "归甲 登录无 没同步3 录音有 文件有")
        wait("开场放完") { apple.isEnabled && apple.isHittable }
        apple.tap()
        XCTAssertTrue(dialog.waitForExistence(timeout: 20))
        answer("仍然登录")
        checkHome()
        wait("换了人，清掉了") { self.ledger == "归乙 登录乙 没同步0 录音无 文件无" }
    }

    // MARK: - 没保存就关掉的句子

    private func reopen(_ args: [String] = []) {
        app.terminate()
        launch(["-LTKeeps", "again"] + args)
    }

    private func checkLedger(_ text: String, _ note: String) {
        XCTAssertTrue(part("debug.ledger").waitForExistence(timeout: 40))
        wait(note) { self.ledger == text }
    }

    /// 留底和存档里各有哪几段。
    private var talks: String { part("debug.ledger").value as? String ?? "" }

    /// 单向、面对面说了没保存，App 就被关掉：再打开直接在存档里，不问。各一条，句数、时间、项目照原来的；再开几次也只有一份。
    func testUnsavedLinesAreSavedNextTime() {
        for project in [false, true] {
            launch(["-LTKeeps", "new", "-LTLeftover", "both"] + (project ? ["-LTLeftoverProject", "pending"] : []))
            checkLedger("归甲 登录甲 没同步5 录音无 文件无", "屏幕上 5 句")
            let before = talks
            XCTAssertTrue(before.hasPrefix("留底[face_to_face3句@") && before.contains(",solo2句@") && before.hasSuffix(" 存档[]"), before)
            XCTAssertEqual(before.components(separatedBy: project ? "#测试项目" : "#无").count, 3, before)
            Thread.sleep(forTimeInterval: 3)
            let kept = before.replacingOccurrences(of: "留底[", with: "留底[] 存档[").replacingOccurrences(of: "] 存档[]", with: "]")
            for _ in 0..<3 {
                reopen()
                checkLedger("归甲 登录甲 没同步5 录音无 文件无", "还是 5 句")
                XCTAssertEqual(talks, kept)
                checkHome()
                XCTAssertEqual(app.alerts.count, 0)
                XCTAssertFalse(dialog.exists, "不弹窗")
            }
            app.terminate()
        }
    }

    /// 只是切出去再回来：不存，屏幕上的照旧。
    func testLeavingAndComingBackSavesNothing() {
        launch(["-LTKeeps", "new", "-LTLeftover", "both"])
        checkLedger("归甲 登录甲 没同步5 录音无 文件无", "屏幕上 5 句")
        let before = talks
        XCTAssertTrue(before.hasSuffix(" 存档[]"), before)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 20) || app.state == .runningBackgroundSuspended)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        checkLedger("归甲 登录甲 没同步5 录音无 文件无", "还是 5 句")
        XCTAssertEqual(talks, before)
    }

    /// 换一个人登录：上次没保存的也算进句数；答应了就一起清掉，再打开也没有。
    func testUnsavedLinesFollowTheAccount() {
        openLogin(["-LTKeeps", "new", "-LTLeaves", "3", "-LTLeftover", "solo"])
        app.terminate()
        openLogin(["-LTKeeps", "again", "-LTLogin", "other"])
        XCTAssertEqual(ledger, "归甲 登录甲 没同步5 录音无 文件无", "3 句加上次没保存的 2 句，只算一遍")
        signIn(byEmail: false)
        XCTAssertTrue(dialog.waitForExistence(timeout: 20))
        XCTAssertTrue(says("5 句翻译尚未同步"))
        answer("仍然登录")
        checkHome()
        wait("换了人，清掉了") { self.ledger == "归乙 登录乙 没同步0 录音无 文件无" }
        XCTAssertEqual(talks, "留底[] 存档[]")
        reopen()
        checkLedger("归乙 登录乙 没同步0 录音无 文件无", "没有上一个人的")
        XCTAssertEqual(talks, "留底[] 存档[]")
    }

    // MARK: - 登录没回应

    /// 服务器一直不回和真的没网，说法不一样；两种登录都是。说完停在原来那一页，还能再点。
    func testTimeoutIsNotBlamedOnTheNetwork() {
        let timeout = "登录响应超时，请重试", offline = "网络不可用"
        for (kind, right, wrong) in [("timeout", timeout, offline), ("offline", offline, timeout)] {
            openLogin(["-LTLogin", kind])
            signIn(byEmail: false)
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 20), "\(kind)：Apple 登录没成功要说")
            XCTAssertTrue(alert.staticTexts[right].exists || alert.label == right, "\(kind)：实际「\(alert.label)」")
            XCTAssertFalse(alert.staticTexts[wrong].exists)
            alert.buttons.firstMatch.tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
            wait("登录页能点") { app.buttons["通过邮箱继续"].isHittable }
            signIn(byEmail: true)
            XCTAssertTrue(app.staticTexts[right].waitForExistence(timeout: 20), "\(kind)：邮箱登录没成功要说")
            XCTAssertFalse(app.staticTexts[wrong].exists)
            let key = app.buttons["登录"]
            XCTAssertTrue(key.isEnabled && key.value as? String != "正在登录", "还能再点")
            app.terminate()
        }
    }
}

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
    private func loginPage(_ args: [String] = [], mode: String = "solo") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", mode, "-LTNoticeIdle", "60", "-LTKeyIdle", "60",
                               "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + args
        app.launch()
        let action = app.buttons["capsule.notice.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 40))
        wait("胶囊能点") { action.isHittable }
        Thread.sleep(forTimeInterval: 1)
        action.tap()
        let email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回到登录页")
        waitReady(app, email)
        return app
    }

    /// 等登录页能点，最多 30 秒，和原来一样。点不到时把当时的样子留下来：52840656791 有一次 30 秒都点不到，没有截图，查不出是什么挡着。
    private func waitReady(_ app: XCUIApplication, _ email: XCUIElement) {
        let end = Date().addingTimeInterval(30)
        while Date() < end {
            if email.isHittable { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot()), tree = XCTAttachment(string: app.debugDescription)
        (picture.name, tree.name) = ("login-stuck", "login-stuck-tree")
        for each in [picture, tree] {
            each.lifetime = .keepAlways
            add(each)
        }
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard"), apple = app.buttons["通过 Apple 继续"]
        XCTFail("""
            等不到：登录页能点。邮箱键 \(email.exists ? "\(email.frame) 能用 \(email.isEnabled)" : "没了")，\
            Apple 键 \(apple.exists ? "\(apple.frame) 能用 \(apple.isEnabled) 点得到 \(apple.isHittable)" : "没了")，\
            窗口 \(app.windows.count)，App 里的弹窗 \(app.alerts.count)，系统弹窗 \(board.alerts.count)，主页的键还在 \(app.buttons["capsule.notice.action"].exists)
            """)
    }

    /// 点「重新登录」回到登录页，每一次都要点得到。两种模式各 5 次。
    func testLoginPageIsReadyEveryTime() {
        for turn in 1...10 {
            let app = loginPage(mode: turn % 2 == 0 ? "face_to_face" : "solo")
            XCTAssertTrue(app.buttons["通过 Apple 继续"].isHittable, "第 \(turn) 次")
            app.terminate()
        }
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

    // MARK: 震动（2026-12-30 Jason 定）

    private func beats(_ app: XCUIApplication) -> [(name: String, how: String)] {
        (part(app, "debug.hand").value as? String ?? "").split(separator: " ").compactMap {
            let parts = $0.split(separator: "@").map(String.init)
            return parts.count == 3 ? (parts[0], parts[2]) : nil
        }
    }

    /// 填好，手指点「登录」那枚键；`byKeyboard` 是按键盘上的「前往」。返回点之前已经震过几下。
    private func press(_ app: XCUIApplication, byKeyboard: Bool = false) -> Int {
        app.buttons["通过邮箱继续"].tap()
        let name = app.textFields.firstMatch, password = app.secureTextFields.firstMatch, key = app.buttons["登录"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertTrue(part(app, "debug.hand").waitForExistence(timeout: 10), "登录页上也读得到震动记录")
        // 登录页淡完、键盘停稳再开始数。
        Thread.sleep(forTimeInterval: 1.5)
        let empty = beats(app).count
        // 还空着：点了没用，也不震。
        key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(beats(app).count, empty, "空着点「登录」不震")
        name.tap()
        name.typeText("tester")
        password.tap()
        password.typeText("not-a-real-one")
        wait("「登录」能点") { key.isEnabled && key.isHittable }
        let before = beats(app).count
        if byKeyboard { password.typeText("\n") } else { key.tap() }
        return before
    }

    /// 从按下「登录」起的每一下，打字也算在内。
    private func felt(_ app: XCUIApplication, after count: Int, _ name: String) -> [(name: String, how: String)] {
        dismissSave(app)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(part(app, "debug.hand").waitForExistence(timeout: 20))
        let all = Array(beats(app).dropFirst(count))
        print("FELT \(name)：\(all.map { "\($0.name)@\($0.how)" }.joined(separator: " "))")
        return all
    }

    /// 从按下到放完正好 3 下：按下、橙点放出来、碰到话筒。底下的主页一下都不震。
    func testEmailSignInIsFeltThreeTimes() {
        for mode in ["solo", "face_to_face"] {
            let app = loginPage(["-LTHandLog", "YES"], mode: mode), before = press(app)
            wait("放完", 60) { self.trace(app).contains("完") }
            let all = felt(app, after: before, mode)
            XCTAssertEqual(all.map(\.name), ["key", "signedIn", "land"], mode)
            XCTAssertTrue(all.allSatisfy { !$0.how.contains("×") }, "\(mode)：都是原来的力度")
            app.terminate()
        }
    }

    /// 用 Apple 登录：按下那一下照旧，后面同样是成功一下、落下一下。
    func testAppleSignInIsFelt() {
        for mode in ["solo", "face_to_face"] {
            let app = loginPage(["-LTHandLog", "YES"], mode: mode), apple = app.buttons["通过 Apple 继续"]
            wait("能点") { apple.isHittable }
            Thread.sleep(forTimeInterval: 2)
            apple.tap()
            let mic = part(app, mode == "solo" ? "solo.mic" : "f2f.mic.near")
            XCTAssertTrue(mic.waitForExistence(timeout: 60), "到主页")
            Thread.sleep(forTimeInterval: 4)
            // 登录页自己打字也震，从按下算起。
            let all = felt(app, after: 0, "Apple \(mode)").map(\.name)
            guard let start = all.lastIndex(of: "launch.press") else { XCTFail("\(mode)：按下没震"); continue }
            XCTAssertEqual(Array(all[start...]), ["launch.press", "signedIn", "land"], mode)
            app.terminate()
        }
    }

    /// 用 Apple 没登录成：从点那一下起，除了开始等服务器那一下（原来就有），正好一下，报错出来那一刻，和密码不对同一种；没网、超时、服务忙乘 0.6（2026-12-31 Jason 定）。
    func testAppleFailureIsFeltOnce() {
        for (args, reason, how) in [(["-LTApple", "failed"], "Apple 登录没有完成，请重试", "系统"),
                                    (["-LTApple", "empty"], "Apple 登录没有返回身份信息，请重试", "系统"),
                                    (["-LTLogin", "fail"], "Apple 登录验证没通过，请重试", "系统"),
                                    (["-LTLogin", "offline"], "网络不可用", "系统×0.6"),
                                    (["-LTLogin", "timeout"], "登录响应超时，请重试", "系统×0.6"),
                                    (["-LTLogin", "busy"], "服务暂时不可用（service_unavailable）", "系统×0.6")] {
            let (app, before) = pressApple(args), alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 30), "\(args)：说原因")
            XCTAssertTrue(app.alerts.staticTexts[reason].exists, "\(args)：\(alert.label)")
            alert.buttons["好"].tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
            let all = afterApple(app, before, "\(args)", waits: args[0] == "-LTLogin")
            XCTAssertEqual(all.map(\.name), ["refused"], "\(args)")
            XCTAssertEqual(all.last?.how, how, "\(args)")
            app.terminate()
        }
    }

    /// Apple 的框上自己点了取消、换账户的提示上点了取消：不算出错，不震，也不弹报错。
    func testCancellingAppleIsNotFelt() {
        let (quiet, begun) = pressApple(["-LTApple", "cancel"])
        XCTAssertFalse(quiet.alerts.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(afterApple(quiet, begun, "Apple 取消", waits: false).map(\.name), [])
        XCTAssertTrue(quiet.buttons["通过 Apple 继续"].isEnabled, "还能再点")
        quiet.terminate()
        let (other, before) = pressApple(["-LTLogin", "other", "-LTLeaves", "3"]), cancel = other.buttons["取消"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 30), "先问")
        wait("能点") { cancel.isHittable }
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
        XCTAssertEqual(afterApple(other, before, "换账户取消", waits: true).map(\.name), [])
    }

    /// 点「通过 Apple 继续」。返回点之前已经震过几下。
    private func pressApple(_ args: [String]) -> (app: XCUIApplication, before: Int) {
        let app = loginPage(["-LTHandLog", "YES"] + args), apple = app.buttons["通过 Apple 继续"]
        wait("能点") { apple.isHittable }
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(part(app, "debug.hand").waitForExistence(timeout: 10), "登录页上也读得到震动记录")
        let before = beats(app).count
        apple.tap()
        return (app, before)
    }

    /// 从点那一下起的每一下。登录页自己打字、换语言的（launch. 开头）不算；`waits`：Apple 那边过了、开始等服务器，照旧有一下 launch.press。
    private func afterApple(_ app: XCUIApplication, _ before: Int, _ name: String, waits: Bool) -> [(name: String, how: String)] {
        let all = felt(app, after: before, name)
        XCTAssertEqual(all.filter { $0.name == "launch.press" }.count, waits ? 1 : 0, "\(name)：开始等服务器那一下照旧")
        return all.filter { !$0.name.hasPrefix("launch.") }
    }

    /// 没登录成正好 2 下：按下、报错出来。账户密码不对是原来的力度，别的都乘 0.6。
    func testFailureIsFeltTwice() {
        for (way, how) in [("fail", "系统"), ("offline", "系统×0.6"), ("timeout", "系统×0.6")] {
            let app = loginPage(["-LTHandLog", "YES", "-LTLogin", way]), before = press(app), key = app.buttons["登录"]
            wait("\(way)：报错出来，还能再点") { key.isEnabled && key.value as? String != "正在登录" && self.beats(app).count > before + 1 }
            let all = felt(app, after: before, way)
            XCTAssertEqual(all.map(\.name), ["key", "refused"], way)
            XCTAssertEqual(all.last?.how, how, way)
            app.terminate()
        }
    }

    /// 按键盘上的「前往」没碰到「登录」键：成功只有放出来、落下两下，密码不对只有报错一下。
    func testKeyboardReturnIsNotFeltAsAPress() {
        let right = loginPage(["-LTHandLog", "YES"]), begun = press(right, byKeyboard: true)
        wait("放完", 60) { self.trace(right).contains("完") }
        XCTAssertEqual(felt(right, after: begun, "前往").map(\.name), ["signedIn", "land"])
        right.terminate()
        let wrong = loginPage(["-LTHandLog", "YES", "-LTLogin", "fail"]), before = press(wrong, byKeyboard: true)
        XCTAssertTrue(wrong.staticTexts["账户或密码不对"].waitForExistence(timeout: 20))
        XCTAssertEqual(felt(wrong, after: before, "前往，密码不对").map(\.name), ["refused"])
    }

    /// 换账户的提示上点「取消」：没登录成也不是出错，不震。
    func testDecliningIsNotFelt() {
        let app = loginPage(["-LTHandLog", "YES", "-LTLogin", "other", "-LTLeaves", "3"]), before = press(app)
        let cancel = app.buttons["取消"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 30), "先问")
        wait("能点") { cancel.isHittable }
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
        XCTAssertEqual(felt(app, after: before, "取消").map(\.name), ["key"])
    }

    /// 放到一半点一下快进：后面只剩落下那一下。
    func testSkippingOnlyFeelsTheLanding() {
        let app = loginPage(["-LTHandLog", "YES", "-LTArriveSlow", "20"]), before = press(app)
        wait("开始放") { self.trace(app).contains("弹出") }
        dismissSave(app)
        Thread.sleep(forTimeInterval: 1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        wait("快进", 10) { self.trace(app).contains("快进") }
        wait("放完", 60) { self.trace(app).contains("完") }
        let steps = order(trace(app))
        XCTAssertLessThan(steps.firstIndex(of: "快进") ?? 99, steps.firstIndex(of: "落下") ?? -1, "点的时候还没落下")
        XCTAssertEqual(felt(app, after: before, "快进").map(\.name), ["key", "signedIn", "land"])
    }

    /// 减弱动态效果：没有落下的动画，只留成功那一下；主页淡出来，问候语也不打字。
    func testReduceMotionOnlyFeelsTheSuccess() {
        for mode in ["solo", "face_to_face"] {
            let app = loginPage(["-LTHandLog", "YES", "-LTCalm", "YES"], mode: mode), before = press(app)
            XCTAssertTrue(part(app, mode == "solo" ? "solo.mic" : "f2f.mic.near").waitForExistence(timeout: 40), "到主页")
            Thread.sleep(forTimeInterval: 3)
            XCTAssertEqual(trace(app), "", "没放动画")
            XCTAssertEqual(felt(app, after: before, "减弱动态 \(mode)").map(\.name), ["key", "signedIn"], mode)
            app.terminate()
        }
    }

    /// 放到一半切到后台：回来停在主页，落下那一下错过了就不补。
    func testBackgroundDoesNotMakeUpTheLanding() {
        let app = loginPage(["-LTHandLog", "YES", "-LTArriveSlow", "30"]), before = press(app)
        wait("开始放") { self.trace(app).contains("弹出") }
        Thread.sleep(forTimeInterval: 1)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        checkHome(app)
        XCTAssertFalse(order(trace(app)).prefix { $0 != "停下" }.contains("落下"), "切走时还没落下")
        XCTAssertEqual(felt(app, after: before, "切后台").map(\.name), ["key", "signedIn"])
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

    /// 从头放到尾：橙点离开跳鼠的尾巴、弹出、收成一点、主页垫上、落下，一步不少；到主页话筒能点，菜单打得开。
    func testLandsOnTheMicrophone() {
        let app = signIn()
        checkHome(app)
        wait("放完") { self.trace(app).contains("完") }
        print("ARRIVE \(trace(app))")
        XCTAssertEqual(order(trace(app)), ["离开", "弹出", "成一点", "主页", "落下", "完"])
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
    /// 每一次都要键盘先开始落、这一页才开始走。落得多快和同一台机器上「只收键盘、页面不走」比，最多慢 100 毫秒：
    /// 测试机收一次键盘自己就要 112 到 308 毫秒（52762464610），和 App 怎么写没关系。两格各来三对，轮着比，看中间那个数。
    func testKeyboardDropsAsThePageLeaves() {
        let app = loginPage(["-LTKeyboardLog", "YES", "-LTKeyboardCompare", "YES"])
        continueAfterFailure = true
        for box in ["邮箱", "密码"] {
            var falls: [String: [Int]] = [:]
            // 键盘开始落以前，「返回」和「只收」走的是同一段代码，差多少都是测试机的抖动；各 3 次压不住（52860728584：234 比 128），和搜索那条一样各 5 次。
            for turn in 1...10 {
                app.buttons["通过邮箱继续"].tap()
                let name = app.textFields.firstMatch
                XCTAssertTrue(name.waitForExistence(timeout: 10))
                wait("\(box) \(turn)：键盘弹出来") { app.keyboards.firstMatch.exists }
                if box == "密码" { app.secureTextFields.firstMatch.tap() }
                Thread.sleep(forTimeInterval: 1.5)
                app.buttons["返回"].firstMatch.tap()
                XCTAssertTrue(name.waitForNonExistence(timeout: 10), "\(box) \(turn)：回到登录页")
                wait("\(box) \(turn)：登录页能点") { app.buttons["通过邮箱继续"].isHittable }
                Thread.sleep(forTimeInterval: 1.5)

                guard let leave = KeyboardLeave.last(app) else { return XCTFail("\(box) \(turn)：没记到返回") }
                leave.check("\(box) \(turn)")
                XCTAssertEqual(app.keyboards.count, 0, "\(box) \(turn)：最后收干净了")
                if let fall = leave.fall { falls[leave.kind, default: []].append(fall) }
                guard let gone = leave.first("没") else { XCTFail("\(box) \(turn)：没记到这一页拿掉"); continue }
                XCTAssertGreaterThan(gone, 200, "\(box) \(turn)：这一页是淡出去的，不是一下没了")
            }
            KeyboardLeave.compare(falls, count: 5, box)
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

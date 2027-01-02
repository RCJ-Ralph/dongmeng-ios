import XCTest

/// 注册页甲（照小样二，2026-12-31 Jason 定）：连的是假服务器，不联网。对的验证码是假的那一个，别的都不对。
/// 2027-01-01 起默认就是这一页，`-LTSignUp NO` 才是原来的。跳鼠在干什么看 debug.pet，震动看 debug.hand，登录成功的动画看 debug.arrive。
final class SignUpUITests: XCTestCase {
    private static let right = "481926", wrong = "111111", typo = "anna@gmial.com", address = "anna@gmail.com"
    private let isWrong = "验证码错误，请重新输入", isSpent = "错了 5 次，这个验证码不能用了", isOffline = "网络断开，请重试"

    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func wait(_ name: String, _ seconds: TimeInterval = 20, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        // 谁叠在上面，看这棵树。
        let tree = XCTAttachment(string: XCUIApplication().debugDescription)
        tree.name = "tree-\(name)"
        tree.lifetime = .keepAlways
        add(tree)
        XCTFail("等不到：\(name)")
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func mood(_ app: XCUIApplication) -> String {
        (part(app, "debug.pet").value as? String ?? "").split(separator: " ").first.map(String.init) ?? ""
    }

    private func beats(_ app: XCUIApplication) -> [String] {
        (part(app, "debug.hand").value as? String ?? "").split(separator: " ").compactMap {
            let parts = $0.split(separator: "@").map(String.init)
            return parts.count == 3 ? parts[0] : nil
        }
    }

    /// 每一下怎么震的：乘过力度的带「×」。
    private func forces(_ app: XCUIApplication) -> [String] {
        (part(app, "debug.hand").value as? String ?? "").split(separator: " ").compactMap {
            let parts = $0.split(separator: "@").map(String.init)
            return parts.count == 3 ? parts[2] : nil
        }
    }

    /// 登录成功的动画放到哪了，值像「弹出0.00 成一点0.93」。
    private func trace(_ app: XCUIApplication) -> String { part(app, "debug.arrive").value as? String ?? "" }

    /// 和原来的邮箱页一样（`EmailArrivalUITests`）：橙点离开跳鼠的尾巴、弹出、收成一点、主页垫上、落下，一步不少。
    private func checkArrival(_ app: XCUIApplication, _ name: String) {
        wait("\(name)：放完", 60) { self.trace(app).contains("完") }
        print("ARRIVE \(name) \(trace(app))")
        let steps = trace(app).split(separator: " ").map { String($0.prefix { !$0.isASCII }) }
        XCTAssertEqual(steps, ["离开", "弹出", "成一点", "主页", "落下", "完"], name)
    }

    /// 登录过期 → 重新登录 → 登录页 → 通过邮箱继续。`isOn` 不写就不带参数，看的是用户手上的样子。
    private func open(_ args: [String] = [], isOn: Bool = true, mode: String = "solo") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", mode, "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTPageProbe", "YES", "-LTPetLog", "YES", "-LTHandLog", "YES",
                               "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + (isOn ? [] : ["-LTSignUp", "NO"]) + args
        app.launch()
        let action = app.buttons["capsule.notice.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 40))
        wait("胶囊能点") { action.isHittable }
        Thread.sleep(forTimeInterval: 1)
        action.tap()
        let email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回到登录页")
        // 和 login2 一样的判法：工具说点不到就用手指真的点一下，进了邮箱页才往下走，不再点第二下。
        if loginPageIsReady(app, email, limit: 20) { email.tap() }
        XCTAssertTrue(app.textFields[isOn ? "邮箱" : "邮箱或用户名"].waitForExistence(timeout: 10))
        wait("键盘弹出来") { app.keyboards.firstMatch.exists }
        wait("橙点落到尾巴上") { (self.part(app, "debug.pet").value as? String ?? "").contains(" 尾巴 ") }
        return app
    }

    private func code(_ app: XCUIApplication) -> XCUIElement { app.textFields["signup.code"] }

    /// 真的在这一屏：几屏的标题一直都在元素树里，光看有没有查不出来；不在这一屏的挪到屏幕外面去了，看它在不在屏幕里。
    private func isAt(_ app: XCUIApplication, _ title: String, within seconds: TimeInterval = 0) -> Bool {
        // 「用密码登录」也是小键上的字，标题的字高 40 上下，按高矮分开。
        let words = app.staticTexts.matching(identifier: title), end = Date().addingTimeInterval(seconds)
        while true {
            if words.allElementsBoundByIndex.contains(where: { $0.frame.height > 30 && $0.frame.minX < app.frame.width }) { return true }
            if Date() >= end { return false }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    /// 页面上的大键「继续」。看着密码时键盘的回车键也叫「继续」，只按名字找会找到两个（52920594901）。
    private func proceed(_ app: XCUIApplication) -> XCUIElement { app.windows.element(boundBy: 0).buttons["继续"] }

    /// 大键底边离整块键盘的顶多远。`keyboards` 只量到第一排键上面一点，数字键盘比字母键盘多留 17，不能拿它量（52904887878）。
    private func gap(_ app: XCUIApplication, _ key: XCUIElement) -> CGFloat {
        let board = part(app, "inputView")
        XCTAssertTrue(board.exists, "找得到整块键盘")
        return board.frame.minY - key.frame.maxY
    }

    /// 打完邮箱，等字真的进了框、「发送验证码」亮了再往下。字是键盘那边送过来的，机器忙、键盘第一次弹说明的时候会晚几秒，
    /// 那时点下去键还是灰的，点了也没用（53065189356）。
    private func fill(_ app: XCUIApplication, _ text: String) {
        let email = app.textFields["邮箱"]
        email.typeText(text)
        wait("邮箱打进去了") { email.value as? String == text && app.buttons["发送验证码"].isEnabled }
    }

    /// 真的看得见：不在这一屏的说明挪到屏幕外面去了，元素树里还在，光看有没有会当成看得见（53065189356）。
    private func isSeen(_ app: XCUIApplication, _ text: String) -> Bool {
        let window = app.windows.firstMatch.frame
        return app.staticTexts.matching(identifier: text).allElementsBoundByIndex.contains { $0.frame.intersects(window) }
    }

    /// 填好邮箱，点「发送验证码」，等 6 格出来。
    private func send(_ app: XCUIApplication) {
        fill(app, Self.address)
        app.buttons["发送验证码"].tap()
        onCode(app)
    }

    private func onCode(_ app: XCUIApplication) {
        XCTAssertTrue(isAt(app, "输入验证码", within: 15), "到填验证码那屏")
        wait("能填") { self.code(app).exists && self.code(app).isHittable }
        Thread.sleep(forTimeInterval: 0.6)
    }

    private func isHome(_ app: XCUIApplication, mode: String = "solo") {
        let mic = part(app, mode == "solo" ? "solo.mic" : "f2f.mic.near")
        wait("到主页", 40) {
            for place in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
                for title in ["以后", "Not Now"] where place.buttons[title].exists { place.buttons[title].tap() }
            }
            return mic.exists && mic.isHittable
        }
        XCTAssertEqual(app.keyboards.count, 0, "键盘收起来了")
        XCTAssertFalse(code(app).exists, "这一页不在了")
    }

    // MARK: 开关

    /// 什么参数都不带，进来就是新的这一页，原来那一页的一样都没有。
    func testTheNewPageIsTheDefault() {
        let app = open()
        XCTAssertTrue(isAt(app, "用邮箱继续"))
        XCTAssertTrue(app.textFields["邮箱"].isHittable)
        XCTAssertTrue(app.buttons["发送验证码"].exists)
        XCTAssertTrue(app.buttons["用密码登录"].isHittable)
        XCTAssertFalse(app.textFields["邮箱或用户名"].exists)
        XCTAssertFalse(app.staticTexts["用邮箱登录"].exists)
    }

    /// 开关关掉：还是原来那一页，新的一样都没有。
    func testTheOldPageIsKeptBehindTheSwitch() {
        let app = open(isOn: false)
        XCTAssertTrue(app.staticTexts["用邮箱登录"].exists)
        XCTAssertTrue(app.secureTextFields["密码"].isHittable)
        XCTAssertTrue(app.buttons["登录"].exists)
        for name in ["发送验证码", "用密码登录", "继续", "重试"] { XCTAssertFalse(app.buttons[name].exists, name) }
        XCTAssertFalse(app.staticTexts["用邮箱继续"].exists)
        XCTAssertFalse(code(app).exists)
    }

    // MARK: 一路走到主页

    /// 没写全、域名打错、验证码不对、再填对。震动：不对那一下，成功两下，别的都不震。
    func testTheWholeWay() {
        let app = open(), email = app.textFields["邮箱"], next = app.buttons["发送验证码"], before = beats(app).count
        XCTAssertFalse(next.isEnabled, "空着不能点")
        XCTAssertTrue(app.buttons["用密码登录"].isHittable)
        email.typeText("anna")
        wait("打进去了") { email.value as? String == "anna" }
        XCTAssertTrue(next.isEnabled, "有字就能点")
        XCTAssertFalse(app.staticTexts["这个邮箱不完整，检查一下"].exists, "还没点，不提前说")
        next.tap()
        XCTAssertTrue(app.staticTexts["这个邮箱不完整，检查一下"].waitForExistence(timeout: 5))
        shot(app, "signup-unfinished")
        XCTAssertNotEqual(mood(app), "耳朵掉了", "没写全不掉耳朵")
        email.typeText("@gmial.com")
        wait("又打进去了") { email.value as? String == Self.typo }
        XCTAssertFalse(app.staticTexts["这个邮箱不完整，检查一下"].exists, "一改就收")
        let fix = app.buttons["是不是 \(Self.address)？"]
        XCTAssertTrue(fix.waitForExistence(timeout: 5))
        shot(app, "signup-typo")
        fix.tap()
        XCTAssertEqual(email.value as? String, Self.address)
        XCTAssertFalse(fix.exists)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "键盘还在")
        next.tap()
        onCode(app)
        XCTAssertTrue(isSeen(app, "已发到 \(Self.address)"))
        XCTAssertEqual(code(app).value as? String, "已填 0 位")
        XCTAssertFalse(app.buttons["重新发送"].exists, "还没到 60 秒")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '秒后可以重新发送'")).firstMatch.exists)
        code(app).typeText("48")
        wait("打进去两位") { self.code(app).value as? String != "已填 0 位" && self.code(app).value as? String != "已填 1 位" }
        XCTAssertEqual(code(app).value as? String, "已填 2 位", "旁白只说填了几位")
        shot(app, "signup-code")
        code(app).typeText("1111")
        XCTAssertTrue(app.staticTexts[isWrong].waitForExistence(timeout: 10), "填满自动交")
        wait("耳朵掉下来") { self.mood(app) == "耳朵掉了" }
        Thread.sleep(forTimeInterval: 1)
        shot(app, "signup-wrong")
        XCTAssertEqual(Array(beats(app).dropFirst(before)), ["refused"], "只有不对那一下")
        code(app).typeText("4")
        wait("又打了一位") { self.code(app).value as? String != "已填 6 位" }
        XCTAssertEqual(code(app).value as? String, "已填 1 位", "格子红着再填，先清空")
        XCTAssertFalse(app.staticTexts[isWrong].exists)
        code(app).typeText("81926")
        isHome(app)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(Array(beats(app).dropFirst(before)), ["refused", "signedIn", "land"], "自动提交那一下不震")
    }

    /// 填验证码登录成功：动画、震动和原来用密码登录一样，两种模式都是。没有手指按键，所以没有按下那一下；落到主页，话筒点得到。
    func testArrivesLikeThePasswordPage() {
        for mode in ["solo", "face_to_face"] {
            let app = open(mode: mode), before = beats(app).count
            send(app)
            code(app).typeText(Self.right)
            isHome(app, mode: mode)
            checkArrival(app, mode)
            Thread.sleep(forTimeInterval: 3)
            XCTAssertEqual(Array(beats(app).dropFirst(before)), ["signedIn", "land"], mode)
            XCTAssertTrue(forces(app).dropFirst(before).allSatisfy { !$0.contains("×") }, "\(mode)：都是原来的力度")
            app.terminate()
        }
    }

    /// 一次填进来 6 位（系统从邮件里填的、粘贴的）：不用再点什么，直接登录。
    func testFillingAllAtOnce() {
        let app = open()
        send(app)
        code(app).typeText("99")
        UIPasteboard.general.string = Self.right
        code(app).press(forDuration: 1.2)
        let paste = app.menuItems["粘贴"]
        XCTAssertTrue(paste.waitForExistence(timeout: 10))
        paste.tap()
        isHome(app)
    }

    /// 错满 5 次：再填不进去，只留重新发送；重新发送以后又能用。
    func testFiveWrongs() {
        let app = open(["-LTAgain", "4"])
        send(app)
        for turn in 1...5 {
            code(app).typeText(Self.wrong)
            let reason = turn == 5 ? isSpent : isWrong
            wait("第 \(turn) 次：\(reason)") { app.staticTexts[reason].exists }
        }
        shot(app, "signup-spent")
        code(app).typeText("4")
        XCTAssertEqual(code(app).value as? String, "已填 6 位", "填不进去了")
        XCTAssertTrue(app.staticTexts[isSpent].exists)
        XCTAssertFalse(app.buttons["重试"].exists)
        let again = app.buttons["重新发送"]
        XCTAssertTrue(again.waitForExistence(timeout: 20))
        again.tap()
        wait("清空了") { self.code(app).value as? String == "已填 0 位" }
        XCTAssertFalse(app.staticTexts[isSpent].exists)
        wait("又开始数") { !again.exists }
        XCTAssertTrue(app.keyboards.firstMatch.exists, "键盘还在")
        code(app).typeText(Self.right)
        isHome(app)
    }

    /// 断网：底下出来「重试」，贴着键盘，离键盘 12（2026-12-31 Ralph 定）；把同一个码再交一次，不用重填。没网不掉耳朵。
    func testRetryKeepsTheCode() {
        let app = open(["-LTDrops", "1"]), place = app.buttons["发送验证码"].frame
        XCTAssertEqual(gap(app, app.buttons["发送验证码"]), 12, accuracy: 1, "「发送验证码」离键盘 12")
        send(app)
        code(app).typeText(Self.right)
        let retry = app.buttons["重试"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts[isOffline].exists)
        XCTAssertEqual(code(app).value as? String, "已填 6 位")
        XCTAssertNotEqual(mood(app), "耳朵掉了")
        XCTAssertFalse(app.buttons["重新发送"].exists)
        XCTAssertEqual(retry.frame.width, place.width, accuracy: 0.5)
        XCTAssertEqual(retry.frame.height, place.height, accuracy: 0.5)
        shot(app, "signup-offline")
        print("SIGNUP 重试：发送验证码 \(place) 重试 \(retry.frame) 键盘 \(part(app, "inputView").frame)")
        XCTAssertEqual(gap(app, retry), 12, accuracy: 1, "「重试」也离键盘 12")
        retry.tap()
        isHome(app)
    }

    /// 等登录的时候：写「正在登录」，返回点不动，也填不进去。
    func testWaitingLocksThePage() {
        let app = open(["-LTConfirm", "slow", "-LTSlow", "12"])
        send(app)
        code(app).typeText(Self.right)
        XCTAssertTrue(app.staticTexts["正在登录"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["返回"].firstMatch.isEnabled)
        wait("等登录") { self.mood(app) == "等登录" }
        shot(app, "signup-wait")
        XCTAssertFalse(app.buttons["重新发送"].exists)
        isHome(app)
    }

    // MARK: 老账户

    /// 以前用密码注册过：补一次密码；填错写「密码不对」，填对进主页。
    func testOldAccountProvesOnce() {
        let app = open(["-LTOldAccount", "YES"]), before = beats(app).count
        send(app)
        code(app).typeText(Self.right)
        XCTAssertTrue(isAt(app, "确认是本人", within: 15))
        let password = app.secureTextFields["signup.proof"], next = proceed(app)
        wait("能填") { password.isHittable }
        wait("捂上眼") { self.mood(app) == "捂眼" }
        XCTAssertFalse(next.isEnabled)
        XCTAssertEqual(beats(app).count, before, "要补密码不算出错，不震")
        password.typeText("not-a-real-one")
        shot(app, "signup-proof")
        app.buttons["显示密码"].tap()
        XCTAssertTrue(app.textFields["密码"].waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(app.staticTexts["密码不对"].waitForExistence(timeout: 15))
        XCTAssertTrue(password.waitForExistence(timeout: 5), "看着的密码盖回去")
        shot(app, "signup-proof-wrong")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        // 先等框里真的少了一个字，再看那行收没收：刚按下去就看，字可能还没删，看到的是按之前的样子（53065189356）。
        password.typeText(XCUIKeyboardKey.delete.rawValue)
        wait("删掉一个字") { (password.value as? String)?.count == "not-a-real-one".count - 1 }
        // 当场没收就记下来：之后几秒有没有自己收、框里的字变没变。记完照样算没过。
        let isStillWrong = app.staticTexts["密码不对"].exists
        if isStillWrong {
            let since = Date()
            print("SIGNUP 没有马上收：框里 \((password.value as? String)?.count ?? -1) 个字，小眼睛 \(app.buttons["显示密码"].exists)")
            shot(app, "signup-proof-stuck")
            let isGone = app.staticTexts["密码不对"].waitForNonExistence(timeout: 5)
            print("SIGNUP 后来\(isGone ? "收了" : "一直没收")：\(Int(Date().timeIntervalSince(since) * 1000)) 毫秒，框里 \((password.value as? String)?.count ?? -1) 个字")
        }
        XCTAssertFalse(isStillWrong, "一改就收")
        password.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20) + "hello777")
        next.tap()
        isHome(app)
        checkArrival(app, "补过密码")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(Array(beats(app).dropFirst(before)), ["refused", "signedIn", "land"], "密码不对一下，成功两下")
    }

    /// 密码也算进那 5 次：错满退回填验证码那屏。
    func testWrongPasswordsCountToo() {
        let app = open(["-LTOldAccount", "YES"])
        send(app)
        code(app).typeText(Self.wrong)
        XCTAssertTrue(app.staticTexts[isWrong].waitForExistence(timeout: 10))
        code(app).typeText(Self.right)
        XCTAssertTrue(isAt(app, "确认是本人", within: 15))
        let password = app.secureTextFields["signup.proof"], next = proceed(app)
        wait("能填") { password.isHittable }
        for turn in 2...5 {
            password.typeText("x")
            wait("第 \(turn) 次能点") { next.isEnabled && !app.staticTexts["密码不对"].exists }
            next.tap()
            if turn < 5 { XCTAssertTrue(app.staticTexts["密码不对"].waitForExistence(timeout: 10), "第 \(turn) 次") }
        }
        XCTAssertTrue(app.staticTexts[isSpent].waitForExistence(timeout: 10))
        XCTAssertTrue(isAt(app, "输入验证码"))
        XCTAssertEqual(code(app).value as? String, "已填 0 位", "格子清空")
        shot(app, "signup-proof-spent")
    }

    // MARK: 返回、换账户

    /// 每一屏点返回都回到填邮箱，邮箱留着；60 秒里再点「发送验证码」直接回去接着数；再点返回才离开。
    func testBackKeepsTheEmail() {
        let app = open(), back = app.buttons["返回"].firstMatch, email = app.textFields["邮箱"]
        send(app)
        code(app).typeText("48")
        back.tap()
        XCTAssertTrue(isAt(app, "用邮箱继续", within: 5))
        wait("框回来了") { email.isHittable }
        XCTAssertEqual(email.value as? String, Self.address)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "键盘还在")
        shot(app, "signup-back")
        app.buttons["发送验证码"].tap()
        onCode(app)
        XCTAssertEqual(code(app).value as? String, "已填 0 位")
        let line = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '秒后可以重新发送'")).firstMatch
        let left = line.label.split(separator: " ").first.flatMap { Int($0) } ?? 60
        XCTAssertLessThan(left, 59, "接着原来的数，没有再发一封")
        back.tap()
        wait("又回来") { email.isHittable }
        app.buttons["用密码登录"].tap()
        XCTAssertTrue(app.textFields["邮箱或用户名"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["邮箱或用户名"].value as? String, Self.address, "邮箱带过去")
        app.secureTextFields["signup.password"].typeText("not-a-real-one")
        shot(app, "signup-password")
        back.tap()
        wait("还在填邮箱") { email.isHittable }
        XCTAssertEqual(email.value as? String, Self.address)
        back.tap()
        XCTAssertTrue(app.buttons["通过邮箱继续"].waitForExistence(timeout: 10), "离开")
        wait("橙点回到字标") { (self.part(app, "debug.pet").value as? String ?? "").contains("藏着 字标 停") }
    }

    /// 换账户的提示上点「取消」：回到填邮箱那屏，邮箱留着。
    func testDecliningTheSwitchReturnsToTheEmail() {
        let app = open(["-LTLogin", "other", "-LTLeaves", "3"]), before = beats(app).count
        send(app)
        code(app).typeText(Self.right)
        let cancel = app.buttons["取消"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 30), "先问")
        wait("能点") { cancel.isHittable }
        shot(app, "signup-asking")
        cancel.tap()
        XCTAssertTrue(isAt(app, "用邮箱继续", within: 10))
        wait("框回来了") { app.textFields["邮箱"].isHittable }
        XCTAssertEqual(app.textFields["邮箱"].value as? String, Self.address)
        wait("键盘弹回来") { app.keyboards.firstMatch.exists }
        wait("看着") { self.mood(app) == "看着" }
        XCTAssertEqual(beats(app).count, before, "取消不震")
    }

    /// 用密码登录：错了写原来那句，按下「登录」照旧震一下。
    func testPasswordLoginStillWorks() {
        let app = open(["-LTLogin", "fail"]), before = beats(app).count
        app.buttons["用密码登录"].tap()
        let account = app.textFields["邮箱或用户名"], password = app.secureTextFields["signup.password"]
        XCTAssertTrue(account.waitForExistence(timeout: 5))
        wait("能填") { account.isHittable && password.isHittable }
        // 手指真的点两格，各点一下：焦点真的过去（跳鼠看着哪格就是哪格），不是只有测试工具说点得到。
        password.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        wait("点到密码框") { self.mood(app) == "捂眼" }
        account.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        wait("点到邮箱框") { self.mood(app) == "看着" }
        // 键盘上的「下一项」到密码（原来的邮箱页也是这样）；键盘弹着也点得到「登录」。
        account.typeText("tester\n")
        wait("下一项到密码框") { self.mood(app) == "捂眼" }
        password.typeText("not-a-real-one")
        XCTAssertTrue(app.buttons["登录"].isHittable)
        app.buttons["登录"].tap()
        XCTAssertTrue(app.staticTexts["账户或密码不对"].waitForExistence(timeout: 15))
        wait("耳朵掉下来") { self.mood(app) == "耳朵掉了" }
        shot(app, "signup-password-wrong")
        XCTAssertEqual(Array(beats(app).dropFirst(before)), ["key", "refused"])
        XCTAssertEqual(account.value as? String, "tester")
    }

    /// 没发出去（没网、太频繁、服务器发信没成）：留在填邮箱那屏，说原因，能再点；不去填验证码那屏，也不说「已发到」。
    func testNotSentStaysOnTheEmail() {
        for (way, reason) in [("offline", isOffline), ("limited", "尝试太频繁，请稍后再试"), ("busy", "验证码发送失败，请重试")] {
            let app = open(["-LTSend", way])
            fill(app, Self.address)
            app.buttons["发送验证码"].tap()
            XCTAssertTrue(app.staticTexts[reason].waitForExistence(timeout: 15), way)
            XCTAssertTrue(isAt(app, "用邮箱继续"))
            checkReason(app, reason, above: app.buttons["用密码登录"])
            // 等过换屏的时间再看：真的没有往下走。
            Thread.sleep(forTimeInterval: 1)
            XCTAssertFalse(isAt(app, "输入验证码"), "\(way)：没发出去就不去填验证码")
            XCTAssertFalse(code(app).exists && code(app).isHittable, way)
            XCTAssertFalse(isSeen(app, "已发到 \(Self.address)"), "\(way)：不能让人以为发出去了")
            XCTAssertEqual(app.textFields["邮箱"].value as? String, Self.address, "\(way)：邮箱留着")
            XCTAssertTrue(app.buttons["发送验证码"].isEnabled)
            XCTAssertNotEqual(mood(app), "耳朵掉了")
            shot(app, "signup-not-sent-\(way)")
            app.terminate()
        }
    }

    /// 信发出去了，回应丢在路上：照着「请重试」再点一次，到填验证码那屏，手里那个验证码能用。
    func testLostAnswerStillReachesTheCode() {
        let app = open(["-LTSend", "lost"])
        fill(app, Self.address)
        app.buttons["发送验证码"].tap()
        XCTAssertTrue(app.staticTexts[isOffline].waitForExistence(timeout: 15))
        let lost = Date()
        XCTAssertTrue(isAt(app, "用邮箱继续"), "还不知道发没发出去，先留在这里")
        Thread.sleep(forTimeInterval: 4)
        app.buttons["发送验证码"].tap()
        onCode(app)
        let gone = Date().timeIntervalSince(lost), count = left(app)
        XCTAssertGreaterThan(count, 0, "一分钟内就点了第二下，倒数还在")
        // 两头都按整秒往上取，最多多出 2；又发了一封的话会多出 4 以上。
        XCTAssertLessThanOrEqual(Double(count), 62 - gone, "从头一封算起，不是又发了一封")
        XCTAssertTrue(isSeen(app, "已发到 \(Self.address)"))
        XCTAssertFalse(isSeen(app, "尝试太频繁，请稍后再试"))
        XCTAssertFalse(app.buttons["重新发送"].exists, "接着服务器的数")
        shot(app, "signup-lost-then-code")
        code(app).typeText(Self.right)
        isHome(app)
    }

    /// 点了「重新发送」，新的还没回话，先填了旧的那个，错了；新的发到以后格子空出来，一位一位打得进去，填满就进。
    func testWrongCodeWhileResending() {
        let app = open(["-LTSend", "once,wait", "-LTSlow", "20", "-LTAgain", "2"])
        send(app)
        let again = app.buttons["重新发送"]
        wait("能重新发送") { again.exists && again.isHittable }
        again.tap()
        let asked = Date()
        wait("清空了") { self.code(app).value as? String == "已填 0 位" }
        code(app).typeText(Self.wrong)
        wait("说错了") { self.isSeen(app, self.isWrong) }
        // 新的要是先回来了，试的就不是这件事。
        XCTAssertLessThan(Date().timeIntervalSince(asked), 20, "说错了的时候新的还没回来")
        wait("新的发到了", 40) { self.isSeen(app, "已发到 \(Self.address)") }
        XCTAssertEqual(code(app).value as? String, "已填 0 位", "格子空出来了")
        shot(app, "signup-resent-after-wrong")
        code(app).typeText(Self.right)
        isHome(app)
    }

    /// 还有几秒能重新发送；没在倒数是 -1。
    private func left(_ app: XCUIApplication) -> Int {
        let line = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '秒后可以重新发送'")).firstMatch
        return line.exists ? line.label.split(separator: " ").first.flatMap { Int($0) } ?? -1 : -1
    }

    /// 切去看邮件再回来：填到一半的、邮箱、倒数都在，键盘也在，接着填就能进。
    func testLeavingForTheMailKeepsEverything() {
        // 倒数长一点，机器慢的时候也数不完。
        let app = open(["-LTAgain", "300"])
        send(app)
        code(app).typeText("48")
        wait("打进去两位") { self.code(app).value as? String == "已填 2 位" }
        // 读一次倒数要多久，机器忙时说不准，前后都记下时间。
        let early = Date(), before = left(app), start = Date()
        XCTAssertGreaterThan(before, 0)
        XCUIDevice.shared.press(.home)
        // 要用工具自己的等法：干等着只读状态，读到的一直是旧的（53165386248）。
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 20) || app.state == .runningBackgroundSuspended, "切走了：\(app.state.rawValue)")
        Thread.sleep(forTimeInterval: 12)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        wait("还在填验证码") { self.code(app).exists && self.code(app).isHittable }
        XCTAssertEqual(code(app).value as? String, "已填 2 位")
        XCTAssertTrue(isSeen(app, "已发到 \(Self.address)"))
        let least = Date().timeIntervalSince(start), after = left(app), most = Date().timeIntervalSince(early)
        XCTAssertGreaterThan(after, 0)
        XCTAssertGreaterThanOrEqual(Double(before - after), least - 2, "走开的时间也算")
        XCTAssertLessThanOrEqual(Double(before - after), most + 2, "没有多数")
        wait("键盘还在") { app.keyboards.firstMatch.exists }
        code(app).typeText("1926")
        isHome(app)
    }

    /// 报错那句写得下：只占一行，左右不出屏，在邮箱框下面，没压着底下的键。
    private func checkReason(_ app: XCUIApplication, _ reason: String, above key: XCUIElement, below box: XCUIElement? = nil) {
        let line = app.staticTexts[reason].frame, window = app.windows.firstMatch.frame
        print("SIGNUP 报错「\(reason)」 \(line) 屏 \(window.size) 底下的键 \(key.frame)")
        XCTAssertLessThan(line.height, 30, "\(reason)：只占一行")
        XCTAssertGreaterThanOrEqual(line.minX, 12, reason)
        XCTAssertLessThanOrEqual(line.maxX, window.maxX - 12, reason)
        XCTAssertGreaterThanOrEqual(line.minY, (box ?? app.textFields["邮箱"]).frame.maxY - 0.5, reason)
        XCTAssertLessThanOrEqual(line.maxY, key.frame.minY + 0.5, reason)
    }

    /// 「验证码发送失败，请重试」在系统大字体下也放得下。小屏、大屏也跑这一条。
    func testDeliveryFailureFitsWithLargeText() {
        let app = open(["-LTSend", "busy", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let reason = "验证码发送失败，请重试"
        fill(app, Self.address)
        app.buttons["发送验证码"].tap()
        XCTAssertTrue(app.staticTexts[reason].waitForExistence(timeout: 15))
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        checkReason(app, reason, above: app.buttons["用密码登录"])
        shot(app, "signup-not-sent-large-text")
    }

    /// 2027-01-01 Ralph 定的六句，真的一步一步走出来：每句都只占一行，不带英文码，不压着别的。
    func testEveryReasonFits() { checkEveryReason() }

    /// 系统大字体下也一样。小屏、大屏也跑这两条。
    func testEveryReasonFitsWithLargeText() {
        checkEveryReason(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], "large-")
    }

    private func checkEveryReason(_ args: [String] = [], _ prefix: String = "") {
        let busy = "服务暂时不可用，请稍后重试", closed = "邮箱注册暂未开放，请使用 Apple 账户登录", expired = "验证码已失效，请重新获取"
        let app = open(["-LTSend", "internal,closed", "-LTConfirm", "http,closed,invalid,conflict,lost", "-LTAgain", "3"] + args)
        let next = app.buttons["发送验证码"], retry = app.buttons["重试"], again = app.buttons["重新发送"]
        func check(_ reason: String, _ name: String, above key: XCUIElement, below box: XCUIElement? = nil) {
            XCTAssertTrue(app.staticTexts[reason].waitForExistence(timeout: 15), "\(name)：\(reason)")
            XCTAssertTrue(key.waitForExistence(timeout: 10), "\(name)：底下的键在")
            XCTAssertTrue(app.keyboards.firstMatch.exists, name)
            checkReason(app, reason, above: key, below: box)
            for code in ["internal_error", "http_502", "not_enabled", "invalid_request", "conflict", "invalid_email_code"] {
                XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", code)).firstMatch.exists, "\(name)：\(code) 不露出来")
            }
            shot(app, "signup-reason-\(prefix)\(name)")
        }
        fill(app, Self.address)
        next.tap()
        check(busy, "send-busy", above: app.buttons["用密码登录"])
        next.tap()
        check(closed, "send-closed", above: app.buttons["用密码登录"])
        next.tap()
        onCode(app)
        let box = code(app)
        box.typeText(Self.right)
        check(busy, "busy", above: retry, below: box)
        retry.tap()
        check(closed, "closed", above: again, below: box)
        XCTAssertFalse(retry.exists, "没开放，再交一次没用")
        box.typeText(Self.right)
        check("输入信息有误，请检查后重新提交", "invalid", above: again, below: box)
        XCTAssertFalse(retry.exists, "要改了才能再交")
        box.typeText(Self.right)
        check("操作未完成，请重试", "conflict", above: retry, below: box)
        // 服务器收下了，回应丢在路上：再交同一个，它已经不认了。
        retry.tap()
        XCTAssertTrue(app.staticTexts[isOffline].waitForExistence(timeout: 15))
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        check(expired, "expired", above: again, below: box)
        XCTAssertFalse(retry.exists, "再交同一个没用，只能重新发送")
        again.tap()
        wait("重新发到了") { self.isSeen(app, "已发到 \(Self.address)") && box.value as? String == "已填 0 位" }
        box.typeText(Self.wrong)
        check(isWrong, "wrong", above: again, below: box)
        XCTAssertFalse(app.staticTexts[expired].exists)
        box.typeText(Self.right)
        isHome(app)
    }

    /// 过了有效期才填：对的码也说「已失效」，只能重新发送；新的那个照常能进。
    func testCodeTypedTooLate() {
        let expired = "验证码已失效，请重新获取"
        let app = open(["-LTLasts", "5", "-LTAgain", "3"])
        send(app)
        Thread.sleep(forTimeInterval: 6)
        code(app).typeText(Self.right)
        XCTAssertTrue(app.staticTexts[expired].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts[isWrong].exists)
        XCTAssertFalse(app.buttons["重试"].exists)
        shot(app, "signup-too-late")
        let again = app.buttons["重新发送"]
        XCTAssertTrue(again.waitForExistence(timeout: 10))
        again.tap()
        wait("重新发到了") { self.isSeen(app, "已发到 \(Self.address)") && self.code(app).value as? String == "已填 0 位" }
        code(app).typeText(Self.right)
        isHome(app)
    }

    // MARK: 位置

    /// 键盘弹着，每一屏的框都在同一个高度，框、小键、大键都完整，谁也没压着谁。三种大小的手机都跑。
    func testEveryStepStaysWhole() { checkEveryStep() }

    /// 系统大字体下也一样。
    func testEveryStepStaysWholeWithLargeText() {
        checkEveryStep(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], "大字体-")
    }

    private func checkEveryStep(_ args: [String] = [], _ prefix: String = "") {
        let app = open(["-LTOldAccount", "YES", "-LTDrops", "1"] + args), back = app.buttons["返回"].firstMatch
        // 一屏不对，后面几屏也接着量，一次看全。
        continueAfterFailure = true
        var tops: [CGFloat] = []
        func check(_ name: String, _ parts: [XCUIElement]) {
            Thread.sleep(forTimeInterval: 0.8)
            let keyboard = app.keyboards.firstMatch.frame, window = app.windows.firstMatch.frame, all = [back] + parts
            print("SIGNUP \(name)：屏 \(window.size) 键盘 \(keyboard.minY) \(all.map { "\($0.label) \($0.frame)" })")
            XCTAssertGreaterThan(keyboard.height, 100, "\(name)：键盘在")
            for part in all {
                XCTAssertTrue(part.isHittable, "\(name)：\(part.label)点得到")
                XCTAssertLessThanOrEqual(part.frame.maxY, keyboard.minY + 0.5, "\(name)：\(part.label)没被键盘挡")
                XCTAssertGreaterThanOrEqual(part.frame.minX, 0, name)
                XCTAssertLessThanOrEqual(part.frame.maxX, window.maxX + 0.5, name)
            }
            for (above, below) in zip(all, all.dropFirst()) {
                XCTAssertLessThanOrEqual(above.frame.maxY, below.frame.minY + 0.5, "\(name)：\(above.label)和\(below.label)没有叠在一起")
            }
            let titles = ["用邮箱继续", "输入验证码", "确认是本人", "用密码登录"].filter { isAt(app, $0) }
            XCTAssertEqual(titles.count, 1, "\(name)：只有这一屏的标题在，\(titles)")
            tops.append(parts[0].frame.minY)
            shot(app, "signup-whole-\(prefix)\(name)")
        }
        let send = app.buttons["发送验证码"]
        fill(app, Self.typo)
        check("填邮箱", [app.textFields["邮箱"], app.buttons["是不是 \(Self.address)？"], app.buttons["用密码登录"], send])
        app.buttons["用密码登录"].tap()
        XCTAssertTrue(app.textFields["邮箱或用户名"].waitForExistence(timeout: 5))
        check("用密码登录", [app.textFields["邮箱或用户名"], app.secureTextFields["signup.password"], app.buttons["登录"]])
        back.tap()
        wait("回来") { send.isHittable }
        app.buttons["是不是 \(Self.address)？"].tap()
        send.tap()
        onCode(app)
        let line = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '秒后可以重新发送'")).firstMatch
        check("填验证码", [code(app), line])
        code(app).typeText(Self.right)
        XCTAssertTrue(app.buttons["重试"].waitForExistence(timeout: 15))
        check("没网", [code(app), app.staticTexts[isOffline], app.buttons["重试"]])
        app.buttons["重试"].tap()
        XCTAssertTrue(isAt(app, "确认是本人", within: 15))
        app.secureTextFields["signup.proof"].typeText("x")
        check("补密码", [app.secureTextFields["signup.proof"], proceed(app)])
        for top in tops { XCTAssertEqual(top, tops[0], accuracy: 1, "换屏时框没有上下动：\(tops)") }
    }

    /// 减弱动态效果：照样走得通；没有落下的动画，成功只震一下，和原来的邮箱页一样。
    func testCalm() {
        let app = open(["-LTCalm", "YES"]), before = beats(app).count
        send(app)
        code(app).typeText(Self.wrong)
        XCTAssertTrue(app.staticTexts[isWrong].waitForExistence(timeout: 10))
        shot(app, "signup-calm-wrong")
        app.buttons["返回"].firstMatch.tap()
        wait("回来") { app.textFields["邮箱"].isHittable }
        app.buttons["发送验证码"].tap()
        onCode(app)
        code(app).typeText(Self.right)
        isHome(app)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(trace(app), "", "没放动画")
        XCTAssertEqual(Array(beats(app).dropFirst(before)), ["refused", "signedIn"], "没有落下那一下")
    }
}

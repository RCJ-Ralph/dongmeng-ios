import XCTest

/// 邮箱登录页的跳鼠（2026-12-30 Jason 看过小样同意）。2027-01-01 起邮箱页换成验证码的新页面：这里原来的 12 条照旧测原来的页面（`-LTSignUp NO`），
/// 新页面上用户还会碰到的那几件（看密码、切走盖回去、键的颜色、掉耳朵、旁白、没人碰）同样的标准各测一遍，名字里带 NewPage。
/// 它在干什么看 debug.pet：「心情 橙点在哪 走着还是停着 说了什么」。
final class JerboaUITests: XCTestCase {
    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func wait(_ name: String, _ seconds: TimeInterval = 20, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTFail("等不到：\(name)")
    }

    private struct State { var mood = "", ball = "", pace = "", words = "" }

    private func pet(_ app: XCUIApplication) -> State {
        let all = (part(app, "debug.pet").value as? String ?? "").split(separator: " ", maxSplits: 3).map(String.init)
        return all.count == 4 ? State(mood: all[0], ball: all[1], pace: all[2], words: all[3]) : State(mood: all.first ?? "")
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// 哪一页：原来的邮箱页；新页面填邮箱那屏；新页面「用密码登录」那屏。
    private enum Page { case old, email, password }
    private var page = Page.old

    private func hidden(_ app: XCUIApplication) -> XCUIElement { app.secureTextFields[page == .old ? "密码" : "signup.password"] }
    private func shown(_ app: XCUIApplication) -> XCUIElement { app.textFields[page == .old ? "密码" : "signup.password"] }

    /// 登录过期 → 重新登录 → 登录页 → 邮箱页，等橙点落到尾巴上。
    private func emailPage(_ args: [String] = [], on page: Page = .old) -> XCUIApplication {
        self.page = page
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTPageProbe", "YES", "-LTPetLog", "YES",
                               "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            + (page == .old ? ["-LTSignUp", "NO"] : []) + args
        app.launch()
        let action = app.buttons["capsule.notice.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 40))
        wait("胶囊能点") { action.isHittable }
        Thread.sleep(forTimeInterval: 1)
        action.tap()
        if open(app) { return app }
        // 工具在登录页说点不到，进了邮箱页还可能接着说（53083065587：「返回」点不到），这一次打开里就量不准「点得到」。
        // 先用手指点「返回」，要真的退回登录页；再和 login2 一样重新打开 App，后面的检查一条不少。连着三次都这样就算没过。
        backByFinger(app)
        return emailPage(args, on: page)
    }

    /// 回 false：工具在登录页说点不到，是用手指点进来的。
    @discardableResult private func open(_ app: XCUIApplication) -> Bool {
        let email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回到登录页")
        // 和 login2 一样的判法：工具说点不到就用手指真的点一下，进了邮箱页才往下走，不再点第二下。
        let isUsual = loginPageIsReady(app, email, limit: 20)
        if isUsual { email.tap() }
        XCTAssertTrue(app.textFields[page == .old ? "邮箱或用户名" : "邮箱"].waitForExistence(timeout: 10))
        waitForKeyboard(app)
        wait("橙点落到尾巴上") { self.pet(app).ball == "尾巴" }
        XCTAssertEqual(pet(app).mood, "看着")
        if isUsual, page == .password { _ = openPasswordPage(app) }
        return isUsual
    }

    /// 等键盘弹出来，和 `wait` 一样最多 20 秒。等不到时把画面、光标在不在框里记下来（52942966435 出过一次），照样算没过。
    private func waitForKeyboard(_ app: XCUIApplication) {
        let end = Date().addingTimeInterval(20)
        while Date() < end {
            if app.keyboards.firstMatch.exists { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        shot(app, "pet-no-keyboard")
        let field = app.textFields[page == .old ? "邮箱或用户名" : "邮箱"]
        XCTFail("等不到：键盘弹出来。框还在 \(field.exists)；\(part(app, "debug.page").value as? String ?? "没有 debug.page")")
    }

    private func fill(_ app: XCUIApplication) {
        app.textFields["邮箱或用户名"].typeText("tester")
        hidden(app).tap()
        wait("捂上眼") { self.pet(app).mood == "捂眼" }
        hidden(app).typeText("not-a-real-one")
    }

    /// 打字框有多高，量屏幕上的像素：正中那一竖条里，上边线和下边线的中点隔多远。
    /// 不用测试工具报的高度：它偶尔把 1.1 点的边线也算进去，报成 53.1，画面其实一个像素都没变（53065189356）。
    private func drawnHeight(_ app: XCUIApplication, _ box: XCUIElement) -> CGFloat {
        let image = app.screenshot().image, scale = image.scale, frame = box.frame
        let strip = CGRect(x: (frame.midX * scale).rounded(), y: ((frame.minY - 4) * scale).rounded(), width: 1, height: ((frame.height + 8) * scale).rounded())
        guard let part = image.cgImage?.cropping(to: strip), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return 0 }
        let height = part.height
        var bytes = [UInt8](repeating: 0, count: height * 4)
        bytes.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress, width: 1, height: height, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(part, in: CGRect(x: 0, y: 0, width: 1, height: height))
        }
        let rows: [[Int]] = (0..<height).map { row in (0..<3).map { Int(bytes[row * 4 + $0]) } }
        var count: [[Int]: Int] = [:]
        for row in rows { count[row, default: 0] += 1 }
        guard let ground = count.max(by: { $0.value < $1.value })?.key else { return 0 }
        var lines: [(first: Int, last: Int)] = []
        for (index, row) in rows.enumerated() {
            let gap: Int = zip(row, ground).map { abs($0 - $1) }.reduce(0, +)
            guard gap > 24 else { continue }
            if let end = lines.last, end.last == index - 1 { lines[lines.count - 1].last = index } else { lines.append((index, index)) }
        }
        guard let top = lines.first, let bottom = lines.last else { return 0 }
        return CGFloat(bottom.first + bottom.last - top.first - top.last) / 2 / scale
    }

    /// 键盘弹着：返回键、两格、「登录」都完整，都点得到，谁也没压着谁。三种大小的手机都跑这一条。
    private func checkWhole(_ app: XCUIApplication, _ name: String) {
        let keyboard = app.keyboards.firstMatch.frame, window = app.windows.firstMatch.frame
        let back = app.buttons["返回"].firstMatch, key = app.buttons["登录"], account = app.textFields["邮箱或用户名"]
        let password = hidden(app).exists ? hidden(app) : shown(app)
        let all = [back, account, password, key]
        print("PET \(name)：屏 \(window.size) 键盘 \(keyboard.minY) 框 \(account.frame) \(password.frame) 登录 \(key.frame)")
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
        XCTAssertEqual(key.frame.height, 52, accuracy: 1, "\(name)：\(key.label)没被压扁")
        for part in [account, password] {
            let height = drawnHeight(app, part)
            print("PET \(name)：\(part.label)画出来高 \(height)，工具说 \(part.frame.height)")
            XCTAssertEqual(height, 52, accuracy: 1, "\(name)：\(part.label)没被压扁")
        }
        if page == .old {
            XCTAssertTrue(app.staticTexts["用邮箱登录"].isHittable, "\(name)：标题看得见")
        } else {
            // 新页面几屏的标题叠在一处，不在这一屏的挪到屏幕外面；「用密码登录」也是小键上的字，按高矮分开。
            let titles = app.staticTexts.matching(identifier: "用密码登录").allElementsBoundByIndex.map(\.frame)
            XCTAssertTrue(titles.contains { $0.height > 30 && $0.minX >= 0 && $0.maxX <= window.maxX && $0.minY > back.frame.maxY - 0.5 }, "\(name)：标题看得见 \(titles)")
        }
        XCTAssertFalse(app.staticTexts["输入你的账户和密码"].exists, "\(name)：小标题拿掉了")
    }

    func testFormStaysWholeAboveTheKeyboard() {
        let app = emailPage(["-LTLogin", "fail"])
        checkWhole(app, "刚进来")
        shot(app, "pet-arrived")
        fill(app)
        checkWhole(app, "填好了")
        shot(app, "pet-cover")
        app.buttons["登录"].tap()
        XCTAssertTrue(app.staticTexts["账户或密码不对"].waitForExistence(timeout: 20))
        wait("耳朵掉下来") { self.pet(app).mood == "耳朵掉了" }
        checkWhole(app, "密码不对")
        XCTAssertTrue(app.staticTexts["账户或密码不对"].isHittable, "报错看得见")
        Thread.sleep(forTimeInterval: 1.5)
        shot(app, "pet-wrong")
    }

    /// 报错那行字：离密码框 12；下面的空不够时（iPhone SE）在框和「登录」键之间上下居中。框和键都不动。三种大小的手机都跑（2026-12-31 Jason 定）。
    func testErrorKeepsItsDistance() {
        let app = emailPage(["-LTLogin", "fail"]), key = app.buttons["登录"], password = app.secureTextFields["密码"]
        fill(app)
        Thread.sleep(forTimeInterval: 0.5)
        let before = [password.frame, key.frame]
        key.tap()
        let error = app.staticTexts["账户或密码不对"]
        XCTAssertTrue(error.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)
        let space = key.frame.minY - password.frame.maxY, above = error.frame.minY - password.frame.maxY, below = key.frame.minY - error.frame.maxY
        print("PET 红字：空 \(space) 字高 \(error.frame.height) 上 \(above) 下 \(below)")
        shot(app, "pet-error-gap")
        XCTAssertGreaterThan(error.frame.height, 10, "量到的是那行字")
        if space >= error.frame.height + 24 {
            XCTAssertEqual(above, 12, accuracy: 0.6, "够高：离框 12，和原来一样")
        } else {
            XCTAssertEqual(above, below, accuracy: 1, "不够高：上下一样")
            XCTAssertGreaterThan(below, 5, "没有贴着「登录」")
        }
        for (now, old) in zip([password.frame, key.frame], before) {
            XCTAssertEqual(now.minY, old.minY, accuracy: 0.5, "报错出来，框和键不动")
            XCTAssertEqual(now.height, old.height, accuracy: 0.5)
        }
    }

    /// 屏幕上这一块的颜色：最多的那种是底，离底最远的是字。0 到 255，按 sRGB。
    private func colors(_ app: XCUIApplication, _ frame: CGRect) -> (ground: [Int], ink: [Int]) {
        let image = app.screenshot().image, scale = image.scale
        guard let part = image.cgImage?.cropping(to: CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return ([], []) }
        let width = part.width, height = part.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var count: [[Int]: Int] = [:]
        for index in stride(from: 0, to: bytes.count, by: 4) { count[(0..<3).map { Int(bytes[index + $0]) }, default: 0] += 1 }
        guard let ground = count.max(by: { $0.value < $1.value })?.key else { return ([], []) }
        func far(_ color: [Int]) -> Int { zip(color, ground).map { abs($0 - $1) }.reduce(0, +) }
        return (ground, count.keys.max { far($0) < far($1) } ?? ground)
    }

    private func check(_ color: [Int], _ hex: Int, _ name: String) {
        let want = [hex >> 16 & 255, hex >> 8 & 255, hex & 255]
        let isSame = color.count == 3 && zip(color, want).allSatisfy { abs($0 - $1) <= 2 }
        XCTAssertTrue(isSame, "\(name)：量到 \(color)，该是 \(want)")
    }

    /// 「登录」键的颜色和小样一样，量的是屏幕上的像素：不能点时底 #4A4946、字 #151515，能点时、等登录时底 #F9F9F7（2026-12-31 Jason 定）。
    /// 不能点的时候旁白照旧知道它不能点。
    func testLoginKeyMatchesTheSample() { checkLoginKey(on: .old) }
    func testNewPageLoginKeyMatchesTheSample() { checkLoginKey(on: .password) }

    private func checkLoginKey(on page: Page) {
        let app = emailPage(["-LTLogin", "slow", "-LTSlow", "25"], on: page), key = app.buttons["登录"]
        func look(_ name: String) -> (ground: [Int], ink: [Int]) {
            let color = colors(app, key.frame.insetBy(dx: key.frame.width * 0.35, dy: 8))
            print("PET 登录键 \(name)：底 \(color.ground) 字 \(color.ink) 能点 \(key.isEnabled)")
            return color
        }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(key.isEnabled, "空着：不能点")
        let empty = look("空着")
        check(empty.ground, 0x4A4946, "空着，底")
        check(empty.ink, 0x151515, "空着，字")
        shot(app, "key-empty")

        app.textFields["邮箱或用户名"].typeText("tester")
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertFalse(key.isEnabled, "只填了账户：不能点")
        check(look("只填了账户").ground, 0x4A4946, "只填了账户，底")

        hidden(app).tap()
        hidden(app).typeText("not-a-real-one")
        wait("能点") { key.isEnabled }
        Thread.sleep(forTimeInterval: 0.5)
        let ready = look("能点")
        check(ready.ground, 0xF9F9F7, "能点，底")
        check(ready.ink, 0x151515, "能点，字")

        key.tap()
        wait("正在登录", 10) { key.value as? String == "正在登录" }
        check(look("等登录").ground, 0xF9F9F7, "等登录，底")
        XCTAssertEqual(key.value as? String, "正在登录", "量的时候还在等")
    }

    /// 系统大字体下也一样。
    func testFormStaysWholeWithLargeText() {
        let app = emailPage(["-LTLogin", "fail", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        fill(app)
        checkWhole(app, "大字体")
        app.buttons["登录"].tap()
        XCTAssertTrue(app.staticTexts["账户或密码不对"].waitForExistence(timeout: 20))
        checkWhole(app, "大字体，密码不对")
        shot(app, "pet-large-text")
    }

    /// 看密码：字、键盘、光标都不丢，接着打的字接在后面，盖回去以后再打也不会整格清空。
    func testShowingThePasswordKeepsEverything() { checkShowing(on: .old) }
    func testNewPageShowingThePasswordKeepsEverything() { checkShowing(on: .password) }

    private func checkShowing(on page: Page) {
        let app = emailPage(on: page)
        XCTAssertFalse(app.buttons["显示密码"].exists, "没字时没有小眼睛")
        fill(app)
        let shown = self.shown(app), hidden = self.hidden(app), eye = app.buttons["显示密码"], shut = app.buttons["隐藏密码"]
        XCTAssertTrue(eye.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(eye.frame.width, 44)
        XCTAssertGreaterThanOrEqual(eye.frame.height, 44)
        eye.tap()
        XCTAssertTrue(shown.waitForExistence(timeout: 5))
        XCTAssertEqual(shown.value as? String, "not-a-real-one")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "键盘还在")
        wait("偷看") { self.pet(app).mood == "偷看" }
        Thread.sleep(forTimeInterval: 0.6)
        shot(app, "pet-peek")
        checkWhole(app, "看着密码")
        shown.typeText("12")
        XCTAssertEqual(shown.value as? String, "not-a-real-one12", "接在后面")
        shut.tap()
        XCTAssertTrue(hidden.waitForExistence(timeout: 5))
        wait("捂回去") { self.pet(app).mood == "捂眼" }
        XCTAssertTrue(app.keyboards.firstMatch.exists, "键盘还在")
        hidden.typeText("3")
        eye.tap()
        XCTAssertTrue(shown.waitForExistence(timeout: 5))
        XCTAssertEqual(shown.value as? String, "not-a-real-one123", "盖回去以后再打一个字，前面的还在")
        // 再点回账户那一格：接着看你打字。
        app.textFields["邮箱或用户名"].tap()
        wait("看着账户") { self.pet(app).mood == "看着" }
        XCTAssertEqual(app.textFields["邮箱或用户名"].value as? String, "tester")
    }

    /// 切走 App 再回来：密码盖回圆点，字还在，跳鼠捂回眼睛。
    func testLeavingTheAppCoversThePassword() { checkLeavingTheApp(on: .old) }
    func testNewPageLeavingTheAppCoversThePassword() { checkLeavingTheApp(on: .password) }

    private func checkLeavingTheApp(on page: Page) {
        let app = emailPage(on: page)
        fill(app)
        app.buttons["显示密码"].tap()
        wait("偷看") { self.pet(app).mood == "偷看" }
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(hidden(app).waitForExistence(timeout: 10), "盖回去了")
        XCTAssertFalse(shown(app).exists)
        XCTAssertTrue(app.buttons["显示密码"].exists)
        wait("捂回去") { self.pet(app).mood == "捂眼" }
        app.buttons["显示密码"].tap()
        XCTAssertEqual(shown(app).value as? String, "not-a-real-one", "字还在")
    }

    /// 只有账户或密码不对才掉耳朵、把看着的密码盖回去；键盘和光标还在原处。再打字就捂回去。
    func testOnlyAWrongPasswordDropsTheEars() {
        checkEars([("fail", "账户或密码不对"), ("offline", "网络不可用"), ("timeout", "登录响应超时，请重试")], on: .old)
    }

    func testNewPageOnlyAWrongPasswordDropsTheEars() {
        checkEars([("fail", "账户或密码不对"), ("offline", "网络断开，请重试"), ("timeout", "登录响应超时，请重试")], on: .password)
    }

    private func checkEars(_ cases: [(way: String, reason: String)], on page: Page) {
        for (way, reason) in cases {
            let app = emailPage(["-LTLogin", way], on: page), isWrong = way == "fail"
            fill(app)
            app.buttons["显示密码"].tap()
            wait("偷看") { self.pet(app).mood == "偷看" }
            var moods = Set<String>()
            app.buttons["登录"].tap()
            let error = app.staticTexts[reason]
            wait("\(way)：报错", 40) {
                moods.insert(self.pet(app).mood)
                return error.exists
            }
            for _ in 0..<12 {
                moods.insert(pet(app).mood)
                Thread.sleep(forTimeInterval: 0.15)
            }
            print("PET \(way)：\(moods.sorted())")
            XCTAssertEqual(moods.contains("耳朵掉了"), isWrong, way)
            XCTAssertEqual(hidden(app).exists, isWrong, "\(way)：只有密码不对才盖回去")
            XCTAssertTrue(app.keyboards.firstMatch.exists, "\(way)：键盘还在")
            let password = isWrong ? hidden(app) : shown(app)
            password.typeText("4")
            wait("\(way)：再打字") { self.pet(app).mood == (isWrong ? "捂眼" : "偷看") }
            XCTAssertFalse(error.exists, "\(way)：一打字报错就收起来")
            app.terminate()
        }
    }

    /// 问要不要换账户：跳鼠停在等登录的样子；点「取消」回到捂着眼，填好的还在。
    func testDecliningTheSwitchCoversAgain() {
        let app = emailPage(["-LTLogin", "other", "-LTLeaves", "3"])
        fill(app)
        app.buttons["登录"].tap()
        let cancel = app.buttons["取消"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 30), "先问")
        wait("停住") { self.pet(app).pace == "停" }
        XCTAssertEqual(pet(app).mood, "等登录")
        wait("能点") { cancel.isHittable }
        shot(app, "pet-asking")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
        wait("捂回去") { self.pet(app).mood == "捂眼" }
        let key = app.buttons["登录"]
        XCTAssertTrue(key.isEnabled && key.value as? String != "正在登录", "填好的还在，能再点")
    }

    /// 旁白读不到跳鼠和气泡。
    func testVoiceOverDoesNotReadThePet() {
        let app = emailPage()
        var words = Set<String>()
        for _ in 0..<30 {
            words.insert(pet(app).words)
            for text in app.staticTexts.allElementsBoundByIndex.map(\.label) {
                XCTAssertTrue(["用邮箱登录", "登录"].contains(text) || text.isEmpty, "多出来一句：\(text)")
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        print("PET 说过：\(words.sorted())")
        XCTAssertGreaterThan(words.count, 1, "这段时间真的冒过气泡")
    }

    /// 新页面上也一样：页面上的字里没有一句是跳鼠说的。
    func testNewPageVoiceOverDoesNotReadThePet() {
        let app = emailPage(on: .email)
        var words = Set<String>(), texts = Set<String>()
        for _ in 0..<30 {
            words.insert(pet(app).words)
            texts.formUnion(app.staticTexts.allElementsBoundByIndex.map(\.label))
            Thread.sleep(forTimeInterval: 0.2)
        }
        print("PET 新页面说过：\(words.sorted())；页面上的字：\(texts.sorted())")
        XCTAssertGreaterThan(words.count, 1, "这段时间真的冒过气泡")
        XCTAssertTrue(texts.contains("发送验证码") || texts.contains("用邮箱继续"), "真的读到了页面上的字")
        XCTAssertEqual(words.intersection(texts), [], "跳鼠说的读不到")
    }

    /// 点返回：橙点回到字标，跳鼠没了，也不再一帧一帧算；再进来一样。
    func testLeavingReturnsTheBall() {
        let app = emailPage()
        for turn in 1...2 {
            app.buttons["返回"].firstMatch.tap()
            wait("第 \(turn) 次：回到字标") {
                let now = self.pet(app)
                return now.mood == "藏着" && now.ball == "字标" && now.pace == "停"
            }
            shot(app, "pet-left-\(turn)")
            open(app)
        }
    }

    /// 没人碰：睡着，再过一会儿停下来不算了；打一个字就醒。
    func testStopsWhenNobodyTouches() { checkStops(on: .old) }
    func testNewPageStopsWhenNobodyTouches() { checkStops(on: .email) }

    private func checkStops(on page: Page) {
        let app = emailPage(on: page)
        wait("睡着", 60) { self.pet(app).mood == "睡着" }
        Thread.sleep(forTimeInterval: 2)
        shot(app, "pet-sleep")
        wait("停下", 120) { self.pet(app).pace == "停" }
        XCTAssertEqual(pet(app).mood, "睡着")
        app.textFields[page == .old ? "邮箱或用户名" : "邮箱"].typeText("a")
        wait("醒了") { self.pet(app).mood == "看着" && self.pet(app).pace == "走" }
    }

    /// 减弱动态效果：样子照样跟着换。
    func testCalm() {
        let app = emailPage(["-LTCalm", "YES", "-LTLogin", "fail"])
        fill(app)
        app.buttons["显示密码"].tap()
        wait("偷看") { self.pet(app).mood == "偷看" }
        app.buttons["登录"].tap()
        wait("耳朵掉下来") { self.pet(app).mood == "耳朵掉了" }
        shot(app, "pet-calm-wrong")
    }
}

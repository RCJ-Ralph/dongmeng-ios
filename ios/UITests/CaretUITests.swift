import XCTest

/// 「用密码登录」那屏：在账户格打完字马上点密码框，光标要留在密码框里（53243783872 的 pet 出过一次：点了以后约 7 秒没有新画面，
/// 再有画面时键盘没了，两格都不亮，后来也没有回来）。光标给了谁、谁收走的，App 自己记在 debug.caret 里（`CaretTrace`），
/// 掉了的那一次把前后每一笔、画面、收走时的调用栈都留下。每一次都要留住，掉一次就算没过。
final class CaretUITests: XCTestCase {
    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// 等到了回 true；等不到不在这里判，叫的人说清楚是哪一步。
    private func comes(_ seconds: TimeInterval = 20, _ isDone: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return isDone()
    }

    private struct Beat {
        var what: String, time: Int, box: String, who: String
        var line: String { "\(what)@\(time)@\(box)@\(who)" }
    }

    private func beats(_ app: XCUIApplication) -> [Beat] {
        let spot = part(app, "debug.caret")
        guard spot.exists, let text = spot.value as? String else { return [] }
        return text.split(separator: " ").compactMap { piece in
            let parts: [String] = piece.split(separator: "@", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4, let time = Int(parts[1]) else { return nil }
            return Beat(what: parts[0], time: time, box: parts[2], who: parts[3])
        }
    }

    /// 光标现在在哪一格；没有是 nil。
    private func holder(_ beats: [Beat]) -> String? {
        var box: String?
        for beat in beats {
            if beat.what == "接" { box = beat.box }
            if beat.what == "放", box == beat.box { box = nil }
        }
        return box
    }

    private func keep(_ app: XCUIApplication, _ name: String, _ lines: [Beat]) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        let stack: String = part(app, "debug.caret").label
        let text = XCTAttachment(string: lines.map(\.line).joined(separator: "\n") + "\n\n收走时从哪里来的：\n" + stack)
        (picture.name, text.name) = (name, name + "-log")
        for each in [picture, text] {
            each.lifetime = .keepAlways
            add(each)
        }
        // 结果包万一没传上来，日志里也有。
        for line in stack.components(separatedBy: "\n").prefix(64) { print("CARET 栈 \(line)") }
    }

    /// 登录过期 → 重新登录 → 登录页 → 填邮箱那屏 → 用密码登录，光标在账户格里。和 `JerboaUITests` 走的一样。
    private func passwordPage(_ args: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTPageProbe", "YES", "-LTPetLog", "YES",
                               "-LTCaretLog", "YES", "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + args
        app.launch()
        let action = app.buttons["capsule.notice.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 40))
        XCTAssertTrue(comes { action.isHittable }, "胶囊能点")
        Thread.sleep(forTimeInterval: 1)
        action.tap()
        let email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回到登录页")
        // 工具在登录页说点不到的那一次量不准，退回去重新打开 App，和 pet 一样。
        guard loginPageIsReady(app, email, limit: 20) else {
            backByFinger(app)
            return passwordPage(args)
        }
        email.tap()
        XCTAssertTrue(app.textFields["邮箱"].waitForExistence(timeout: 10))
        XCTAssertTrue(comes { app.keyboards.firstMatch.exists }, "键盘弹出来")
        _ = openPasswordPage(app)
        XCTAssertTrue(comes { self.holder(self.beats(app)) == "账户" }, "光标先在账户格：\(beats(app).map(\.line))")
        return app
    }

    /// 一个来回：账户格打字，马上点密码框（`byKey`：按键盘上的「下一项」过去），光标要到密码框，等稳了还在。回掉了是怎么掉的，没掉是 nil。
    private func trip(_ app: XCUIApplication, _ name: String, byKey: Bool = false) -> String? {
        let account = app.textFields["邮箱或用户名"], password = app.secureTextFields["signup.password"]
        if holder(beats(app)) != "账户" {
            account.tap()
            guard comes(20, { self.holder(self.beats(app)) == "账户" }) else {
                let all = Array(beats(app).suffix(20))
                keep(app, "caret-\(name)-account", all)
                return "\(name)：点了账户格，光标没到。\(all.map(\.line))"
            }
        }
        account.typeText("a")
        let before = beats(app).count
        if byKey { account.typeText("\n") } else { password.tap() }
        let isIn = comes { self.beats(app).dropFirst(before).contains { $0.what == "接" && $0.box == "密码" } }
        // 出事那次是拿到以后才掉的，再看一会儿。
        Thread.sleep(forTimeInterval: 1.2)
        let all = beats(app), new = Array(all.dropFirst(before)), isHeld = holder(all) == "密码", isUp = app.keyboards.firstMatch.exists
        let taken = new.first { $0.what == "接" && $0.box == "密码" }, drop = new.last { $0.what == "放" && $0.box == "密码" }
        let stalls: [String] = new.filter { ["卡", "全停", "停"].contains($0.what) }.map(\.line)
        print("CARET \(name) \(isIn && isHeld && isUp && drop == nil ? "留住了" : "掉了") 卡过 \(stalls)")
        if isIn, isHeld, isUp, drop == nil {
            password.typeText("b")
            return nil
        }
        print("CARET \(name) 每一笔 \(new.map(\.line).joined(separator: " "))")
        keep(app, "caret-\(name)", new)
        guard let start = taken else { return "\(name)：点了密码框，光标没到" }
        guard let end = drop else { return "\(name)：光标\(isHeld ? "在，键盘没了" : "不在密码框，也没记到谁收的")" }
        return "\(name)：光标拿到后 \(end.time - start.time) 毫秒被收走，是「\(end.who)」收的"
    }

    private func check(_ lost: [String], of count: Int) {
        print("CARET 一共 \(count) 次，掉了 \(lost.count) 次 \(lost)")
        XCTAssertEqual(lost.count, 0, "密码框的光标不能自己没了：\(lost.joined(separator: "；"))")
    }

    /// 一次打开里来回很多次：25 次用手指点过去，5 次按键盘上的「下一项」过去。
    func testPasswordFieldKeepsTheCaret() {
        let app = passwordPage()
        var lost: [String] = []
        for turn in 1...25 { if let why = trip(app, "来回\(turn)") { lost.append(why) } }
        for turn in 1...5 { if let why = trip(app, "下一项\(turn)", byKey: true) { lost.append(why) } }
        check(lost, of: 30)
    }

    /// 出事那次是打开以后头一回点密码框，头一回还要装密码键盘，和后面的不一样：每次都重新打开 App。
    func testFirstTapOfEachLaunchKeepsTheCaret() {
        var lost: [String] = []
        for turn in 1...8 {
            let app = passwordPage()
            if let why = trip(app, "头一回\(turn)") { lost.append(why) }
            app.terminate()
        }
        check(lost, of: 8)
    }

    /// 点的那一刻主线程停 7 秒（出事那次量到的约 7 秒），停在四处：点之前、两格之间、刚拿到、拿到后的下一拍，每处 3 次。
    func testPasswordFieldKeepsTheCaretAfterAStall() {
        let app = passwordPage(["-LTCaretStall", "7"])
        var lost: [String] = []
        for turn in 1...12 {
            let name = "卡顿\(turn)", before = beats(app).count
            if let why = trip(app, name) { lost.append(why) }
            XCTAssertEqual(beats(app).dropFirst(before).filter { $0.what == "停完" }.count, 1, "\(name)：真的停过一次")
        }
        let places = Set(beats(app).filter { $0.what == "停" }.map(\.box))
        XCTAssertEqual(places, ["点之前", "两格之间", "刚拿到", "下一拍"])
        check(lost, of: 12)
    }

    /// 记录自己要信得过：换格、「下一项」、等用户答要不要换账户（只清 `focused`）、退回登录页（`Keyboard.drop`），四种各是谁收的都分得出来。
    func testTheCaretLogSaysWho() {
        let app = passwordPage(["-LTLogin", "other", "-LTLeaves", "3"])
        let account = app.textFields["邮箱或用户名"], password = app.secureTextFields["signup.password"]
        func last(_ what: String, _ box: String) -> String { beats(app).last { $0.what == what && $0.box == box }?.who ?? "没记到" }
        account.typeText("tester")
        password.tap()
        XCTAssertTrue(comes { self.holder(self.beats(app)) == "密码" }, "点到密码框")
        XCTAssertEqual(last("放", "账户"), "换格")
        XCTAssertEqual(last("接", "密码"), "外面")
        account.tap()
        XCTAssertTrue(comes { self.holder(self.beats(app)) == "账户" }, "点回账户格")
        XCTAssertEqual(last("放", "密码"), "换格")
        account.typeText("\n")
        XCTAssertTrue(comes { self.holder(self.beats(app)) == "密码" }, "下一项到密码框")
        XCTAssertEqual(last("接", "密码"), "要光标")
        password.typeText("not-a-real-one\n")
        let cancel = app.buttons["取消"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 30), "先问要不要换账户")
        XCTAssertTrue(comes { self.holder(self.beats(app)) == nil }, "问的时候键盘收着")
        XCTAssertEqual(last("放", "密码"), "更新收")
        XCTAssertTrue(comes { cancel.isHittable })
        cancel.tap()
        // 取消以后回到填邮箱那屏，光标在邮箱格里；再点返回就离开，键盘和那一页一起走。
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
        let back = app.buttons["返回"].firstMatch
        XCTAssertTrue(app.textFields["邮箱"].waitForExistence(timeout: 10), "回到填邮箱那屏")
        XCTAssertTrue(comes { self.holder(self.beats(app)) == "账户" }, "光标回到邮箱格：\(beats(app).suffix(12).map(\.line))")
        XCTAssertTrue(comes { back.isHittable })
        back.tap()
        XCTAssertTrue(comes { self.holder(self.beats(app)) == nil }, "离开时键盘收了")
        XCTAssertEqual(last("放", "账户"), "收键盘")
        print("CARET 谁收的都分得出来")
    }
}

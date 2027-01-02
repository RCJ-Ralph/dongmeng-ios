import XCTest

/// 登录页的判法（late2、login2），2027-01-01 08:53 Ralph 点头，代替原来的 late、login；原来那两份的判法一个字没动，还留着。
/// 三条专查 180 次里，测试工具 8 次说「通过邮箱继续」点不到，紧接着手指 8 次都点得进去（52985927174、52989497243、53004144324）。
/// 所以只有「回到登录页」这一处换判法：工具说点不到就用手指真的点一下，必须进得了邮箱页，工具说的只印出来、数清楚。
/// 键不在、键不能用、App 自己也摸不到、手指点不进去，照样算没过；手指只点一次，没进去不再点。
enum LoginBackup {
    /// 工具说点不到的一共几次，连着几次。
    static var said = 0
    static var inARow = 0
}

extension XCTestCase {
    private func box(_ frame: CGRect) -> String { "(\(Int(frame.minX)) \(Int(frame.minY)) \(Int(frame.width)) \(Int(frame.height)))" }

    private func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func pageProbe(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any)["debug.page"].firstMatch.value as? String ?? ""
    }

    private func keepBackup(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot()), tree = XCTAttachment(string: app.debugDescription)
        (picture.name, tree.name) = (name, name + "-tree")
        for each in [picture, tree] {
            each.lifetime = .keepAlways
            add(each)
        }
    }

    /// 手指点之前，键本身要好好的：在、能用，App 自己按旁白的办法也摸得到它，没有只管旁白的那层或标志挡着。好的回 nil。
    private func trouble(_ keys: [XCUIElement], _ probe: String) -> String? {
        let parts: [String] = probe.components(separatedBy: "；")
        let touched: String = parts.first { $0.hasPrefix("旁白摸到") } ?? ""
        let hits: String = parts.first { $0.hasPrefix("按下去") } ?? ""
        if hits.isEmpty || hits.contains("Shade") || hits.contains("MarkDots") { return "按下去碰到的不对：\(hits)" }
        for key in keys {
            guard let shot = try? key.snapshot() else { return "键不在" }
            if !shot.isEnabled { return "「\(shot.label)」不能用" }
            if !touched.contains(box(shot.frame)) { return "App 自己摸不到「\(shot.label)」：\(touched)" }
        }
        return nil
    }

    /// 手指真的点一下「通过邮箱继续」。时间都从开机算起，和 App 里记的是同一个钟；带了 `-LTKeyboardLog YES` 才有，没带时 `lifted` 是 nil。
    /// `lifted`：App 收到的手指抬起，是哪一刻。`handled`：App 真的按下了这枚键，是哪一刻，App 自己记的。
    /// `answered`：有 `handled` 就是它；没有就取键盘开始弹和测试工具点完里早的那个，只会比真的晚。
    private func pressEmail(_ app: XCUIApplication, _ email: XCUIElement) -> (isIn: Bool, lifted: TimeInterval?, handled: TimeInterval?, answered: TimeInterval) {
        let asked = now()
        email.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let tapped = now()
        let isIn = app.textFields.firstMatch.waitForExistence(timeout: 8)
        // pet、signup、se、max 打开 App 时不带键盘记录，直接读会当成找不到、算没过（53075296587）。没有记录就拿工具点完的时刻算，只会更晚、更严。
        let record = app.descendants(matching: .any)["debug.keyboard"].firstMatch
        let text = record.exists ? record.value as? String ?? "" : ""
        var marks: [(name: String, at: TimeInterval)] = []
        for beat in text.components(separatedBy: " ") {
            let parts: [String] = beat.components(separatedBy: "@")
            if parts.count == 3, let time = Double(parts[1]) { marks.append((parts[0], time / 1000)) }
        }
        let lifted = marks.last { $0.name == "抬" && $0.at > asked - 0.01 && $0.at < tapped + 0.01 }?.at
        var handled: TimeInterval?
        if let lifted { handled = marks.first { $0.name == "按下通过邮箱继续" && $0.at >= lifted - 0.01 }?.at }
        // 点完以后 App 在忙什么，从手指抬起算：按下、邮箱页出现、要键盘、要完、键盘弹、主线程忙了多久。只印出来，不拿来判。
        if let lifted {
            let after: [String] = text.components(separatedBy: " ").compactMap { beat in
                let parts: [String] = beat.components(separatedBy: "@")
                guard parts.count == 3, let time = Double(parts[1]), time / 1000 >= lifted - 0.01 else { return nil }
                return "\(parts[0]) \(String(format: "%.2f", time / 1000 - lifted))" + (parts[2] == "0" ? "" : "（\(parts[2])）")
            }
            print("PAGE 点完以后 工具点完 \(String(format: "%.2f", tapped - lifted))，" + after.joined(separator: "，"))
        }
        var answered = tapped
        if let handled { answered = handled } else if let lifted, let rise = marks.first(where: { $0.name == "弹" && $0.at >= lifted })?.at { answered = min(rise, tapped) }
        return (isIn, lifted, handled, answered)
    }

    /// 给 login2 用，代替 `waitForLoginPage`。工具说能点：和原来一样往下走，回 true。
    /// 3 秒还说点不到：记现场，两枚键都要好好的，手指点一下要进得了邮箱页，然后回 false：这一次已经在邮箱页上了，叫的人重新打开 App 再走后面的步骤。
    /// 原来的标准是 30 秒以内能点。手指在三秒多就点、测试工具十秒内就点完，点得进去就是早于 30 秒能点，不会放过更慢的。
    func loginPageIsReady(_ app: XCUIApplication, _ email: XCUIElement, limit: TimeInterval) -> Bool {
        let start = now()
        while now() - start < 3 {
            if email.isHittable {
                LoginBackup.inARow = 0
                return true
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        LoginBackup.said += 1
        LoginBackup.inARow += 1
        let scene = look(app, email)
        keepBackup(app, "backup-slow")
        if let wrong = trouble([email, app.buttons["通过 Apple 继续"]], pageProbe(app)) {
            XCTFail("登录页的键不对：\(wrong)。\(scene)")
            return false
        }
        let press = pressEmail(app, email), done = press.answered - start
        keepBackup(app, "backup-tapped")
        print("PAGE 备用 工具说点不到（到现在 \(LoginBackup.said) 次）；手指点完在第 \(String(format: "%.1f", done)) 秒，\(press.isIn ? "进了邮箱页" : "没进去")；\(scene)")
        XCTAssertTrue(press.isIn, "手指点了「通过邮箱继续」，要进邮箱页。\(scene)")
        XCTAssertLessThan(done, limit, "手指要在 \(Int(limit)) 秒以内点得动")
        XCTAssertLessThan(LoginBackup.inARow, 3, "连着三次打开都说点不到，不再往下走")
        return false
    }

    /// 给 pet 用：工具失灵的那一次，手指点一下「返回」，要真的退回登录页。只点一次。工具这时怎么说也印出来。
    func backByFinger(_ app: XCUIApplication) {
        let back = app.buttons["返回"].firstMatch
        XCTAssertTrue(back.exists && back.isEnabled, "「返回」在，也能用")
        let said = back.isHittable
        back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let isBack = app.buttons["通过邮箱继续"].waitForExistence(timeout: 8) && app.textFields.firstMatch.waitForNonExistence(timeout: 8)
        keepBackup(app, "backup-back")
        print("PAGE 备用 「返回」工具说\(said ? "点得到" : "点不到")；手指点了\(isBack ? "退回登录页" : "没退回去")")
        XCTAssertTrue(isBack, "手指点了「返回」，要退回登录页")
    }

    /// 给 late2 用：回到登录页的这一次过不过，回没过的原因；过了是 nil。原来的标准是 3 秒以内能点，没变。
    /// 工具说能点：几秒照原来那样算，超过 3 秒就没过；再用手指点一下，也要进得去。
    /// 半秒还说点不到：手指马上点，要 3 秒以内点下去，App 也要 3 秒以内按下这枚键。量不出来、说不清的也算没过。
    /// App 什么时候按下，原来是从键盘弹出往回推的，机器一忙就推不准（53075296587 第 16 次），现在 App 自己记。3 秒没变。
    fileprivate func openByFinger(_ app: XCUIApplication, _ email: XCUIElement, _ name: String, keepsUsual: Bool) -> String? {
        let start = now()
        var ready: TimeInterval?
        repeat {
            if email.isHittable {
                ready = now() - start
                break
            }
            Thread.sleep(forTimeInterval: 0.1)
        } while now() - start < 0.5
        // 平常是什么样也记下来；慢的时候要赶在 3 秒以内点，只问 App 自己一次。
        if ready != nil, keepsUsual { print("PAGE 平常 \(look(app, email))") }
        let probe = pageProbe(app)
        if let wrong = trouble([email], probe) {
            keepBackup(app, "backup-wrong")
            print("PAGE \(name) 键不对：\(wrong)")
            return "\(name)：\(wrong)"
        }
        let press = pressEmail(app, email)
        let lift: String = press.lifted.map { String(format: "%.1f", $0 - start) } ?? "没记到"
        let answer: String = press.handled.map { String(format: "%.1f", $0 - start) } ?? "没记到"
        let end: String = press.isIn ? "进了邮箱页" : "没进去"
        if let ready {
            print("PAGE \(name) 工具说能点 \(String(format: "%.1f", ready)) 秒；手指第 \(lift) 秒抬起，App 第 \(answer) 秒按下，\(end)")
        } else {
            LoginBackup.said += 1
            print("PAGE \(name) 工具说点不到；手指第 \(lift) 秒抬起，App 第 \(answer) 秒按下，\(end)；\(probe)")
            keepBackup(app, "backup-tapped")
        }
        if !press.isIn { return "\(name)：手指点了没进邮箱页" }
        guard let lifted = press.lifted else { return "\(name)：App 没记到手指" }
        guard let handled = press.handled else { return "\(name)：App 没记到键被按下" }
        if let ready { return ready > 3 ? "\(name)：\(String(format: "%.1f", ready)) 秒才能点" : nil }
        return tooLate(name, lifted: lifted - start, handled: handled - start)
    }

    /// 工具说点不到的那一次，按 App 自己记的两个时刻判，都从回到登录页算起；过了是 nil。
    fileprivate func tooLate(_ name: String, lifted: TimeInterval, handled: TimeInterval) -> String? {
        if lifted > 3 { return "\(name)：手指第 \(String(format: "%.1f", lifted)) 秒才点下去，说不清 3 秒以内能不能点" }
        return handled > 3 ? "\(name)：App 第 \(String(format: "%.1f", handled)) 秒才按下" : nil
    }

    /// 对照用：手指点一下，回 App 按下比手指抬起晚几秒；没记全是 nil。
    fileprivate func delay(_ app: XCUIApplication, _ email: XCUIElement) -> TimeInterval? {
        let press = pressEmail(app, email)
        XCTAssertTrue(press.isIn, "慢归慢，还是要进邮箱页")
        guard let lifted = press.lifted, let handled = press.handled else { return nil }
        return handled - lifted
    }
}

/// `LoginPageProbeUITests` 的备用判法：一样是两种模式各打开 20 次，每一次都用手指真的点进去。
final class LoginPageProbe2UITests: XCTestCase {
    func testOpenFortyTimes() {
        continueAfterFailure = true
        var late: [String] = []
        for turn in 1...40 {
            let mode = turn % 2 == 0 ? "face_to_face" : "solo", app = XCUIApplication()
            app.launchArguments = ["-LTServer", "YES", "-LTStartMode", mode, "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTPageProbe", "YES", "-LTKeyboardLog", "YES",
                                   "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let action = app.buttons["capsule.notice.action"], email = app.buttons["通过邮箱继续"], name = "第 \(turn) 次 \(mode)"
            guard action.waitForExistence(timeout: 60) else { late.append("\(name)：胶囊没出来"); continue }
            Thread.sleep(forTimeInterval: 1)
            action.tap()
            guard email.waitForExistence(timeout: 20) else { late.append("\(name)：没回到登录页"); continue }
            if let wrong = openByFinger(app, email, name, keepsUsual: turn <= 2) { late.append(wrong) }
            app.terminate()
        }
        print("PAGE 备用 一共 40 次，工具说点不到 \(LoginBackup.said) 次，没过 \(late.count) 次")
        XCTAssertEqual(late, [], "回到登录页，手指应该马上点得动")
    }

    /// 对照：App 收到手指以后故意停 4 秒才按下，量出来就要晚 4 秒，照上面的判法要没过。量不出来，上面那条就抓不到真的慢。
    func testSlowPressIsCaught() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTPageProbe", "YES", "-LTKeyboardLog", "YES",
                               "-LTPressStall", "4", "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let action = app.buttons["capsule.notice.action"], email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(action.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 1)
        action.tap()
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回到登录页")
        guard let late = delay(app, email) else { return XCTFail("App 没记全") }
        print("PAGE 对照 停 4 秒，量到晚 \(String(format: "%.2f", late)) 秒")
        XCTAssertGreaterThanOrEqual(late, 3.9)
        XCTAssertNotNil(tooLate("对照", lifted: 0, handled: late), "晚这么多要算没过")
    }

    /// 对照：要键盘之前故意停 4 秒，记下来的要看得出是等键盘，不是晚按下。看不出来，这份记录就没用。
    func testSlowKeyboardIsSeen() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTPageProbe", "YES", "-LTKeyboardLog", "YES",
                               "-LTFocusStall", "4", "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let action = app.buttons["capsule.notice.action"], email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(action.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 1)
        action.tap()
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回到登录页")
        guard let late = delay(app, email) else { return XCTFail("App 没记全") }
        XCTAssertLessThan(late, 3, "按下这一步不慢")
        let text = app.descendants(matching: .any)["debug.keyboard"].firstMatch.value as? String ?? ""
        var marks: [(name: String, at: Double, more: Double)] = []
        for beat in text.components(separatedBy: " ") {
            let parts: [String] = beat.components(separatedBy: "@")
            if parts.count == 3, let at = Double(parts[1]), let more = Double(parts[2]) { marks.append((parts[0], at, more)) }
        }
        guard let asked = marks.first(where: { $0.name == "要键盘" }), let given = marks.first(where: { $0.name == "要完键盘" }) else { return XCTFail("没记到要键盘：\(text)") }
        XCTAssertGreaterThanOrEqual(given.at - asked.at, 3900, text)
        XCTAssertTrue(marks.contains { $0.name == "忙" && $0.more >= 3900 }, "主线程忙了多久也要记到：\(text)")
    }
}

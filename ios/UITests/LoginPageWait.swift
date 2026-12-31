import XCTest

/// 回到登录页以后，等「通过邮箱继续」能点。平常 0.2 秒；偶尔十几秒都点不到（52840656791 一次，52886402065 三次，和电脑忙不忙对不上），
/// 52904887878 抓到一次：按下去碰到的是 `HomeShade`，手指真点进得去。
/// 它不接手指以后又出过一次（52920594901，8.5 秒自己好了）：按下去已经碰不到它，所以不是它，原因还没查到；旁白摸下去碰到的也正常（52942966435，两次）；接着在 3 秒时手指真的点一下。等多久、怎么算没过都和原来一样；只是点不到时把当时的画面、谁挡着、手指真的点下去有没有用都记下来。
/// App 要带 `-LTPageProbe YES`。
extension XCTestCase {
    /// 点不到时的现场。
    func look(_ app: XCUIApplication, _ email: XCUIElement) -> String {
        let probe = app.descendants(matching: .any)["debug.page"].firstMatch, apple = app.buttons["通过 Apple 继续"]
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        return """
            邮箱键 \(email.exists ? "\(email.frame) 能用 \(email.isEnabled)" : "没了")，\
            Apple 键 \(apple.exists ? "\(apple.frame) 能用 \(apple.isEnabled) 点得到 \(apple.isHittable)" : "没了")，\
            窗口 \(app.windows.count)，App 里的弹窗 \(app.alerts.count)，系统弹窗 \(board.alerts.count)，\
            跳过键点得到 \(app.buttons["跳过登录（预览）"].isHittable)，主页的键还在 \(app.buttons["capsule.notice.action"].exists) 话筒还在 \(app.buttons["solo.mic"].exists)；\
            \(probe.exists ? probe.value as? String ?? "" : "没有 debug.page")
            """
    }

    private func keepPage(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot()), tree = XCTAttachment(string: app.debugDescription)
        (picture.name, tree.name) = (name, name + "-tree")
        for each in [picture, tree] {
            each.lifetime = .keepAlways
            add(each)
        }
    }

    /// `triesFinger`：3 秒还点不到时，除了记现场，当场真的点一下，看进不进得去；进得去也照样按等了几秒算，不算过。
    /// 等到能点为止，返回等了几秒；`limit` 秒还点不到，手指真的点一下，回 nil。3 秒还点不到就先记一次现场。
    func timeUntilLoginPageIsReady(_ app: XCUIApplication, _ email: XCUIElement, limit: TimeInterval, triesFinger: Bool = false) -> (seconds: TimeInterval?, story: String) {
        let start = Date()
        var story = ""
        while Date().timeIntervalSince(start) < limit {
            if email.isHittable {
                let seconds = Date().timeIntervalSince(start)
                if !story.isEmpty {
                    story += "\n等了 \(String(format: "%.1f", seconds)) 秒自己好了：\(look(app, email))"
                    keepPage(app, "login-late-ok")
                    print("PAGE 慢 \(story)")
                }
                return (seconds, story)
            }
            if story.isEmpty, Date().timeIntervalSince(start) > 3 {
                story = "3 秒时：" + look(app, email)
                keepPage(app, "login-late")
                if triesFinger, email.exists {
                    let board = XCTAttachment(string: XCUIApplication(bundleIdentifier: "com.apple.springboard").debugDescription)
                    (board.name, board.lifetime) = ("login-late-system-tree", .keepAlways)
                    add(board)
                    let waited = Date().timeIntervalSince(start)
                    email.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                    let isIn = app.textFields.firstMatch.waitForExistence(timeout: 8)
                    story += "\n\(String(format: "%.1f", waited)) 秒时手指真的点一下：\(isIn ? "进了邮箱页" : "没反应")"
                    keepPage(app, "login-late-tapped")
                    if isIn {
                        print("PAGE 慢 \(story)")
                        return (waited, story)
                    }
                }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        story += "\n\(Int(limit)) 秒时：" + look(app, email)
        keepPage(app, "login-stuck")
        if email.exists {
            // 分清是手指真的点不到，还是只有测试工具这么判断。点得进去也照样算没过。
            email.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            story += "\n手指真的点一下：\(app.textFields.firstMatch.waitForExistence(timeout: 8) ? "进了邮箱页" : "没反应")"
            keepPage(app, "login-stuck-tapped")
        }
        print("PAGE 没好 \(story)")
        return (nil, story)
    }

    func waitForLoginPage(_ app: XCUIApplication, _ email: XCUIElement, limit: TimeInterval) {
        let result = timeUntilLoginPageIsReady(app, email, limit: limit)
        if result.seconds == nil { XCTFail("等不到：登录页能点。\(result.story)") }
    }
}

/// 专门查上面那个毛病：两种模式各打开 20 次。不进整轮。有一次超过 3 秒就算没过。
final class LoginPageProbeUITests: XCTestCase {
    func testOpenFortyTimes() {
        continueAfterFailure = true
        var late: [String] = []
        for turn in 1...40 {
            let mode = turn % 2 == 0 ? "face_to_face" : "solo", app = XCUIApplication()
            app.launchArguments = ["-LTServer", "YES", "-LTStartMode", mode, "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTPageProbe", "YES",
                                   "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let action = app.buttons["capsule.notice.action"], email = app.buttons["通过邮箱继续"]
            guard action.waitForExistence(timeout: 60) else { late.append("第 \(turn) 次 \(mode)：胶囊没出来"); continue }
            Thread.sleep(forTimeInterval: 1)
            action.tap()
            guard email.waitForExistence(timeout: 20) else { late.append("第 \(turn) 次 \(mode)：没回到登录页"); continue }
            let seconds = timeUntilLoginPageIsReady(app, email, limit: 40, triesFinger: true).seconds
            print("PAGE 第 \(turn) 次 \(mode) \(seconds.map { String(format: "%.1f 秒", $0) } ?? "40 秒没好")")
            if seconds ?? 40 > 3 { late.append("第 \(turn) 次 \(mode)") }
            if turn <= 2 {
                // 平常是什么样也记下来，和点不到时比；这一页按下去不该碰到只管旁白的那层，也不该碰到标志。
                print("PAGE 平常 \(look(app, email))")
                let probe = app.descendants(matching: .any)["debug.page"].firstMatch.value as? String ?? ""
                let hits = probe.components(separatedBy: "；").first { $0.hasPrefix("按下去") } ?? ""
                XCTAssertFalse(hits.isEmpty, "读得到按下去碰到谁")
                XCTAssertFalse(hits.contains("Shade") || hits.contains("MarkDots"), hits)
            }
            app.terminate()
        }
        XCTAssertEqual(late, [], "回到登录页应该马上能点")
    }
}

import XCTest

/// 回到登录页以后，测试工具偶尔说「通过邮箱继续」点不到（见 `LoginPageProbeUITests`）。那条先记几秒现场再点，分不清点的那一刻工具是不是已经改口了。
/// 这里只开单向：专门查的三轮里，慢的五次都是单向。1 秒还说点不到，就再问一次、马上用手指真的点，中间什么都不记；下一次慢的先记系统那边是什么样，再点。
/// 不替代原来那条，也不进整轮。工具说过点不到就算没过，手指点得进去也一样；手指点不进去另外写明。
final class LoginFingerUITests: XCTestCase {
    func testFingerWhileTheToolSaysNo() {
        continueAfterFailure = true
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var slow: [String] = [], dead: [String] = []
        for turn in 1...40 {
            let app = XCUIApplication()
            app.launchArguments = ["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTPageProbe", "YES",
                                   "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let action = app.buttons["capsule.notice.action"], email = app.buttons["通过邮箱继续"], field = app.textFields.firstMatch
            guard action.waitForExistence(timeout: 60) else { dead.append("第 \(turn) 次：胶囊没出来"); continue }
            Thread.sleep(forTimeInterval: 1)
            action.tap()
            guard email.waitForExistence(timeout: 20) else { dead.append("第 \(turn) 次：没回到登录页"); continue }

            let start = Date()
            var isReady = email.isHittable
            while !isReady, Date().timeIntervalSince(start) < 1 {
                Thread.sleep(forTimeInterval: 0.1)
                isReady = email.isHittable
            }
            if isReady {
                // 平常系统那边是什么样，留两份和慢的时候比。
                if turn <= 2 { keep(board.debugDescription, "finger-usual-system-tree") }
                print("FINGER 第 \(turn) 次 马上能点")
                app.terminate()
                continue
            }

            var story = "第 \(turn) 次 \(String(format: "%.1f", Date().timeIntervalSince(start))) 秒还说点不到"
            if slow.count % 2 == 1 {
                let others = ["通过 Apple 继续", "跳过登录（预览）"].map { "\($0) \(app.buttons[$0].isHittable)" }.joined(separator: "，")
                story += "；别的键：\(others)；系统弹窗 \(board.alerts.count)，系统的窗口 \(board.windows.count)"
                keep(board.debugDescription, "finger-slow-system-tree")
            }
            // 点之前再问一次，紧接着就点。
            let saysNo = !email.isHittable, asked = Date()
            email.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let tapped = Date(), isIn = field.waitForExistence(timeout: 20)
            story += "；点之前工具说\(saysNo ? "点不到" : "点得到了")，\(String(format: "%.1f", tapped.timeIntervalSince(asked))) 秒后点完，"
            story += isIn ? "手指点进了邮箱页（再等 \(String(format: "%.1f", Date().timeIntervalSince(tapped))) 秒看到打字框）" : "手指点了 20 秒没反应"
            print("FINGER \(story)")
            slow.append(story)
            if !isIn {
                dead.append("第 \(turn) 次：手指点了没反应")
                keep(app.debugDescription, "finger-dead-tree")
            }
            app.terminate()
        }
        print("FINGER 一共 40 次，工具说点不到 \(slow.count) 次，手指点不动或没走到 \(dead.count) 次")
        XCTAssertEqual(dead, [], "手指应该点得动")
        XCTAssertEqual(slow, [], "回到登录页应该马上能点")
    }

    private func keep(_ text: String, _ name: String) {
        let note = XCTAttachment(string: text)
        (note.name, note.lifetime) = (name, .keepAlways)
        add(note)
    }
}

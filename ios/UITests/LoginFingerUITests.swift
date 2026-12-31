import XCTest

/// 回到登录页以后，测试工具偶尔说「通过邮箱继续」点不到（见 `LoginPageProbeUITests`）。那条先记几秒现场再点，分不清点的那一刻工具是不是已经改口了。
/// 这里只开单向：专门查的三轮里，慢的五次都是单向。1 秒还说点不到，就先把页面上每个东西挨个问一遍点不点得到，再用手指真的点；下一次慢的再问一次就马上点，中间什么都不记，这样轮着来。
/// 问的时候要是一个都点不到，更像工具自己那边断了；只有几个点不到，就看是哪几个。平常也问两遍，好比：
/// 平常满屏的空元素和键同时都算点得到（52989497243），所以不能靠「哪块空元素变成点得到」来找是谁。
/// 52985927174、52989497243 各 40 次，慢了 3 次，紧接着用手指点都进得去，挨个问一次都没轮上：所以改成先问，开 100 次。
/// 系统那边的窗口每次都数一下，看多出来的那个是不是只在慢的时候有。
/// 不替代原来那条，也不进整轮。工具说过点不到就算没过，手指点得进去也一样；手指点不进去另外写明。
final class LoginFingerUITests: XCTestCase {
    func testFingerWhileTheToolSaysNo() {
        continueAfterFailure = true
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var slow: [String] = [], dead: [String] = []
        for turn in 1...100 {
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
                if turn <= 2 {
                    keep(board.debugDescription, "finger-usual-system-tree")
                    print("FINGER 第 \(turn) 次 平常挨个问：\(askAll(app, "finger-usual-ask"))")
                }
                print("FINGER 第 \(turn) 次 马上能点，系统的窗口 \(board.windows.count)")
                app.terminate()
                continue
            }

            var story = "第 \(turn) 次 \(String(format: "%.1f", Date().timeIntervalSince(start))) 秒还说点不到"
            if slow.count % 2 == 0 {
                story += "；系统的窗口 \(board.windows.count)"
                // 挨个问要几秒，问完键可能已经好了：最后再问一次键，看问的这一阵它是不是一直点不到。
                story += "；挨个问：\(askAll(app, "finger-slow-ask"))；问完键点得到 \(email.isHittable)；系统弹窗 \(board.alerts.count)，系统的窗口 \(board.windows.count)"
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
        print("FINGER 一共 100 次，工具说点不到 \(slow.count) 次，手指点不动或没走到 \(dead.count) 次")
        XCTAssertEqual(dead, [], "手指应该点得动")
        XCTAssertEqual(slow, [], "回到登录页应该马上能点")
    }

    /// 页面上每个东西：种类、位置、标识、点不点得到，按画面树的次序全留在附件里；返回点得到的有哪些。
    private func askAll(_ app: XCUIApplication, _ name: String) -> String {
        let start = Date(), all = app.descendants(matching: .any)
        var lines: [String] = [], reached: [String] = []
        let count = all.count
        for index in 0..<count {
            let each = all.element(boundBy: index)
            // 标语一直在换，数目会变；没了就跳过，别让测试在这里停下。
            guard let shot = try? each.snapshot() else { lines.append("\(index) 没了"); continue }
            let canTap = each.exists && each.isHittable, box = shot.frame
            let line = "\(index) 种类 \(shot.elementType.rawValue) (\(Int(box.minX)) \(Int(box.minY)) \(Int(box.width)) \(Int(box.height)))"
                + " 标识「\(shot.identifier)」 名字「\(shot.label.prefix(16))」"
            lines.append(line + " 点得到 \(canTap)")
            if canTap { reached.append(line) }
        }
        let time = String(format: "%.1f", Date().timeIntervalSince(start))
        keep("用了 \(time) 秒，开头 \(count) 个，结尾 \(all.count) 个\n" + lines.joined(separator: "\n"), name)
        return "\(count) 个里点得到 \(reached.count) 个，用了 \(time) 秒 [" + reached.joined(separator: " | ") + "]"
    }

    private func keep(_ text: String, _ name: String) {
        let note = XCTAttachment(string: text)
        (note.name, note.lifetime) = (name, .keepAlways)
        add(note)
    }
}

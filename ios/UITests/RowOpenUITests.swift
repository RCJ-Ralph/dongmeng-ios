import XCTest

/// 从菜单点开一个项目：一碰就亮，松手马上滑进来，先到的是键和标题，里面的停稳了再淡出来（2026-12-30 Ralph：「菜单和打断规则都做」）。
/// 时刻看 debug.row，画在哪儿看 debug.edge，都是 App 自己记的，不受测试机来回问的快慢影响。
final class RowOpenUITests: XCTestCase {
    private func open(_ args: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "side-menu"] + args + ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["menu.panel"].firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    private func value(_ app: XCUIApplication, _ id: String) -> String {
        let mark = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 10), id)
        let text = mark.value as? String ?? ""
        print("EDGE \(id) \(text)")
        return text
    }

    /// 每碰一次一段：「亮 → 0.061」这样，同名的只留头一个。
    private func touches(_ app: XCUIApplication) -> [[String: Double]] {
        value(app, "debug.row").components(separatedBy: " | ").map { piece in
            var marks: [String: Double] = [:]
            for word in piece.split(separator: " ") {
                let name = String(word.prefix { !$0.isNumber })
                if let time = Double(word.dropFirst(name.count)), marks[name] == nil { marks[name] = time }
            }
            return marks
        }
    }

    private func leave(_ app: XCUIApplication) {
        let back = app.buttons["project.back"]
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 30), "退出去了")
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// 测试机忙起来，光排队就能把松手到开始滑拖过 1 秒（52747142688：1.6 秒），App 照规矩直接显示，量不到滑进来这一下。
    /// 「超过 1 秒直接显示」有另外一条管；要看滑的这几条放到 30 秒，改看主线程自己算了多久：还是不许到 1 秒。
    /// 只数自己算的，查不出松手以后在干等（读文件、等锁）：那种由 `testProjectSlidesInOnRelease` 看真实的时间。
    private static let patient = ["-LTEdgePatience", "30"]

    private func checkWork(_ marks: [String: Double], _ name: String) {
        guard let up = marks["抬算"], let go = marks["滑算"] else { return XCTFail("\(name)：没记到算了多久 \(marks)") }
        print(String(format: "EDGE \(name)：松手到开始滑自己算了 %.3f 秒", go - up))
        XCTAssertLessThan(go - up, 1, "\(name)：松手到开始滑，App 自己不到 1 秒")
    }

    /// 松手就滑，内容等停稳了才出来。打出松手到开始滑隔了多久。
    @discardableResult
    private func check(_ app: XCUIApplication, _ name: String) -> Double? {
        app.buttons["menu.projectHeader"].firstMatch.tap()
        XCTAssertTrue(app.buttons["project.newTranslation"].waitForExistence(timeout: 20), "\(name)：里面的出来了")
        Thread.sleep(forTimeInterval: 1)
        leave(app)
        let marks = touches(app).last ?? [:], edge = value(app, "debug.edge").components(separatedBy: " | ")
        guard let up = marks["抬"], let go = marks["滑"], let still = marks["停"], let content = marks["内容"], marks["亮"] != nil || marks["开"] != nil else {
            XCTFail("\(name)：少了一步 \(marks)")
            return nil
        }
        print(String(format: "EDGE \(name)：松手到开始滑 %.3f 秒", go - up))
        checkWork(marks, name)
        XCTAssertNil(marks["作废"], name)
        XCTAssertGreaterThanOrEqual(still - go, 0.35, "\(name)：滑满才算停")
        XCTAssertGreaterThanOrEqual(content, still, "\(name)：内容等停稳了才出来")
        XCTAssertEqual(edge.map { String($0.prefix(1)) }.suffix(2), ["进", "出"], "\(name)：是滑进来的，不是直接出来")
        return go - up
    }

    /// 三次里最快的一次，真实的时间也不许到 1 秒：测试机偶尔卡一下不算，App 每次都在等就过不了。
    func testProjectSlidesInOnRelease() {
        let app = open(Self.patient)
        let waits = (1...3).compactMap { check(app, "不忙 \($0)") }
        XCTAssertEqual(waits.count, 3)
        XCTAssertLessThan(waits.min() ?? .infinity, 1, "最快的一次，松手到开始滑也要不到 1 秒：\(waits)")
    }

    /// 主线程一直忙着，照样松手就滑，不等它稳下来：页面盖上来以后最多再忙 3 轮就要开始滑，松手到开始滑总共最多 12 轮。
    /// 要是等它稳下来，得等到这 3 秒忙完：每次 0.06 秒是四十来轮，0.15 秒是将近二十轮。数的是轮数，测试机快慢不影响。
    /// 「超过 1 秒直接显示」另外测，这里放到 30 秒：测试机忙起来自己就要 1.2 秒（52713243079），那样量到的是另一条规矩。
    func testSlidesWhenThePhoneIsBusy() {
        for load in ["0.06", "0.15"] {
            let app = open(["-LTHog", load, "-LTEdgePatience", "30"])
            for turn in 1...2 {
                let name = "每次忙 \(load) 秒 \(turn)"
                check(app, name)
                let marks = touches(app).last ?? [:]
                guard let up = marks["抬忙"], let cover = marks["盖忙"], let go = marks["滑忙"] else { return XCTFail("\(name)：没数到忙了几轮 \(marks)") }
                print("EDGE \(name)：松手到盖上忙了 \(Int(cover - up)) 轮，盖上到开始滑 \(Int(go - cover)) 轮")
                XCTAssertLessThanOrEqual(go - cover, 3, "\(name)：盖上来马上滑，不等主线程空下来")
                XCTAssertLessThanOrEqual(go - up, 12, "\(name)：松手到开始滑")
            }
        }
    }

    /// 从松手算起卡了超过 1 秒：不滑了，直接显示，里面的跟着出来。
    func testShowsAtOnceAfterASecond() {
        let app = open(["-LTHog", "1.3"])
        app.buttons["menu.projectHeader"].firstMatch.tap()
        XCTAssertTrue(app.buttons["project.newTranslation"].waitForExistence(timeout: 20))
        leave(app)
        let marks = touches(app).last ?? [:], edge = value(app, "debug.edge").components(separatedBy: " | ").filter { !$0.isEmpty }
        let late = (edge.first ?? "").split(separator: " ").first { $0.hasPrefix("松") }.flatMap { Double($0.dropFirst()) } ?? 0
        XCTAssertGreaterThan(late, 1, "这一下要真的卡过 1 秒")
        XCTAssertEqual(edge.map { String($0.prefix(1)) }, ["直", "出"], "\(edge.first ?? "")")
        XCTAssertGreaterThanOrEqual(marks["内容"] ?? 0, marks["停"] ?? .infinity, "\(marks)")
    }

    /// 半路上：键和标题已经在了，里面的还没有；点开它的那一行还亮着，返回以后才灭。
    func testTheShellComesFirst() throws {
        // 放慢 50 倍，进来走 18 秒。先等 4 秒，看的一定是半路。
        let app = open(["-LTEdgeSlow", "50"] + Self.patient), row = app.buttons["menu.projectHeader"].firstMatch
        let title = row.label.replacingOccurrences(of: "项目：", with: ""), spot = CGPoint(x: row.frame.minX + 5, y: row.frame.midY)
        let before = try light(at: spot, app)
        row.tap()
        Thread.sleep(forTimeInterval: 4)
        XCTAssertGreaterThan(try light(at: spot, app), before + 10, "那一行还亮着")
        XCTAssertTrue(app.buttons["project.back"].exists, "返回键先到")
        XCTAssertTrue(app.buttons["project.more"].exists, "右上角的键先到")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch.exists, "标题先到")
        XCTAssertFalse(app.buttons["project.newTranslation"].exists, "里面的还没出来")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 38, dy: 81)).tap()
        XCTAssertTrue(app.buttons["project.back"].waitForNonExistence(timeout: 40), "进来的途中点返回，照样退出去")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(try light(at: spot, app), before, accuracy: 3, "返回以后灭了")
        XCTAssertNil(touches(app).last?["内容"], "没进完就退了，里面的不出来")
        checkWork(touches(app).last ?? [:], "半路")
    }

    /// 快速划列表：从项目那一行起手也不亮、不开。
    func testScrollingDoesNotFlash() {
        let app = open(), from = app.buttons["menu.projectHeader"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        for _ in 1...3 {
            from.press(forDuration: 0, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -160)), withVelocity: 2_000, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 1)
            let back = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35))
            back.press(forDuration: 0, thenDragTo: back.withOffset(CGVector(dx: 0, dy: 300)), withVelocity: 2_000, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 1)
        }
        let all = touches(app)
        XCTAssertTrue(all.contains { $0["作废"] != nil }, "碰着了那一行：\(all)")
        XCTAssertTrue(all.allSatisfy { $0["开"] == nil }, "没开：\(all)")
        XCTAssertTrue(all.allSatisfy { $0["亮"] == nil }, "也没亮：\(all)")
        XCTAssertFalse(app.buttons["project.back"].exists)
    }

    /// 长按是弹菜单，不开那一页。头一下按 3 秒：刚打开的 App 头一次碰会卡住 0.7 秒（52713243079），
    /// 按 1.4 秒时等 App 醒过来手指已经抬了，菜单没有机会弹。碰过一次就不卡了，第二下按 1.4 秒照样要弹。
    func testHoldingOpensTheMenuOnly() {
        let app = open()
        for seconds in [3, 1.4] {
            app.buttons["menu.projectHeader"].firstMatch.press(forDuration: seconds)
            XCTAssertTrue(app.buttons["编辑项目"].waitForExistence(timeout: 10), "按 \(seconds) 秒：长按菜单")
            XCTAssertFalse(app.buttons["project.back"].exists, "按 \(seconds) 秒")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
            XCTAssertTrue(app.buttons["编辑项目"].waitForNonExistence(timeout: 10), "按 \(seconds) 秒：菜单收走")
            Thread.sleep(forTimeInterval: 1.5)
        }
        let all = touches(app).filter { $0["作废"] != nil || $0["开"] != nil }
        XCTAssertEqual(all.count, 2, "两下都记到了：\(all)")
        XCTAssertTrue(all.allSatisfy { $0["作废"] != nil && $0["开"] == nil }, "\(all)")
    }

    /// 按了 1.4 秒，但 App 从碰到起就卡住，松手以后才醒：这一下不是点，不能把项目打开。
    func testALatePressIsNotATap() {
        let app = open(["-LTHog", "2"])
        app.buttons["menu.projectHeader"].firstMatch.press(forDuration: 1.4)
        Thread.sleep(forTimeInterval: 4)
        let marks = touches(app).first ?? [:]
        XCTAssertFalse(app.buttons["project.back"].exists, "没开那一页")
        XCTAssertNotNil(marks["作废"], "\(marks)")
        XCTAssertNil(marks["开"], "\(marks)")
    }

    /// 记录那几行也一样（52775633971：按了 1 秒，没弹菜单，把记录打开了）：侧边菜单里的、历史列表里的。
    func testALatePressOnARecordIsNotATap() {
        let app = open(["-LTHoldStall", "2"])
        let rows = app.buttons.matching(identifier: "menu.recent"), seen = (0..<rows.count).filter { rows.element(boundBy: $0).isHittable }
        XCTAssertGreaterThan(seen.count, 1)
        // 看得见的头一条和最后一条：项目里的、「最近使用」里的。
        for index in [seen[0], seen[seen.count - 1]] {
            let row = rows.element(boundBy: index)
            row.press(forDuration: 1.4)
            Thread.sleep(forTimeInterval: 4)
            // 菜单要是弹出来了，点空处收掉；没弹就别点，免得点到别的行。
            if app.buttons["删除会话"].exists {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
                Thread.sleep(forTimeInterval: 4)
            }
            XCTAssertTrue(row.exists && row.isHittable, "第 \(index) 行：还在菜单里，没打开那条记录")
        }
        app.terminate()
        app.launchArguments = ["-LTScreen", "archive-list", "-LTRich", "YES", "-LTHoldStall", "2", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let entry = app.buttons.matching(identifier: "history.row").element(boundBy: 1)
        XCTAssertTrue(entry.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        entry.press(forDuration: 1.4)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(app.buttons["archive.record.back"].exists, "没打开那条记录")
    }

    /// App 卡住时在一行上划一下（挪 40），不是点，哪个列表都不能把它打开。真的点一下，卡住了也照样打开。
    func testALateSwipeOnARowIsNotATap() {
        continueAfterFailure = false
        // 能长按的那几行（菜单、历史列表）卡住时菜单可能先弹出来，这里不看「真的点一下」。
        for (screen, id, back, taps) in [("side-menu", "menu.recent", "archive.record.back", false), ("side-menu", "menu.projectHeader", "project.back", false),
                                         ("archive-list", "history.row", "archive.record.back", false), ("archive-search", "archive.search.result", "archive.record.back", true),
                                         ("projects", "projects.row", "project.back", true), ("project-page", "project.record", "archive.record.back", true)] {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", screen, "-LTHoldStall", "1.5", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let row = app.buttons.matching(identifier: id).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 30), "\(screen) 的 \(id)")
            Thread.sleep(forTimeInterval: 1.5)
            let from = row.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            from.press(forDuration: 0, thenDragTo: from.withOffset(CGVector(dx: 40, dy: 0)), withVelocity: 1_500, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 4)
            XCTAssertFalse(app.buttons[back].exists, "\(screen) 的 \(id)：划一下没打开")
            if taps {
                row.tap()
                XCTAssertTrue(app.buttons[back].waitForExistence(timeout: 20), "\(screen) 的 \(id)：真的点一下，卡住了也打开")
            }
            app.terminate()
        }
    }

    /// 录音详情里的「删除整段，分段留着」：没有再问一次，也撤不回来。App 卡住时从它上面划过去，横着竖着都不能删；真的点一下才删，分段还在。
    func testALateSwipeDoesNotDeleteTheJoinedRecording() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "archive-record", "-LTTakes", "YES", "-LTHoldStall", "1.5", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let join = app.buttons["archive.takes.join"], remove = app.buttons["archive.takes.remove"], whole = app.buttons["archive.take.all"]
        // 竖着划完页面自己会往下滑一截，键可能到了屏幕上面：看它在哪边，往那边找。
        func show(_ key: XCUIElement) {
            for _ in 0..<6 where !key.isHittable {
                if key.exists, key.frame.midY < app.frame.midY {
                    app.swipeDown(velocity: .slow)
                } else {
                    app.swipeUp(velocity: .slow)
                }
                Thread.sleep(forTimeInterval: 3)
            }
            XCTAssertTrue(key.isHittable, "\(key) 点得到")
        }
        XCTAssertTrue(join.waitForExistence(timeout: 30), "有两段，能合成")
        // 两段都压好了才能合成。
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in join.isEnabled }, object: nil)
        XCTAssertTrue(XCTWaiter().wait(for: [ready], timeout: 60) == .completed || join.isEnabled, "两段都压好了")
        show(join)
        join.tap()
        XCTAssertTrue(whole.waitForExistence(timeout: 60), "拼好了整段")
        for way in [CGVector(dx: 40, dy: 0), CGVector(dx: 0, dy: -40)] {
            Thread.sleep(forTimeInterval: 2)
            show(remove)
            let from = remove.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            from.press(forDuration: 0, thenDragTo: from.withOffset(way), withVelocity: 1_500, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 4)
            XCTAssertTrue(whole.exists && remove.exists, "划 (\(Int(way.dx)), \(Int(way.dy)))：整段还在")
        }
        show(remove)
        remove.tap()
        XCTAssertTrue(whole.waitForNonExistence(timeout: 20), "真的点一下才删")
        XCTAssertTrue(app.buttons["archive.take.1"].exists && app.buttons["archive.take.2"].exists, "分段都还在")
    }

    /// 进来的途中又点另一行：还是那一页，只进一次。
    func testTwoRowsOpenOnePage() {
        let app = open(["-LTEdgeSlow", "50"] + Self.patient), rows = app.buttons.matching(identifier: "menu.projectHeader")
        XCTAssertGreaterThan(rows.count, 1)
        let first = rows.element(boundBy: 0), title = first.label.replacingOccurrences(of: "项目：", with: "")
        let second = rows.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
        first.tap()
        second.tap()
        XCTAssertTrue(app.buttons["project.newTranslation"].waitForExistence(timeout: 40))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch.exists, "是先点的那个")
        leaveSlowly(app)
        checkWork(touches(app).first ?? [:], "连点两行")
        XCTAssertEqual(value(app, "debug.edge").components(separatedBy: " | ").filter { !$0.isEmpty }.map { String($0.prefix(1)) }, ["进", "出"])
    }

    /// 「减弱动态效果」：不滑，淡进来，里面的照样等停稳。
    func testStillFadesIn() {
        let app = open(["-LTEdgeStill", "YES"])
        app.buttons["menu.projectHeader"].firstMatch.tap()
        XCTAssertTrue(app.buttons["project.newTranslation"].waitForExistence(timeout: 20))
        leave(app)
        let marks = touches(app).last ?? [:]
        XCTAssertGreaterThanOrEqual(marks["内容"] ?? 0, marks["停"] ?? .infinity, "\(marks)")
    }

    private func leaveSlowly(_ app: XCUIApplication) {
        app.buttons["project.back"].tap()
        XCTAssertTrue(app.buttons["project.back"].waitForNonExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// 屏幕上这一点有多亮，0–255。
    private func light(at point: CGPoint, _ app: XCUIApplication) throws -> Double {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        let spot = try XCTUnwrap(image.cropping(to: CGRect(x: point.x * scale, y: point.y * scale, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(spot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return bytes[0..<3].map(Double.init).reduce(0, +) / 3
    }
}

import XCTest

/// 从菜单点开的记录、项目：从右边进来，点「‹」也往右边退出去，露出打开的菜单（2026-12-29 Ralph：「改成往右」）。
/// 2026-12-30 起，知道是哪种主屏的记录点了是接着翻，只有以前同步来的还进详情：这里用的都是那种（`-LTOldRecords`）。
/// 看的是屏幕上每一帧画在哪儿（debug.edge），不是只看结果。
final class EdgeDoorUITests: XCTestCase {
    private struct Shot { let x: Int, y: Int, ink: Int }

    private func open(_ args: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "side-menu", "-LTOldRecords", "YES"] + args + ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(part(app, "menu.panel").waitForExistence(timeout: 30))
        settle()
        return app
    }

    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func settle() { Thread.sleep(forTimeInterval: 1.5) }

    /// 每一次进出：名字和逐帧位置。
    private func moves(_ app: XCUIApplication) -> [(name: String, shots: [Shot])] {
        let mark = part(app, "debug.edge")
        XCTAssertTrue(mark.waitForExistence(timeout: 10))
        let text = mark.value as? String ?? ""
        print("EDGE \(text)")
        return text.components(separatedBy: " | ").filter { !$0.isEmpty }.map { piece in
            let words = piece.split(separator: " ").map(String.init)
            return (words[0], words.dropFirst().compactMap { word in
                let n = word.split(separator: ",").compactMap { Int($0) }
                return n.count == 3 ? Shot(x: n[0], y: n[1], ink: n[2]) : nil
            })
        }
    }

    /// 正在半路上的那几帧：离开起点、还没到终点。直接蹦过去的一帧也没有。
    private func between(_ shots: [Shot], width: Int) -> Int { shots.filter { $0.x > 0 && $0.x < width }.count }
    private func fading(_ shots: [Shot]) -> Int { shots.filter { $0.ink > 0 && $0.ink < 100 }.count }

    private func checkIn(_ shots: [Shot], width: Int, _ name: String) {
        XCTAssertGreaterThan(shots.count, 2, "\(name)：看得到进来的过程")
        XCTAssertGreaterThanOrEqual(between(shots, width: width), 2, "\(name)：进来的半路上看得到")
        XCTAssertGreaterThan(shots.first?.x ?? 0, width / 4, "\(name)：从右边进来")
        XCTAssertEqual(shots.last?.x ?? -1, 0, accuracy: 1, "\(name)：停在原位")
        for (a, b) in zip(shots, shots.dropFirst()) { XCTAssertLessThanOrEqual(b.x, a.x + 1, "\(name)：一直往左走，不回弹") }
        XCTAssertTrue(shots.allSatisfy { $0.y == 0 }, "\(name)：不上下动")
    }

    private func checkOut(_ shots: [Shot], width: Int, _ name: String) {
        XCTAssertGreaterThan(shots.count, 2, "\(name)：看得到退出去的过程")
        XCTAssertGreaterThanOrEqual(between(shots, width: width), 2, "\(name)：退出去的半路上看得到")
        XCTAssertGreaterThan(shots.last?.x ?? 0, width * 9 / 10, "\(name)：退到右边外面")
        for (a, b) in zip(shots, shots.dropFirst()) { XCTAssertGreaterThanOrEqual(b.x, a.x - 1, "\(name)：一直往右走，不回弹") }
        XCTAssertTrue(shots.allSatisfy { $0.y == 0 }, "\(name)：不上下动")
    }

    /// 点「‹」：整页往右走，菜单还开着，滚到的地方不变。
    func testBackKeyLeavesToTheRight() {
        let app = open(Self.patient), width = Int(app.frame.width)
        let rows = [(app.buttons.matching(identifier: "menu.recent").firstMatch, "archive.record.back", "记录"),
                    (app.buttons["menu.projectHeader"].firstMatch, "project.back", "项目")]
        for (index, (row, id, name)) in rows.enumerated() {
            let place = row.frame, back = app.buttons[id]
            row.tap()
            XCTAssertTrue(back.waitForExistence(timeout: 10), name)
            settle()
            back.tap()
            XCTAssertTrue(back.waitForNonExistence(timeout: 10), name)
            settle()
            let all = moves(app)
            XCTAssertEqual(all.map(\.name), Array(repeating: ["进", "出"], count: index + 1).flatMap { $0 }, "\(name)：进一次、出一次")
            checkIn(all[index * 2].shots, width: width, name)
            checkOut(all[index * 2 + 1].shots, width: width, name)
            XCTAssertTrue(part(app, "menu.close").isHittable, "\(name)：菜单开着")
            XCTAssertEqual(row.frame.minY, place.minY, accuracy: 1, "\(name)：滚到的地方不变")
            XCTAssertEqual(row.frame.minX, place.minX, accuracy: 1, name)
        }
        checkWork(app)
    }

    /// 测试机忙起来，光排队就能拖过 1 秒，App 照规矩直接显示，量不到滑进来（52775633971：1.008 秒）。看怎么退出去的这两条放到 30 秒，
    /// 改看主线程自己算了多久，还是不许到 1 秒，和 `RowOpenUITests` 一样。真的等了多久，另外几条照旧按 1 秒看。
    private static let patient = ["-LTEdgePatience", "30"]

    /// 点开项目那一次，松手到开始滑，App 自己算了多久。
    private func checkWork(_ app: XCUIApplication) {
        let all = part(app, "debug.row").value as? String ?? "", text = all.components(separatedBy: " | ").last { $0.contains("滑算") } ?? all
        func mark(_ name: String) -> Double? { text.split(separator: " ").first { $0.hasPrefix(name) }.flatMap { Double($0.dropFirst(name.count)) } }
        guard let up = mark("抬算"), let go = mark("滑算") else { return XCTFail("没记到算了多久：\(text)") }
        print(String(format: "EDGE 点开项目，松手到开始滑自己算了 %.3f 秒", go - up))
        XCTAssertLessThan(go - up, 1, "松手到开始滑，App 自己不到 1 秒")
    }

    /// 右滑关掉也只走这一次，不再往下收一遍。
    func testSwipeLeavesOnce() {
        let app = open(), width = Int(app.frame.width), back = app.buttons["archive.record.back"]
        app.buttons.matching(identifier: "menu.recent").firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        settle()
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.55)).withOffset(CGVector(dx: 1, dy: 0))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: app.frame.width * 0.8, dy: 0)))
        XCTAssertTrue(back.waitForNonExistence(timeout: 10))
        settle()
        let all = moves(app)
        XCTAssertEqual(all.map(\.name), ["进", "出"])
        checkOut(all[1].shots, width: width, "右滑")
        XCTAssertTrue(part(app, "menu.close").isHittable)
    }

    /// 连点两下只退一次，第二下也不会点到底下的菜单。
    func testTwoTapsLeaveOnce() {
        let app = open(), back = app.buttons["archive.record.back"]
        app.buttons.matching(identifier: "menu.recent").firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        settle()
        back.doubleTap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 10))
        settle()
        XCTAssertEqual(moves(app).map(\.name), ["进", "出"])
        XCTAssertTrue(part(app, "menu.close").isHittable, "菜单开着")
    }

    /// 画面一直不稳：最多等 1 秒就直接显示，不滑，也不会一直停在菜单上。
    func testShowsAnywayWhenThePhoneStaysBusy() {
        let app = open(["-LTEdgeBusy", "YES"]), back = app.buttons["archive.record.back"]
        for turn in 1...2 {
            app.buttons.matching(identifier: "menu.recent").firstMatch.tap()
            XCTAssertTrue(back.waitForExistence(timeout: 10))
            settle()
            let text = part(app, "debug.edge").value as? String ?? "", last = moves(app).last
            XCTAssertEqual(last?.name, "直接", "第 \(turn) 次：\(text)")
            XCTAssertEqual(last?.shots.last?.x, 0, "停在原位")
            XCTAssertEqual(between(last?.shots ?? [], width: Int(app.frame.width)), 0, "不滑")
            // 「等 1.05 隔 0.07」：超出 1 秒的只能是最后那一帧自己卡住的时间。
            let note = text.components(separatedBy: " ").last { $0.hasPrefix("等") }
            let numbers = note?.dropFirst().components(separatedBy: "隔").compactMap(Double.init) ?? []
            XCTAssertEqual(numbers.count, 2, text)
            if numbers.count == 2 { XCTAssertLessThanOrEqual(numbers[0] - numbers[1], 1.01, "第 \(turn) 次等了 \(numbers[0]) 秒") }
            XCTAssertTrue(app.buttons["archive.more"].isHittable, "挡点按的那层撤了")
            back.tap()
            XCTAssertTrue(back.waitForNonExistence(timeout: 10))
            settle()
        }
    }

    /// 正在进来的时候就点「‹」：接着退出去，不停在半路。
    func testBackWhileComingIn() {
        // 放慢 50 倍，进来走 18 秒。两下之间测试机自己有时隔 9 秒（52544501587），有时只隔 0.6 秒（52563078654，
        // 那时页面还停在右边外面，按设计不收点按）：固定先等 4 秒，第二下才一定落在半路上。
        let app = open(["-LTEdgeSlow", "50"]), back = app.buttons["archive.record.back"]
        let row = app.buttons.matching(identifier: "menu.recent").firstMatch
        let key = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 38, dy: 81))
        row.tap()
        Thread.sleep(forTimeInterval: 4)
        key.tap()
        let isOut = back.waitForNonExistence(timeout: 30)
        settle()
        let all = moves(app)
        XCTAssertTrue(isOut, "退出去了")
        XCTAssertEqual(all.map(\.name), ["进", "出"])
        XCTAssertGreaterThan(all[0].shots.last?.x ?? 0, 0, "点的时候还没进完")
        XCTAssertGreaterThanOrEqual(between(all[0].shots, width: Int(app.frame.width)), 2, "已经在往里走")
        XCTAssertGreaterThan(all[1].shots.last?.x ?? 0, Int(app.frame.width) * 9 / 10)
        XCTAssertTrue(part(app, "menu.close").isHittable)
        XCTAssertTrue(row.isHittable, "菜单还能点")
    }

    /// 页面还没进完，点它右上角的「更多」（画面上那里还是菜单）：什么都不发生；进完了再点才开。
    func testTapWhileComingInDoesNothing() {
        let app = open(["-LTEdgeSlow", "50"]), more = app.buttons["archive.more"], item = app.buttons["编辑标题"]
        let key = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width - 38, dy: 81))
        app.buttons.matching(identifier: "menu.recent").firstMatch.tap()
        Thread.sleep(forTimeInterval: 4)
        key.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(item.exists, "还没进完，点不到")
        Thread.sleep(forTimeInterval: 18)
        XCTAssertFalse(item.exists, "也不会晚一点才弹出来")
        XCTAssertEqual(more.frame.midX, app.frame.width - 38, accuracy: 6, "上面点的就是它")
        key.tap()
        XCTAssertTrue(item.waitForExistence(timeout: 10), "进完了照常能点")
    }

    /// 「减弱动态效果」：不滑，淡进淡出。
    func testStillFades() {
        let app = open(["-LTEdgeStill", "YES"]), back = app.buttons["archive.record.back"]
        app.buttons.matching(identifier: "menu.recent").firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        settle()
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 10))
        settle()
        let all = moves(app)
        XCTAssertEqual(all.map(\.name), ["进", "出"])
        XCTAssertTrue(all.flatMap(\.shots).allSatisfy { $0.x == 0 && $0.y == 0 }, "位置不动")
        XCTAssertLessThan(all[0].shots.first?.ink ?? 100, 90, "淡进来")
        XCTAssertGreaterThanOrEqual(fading(all[0].shots), 1, "淡进来的半路上看得到")
        XCTAssertGreaterThanOrEqual(fading(all[1].shots), 1, "淡出去的半路上看得到")
        XCTAssertLessThan(all[1].shots.last?.ink ?? 100, 20, "淡出去")
        XCTAssertTrue(part(app, "menu.close").isHittable)
    }

    /// 右滑没划够，正弹回去时又划：接着现在的位置走，划够了照样退。
    func testGrabbingItWhileItSpringsBack() {
        let app = open(["-LTEdgeSlow", "50"]), back = app.buttons["archive.record.back"], width = Int(app.frame.width)
        app.buttons.matching(identifier: "menu.recent").firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 18)
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 1, dy: 0))
        // 停住再抬手，只看划了多远：头一次不到一半，弹回；第二次过了一半。
        edge.press(forDuration: 0.02, thenDragTo: edge.withOffset(CGVector(dx: 150, dy: 0)), withVelocity: 600, thenHoldForDuration: 0.3)
        edge.press(forDuration: 0.02, thenDragTo: edge.withOffset(CGVector(dx: 300, dy: 0)), withVelocity: 1200, thenHoldForDuration: 0.2)
        XCTAssertTrue(back.waitForNonExistence(timeout: 40), "划够了就退")
        settle()
        let all = moves(app)
        XCTAssertEqual(all.map(\.name), ["进", "回", "出"])
        checkOut(all[2].shots, width: width, "第二次")
    }

    /// 「减弱动态效果」，淡进来的途中点「‹」：从现在的深浅淡出去，不先跳成全亮。
    func testLeavingWhileItFadesIn() {
        let app = open(["-LTEdgeStill", "YES", "-LTEdgeSlow", "100"])
        app.buttons.matching(identifier: "menu.recent").firstMatch.tap()
        // 淡进来 20 秒：同样先等 4 秒，点在半路上。
        Thread.sleep(forTimeInterval: 4)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 38, dy: 81)).tap()
        let isOut = app.buttons["archive.record.back"].waitForNonExistence(timeout: 40)
        settle()
        let all = moves(app)
        XCTAssertTrue(isOut, "退出去了")
        XCTAssertEqual(all.map(\.name), ["进", "出"])
        let first = all[0].shots.last?.ink ?? 0, out = all[1].shots
        XCTAssertLessThan(first, 100, "点的时候还没淡完")
        XCTAssertGreaterThan(first, 0, "已经在淡进来")
        XCTAssertGreaterThan(out.count, 2)
        XCTAssertLessThanOrEqual(out.map(\.ink).max() ?? 100, first + 8, "没有先跳成全亮")
        XCTAssertLessThan(out.last?.ink ?? 100, 20, "淡出去")
    }

    /// 「在此项目新建翻译」也从这扇门出去，再回到主屏。
    func testNewTranslationLeavesTheSameWay() {
        let app = open(Self.patient), start = app.buttons["project.newTranslation"]
        app.buttons["menu.projectHeader"].firstMatch.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        settle()
        start.tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 10))
        settle()
        let all = moves(app)
        XCTAssertEqual(all.map(\.name), ["进", "出"])
        checkWork(app)
        checkOut(all[1].shots, width: Int(app.frame.width), "新建翻译")
        XCTAssertFalse(part(app, "menu.close").exists && part(app, "menu.close").isHittable, "菜单收起来了")
    }
}

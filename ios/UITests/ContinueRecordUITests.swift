import XCTest

/// 点「最近使用」里的一条，回到那条的主屏接着翻（2026-12-30 Ralph 看过小样定的；「新建翻译」：「当前的也要自动保留啊」）。
/// 存进原来那条、换语言另起一条这些规则在核心包的 ResumedTalkTests、RecordingTakesTests；这里看屏幕上对不对。
final class ContinueRecordUITests: XCTestCase {
    private func open(_ args: [String]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = args + ["-LTKeyIdle", "60", "-LTNoticeIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        return app
    }

    private func openMenuScreen(_ args: [String] = []) -> XCUIApplication {
        let app = open(["-LTScreen", "side-menu"] + args)
        XCTAssertTrue(part(app, "menu.panel").waitForExistence(timeout: 30))
        settle()
        return app
    }

    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func settle() { Thread.sleep(forTimeInterval: 1.5) }

    private func onScreen(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func record(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "menu.recent").matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    private func waitFor(_ message: String, timeout: TimeInterval = 20, _ isTrue: @escaping () -> Bool) {
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in isTrue() }, object: nil)
        if XCTWaiter().wait(for: [expected], timeout: timeout) != .completed { XCTAssertTrue(isTrue(), message) }
    }

    private func shoot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// 点一条，菜单收走。
    private func pick(_ app: XCUIApplication, _ name: String) {
        let row = record(app, name)
        waitFor("点得到「\(name)」") { row.exists && row.isHittable }
        row.tap()
        XCTAssertTrue(part(app, "menu.panel").waitForNonExistence(timeout: 20), "\(name)：菜单收起")
        settle()
        XCTAssertFalse(app.buttons["archive.record.back"].exists, "\(name)：不是滑进详情页")
    }

    private func openMenu(_ app: XCUIApplication, face: Bool) {
        if face {
            app.buttons["f2f.more"].tap()
            XCTAssertTrue(app.buttons["f2f.key.menu"].waitForExistence(timeout: 10))
            app.buttons["f2f.key.menu"].tap()
        } else {
            app.buttons["solo.menu"].tap()
        }
        XCTAssertTrue(part(app, "menu.panel").waitForExistence(timeout: 10))
        settle()
    }

    /// 单向的一条：语言、句子都是那条的，停在最后一句，底下一条「New」，话筒没开。
    func testSoloRecordOpensItsScreen() {
        let app = openMenuScreen()
        app.buttons["展开海防港 · 进口"].tap()
        settle()
        pick(app, "港口提货")
        let current = part(app, "solo.current"), mark = part(app, "newMark")
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        XCTAssertTrue(current.label.contains("海关最近查得比较严"), "停在上次最后一句：\(current.label)")
        XCTAssertTrue(onScreen(app, "这批货为什么延迟了").exists, "前面的也在")
        XCTAssertTrue(mark.exists)
        XCTAssertGreaterThanOrEqual(mark.frame.minY, current.frame.maxY, "画在上次最后一句底下")
        XCTAssertFalse(part(app, "greeting").exists, "问候语不出来")
        shoot("continue-solo")
        // 话筒没开：过几秒也没有新句子。
        Thread.sleep(forTimeInterval: 4)
        XCTAssertTrue(current.label.contains("海关最近查得比较严"), "话筒不自动打开")
    }

    /// 接着说：上次的还在上面；新翻满三句，New 自己没有了，字没有跟着没。
    func testNewMarkLeavesAfterThreeLines() {
        let app = openMenuScreen()
        app.buttons["展开海防港 · 进口"].tap()
        settle()
        pick(app, "港口提货")
        let mark = part(app, "newMark"), current = part(app, "solo.current")
        XCTAssertTrue(mark.waitForExistence(timeout: 10))
        app.buttons["solo.mic"].tap()
        waitFor("有新句子") { current.exists && !current.label.contains("海关最近查得比较严") }
        XCTAssertTrue(mark.exists, "才说一句，还在")
        XCTAssertTrue(mark.waitForNonExistence(timeout: 40), "满三句以后没有了")
        app.buttons["solo.mic"].tap()
        settle()
        XCTAssertTrue(onScreen(app, "海关最近查得比较严").exists, "上次的句子还在上面")
        shoot("continue-solo-after")
    }

    /// 面对面的一条：回到面对面，New 画在两半中间，两边的字各归各边。
    func testFaceRecordOpensItsScreen() {
        let app = openMenuScreen()
        pick(app, "法语")
        XCTAssertTrue(app.buttons["f2f.mic.near"].waitForExistence(timeout: 10), "回到面对面")
        let near = part(app, "f2f.near.current"), far = part(app, "f2f.far.current"), mark = part(app, "newMark")
        XCTAssertTrue(near.waitForExistence(timeout: 10))
        XCTAssertTrue(near.label.contains("走廊尽头左手边"), "我这半是中文：\(near.label)")
        XCTAssertTrue(far.label.contains("Au bout du couloir"), "对方那半是法语：\(far.label)")
        XCTAssertTrue(mark.exists)
        XCTAssertGreaterThan(mark.frame.midY, far.frame.midY, "在对方那半下面")
        XCTAssertLessThan(mark.frame.midY, near.frame.midY, "在我这半上面")
        XCTAssertEqual(mark.frame.midX, app.frame.midX, accuracy: 2)
        shoot("continue-face")
    }

    /// 只开关一下菜单、又点到同一条：照旧，不重新出现。换到另一条再马上点回来：离开不到五分钟，也不出现。
    func testNewMarkOnlyShowsWhenComingBack() {
        let app = openMenuScreen()
        pick(app, "法语")
        let mark = part(app, "newMark")
        XCTAssertTrue(mark.waitForExistence(timeout: 10))
        openMenu(app, face: true)
        XCTAssertTrue(record(app, "法语").exists, "还没接着说，它还在列表里原来的地方")
        XCTAssertFalse(part(app, "menu.ongoing").exists)
        pick(app, "法语")
        XCTAssertTrue(onScreen(app, "走廊尽头左手边").exists, "还是那一条")
        openMenu(app, face: true)
        app.buttons["展开海防港 · 进口"].tap()
        settle()
        pick(app, "港口提货")
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "这一条是第一次点回来")
        openMenu(app, face: false)
        pick(app, "法语")
        XCTAssertTrue(onScreen(app, "走廊尽头左手边").waitForExistence(timeout: 10))
        XCTAssertFalse(mark.exists, "刚离开又回来，不出现")
    }

    /// 正在录音时点「新建翻译」：不问，录音停下来，屏幕清空。
    func testNewTranslationDoesNotAsk() {
        let app = open(["-LTScreen", "f2f-split-live"])
        let key = app.buttons["f2f.record"]
        XCTAssertTrue(key.waitForExistence(timeout: 30))
        key.tap()
        waitFor("开始录音") { key.label == "停止录音" }
        openMenu(app, face: true)
        app.buttons["menu.new"].tap()
        XCTAssertTrue(part(app, "menu.panel").waitForNonExistence(timeout: 20), "直接收起菜单")
        XCTAssertFalse(app.buttons["结束并保存"].exists, "不弹窗")
        waitFor("录音停了") { key.label == "开始录音" }
        XCTAssertTrue(part(app, "f2f.near.bar").waitForNonExistence(timeout: 10), "屏幕清空")
    }

    /// 有没存的句子时单向、面对面互换：不问，直接换过去，换走以前的存好（2026-12-30 Ralph 定）。
    func testSwitchingModesSavesWithoutAsking() {
        for face in [true, false] {
            let app = open(["-LTServer", "YES", "-LTStartMode", face ? "face_to_face" : "solo", "-LTLeftover", face ? "face" : "solo"])
            let away = app.buttons[face ? "f2f.mode.broadcast" : "dial.mode.facetoface"]
            XCTAssertTrue(away.waitForExistence(timeout: 40))
            waitFor("模式键能点", timeout: 40) { away.isHittable }
            settle()
            away.tap()
            let there = app.buttons[face ? "solo.mic" : "f2f.mic.near"]
            waitFor("直接换过去") { there.exists && there.isHittable }
            XCTAssertFalse(app.buttons["结束并保存"].exists, "不弹窗")
            settle()
            XCTAssertFalse(onScreen(app, face ? "第一句面对面" : "第一句单向").exists, "换过来以后屏幕是空的")
            openMenu(app, face: !face)
            let rows = app.buttons.matching(identifier: "menu.recent")
            XCTAssertEqual(rows.count, 1, "存成一条")
            XCTAssertTrue((rows.firstMatch.value as? String ?? "").contains(face ? "面对面" : "单向"))
            app.terminate()
        }
    }

    /// 屏幕上有没存的，点另一条记录：自动存成一条；再点回来，还是那一条，句子不多也不少。
    func testLeavingAndComingBackKeepsOneRecord() {
        let app = open(["-LTServer", "YES", "-LTStartMode", "face_to_face", "-LTLeftover", "both"])
        let key = app.buttons["f2f.more"]
        XCTAssertTrue(key.waitForExistence(timeout: 40))
        waitFor("主屏能点", timeout: 40) { key.isHittable }
        openMenu(app, face: true)
        app.buttons["menu.new"].tap()
        XCTAssertTrue(part(app, "menu.panel").waitForNonExistence(timeout: 20))
        settle()
        openMenu(app, face: true)
        let rows = app.buttons.matching(identifier: "menu.recent")
        XCTAssertEqual(rows.count, 2, "单向、面对面各存一条，没有问")
        let solo = rows.matching(NSPredicate(format: "value CONTAINS '单向'")).firstMatch
        solo.tap()
        XCTAssertTrue(part(app, "menu.panel").waitForNonExistence(timeout: 20))
        XCTAssertTrue(part(app, "solo.current").waitForExistence(timeout: 10), "换到单向")
        XCTAssertTrue(onScreen(app, "第一句单向").exists)
        settle()
        openMenu(app, face: false)
        app.buttons["menu.new"].tap()
        XCTAssertTrue(part(app, "menu.panel").waitForNonExistence(timeout: 20))
        settle()
        openMenu(app, face: false)
        XCTAssertEqual(rows.count, 2, "看了一眼，没有多出一条")
    }

    /// 单向：存档里有这一条，菜单键右边就有详情键，圆心隔 56；点开是这条记录，返回回到主屏。新的一段还没存，没有它；面对面也没有。
    func testDetailKeyOpensTheRecord() {
        let app = openMenuScreen()
        app.buttons["展开海防港 · 进口"].tap()
        settle()
        pick(app, "港口提货")
        let key = app.buttons["solo.detail"], menu = app.buttons["solo.menu"]
        waitFor("详情键出来") { key.exists && key.isHittable }
        settle()
        XCTAssertEqual(key.frame.midX - menu.frame.midX, 56, accuracy: 1)
        XCTAssertEqual(key.frame.midY, menu.frame.midY, accuracy: 1)
        shoot("solo-detail")
        key.tap()
        let back = app.buttons["archive.record.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 20), "打开这条记录")
        settle()
        back.tap()
        waitFor("回到主屏") { !back.exists && key.exists && key.isHittable }
        XCTAssertFalse(part(app, "menu.panel").exists, "不是回到菜单")
        openMenu(app, face: false)
        app.buttons["menu.new"].tap()
        XCTAssertTrue(part(app, "menu.panel").waitForNonExistence(timeout: 20))
        settle()
        XCTAssertFalse(key.exists && key.isHittable, "新的一段还没有详情")
        openMenu(app, face: false)
        pick(app, "法语")
        XCTAssertTrue(app.buttons["f2f.mic.near"].waitForExistence(timeout: 10))
        XCTAssertFalse(key.exists && key.isHittable, "面对面从翻译存档进")
    }

    /// 长的状态胶囊展开时详情键让开，胶囊收成圆它就回来；再点开圆，又让开。
    func testDetailKeyMakesRoomForTheCapsule() {
        // 有没推上去的句子才算满着；停得久一点，不会还没看就自己收成圆。
        let app = openMenuScreen(["-LTUnsynced", "126", "-LTCloudFull", "YES", "-LTNoticeIdle", "60"])
        app.buttons["展开海防港 · 进口"].tap()
        settle()
        pick(app, "港口提货")
        let key = app.buttons["solo.detail"], text = part(app, "capsule.notice.text"), circle = part(app, "capsule.notice.circle")
        XCTAssertTrue(text.waitForExistence(timeout: 20), "云端历史已满")
        settle()
        XCTAssertFalse(key.exists && key.isHittable, "胶囊展开着，详情键融回菜单键")
        shoot("solo-detail-away")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertTrue(circle.waitForExistence(timeout: 10), "点别处，胶囊收成圆")
        waitFor("详情键回来") { key.exists && key.isHittable }
        shoot("solo-detail-back")
        circle.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        settle()
        XCTAssertFalse(key.exists && key.isHittable, "又让开")
    }
}

import XCTest

/// 面对面「滑一滑就专注」第 2 步：底栏什么时候自己收、怎么回来（讨论）。规则本身在核心包 `BarRestTests`，这里看接得对不对。
final class SlideBarUITests: XCTestCase {
    private var app: XCUIApplication!
    /// 底栏收着才有的一块（旁白点它就回来）。
    private var raise: XCUIElement { app.buttons["f2f.raise"] }
    private var record: XCUIElement { app.buttons["f2f.record"] }
    private var near: XCUIElement { app.buttons["f2f.mic.near"] }
    private var bar: XCUIElement { app.descendants(matching: .any)["f2f.near.bar"].firstMatch }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func open(_ screen: String, _ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-LTNoticeIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + more
        app.launch()
        XCTAssertTrue(near.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(raise.exists, "一开始底栏在")
    }

    private func spot(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x / 393, dy: y / 852)) }

    /// 点底下空着的地方（两枚键中间）。
    private func tapEmpty() { spot(170, 799).tap() }

    private func drag(from y: CGFloat, by dy: CGFloat, x: CGFloat = 157) {
        let start = spot(x, y)
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: 200, thenHoldForDuration: 0.5)
    }

    private func isLowered(_ what: String, timeout: TimeInterval = 15) {
        XCTAssertTrue(raise.waitForExistence(timeout: timeout), what)
        let end = Date().addingTimeInterval(10)
        while record.isHittable, Date() < end { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertFalse(record.isHittable, "\(what)：录音键跟着底栏沉下去了")
        XCTAssertTrue(near.isHittable, "\(what)：我的话筒还在")
    }

    private func isRaised(_ what: String) {
        XCTAssertTrue(raise.waitForNonExistence(timeout: 15), what)
        let end = Date().addingTimeInterval(10)
        while !record.isHittable, Date() < end { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertTrue(record.isHittable, what)
    }

    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "bar-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// 我一开口底栏自己沉，说完不回来；点底下空处回来，不误开转盘、不误换模式。
    func testTalkingLowersTheBar() {
        open("f2f-split-live")
        near.press(forDuration: 1.2)
        isLowered("一开口就沉，说完留着")
        XCTAssertEqual(near.value as? String, "按住说话")
        shot("talked")
        Thread.sleep(forTimeInterval: 6)
        XCTAssertTrue(raise.exists, "没在说话，不自己回来")
        tapEmpty()
        isRaised("点空处回来")
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "点一下不开转盘")
        XCTAssertTrue(app.buttons["f2f.mode.broadcast"].exists, "还在面对面")
        Thread.sleep(forTimeInterval: 6)
        XCTAssertFalse(raise.exists, "没在说话，也不自己收")
        shot("raised")
    }

    /// 锁着说话时把底栏叫出来，过 4 秒没碰再收；话筒一直没断。
    func testComesBackDownWhileTalking() {
        open("f2f-split-live", ["-LTTalkQuiet", "600"])
        let start = near.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: -70, dy: 0)))
        isLowered("按着说的途中就沉了")
        XCTAssertEqual(near.value as? String, "已锁定，正在说", "沉下去的时候手势没断，照样锁得上")
        shot("locked")
        tapEmpty()
        XCTAssertTrue(raise.waitForNonExistence(timeout: 3.5), "点空处叫得出来")
        isLowered("过一会儿没碰，又收了")
        XCTAssertEqual(near.value as? String, "已锁定，正在说", "一直在说")
    }

    /// 还一句都没有，按了一下没说话：底栏沉下去也要回来，不能只剩一句提示。
    func testNothingSaidBringsItBack() {
        open("main-f2f")
        near.press(forDuration: 0.3)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(record.isHittable, "没有字可看，底栏在")
        XCTAssertFalse(raise.exists)
    }

    /// 对方开口，我这边不动。
    func testFarTalkingLeavesTheBar() {
        open("f2f-split-live")
        app.buttons["f2f.mic.far"].press(forDuration: 1.2)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(raise.exists)
        XCTAssertTrue(record.isHittable)
    }

    /// 拖刻度往回翻，底栏收；拖回最新一句，它回来。
    /// 方向和直接拉正文一样：往中线拖（往上）看更早的（`PositionBar.position`）。53159151642 里这条写反了，往下拖，
    /// 本来就停在最新一句，底栏不收是对的。起手避开中线上下各 22 的把手：平时中线在 386，底栏收着时在 426。
    func testScrubbingTheTicks() {
        open("f2f-lines-24")
        drag(from: 540, by: -60, x: 380)
        isLowered("往回翻就收")
        XCTAssertNotEqual(bar.value as? String, "从新到旧第 1 句，共 24 句")
        shot("scrubbed")
        drag(from: 500, by: 160, x: 380)
        isRaised("回到最新一句就回来")
        XCTAssertEqual(bar.value as? String, "从新到旧第 1 句，共 24 句")
    }

    /// 只有一句、没有可翻的，也推得动；点空处回来。
    func testOneSentenceCanStillPush() {
        open("f2f-lines-1")
        drag(from: 640, by: -170)
        isLowered("一句也推得动")
        shot("one")
        tapEmpty()
        isRaised("点空处回来")
    }

    /// 短频快的话筒还没有收起来的样子：先不收。
    func testDuoStaysForNow() {
        open("f2f-lines-24")
        app.buttons["f2f.more"].tap()
        let turn = app.buttons["f2f.key.switch"]
        XCTAssertTrue(turn.waitForExistence(timeout: 5))
        turn.tap()
        Thread.sleep(forTimeInterval: 2.5)
        drag(from: 640, by: -170)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(raise.exists)
    }
}

import XCTest

/// 戴耳机：连上时胶囊问一次怎么戴，收成小圆，点它、滑它随时能换；设置里选每次先用哪种（2026-12-30 Ralph 看过小样定的）。
/// 模拟器插不了耳机，「连上、拔掉」是 App 自己当作的（`-LTEars`）；真的声音从哪边出在 `EchoCheckUITests.testHeadphones` 里查。
final class HeadphoneUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String], screen: String = "main-f2f") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen] + extra
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func leaves(_ element: XCUIElement, within seconds: TimeInterval) {
        wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)], timeout: seconds)
    }

    /// 连上就问；选「一人一只」提示右耳给对方，再收成小圆；点小圆展开，刚才选的还选着。
    func testAsksAndRemembers() {
        let app = launch(["-LTEars", "3", "-LTEarsFresh", "YES", "-LTNoticeIdle", "60"])
        let two = element(app, "capsule.ear.oneEach"), me = element(app, "capsule.ear.onlyMe")
        XCTAssertTrue(two.waitForExistence(timeout: 30), "连上耳机没有问")
        XCTAssertTrue(me.isSelected, "没选过，按「只有我戴」")
        // 刚冒出来的一秒里点不算，和别的胶囊一样。
        sleep(2)
        two.tap()
        let circle = element(app, "capsule.ear.circle")
        XCTAssertTrue(circle.waitForExistence(timeout: 20), "没收成小圆")
        XCTAssertEqual(circle.value as? String, "一人一只")
        circle.tap()
        XCTAssertTrue(two.waitForExistence(timeout: 10), "点小圆没展开")
        XCTAssertTrue(two.isSelected)
        XCTAssertFalse(me.isSelected)
    }

    /// 按在胶囊上往左滑，也能换。
    func testSlides() {
        let app = launch(["-LTEars", "3", "-LTEarsFresh", "YES", "-LTNoticeIdle", "60"])
        let me = element(app, "capsule.ear.onlyMe")
        XCTAssertTrue(me.waitForExistence(timeout: 30))
        sleep(2)
        let start = me.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -100, dy: 0)))
        let circle = element(app, "capsule.ear.circle")
        XCTAssertTrue(circle.waitForExistence(timeout: 20), "滑完没收成小圆")
        XCTAssertEqual(circle.value as? String, "一人一只")
    }

    /// 没人碰就自己收；拔掉耳机，小圆也走。
    func testFoldsByItselfAndLeaves() {
        let app = launch(["-LTEars", "3,40", "-LTEarsFresh", "YES"])
        XCTAssertTrue(element(app, "capsule.ear.onlyMe").waitForExistence(timeout: 30))
        let circle = element(app, "capsule.ear.circle")
        XCTAssertTrue(circle.waitForExistence(timeout: 25), "7 秒后没收成小圆")
        XCTAssertEqual(circle.value as? String, "只有我戴")
        leaves(circle, within: 60)
    }

    /// 单声道的分不了左右：不弹，只留小圆。
    func testMonoOnlyShowsACircle() {
        let app = launch(["-LTEars", "3", "-LTEarsFresh", "YES", "-LTEarsMono", "YES"])
        XCTAssertTrue(element(app, "capsule.ear.circle").waitForExistence(timeout: 30))
        XCTAssertFalse(element(app, "capsule.ear.oneEach").exists)
    }

    /// 单向翻译：说一声「通过耳机播放」，留一个小圆。
    func testSoloTells() {
        let app = launch(["-LTEars", "3"], screen: "main")
        let circle = element(app, "capsule.ear.circle")
        XCTAssertTrue(circle.waitForExistence(timeout: 40))
        XCTAssertEqual(circle.value as? String, "通过耳机播放")
        XCTAssertFalse(element(app, "capsule.ear.oneEach").exists)
        sleep(2)
        XCTAssertEqual(circle.frame.midX, 355, accuracy: 1, "没有提醒，耳机贴最边上")
    }

    /// 单向来了提醒（2026-12-31 Ralph 定）：提醒在右，耳机在左，提醒展开时把它往左推；提醒收成圆，两个圆隔着 56。
    func testSoloEarStaysLeftOfTheNotice() {
        let app = launch(["-LTEars", "3", "-LTNoticeIdle", "20"], screen: "solo-lines-7-rec-offline")
        let notice = element(app, "capsule.notice"), circle = element(app, "capsule.ear.circle"), menu = app.buttons["菜单"]
        XCTAssertTrue(notice.waitForExistence(timeout: 30))
        XCTAssertTrue(circle.waitForExistence(timeout: 40), "放得下，耳机在胶囊左边")
        sleep(2)
        XCTAssertEqual(notice.frame.maxX, 377, accuracy: 1, "提醒一直贴着右边")
        XCTAssertLessThanOrEqual(circle.frame.maxX, notice.frame.minX + 4, "不压在提醒上")
        XCTAssertGreaterThanOrEqual(circle.frame.midX - 22, menu.frame.maxX + 11, "不碰菜单键")
        keep(app, "solo-ear-pushed")
        let round = element(app, "capsule.notice.circle")
        XCTAssertTrue(round.waitForExistence(timeout: 40), "没人碰，提醒收成圆")
        sleep(2)
        XCTAssertEqual(round.frame.midX, 355, accuracy: 1)
        XCTAssertEqual(circle.frame.midX, 299, accuracy: 1)
        keep(app, "solo-ear-beside")
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// 扬声器放给对方听、音量只有一成：灰的说一声，自己走，耳机小圆还在。
    func testQuietSpeakerIsMentioned() {
        // 第 3 秒连上，耳机那团先展开 15 秒，收成圆以后才轮到它，再说 15 秒：测试机忙时十几秒后才开始看，也看得到它来、它走。
        let app = launch(["-LTEars", "3", "-LTEarsQuiet", "YES", "-LTNoticeIdle", "15"])
        let notice = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '手机音量太小'")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 40))
        leaves(notice, within: 20)
        XCTAssertTrue(element(app, "capsule.ear.circle").waitForExistence(timeout: 20))
    }

    /// 连着蓝牙设备才有「当音箱用」，打开就不算耳机；没连时没有。
    func testUsedAsASpeaker() {
        var app = launch(["-LTEars", "YES"], screen: "account")
        XCTAssertTrue(element(app, "settings.headphones").waitForExistence(timeout: 30))
        element(app, "settings.headphones").tap()
        let loud = element(app, "headphones.loud")
        XCTAssertTrue(loud.waitForExistence(timeout: 15))
        XCTAssertEqual(loud.value as? String, "0")
        // 开关画在行的右边。
        func flip() {
            loud.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -39, dy: 0)).tap()
            sleep(1)
        }
        flip()
        XCTAssertEqual(loud.value as? String, "1")
        // 改回来，别影响后面的测试。
        flip()
        XCTAssertEqual(loud.value as? String, "0")
        app.terminate()
        app = launch([], screen: "account")
        XCTAssertTrue(element(app, "settings.headphones").waitForExistence(timeout: 30))
        element(app, "settings.headphones").tap()
        XCTAssertTrue(element(app, "headphones.oneEach").waitForExistence(timeout: 15))
        XCTAssertFalse(element(app, "headphones.loud").exists)
    }

    /// 「左右对调」默认关，打开以后关掉 App 再打开还在。
    func testSwapIsRemembered() {
        func open() -> (swap: XCUIElement, app: XCUIApplication) {
            let app = launch([], screen: "account"), row = element(app, "settings.headphones")
            XCTAssertTrue(row.waitForExistence(timeout: 30))
            row.tap()
            let swap = element(app, "headphones.swap")
            XCTAssertTrue(swap.waitForExistence(timeout: 15))
            return (swap, app)
        }
        // 开关画在行的右边。
        func flip(_ swap: XCUIElement) {
            swap.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -39, dy: 0)).tap()
            sleep(1)
        }
        var page = open()
        XCTAssertEqual(page.swap.value as? String, "0")
        flip(page.swap)
        XCTAssertEqual(page.swap.value as? String, "1")
        page.app.terminate()
        page = open()
        XCTAssertEqual(page.swap.value as? String, "1", "没存住")
        // 改回来，别影响后面的测试。
        flip(page.swap)
        XCTAssertEqual(page.swap.value as? String, "0")
    }

    /// 选了「一人一只」以后新建翻译：回到设置里的默认，不重新问，只换小圆。
    func testNewTranslationGoesBackToTheUsual() {
        let app = launch(["-LTEars", "3", "-LTEarsFresh", "YES", "-LTNoticeIdle", "60"])
        let two = element(app, "capsule.ear.oneEach"), circle = element(app, "capsule.ear.circle")
        XCTAssertTrue(two.waitForExistence(timeout: 30))
        sleep(2)
        two.tap()
        XCTAssertTrue(circle.waitForExistence(timeout: 20))
        XCTAssertEqual(circle.value as? String, "一人一只")
        app.buttons["f2f.more"].tap()
        XCTAssertTrue(app.buttons["f2f.key.menu"].waitForExistence(timeout: 10))
        app.buttons["f2f.key.menu"].tap()
        let new = element(app, "menu.new")
        XCTAssertTrue(new.waitForExistence(timeout: 15))
        new.tap()
        XCTAssertTrue(circle.waitForExistence(timeout: 15))
        wait(for: [expectation(for: NSPredicate(format: "value == '只有我戴'"), evaluatedWith: circle)], timeout: 10)
        XCTAssertFalse(two.exists, "不重新问")
    }

    /// 设置里换了，关掉再打开还在。
    func testSettingsPage() {
        func open() -> (one: XCUIElement, two: XCUIElement, app: XCUIApplication) {
            let app = launch([], screen: "account"), row = element(app, "settings.headphones")
            XCTAssertTrue(row.waitForExistence(timeout: 30))
            row.tap()
            let two = element(app, "headphones.oneEach")
            XCTAssertTrue(two.waitForExistence(timeout: 15))
            return (element(app, "headphones.onlyMe"), two, app)
        }
        var page = open()
        page.one.tap()
        XCTAssertTrue(page.one.isSelected)
        page.two.tap()
        XCTAssertTrue(page.two.isSelected)
        XCTAssertFalse(page.one.isSelected)
        page.app.terminate()
        page = open()
        XCTAssertTrue(page.two.isSelected, "没存住")
        // 换回来，别影响后面的测试。
        page.one.tap()
        XCTAssertTrue(page.one.isSelected)
    }
}

import XCTest

/// 面对面的短频快：换用法、一只手指换人说、翻正、左手（2026-12-29 Ralph 定）。
/// 预览里没有真的声音：我说完最新一句是「好的，我马上整理。」，对方说完是「一共需要几份？」，靠它看刚才算谁说的。
final class DuoUITests: XCTestCase {
    private var app: XCUIApplication!
    private var more: XCUIElement { app.buttons["f2f.more"] }
    private var turn: XCUIElement { app.buttons["f2f.key.switch"] }
    private var near: XCUIElement { app.buttons["f2f.mic.near"] }
    private var far: XCUIElement { app.buttons["f2f.duo.far"] }
    private var flip: XCUIElement { app.buttons["f2f.flip"] }
    private var farMic: XCUIElement { app.buttons["f2f.mic.far"] }
    private var latest: XCUIElement { app.staticTexts["f2f.near.current"] }
    private let mine = "好的，我马上整理。", theirs = "一共需要几份？"

    override func setUp() { continueAfterFailure = true }

    private func open(_ screen: String, _ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-LTKeyIdle", "60", "-LTPanelIdle", "120", "-LTTalkQuiet", "120",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func middle(_ element: XCUIElement) -> XCUICoordinate {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    /// 按住我的话筒 0.5 秒，横着滑 `dx`，停 `hold` 秒再松手。
    private func talk(_ dx: CGFloat = 0, hold: Double = 0.8) {
        let start = middle(near)
        start.press(forDuration: 0.5, thenDragTo: start.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: 200, thenHoldForDuration: hold)
    }

    private func reads(_ text: String, _ note: String, line: UInt = #line) {
        let hit = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: latest)
        // 到点再看最后一眼：读到一半的那次会作废。
        XCTAssertTrue(XCTWaiter().wait(for: [hit], timeout: 8) == .completed || (latest.exists && latest.label.contains(text)), "\(note)，现在是「\(latest.exists ? latest.label : "没有")」", line: line)
    }

    private func switchOver() {
        more.tap()
        XCTAssertTrue(turn.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        turn.tap()
        Thread.sleep(forTimeInterval: 1.8)
    }

    /// 讨论：标志键里多一枚，在最左边；点了换成短频快，正上方变成录音键；再点换回来，一切照旧。
    func testSwitchingThereAndBack() {
        open("f2f-split-live")
        let unit = app.frame.width / 393
        let nearHome = near.frame, farHome = farMic.frame
        XCTAssertFalse(far.exists)
        XCTAssertFalse(flip.exists)
        more.tap()
        XCTAssertTrue(turn.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertEqual(turn.label, "换成短频快")
        XCTAssertTrue(app.buttons["f2f.key.menu"].exists)
        XCTAssertFalse(app.buttons["f2f.key.zoom"].exists, "讨论里正上方没有键")
        XCTAssertLessThan(turn.frame.midX, app.buttons["f2f.key.menu"].frame.midX - 40 * unit, "永远在最左边")
        shoot("讨论-小键展开")
        turn.tap()
        Thread.sleep(forTimeInterval: 1.8)
        shoot("短频快")
        XCTAssertTrue(far.exists)
        XCTAssertTrue(flip.exists)
        XCTAssertFalse(farMic.exists, "左上角收成了翻正")
        XCTAssertFalse(app.buttons["f2f.record"].exists, "录音键收进标志键")
        XCTAssertEqual(far.frame.midX, near.frame.midX - 105.9 * unit, accuracy: 2)
        XCTAssertEqual(flip.frame.width, 44, accuracy: 1.5)
        more.tap()
        XCTAssertTrue(turn.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertEqual(turn.label, "换成讨论")
        XCTAssertTrue(app.buttons["f2f.key.record"].exists, "正上方是录音键")
        XCTAssertFalse(app.buttons["f2f.key.zoom"].exists, "短频快没有专注")
        shoot("短频快-小键展开")
        turn.tap()
        Thread.sleep(forTimeInterval: 1.8)
        XCTAssertFalse(far.exists)
        XCTAssertFalse(flip.exists)
        XCTAssertTrue(app.buttons["f2f.record"].exists)
        XCTAssertEqual(near.frame.midX, nearHome.midX, accuracy: 1)
        XCTAssertEqual(farMic.frame.midX, farHome.midX, accuracy: 1)
        XCTAssertEqual(farMic.frame.width, farHome.width, accuracy: 1)
        shoot("回到讨论")
    }

    /// 按住是我说；滑过去换对方说；滑过去再滑回来又是我；松手就停，回到我这边。
    func testSlidingChangesWhoTalks() {
        open("f2f-split-live")
        switchOver()
        let unit = app.frame.width / 393
        talk()
        reads(mine, "按住是我说")
        XCTAssertNotEqual(near.value as? String, "正在说", "松手就停")
        talk(-80 * unit)
        reads(theirs, "滑过去是对方说")
        XCTAssertNotEqual(far.value as? String, "正在说")
        talk(-30 * unit)
        reads(mine, "没过界线还是我")
        talk(70 * unit)
        reads(mine, "往反方向滑不换人")
        XCTAssertFalse(app.buttons["f2f.lock.near"].exists, "短频快没有锁")
        XCTAssertFalse(app.buttons["f2f.lock.far"].exists)
    }

    /// 直接按左边那枚不开口，圈只顿一下。
    func testPressingTheirMicOnlyNudges() {
        open("f2f-split-live")
        switchOver()
        talk()
        reads(mine, "先说一句")
        let lines = latest.label
        middle(far).press(forDuration: 0.8)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(latest.label, lines)
        XCTAssertNotEqual(far.value as? String, "正在说")
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "也不会弹出转盘")
    }

    /// 翻正：点一下转过来，再点转回去；按住超过 0.4 秒不算；换回讨论自动转回，再换过来恢复。
    func testFlipping() {
        open("f2f-lines-7-duo")
        let half = app.otherElements["对方看的一半"], away = app.otherElements["对方看的一半（倒置）"]
        XCTAssertEqual(flip.label, "翻正，两半都朝我")
        XCTAssertTrue(away.exists)
        middle(flip).press(forDuration: 0.9)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(flip.label, "翻正，两半都朝我", "按久了不算")
        flip.tap()
        Thread.sleep(forTimeInterval: 1.2)
        XCTAssertEqual(flip.label, "转回去，朝对方")
        XCTAssertTrue(half.exists)
        let text = app.staticTexts["f2f.far.current"]
        XCTAssertGreaterThan(text.frame.minY, flip.frame.maxY, "字不压在翻正键上")
        shoot("翻正")
        switchOver()
        XCTAssertTrue(away.exists, "讨论里总是朝着对方")
        shoot("翻正后回到讨论")
        switchOver()
        XCTAssertEqual(flip.label, "转回去，朝对方", "切回来恢复")
        XCTAssertTrue(half.exists)
        flip.tap()
        Thread.sleep(forTimeInterval: 1.2)
        XCTAssertTrue(away.exists)
    }

    /// 按下以后 App 卡 2 秒，滑过去、松手都在这中间：照样算对方说的。
    func testSlidingCountsWhenThePhoneIsBusy() {
        open("f2f-split-live", ["-LTMicStall", "2"])
        switchOver()
        let unit = app.frame.width / 393
        talk(-80 * unit, hold: 0.3)
        reads(theirs, "滑过去是对方说")
        talk(-30 * unit, hold: 0.3)
        reads(mine, "没过界线还是我")
    }

    /// 讨论里也一样：卡住的时候滑到锁再松手，照样锁上。
    func testLockingCountsWhenThePhoneIsBusy() {
        open("f2f-split-live", ["-LTMicStall", "2"])
        let unit = app.frame.width / 393
        talk(-70 * unit, hold: 0.3)
        XCTAssertTrue(app.buttons["f2f.lock.near"].waitForExistence(timeout: 6), "锁上了")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(near.value as? String, "已锁定，正在说")
    }

    /// 左手：整个对调，往右滑换对方说；讨论不变。
    func testLeftHand() {
        open("f2f-split-live", ["-lt.duo.left", "YES"])
        let unit = app.frame.width / 393
        XCTAssertGreaterThan(near.frame.midX, app.frame.midX, "讨论不受影响")
        switchOver()
        XCTAssertLessThan(near.frame.midX, 60 * unit)
        XCTAssertEqual(far.frame.midX, near.frame.midX + 105.9 * unit, accuracy: 2)
        shoot("短频快-左手")
        talk(80 * unit)
        reads(theirs, "往右滑是对方说")
        talk()
        reads(mine, "按住是我说")
        switchOver()
        XCTAssertGreaterThan(near.frame.midX, app.frame.midX)
    }

    /// 录音键在小键里，录着音切到讨论也不断。
    func testRecordingGoesOnAcrossTheSwitch() {
        open("f2f-split-live")
        switchOver()
        more.tap()
        let record = app.buttons["f2f.key.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertEqual(record.label, "开始录音")
        record.tap()
        let clock = app.staticTexts["f2f.clock"]
        XCTAssertTrue(clock.waitForExistence(timeout: 6), "底栏显示时长")
        Thread.sleep(forTimeInterval: 1.5)
        shoot("短频快-录音")
        switchOver()
        XCTAssertTrue(far.waitForNonExistence(timeout: 4), "换回了讨论")
        XCTAssertTrue(clock.exists, "录音不断")
        XCTAssertEqual(app.buttons["f2f.record"].label, "停止录音")
    }

    /// 讨论里对方锁着时换过来：听完就收锁，左上角再收成圆；这时按我的话筒直接接着说。
    func testLockedLineFinishesFirst() {
        open("f2f-split-live")
        let start = middle(farMic), unit = app.frame.width / 393
        start.press(forDuration: 0.4, thenDragTo: start.withOffset(CGVector(dx: 80 * unit, dy: 0)), withVelocity: 200, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.buttons["f2f.lock.far"].waitForExistence(timeout: 4), "对方锁住了")
        Thread.sleep(forTimeInterval: 0.8)
        switchOver()
        XCTAssertTrue(far.exists, "底栏先换")
        XCTAssertTrue(flip.waitForExistence(timeout: 8), "最多再听 3 秒")
        XCTAssertTrue(app.buttons["f2f.lock.far"].waitForNonExistence(timeout: 4))
        reads(theirs, "对方那句留着")
        talk()
        reads(mine, "接着我说")
    }

    /// 切到单向再回来：单向的底栏和原来一样，回来还是短频快。
    func testSoloIsUntouched() {
        open("main-f2f")
        app.buttons["f2f.mode.broadcast"].tap()
        XCTAssertTrue(app.buttons["solo.mic"].waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1.5)
        let mic = app.buttons["solo.mic"].frame, face = app.buttons["dial.mode.facetoface"].frame
        shoot("单向-从讨论来")
        app.buttons["dial.mode.facetoface"].tap()
        XCTAssertTrue(more.waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1.5)
        switchOver()
        shoot("短频快-问候语")
        app.buttons["f2f.mode.broadcast"].tap()
        XCTAssertTrue(app.buttons["solo.mic"].waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1.5)
        shoot("单向-从短频快来")
        XCTAssertEqual(app.buttons["solo.mic"].frame.midX, mic.midX, accuracy: 0.5)
        XCTAssertEqual(app.buttons["dial.mode.facetoface"].frame.midX, face.midX, accuracy: 0.5)
        app.buttons["dial.mode.facetoface"].tap()
        XCTAssertTrue(far.waitForExistence(timeout: 8), "回来还是短频快")
        XCTAssertTrue(flip.exists)
    }

    /// 截几张停住的样子。
    func testStills() {
        for screen in ["f2f-lines-7-duo", "f2f-lines-7-duo-near", "f2f-lines-7-duo-far", "f2f-lines-7-flip", "f2f-lines-7-duo-fan",
                       "f2f-lines-7-duo-rec", "f2f-lines-7-duo-voice"] {
            open(screen)
            shoot(screen)
            app.terminate()
        }
    }

    /// 设置里的开关：打开再关掉，都记得住。
    func testLeftHandSwitch() {
        app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTOpenSettings", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let row = app.descendants(matching: .any)["settings.leftHand"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        func press() {
            row.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -39, dy: 0)).tap()
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertEqual(row.value as? String, "0", "默认右手")
        press()
        XCTAssertEqual(row.value as? String, "1")
        shoot("设置-左手")
        press()
        XCTAssertEqual(row.value as? String, "0")
    }
}

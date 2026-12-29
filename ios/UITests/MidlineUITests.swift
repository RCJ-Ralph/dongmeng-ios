import XCTest

/// 面对面的中线可以拉（画板「中线可拉」，2026-12-29）。长度按 393×852 画布写，用的时候换算到这台机器。
final class MidlineUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private var line: XCUIElement { app.descendants(matching: .any)["f2f.midline"] }
    private var near: XCUIElement { app.staticTexts["f2f.near.current"] }
    private var far: XCUIElement { app.staticTexts["f2f.far.current"] }
    private var more: XCUIElement { app.buttons["f2f.more"] }
    private var tall: CGFloat { app.frame.height / 852 }

    private func open(_ screen: String = "f2f-lines-7-three", _ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-LTKeyIdle", "60", "-LTPanelIdle", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        XCTAssertTrue(near.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// 按住中线拉 `distance`（屏幕上的点），停 `hold` 秒再抬手，等它停稳。
    private func pull(_ distance: CGFloat, hold: TimeInterval = 0.3) {
        let start = line.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: hold)
        Thread.sleep(forTimeInterval: 1.5)
    }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func say(_ name: String) {
        print("MIDLINE \(name)：屏幕 \(app.frame.size)，中线 \(line.frame.midY / tall)（画布上离正中 \(line.frame.midY / tall - 386.5)），我方那句 \(near.frame)，对方那句 \(far.frame)，商标键 \(more.frame)，对方话筒 \(app.buttons["f2f.mic.far"].frame)")
    }

    /// 停在哪就是哪，不滑不吸；两半的字跟着整块走，不丢、不换。
    func testStopsWhereTheFingerStops() {
        open()
        let from = line.frame.midY, nearFrom = near.frame, farFrom = far.frame, nearText = near.label, farText = far.label
        XCTAssertEqual(from, 386.5 * tall, accuracy: 1.5)
        var moved: CGFloat = 0
        for step in [37 * tall, 41 * tall, -113 * tall, 20 * tall] {
            pull(step)
            moved += step
            say("拉 \(step)")
            XCTAssertEqual(line.frame.midY - from, moved, accuracy: 2, "松手停在哪就是哪")
            XCTAssertEqual(near.frame.minY - nearFrom.minY, moved, accuracy: 2, "我方的字跟着走")
            XCTAssertEqual(far.frame.minY - farFrom.minY, moved, accuracy: 2, "对方的字跟着走")
            XCTAssertEqual(near.frame.size.height, nearFrom.size.height, accuracy: 0.5, "不重新断行")
            XCTAssertEqual(far.frame.size.height, farFrom.size.height, accuracy: 0.5)
            XCTAssertEqual(near.label, nearText)
            XCTAssertEqual(far.label, farText)
        }
        let rest = line.frame.midY
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(line.frame.midY, rest, accuracy: 0.5, "不会自己再动")
    }

    /// 只点一下不动；连点两下回正中。
    /// 拉 60：每种屏都在范围里（SE 平时最低只到 77）。
    func testDoubleTapGoesHome() {
        open("f2f-lines-7-three", ["-LTMidlineCount", "YES"])
        defer { print("MIDLINE 触摸 \(app.descendants(matching: .any)["debug.midline"].label)") }
        let from = line.frame.midY
        pull(60 * tall)
        XCTAssertEqual(line.frame.midY - from, 60 * tall, accuracy: 2)
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3)).tap()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(line.frame.midY - from, 60 * tall, accuracy: 2, "只点一下，线回原处")
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).doubleTap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(line.frame.midY, from, accuracy: 1.5, "连点两下回正中")
    }

    /// 手指离开了，手势没说松手：线照样停在松手的地方，再点一下不会被当成接着拖。
    func testStaysPutWhenTheReleaseIsLost() {
        open("f2f-lines-7-three", ["-LTMidlineCount", "YES", "-LTMidlineLost", "YES"])
        defer { print("MIDLINE 触摸 \(app.descendants(matching: .any)["debug.midline"].label)") }
        let from = line.frame.midY
        pull(60 * tall)
        XCTAssertEqual(line.frame.midY - from, 60 * tall, accuracy: 2)
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3)).tap()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(line.frame.midY - from, 60 * tall, accuracy: 2, "点一下，线回原处")
        pull(-40 * tall)
        XCTAssertEqual(line.frame.midY - from, 20 * tall, accuracy: 2, "接着还能再拉")
    }

    func testReleaseOrder() {
        open("f2f-lines-7-three", ["-LTMidlineCount", "YES"])
        for round in 1...100 {
            pull(round % 2 == 0 ? -40 : 40)
            print("RELEASE 第\(round)遍 \(line.frame.midY)")
        }
        print("MIDLINE 触摸 \(app.descendants(matching: .any)["debug.midline"].label)")
    }

    /// 拉过头会弹回来；两头三行的句子都不被压住。平时和专注都看。
    func testThreeLinesFitAtBothEnds() {
        open()
        for name in ["平时", "专注"] {
            let mic = app.buttons["f2f.mic.far"]
            pull(500 * tall)
            say("\(name)拉到最低")
            keep("\(name)-最低")
            XCTAssertEqual(near.frame.height, 87, accuracy: 8, "这句要正好三行，才量得准")
            XCTAssertLessThanOrEqual(near.frame.maxY, more.frame.minY + 6, "\(name)：我方第三行不被商标键压住")
            let low = line.frame.midY
            pull(60 * tall)
            XCTAssertEqual(line.frame.midY, low, accuracy: 1, "再拉也不过头")
            pull(-700 * tall)
            say("\(name)拉到最高")
            keep("\(name)-最高")
            XCTAssertGreaterThanOrEqual(far.frame.minY, mic.frame.maxY - 6, "\(name)：对方第三行不被话筒压住")
            guard name == "平时" else { break }
            line.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).doubleTap()
            Thread.sleep(forTimeInterval: 1.5)
            focus()
        }
    }

    private func focus() {
        more.tap()
        XCTAssertTrue(app.buttons["f2f.key.zoom"].waitForExistence(timeout: 5))
        app.buttons["f2f.key.zoom"].tap()
        Thread.sleep(forTimeInterval: 2.5)
    }

    /// 专注时拉得更远；退出来夹进平时的范围，再进去还在上次的地方。
    func testFocusRemembersThePlace() {
        open()
        focus()
        XCTAssertEqual(line.frame.midY, 426.5 * tall, accuracy: 1.5)
        pull(500 * tall)
        let deep = line.frame.midY
        say("专注")
        focus()
        let shallow = line.frame.midY
        say("退出专注")
        XCTAssertLessThanOrEqual(near.frame.maxY, more.frame.minY + 6, "夹进平时的范围")
        XCTAssertLessThan(shallow, deep - 40 * tall, "平时的范围比专注小")
        focus()
        XCTAssertEqual(line.frame.midY, deep, accuracy: 1.5, "再进专注，回到上次拉的位置")
    }

    /// 滚字、定位条、横着划开菜单，都和原来一样；起手在中线上横划也能开菜单，中线回原处。
    func testOtherGesturesStillWork() {
        open("f2f-lines-7", ["-LTHandLog", "YES"])
        let from = line.frame.midY, latest = near.label
        let page = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.4, dy: 500 * tall))
        page.press(forDuration: 0.05, thenDragTo: page.withOffset(CGVector(dx: 0, dy: -70)), withVelocity: XCUIGestureVelocity(400), thenHoldForDuration: 0.4)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertNotEqual(near.label, latest, "上下滚字")
        XCTAssertEqual(line.frame.midY, from, accuracy: 1, "滚字不带动中线")

        let bar = app.descendants(matching: .any)["f2f.near.bar"]
        let top = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0)).withOffset(CGVector(dx: 0, dy: 12))
        let read = bar.value as? String
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: -33 * tall)), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.2)
        Thread.sleep(forTimeInterval: 1.2)
        XCTAssertNotEqual(bar.value as? String, read, "定位条最上面一截还是定位条的")
        XCTAssertEqual(line.frame.midY, from, accuracy: 1, "拖定位条不带动中线")

        for y in [460 * tall, line.frame.midY + 8, line.frame.midY + 8, line.frame.midY + 8] {
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: y))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 240, dy: 0)), withVelocity: XCUIGestureVelocity(700), thenHoldForDuration: 0)
            let close = app.descendants(matching: .any)["menu.close"]
            let isOpen = close.waitForExistence(timeout: 5)
            print("MIDLINE 从 \(y) 横划：\(isOpen ? "开了" : "没开") \(app.descendants(matching: .any)["debug.hand"].value ?? "")")
            XCTAssertTrue(isOpen, "从 \(y) 横着划开菜单")
            guard isOpen else { continue }
            Thread.sleep(forTimeInterval: 1.2)
            close.tap()
            Thread.sleep(forTimeInterval: 2)
            XCTAssertEqual(line.frame.midY, from, accuracy: 1, "中线回原处")
        }
    }

    /// 中线拉到最低、最高，碰哪里 App 都好好的，中线下面照样能横着划开菜单。平时和专注都看。
    func testMenuStillOpensAtBothEnds() {
        open()
        for name in ["平时", "专注"] {
            for distance in [500, -700] as [CGFloat] {
                pull(distance * tall)
                let y = line.frame.midY + 40
                let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: y))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 240, dy: 0)), withVelocity: XCUIGestureVelocity(700), thenHoldForDuration: 0)
                let close = app.descendants(matching: .any)["menu.close"]
                XCTAssertTrue(close.waitForExistence(timeout: 5), "\(name)，中线在 \(line.frame.midY)，从 \(y) 横着划开菜单")
                XCTAssertEqual(app.state, .runningForeground)
                guard close.exists else { return }
                Thread.sleep(forTimeInterval: 1.2)
                close.tap()
                Thread.sleep(forTimeInterval: 2)
            }
            if name == "平时" { focus() }
        }
    }

    /// 转盘开着不能拉；关上又能拉。
    func testDialBlocksThePull() {
        open("f2f-lines-7-dial")
        XCTAssertFalse(line.exists, "转盘开着，旁白也不读")
        let from = near.frame.minY
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.4, dy: 386.5 * tall))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 60 * tall)), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.2)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(near.frame.minY, from, accuracy: 1, "转盘开着，拉不动")
        pull(50 * tall)
        XCTAssertEqual(near.frame.minY - from, 50 * tall, accuracy: 2, "转盘收起来就能拉")
    }

    /// 停稳以后不再刷新画面。
    func testStopsDrawingWhenStill() {
        open("f2f-lines-7", ["-LTMidlineCount", "YES"])
        let count = app.descendants(matching: .any)["debug.midline"]
        func frames() -> Int { Int(count.value as? String ?? "") ?? -1 }
        XCTAssertEqual(frames(), 0, "没碰过，一帧都没走")
        pull(70 * tall)
        Thread.sleep(forTimeInterval: 1)
        let after = frames()
        XCTAssertGreaterThan(after, 5, "拉的时候在走")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(frames(), after, "停稳了就歇")
        print("MIDLINE 一共走了 \(after) 帧")
    }

    /// 各种停法拍一张：等界面真的出来、停稳了再拍，不按固定秒数。
    func testPictures() {
        let three = "f2f-lines-7-three", all: [(String, String, String)] = [
            ("top", three, "上400"), ("low", three, "400"), ("focus-top", three + "-focus", "上400"), ("focus-low", three + "-focus", "400"),
            ("low-dial", three + "-dial", "400"), ("low-dial-150", three + "-dial", "100"), ("long-low", "f2f-lines-7-long", "400"),
            ("long-top", "f2f-lines-7-long", "上400"), ("idle-low", "main-f2f", "400"), ("idle-top", "main-f2f", "上400"),
        ]
        for (name, screen, place) in all {
            app = XCUIApplication()
            app.launchArguments = ["-LTScreen", screen, "-LTMidline", place, "-LTKeyIdle", "60", "-LTPanelIdle", "600",
                                   "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            XCTAssertTrue(app.buttons["f2f.more"].waitForExistence(timeout: 60), name)
            Thread.sleep(forTimeInterval: 3)
            keep(name)
        }
    }

    /// 旁白一格 20，读得出两半多大。
    func testVoiceOverAdjusts() {
        open()
        XCTAssertEqual(line.label, "拉动中线，调两半的大小")
        XCTAssertEqual(line.value as? String, "对方一半占 45%，我方一半占 55%")
    }
}

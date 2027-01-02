import XCTest

/// 2026-12-28 晚上 Ralph 真机反馈的几条。
final class BatchTests: XCTestCase {
    private func open(_ args: [String], english: Bool = false) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = args + (english ? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] : ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"])
        app.launch()
        return app
    }

    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func shoot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// 点底栏空白处展开：两边代码都不亮；点一边亮一边。
    func testStripOpensWithNoSideLit() {
        for screen in ["main", "main-f2f"] {
            let app = open(["-LTScreen", screen, "-LTPanelIdle", "120", "-LTSpeechLanguages", "all"])
            XCTAssertTrue(part(app, "f2f.targetCode").waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 2)
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 196, dy: 735)).tap()
            XCTAssertTrue(part(app, "dial.selectedLanguage").waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 1.5)
            let left = part(app, "dial.sourceCode"), right = part(app, "dial.targetCode")
            shoot("side-\(screen)-none")
            XCTAssertFalse(left.isSelected || right.isSelected, "\(screen)：没点哪一边就都不亮")
            left.tap()
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(left.isSelected && !right.isSelected, "\(screen)：点左边亮左边")
            app.terminate()
        }
    }

    /// 没点哪一边就转：改的是右边，右边亮起来，左边不变。
    func testTurningPicksTheRightSide() {
        let app = open(["-LTScreen", "main", "-LTPanelIdle", "120", "-LTSpeechLanguages", "all"])
        XCTAssertTrue(part(app, "f2f.targetCode").waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 196, dy: 735)).tap()
        let name = part(app, "dial.selectedLanguage")
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        let left = part(app, "dial.sourceCode"), right = part(app, "dial.targetCode")
        let was = (left: left.label, right: right.label), from = app.coordinate(withNormalizedOffset: .zero)
        func spot(_ degrees: CGFloat) -> XCUICoordinate {
            let radians = degrees * .pi / 180
            return from.withOffset(CGVector(dx: 196.5 + 266 * sin(radians), dy: 822 - 266 * cos(radians)))
        }
        spot(18).press(forDuration: 0.1, thenDragTo: spot(-18))
        Thread.sleep(forTimeInterval: 2)
        shoot("side-turned")
        XCTAssertTrue(right.isSelected && !left.isSelected)
        XCTAssertNotEqual(right.label, was.right)
        XCTAssertEqual(left.label, was.left)
    }

    /// 快到半夜的记录：时间块不掉出卡片，不压住「翻译记录」。
    func testLateRecordStaysInItsCard() {
        for time in ["23:59", "14:50"] {
            let app = open(["-LTScreen", "archive-record", "-LTRecordAt", time])
            let block = part(app, "record.event"), next = app.staticTexts["翻译记录"].firstMatch
            XCTAssertTrue(block.waitForExistence(timeout: 30))
            XCTAssertTrue(next.waitForExistence(timeout: 10))
            shoot("record-\(time.prefix(2))")
            XCTAssertLessThan(block.frame.maxY, next.frame.minY, time)
            app.terminate()
        }
    }

    /// 「自定义」整页打开，不是弹窗：✕ 在安全区下面，点它回设置；添加翻译卡还是从小窗长上来。
    func testCustomOpensFullScreen() {
        let app = open(["-skipLogin", "-LTCards", "4", "-LTPanelIdle", "120", "-LTSpeechLanguages", "all"])
        let menu = part(app, "solo.menu")
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        menu.tap()
        for id in ["menu.account", "settings.custom"] {
            let row = part(app, id)
            XCTAssertTrue(row.waitForExistence(timeout: 10), id)
            Thread.sleep(forTimeInterval: 1.2)
            row.tap()
        }
        let small = part(app, "custom.add")
        XCTAssertTrue(small.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        shoot("custom-page")
        let frames = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'custom.card.'"))
        XCTAssertGreaterThan(frames.count, 0)
        small.tap()
        let save = part(app, "custom.save")
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        shoot("custom-window")
        part(app, "custom.cancel").tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        shoot("custom-back")
    }

    /// 从菜单进去的几页，返回都回到菜单，不是主屏。
    func testPagesFromMenuGoBackToMenu() {
        let app = open(["-LTScreen", "side-menu", "-LTRich", "YES"])
        let key = part(app, "menu.close")
        XCTAssertTrue(key.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        for (row, close) in [("menu.archive", "archive.close"), ("menu.projects", "projects.close"), ("menu.account", "settings.close")] {
            part(app, row).tap()
            let back = part(app, close)
            XCTAssertTrue(back.waitForExistence(timeout: 10), row)
            Thread.sleep(forTimeInterval: 1.5)
            shoot("full-\(row)")
            // 全屏：关闭键都在同一行，中心离屏幕顶 82。
            XCTAssertEqual(back.frame.midY, 82, accuracy: 1.5, row)
            back.tap()
            XCTAssertTrue(back.waitForNonExistence(timeout: 10), row)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue(key.exists && key.isHittable, "\(row)：要回到菜单")
        }
        shoot("back-in-menu")
    }

    /// 设置里的每一页都是整屏，返回一层层退。
    func testSettingsPagesAreFullScreen() {
        let app = open(["-LTScreen", "side-menu"])
        let account = part(app, "menu.account")
        XCTAssertTrue(account.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        account.tap()
        for row in ["settings.profile", "settings.custom", "settings.security", "settings.about", "settings.subscription"] {
            let entry = part(app, row)
            XCTAssertTrue(entry.waitForExistence(timeout: 10), row)
            Thread.sleep(forTimeInterval: 1)
            entry.tap()
            Thread.sleep(forTimeInterval: 1.5)
            shoot("full-\(row)")
            XCTAssertFalse(entry.exists && entry.isHittable, "\(row)：没进去")
            let close = part(app, "plans.close")
            if close.exists { close.tap() } else if part(app, "settings.back").exists { part(app, "settings.back").tap() } else { app.navigationBars.buttons.firstMatch.tap() }
        }
    }

    /// 单向的问候语在空白正中：胶囊几行、面板开没开、专注，都按规则让位。面对面不动。
    func testGreetingSitsInTheMiddle() {
        for (cards, rows) in [("0", 0), ("3", 1), ("5", 1), ("6", 2), ("9", 3)] {
            let app = open(["-LTScreen", "main", "-LTCards", cards, "-LTPanelIdle", "120", "-LTSpeechLanguages", "all"])
            let words = part(app, "greeting")
            XCTAssertTrue(words.waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 2)
            let size = app.frame.size, sy = size.height / 852, bar = size.height - 151 * size.width / 393
            let room: CGFloat = rows == 0 ? 0 : CGFloat(rows) * 52 - 8 + 12
            XCTAssertEqual(words.frame.midY, (59 * sy + bar - room) / 2, accuracy: 6, "\(cards) 张卡")
            shoot("greeting-\(cards)")
            if cards == "9" {
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: size.width / 2, dy: size.height - 117)).tap()
                Thread.sleep(forTimeInterval: 2)
                shoot("greeting-dial")
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: size.width / 2, dy: 200)).tap()
                Thread.sleep(forTimeInterval: 2)
            }
            // 还没有字幕可看，往下拉底栏也不收，问候语不动（2026-12-31 起没有缩放键，往回翻才收）。
            let middle = words.frame.midY
            app.pullSolo()
            Thread.sleep(forTimeInterval: 2)
            shoot("greeting-pulled-\(cards)")
            XCTAssertFalse(app.buttons["solo.raise"].exists, "没有字幕，底栏不收")
            XCTAssertEqual(words.frame.midY, middle, accuracy: 1, "问候语不跟着动")
            app.terminate()
        }
    }

    private func slide(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat, by move: CGVector, _ speed: XCUIGestureVelocity = .default) {
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(move), withVelocity: speed, thenHoldForDuration: 0)
    }

    /// 23 点以后「现在」那条线还在。只拍图，人来看。
    func testNowLineLateAtNight() {
        for time in ["23:05", "23:40"] {
            let app = open(["-LTScreen", "archive-day", "-LTNow", time])
            XCTAssertTrue(part(app, "archive.day.pages").waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 2)
            for _ in 0..<3 { app.swipeUp(velocity: .fast) }
            Thread.sleep(forTimeInterval: 1.5)
            shoot("now-\(time.prefix(2))\(time.suffix(2))")
            app.terminate()
        }
    }

    /// 历史列表、月历下面的记录条、长按和左滑。只拍图，人来看；行为在 InteractionTests 里查。
    func testArchivePictures() {
        for screen in ["history", "archive-list", "archive-year", "archive-search"] {
            let app = open(["-LTScreen", screen, "-LTRich", "YES"])
            Thread.sleep(forTimeInterval: 5)
            shoot("list-\(screen)")
            if screen == "archive-list" {
                let row = app.buttons.matching(identifier: "history.row").element(boundBy: 1)
                XCTAssertTrue(row.waitForExistence(timeout: 10))
                row.swipeLeft()
                Thread.sleep(forTimeInterval: 1)
                shoot("list-swiped")
                // 往回滑收起来：点别处会点到别的记录，进了详情。
                row.swipeRight()
                Thread.sleep(forTimeInterval: 1)
                row.press(forDuration: 1.2)
                Thread.sleep(forTimeInterval: 1.5)
                shoot("list-held")
            }
            app.terminate()
        }
    }

    /// 历史列表里在一条记录上往右划，松手不能打开它；点一下照样打开。
    func testSwipingAHistoryRowDoesNotOpenIt() {
        let app = open(["-LTScreen", "archive-list", "-LTRich", "YES"])
        let row = app.buttons.matching(identifier: "history.row").element(boundBy: 1), back = part(app, "archive.record.back")
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        let y = row.frame.midY
        for (speed, name) in [(XCUIGestureVelocity.slow, "慢"), (.default, "中"), (.fast, "快")] {
            slide(app, 120, y, by: CGVector(dx: 180, dy: 0), speed)
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertFalse(back.exists, "\(name)：往右划打开了记录｜\(part(app, "debug.pageSwipe").value as? String ?? "没有记录")")
            guard !back.exists else { return }
        }
        row.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 10), "点一下要打开")
    }

    /// 两张手牌的胶囊：几行、面对面、没存成卡的。
    func testHandPictures() {
        for screen in ["main-cards", "main-f2f-cards", "main-dial"] {
            let app = open(["-LTScreen", screen, "-LTCards", "8", "-LTSpeechLanguages", "all"])
            Thread.sleep(forTimeInterval: 5)
            shoot("hand-\(screen)")
            app.terminate()
        }
    }

    /// 真开场进主屏，录像看胶囊是不是和问候语、按键一起到。
    func testOpeningForVideo() {
        for _ in 0..<2 {
            let app = open(["-skipLogin", "-LTOpening", "-LTCards", "5", "-LTPanelIdle", "120", "-LTSpeechLanguages", "all"], english: true)
            Thread.sleep(forTimeInterval: 8)
            XCTAssertTrue(part(app, "greeting").exists)
            app.terminate()
        }
    }

    /// 单向和面对面来回切两遍，录像看商标键长出来、胶囊化开。
    func testSwitchForVideo() {
        let app = open(["-skipLogin", "-LTCards", "8", "-LTPanelIdle", "2", "-LTSpeechLanguages", "all"], english: true)
        let face = part(app, "dial.mode.facetoface"), solo = part(app, "f2f.mode.broadcast")
        XCTAssertTrue(face.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 6)
        for _ in 0..<2 {
            face.tap()
            Thread.sleep(forTimeInterval: 4)
            XCTAssertTrue(app.buttons["f2f.more"].exists)
            solo.tap()
            Thread.sleep(forTimeInterval: 4)
        }
    }
}

import XCTest

/// 在模拟器里点按和拖动。截图写到仓库的 screenshots/，CI 会一并上传。
final class InteractionTests: XCTestCase {
    private var shotDir: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("screenshots")
    }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(at: shotDir, withIntermediateDirectories: true)
    }

    func testDragOnDialChangesSelection() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTArc", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-LTPanelIdle", "120"]
            + Self.allLanguages
        app.launch()

        let letter = app.descendants(matching: .any)["dial.selectedLetter"]
        XCTAssertTrue(letter.waitForExistence(timeout: 8))
        save(app, "solo-arc.png")

        app.descendants(matching: .any)["dial.targetCode"].tap()
        let language = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(language.waitForExistence(timeout: 4))
        let beforeLetter = letter.label
        let beforeName = language.label
        save(app, "before-drag.png")

        // 字母环：手指逆时针绕约 50°，字母环跟着转约 6 个字母，松手外圈转到那个字母下的语言。
        dragAroundDial(app, radius: 200, from: -25, to: 25)
        let letterMoved = NSPredicate { _, _ in
            letter.label != beforeLetter && language.label != beforeName
        }
        awaits(for: letterMoved, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        save(app, "after-drag.png")

        // 外圈语言名：手指顺时针绕约 36°，语言名 1:1 跟手，松手吸到最近的语言。
        let ringBefore = language.label
        dragAroundDial(app, radius: 266, from: -18, to: 18)
        let ringMoved = NSPredicate { _, _ in language.label != ringBefore }
        awaits(for: ringMoved, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        save(app, "after-ring-drag.png")
    }

    /// 只有弧形时拖字母环：语言环跟着长出来，松手选中那个字母下的语言（设计稿 ddown：拖字母环时转盘没开就打开）。
    func testDraggingLetterRingOpensDial() {
        let app = launch(skipLogin: true, allLanguages: true, panelIdle: 120)
        let letter = app.descendants(matching: .any)["dial.selectedLetter"]
        XCTAssertTrue(letter.waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].isHittable, "弧形上没有语言环")
        let beforeLetter = letter.label
        dragAroundDial(app, radius: 200, from: -25, to: 25)
        let language = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(language.waitForExistence(timeout: 4), "拖字母环应当打开转盘")
        let moved = NSPredicate { _, _ in letter.label != beforeLetter }
        awaits(for: moved, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        save(app, "letter-drag-opens-dial.png")
    }

    /// 字母环两头不接：从 Y 往 Z 那边拖过头，停在 Z（中文），不会绕到 A。
    func testLetterRingDoesNotWrapPastZ() {
        let app = launch(skipLogin: true, allLanguages: true, panelIdle: 120)
        let letter = app.descendants(matching: .any)["dial.selectedLetter"]
        XCTAssertTrue(letter.waitForExistence(timeout: 8))
        XCTAssertEqual(letter.label, "Y")
        // 手指逆时针绕约 60°（+30° 到 −30°）：字母往后约 7 个，过了 Z 有阻尼，松手停在 Z。
        // 中文正好是源语言，选它会两边对调，目标变成 CHN。
        dragAroundDial(app, radius: 200, from: 30, to: -30)
        let landed = NSPredicate { _, _ in letter.label == "Z" }
        awaits(for: landed, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        XCTAssertEqual(code(app.descendants(matching: .any)["dial.targetCode"]), "CHN")
        save(app, "letter-drag-stops-at-z.png")
    }

    func testTapLetterSelectsThatLetter() {
        let app = launch(skipLogin: true, allLanguages: true, panelIdle: 120)
        let selected = app.descendants(matching: .any)["dial.selectedLetter"]
        XCTAssertTrue(selected.waitForExistence(timeout: 8))
        XCTAssertEqual(selected.label, "Y")
        save(app, "tap-letter-before.png")

        app.descendants(matching: .any)["dial.letter.X"].tap()
        let becameX = NSPredicate { _, _ in selected.label == "X" }
        awaits(for: becameX, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        save(app, "tap-letter-after.png")
    }

    /// 点左边 CHN 选源语言：CHN 留在左边变成胶囊，不能飞到右边和 USA 叠在一起（2026-12-16 Ralph 报的 bug）。
    func testSourcePillStaysOnTheLeft() {
        let app = launch(skipLogin: true, panelIdle: 120)
        let source = app.descendants(matching: .any)["dial.sourceCode"]
        let target = app.descendants(matching: .any)["dial.targetCode"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        let middle = app.windows.firstMatch.frame.midX
        source.tap()
        XCTAssertTrue(app.descendants(matching: .any)["dial.selectedLanguage"].waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertLessThan(source.frame.midX, middle)
        XCTAssertGreaterThan(target.frame.midX, middle)
        save(app, "dial-source-open.png")
        // 再点右边换成编辑目标语言，两边还在各自一侧。
        target.tap()
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertLessThan(source.frame.midX, middle)
        XCTAssertGreaterThan(target.frame.midX, middle)
    }

    func testSwapExchangesLanguagesWhenOpenAndClosed() {
        let app = launch(skipLogin: true, panelIdle: 120)
        let source = app.descendants(matching: .any)["dial.sourceCode"]
        let target = app.descendants(matching: .any)["dial.targetCode"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        let left = source.label
        let right = target.label
        XCTAssertNotEqual(left, right)

        target.tap()
        XCTAssertTrue(app.descendants(matching: .any)["dial.selectedLanguage"].waitForExistence(timeout: 4))
        save(app, "swap-open-before.png")
        app.descendants(matching: .any)["dial.swap"].tap()

        let swapped = NSPredicate { _, _ in source.label == right && target.label == left }
        awaits(for: swapped, evaluatedWith: nil)
        waitForAwaited(timeout: 4)

        target.tap()
        let closed = NSPredicate { _, _ in !app.descendants(matching: .any)["dial.selectedLanguage"].exists }
        awaits(for: closed, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        // 收成一条以后写的是完整的语言名。
        let bar = app.descendants(matching: .any)["f2f.targetCode"]
        XCTAssertTrue(bar.waitForExistence(timeout: 4))
        XCTAssertEqual(app.descendants(matching: .any)["f2f.sourceCode"].label, right)
        XCTAssertEqual(bar.label, left)
        Thread.sleep(forTimeInterval: 0.8)
        save(app, "swap-closed-after.png")

        bar.tap()
        let reopened = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 4))
        XCTAssertEqual(reopened.label, "中文")
        let arabic = app.descendants(matching: .any)["阿拉伯语"]
        let vietnamese = app.descendants(matching: .any)["越南语"]
        XCTAssertTrue(arabic.waitForExistence(timeout: 2))
        XCTAssertTrue(vietnamese.waitForExistence(timeout: 2))
        let apart = hypot(arabic.frame.midX - vietnamese.frame.midX, arabic.frame.midY - vietnamese.frame.midY)
        XCTAssertGreaterThan(apart, 36, "交换后再打开，外圈标签叠在一起")
        save(app, "swap-open-after.png")
    }

    func testArchiveFromMenuKeepsGreeting() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let greeting = app.descendants(matching: .any)["greeting"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 8))
        XCTAssertEqual(greeting.label, Self.morning)
        save(app, "main-idle.png")

        // 存档键没有了，从菜单进（2026-12-26 Ralph 定）。
        XCTAssertFalse(app.buttons["dial.archive"].exists)
        app.buttons["菜单"].tap()
        let archive = app.descendants(matching: .any)["menu.archive"]
        XCTAssertTrue(archive.waitForExistence(timeout: 4))
        archive.tap()
        // 存档全屏打开；截图模式的历史是示例数据：有一条改过标题的。
        XCTAssertTrue(app.buttons["港口提货"].waitForExistence(timeout: 4))
        app.buttons["archive.close"].tap()
        // 从菜单进去的，回到菜单（2026-12-28 Ralph 定）。
        closeMenu(app)
        XCTAssertTrue(greeting.waitForExistence(timeout: 4))
        XCTAssertEqual(greeting.label, Self.morning)
    }

    func testLongGreetingStaysCenteredAndDialOpens() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTArc", "-LTGreeting", "Night owl mode",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let greeting = app.descendants(matching: .any)["greeting"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 8))
        XCTAssertEqual(greeting.label, "Night owl mode")
        save(app, "greeting-nightowl.png")
        let oneLine = greeting.frame.height
        app.terminate()

        // 放不下的一句换成两行，字号不变，不超出屏幕。
        app.launchArguments[3] = "Is there anything I can help with?"
        app.launch()
        XCTAssertTrue(greeting.waitForExistence(timeout: 8))
        XCTAssertEqual(greeting.label, "Is there anything I can help with?")
        XCTAssertEqual(greeting.frame.midX, app.frame.midX, accuracy: 1)
        XCTAssertGreaterThan(greeting.frame.height, oneLine * 1.6, "没有换行")
        XCTAssertLessThanOrEqual(greeting.frame.maxX, app.frame.maxX - 16)
        save(app, "greeting-two-lines.png")
        app.terminate()

        let dial = XCUIApplication()
        dial.launchArguments = ["-LTScreen", "main-dial", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        dial.launch()
        XCTAssertTrue(dial.descendants(matching: .any)["dial.selectedLanguage"].waitForExistence(timeout: 8))
        save(dial, "dial-open.png")
    }

    func testOpenDialGreekAndUkrainian() {
        let closed = launch(skipLogin: true, allLanguages: true, panelIdle: 120)
        XCTAssertTrue(closed.descendants(matching: .any)["dial.letter.W"].waitForExistence(timeout: 8))
        closed.descendants(matching: .any)["dial.letter.W"].tap()
        let letter = closed.descendants(matching: .any)["dial.selectedLetter"]
        let target = closed.descendants(matching: .any)["dial.targetCode"]
        let landed = NSPredicate { _, _ in letter.label == "W" && self.code(target) == "UKR" }
        awaits(for: landed, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        closed.terminate()

        let shots = [
            ("el", "希腊语", "zh-Hans", "zh_CN", "dial-greek.png", "X"),
            ("uk", "乌克兰语", "zh-Hans", "zh_CN", "dial-ukrainian.png", "W"),
            ("en", "英语", "zh-Hans", "zh_CN", "dial-english.png", "Y"),
            ("hi", "印地语", "zh-Hans", "zh_CN", "dial-hindi.png", "Y"),
            ("es", "西班牙语", "zh-Hans", "zh_CN", "dial-spanish.png", "X"),
            ("el", "Greek", "en", "en_US", "dial-greek-en.png", "G"),
            ("uk", "Ukrainian", "en", "en_US", "dial-ukrainian-en.png", "U"),
            ("en", "English", "en", "en_US", "dial-english-en.png", "E"),
            ("hi", "Hindi", "en", "en_US", "dial-hindi-en.png", "H"),
            ("es", "Spanish", "en", "en_US", "dial-spanish-en.png", "S"),
        ]
        for (id, name, language, locale, file, letter) in shots {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", "main-dial", "-LTLanguage", id,
                                   "-AppleLanguages", "(\(language))", "-AppleLocale", locale] + Self.allLanguages
            app.launch()
            let label = app.descendants(matching: .any)["dial.selectedLanguage"]
            XCTAssertTrue(label.waitForExistence(timeout: 8), file)
            XCTAssertEqual(label.label, name, file)
            XCTAssertEqual(app.descendants(matching: .any)["dial.selectedLetter"].label, letter, file)
            let pill = app.descendants(matching: .any)["dial.targetCode"]
            XCTAssertEqual(pill.label, name, "\(file) 旁白读语言名")
            XCTAssertEqual(code(pill).count, 3, file)
            save(app, file)
            app.terminate()
        }
    }

    func testGreetingRemainsAfterClosingMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let greeting = app.descendants(matching: .any)["greeting"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 8))
        XCTAssertEqual(greeting.label, Self.morning)
        app.buttons["菜单"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["menu.panel"].waitForExistence(timeout: 4))
        // 每条记录：没起名的写语言，右边是时间；旁白读第一句话、模式、时间。
        let recents = app.buttons.matching(identifier: "menu.recent")
        let french = recents.matching(NSPredicate(format: "label == '法语'")).firstMatch
        XCTAssertTrue(french.exists)
        XCTAssertEqual(french.value as? String, "请问洗手间在哪里？，面对面，21:49")
        // 最近用过的项目展开着，别的折着；点右边的小箭头展开。
        XCTAssertTrue(app.buttons["收起样品与质检"].exists)
        XCTAssertFalse(recents.matching(NSPredicate(format: "label == '港口提货'")).firstMatch.exists)
        app.buttons["展开海防港 · 进口"].tap()
        XCTAssertTrue(recents.matching(NSPredicate(format: "label == '港口提货'")).firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(recents.matching(NSPredicate(format: "label == '港口提货'")).firstMatch.value as? String, "您好，请问这批货什么时候到港？，单向播报，08:00")
        save(app, "side-menu.png")
        app.descendants(matching: .any)["menu.close"].tap()
        let closed = NSPredicate { _, _ in !app.descendants(matching: .any)["menu.panel"].exists }
        awaits(for: closed, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        XCTAssertTrue(greeting.waitForExistence(timeout: 4))
        XCTAssertEqual(greeting.label, Self.morning)
        save(app, "greeting-after-menu.png")
    }

    /// 主屏上半部向右滑拉开侧边菜单（80:6848），向左滑关上。
    func testSwipeOpensAndClosesSideMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let greeting = app.descendants(matching: .any)["greeting"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 8))
        greeting.swipeRight()
        let panel = app.descendants(matching: .any)["menu.panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["menu.archive"].exists)
        app.descendants(matching: .any)["menu.close"].swipeLeft()
        let closed = NSPredicate { _, _ in !panel.exists }
        awaits(for: closed, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
    }

    /// 从哪个键打开就从哪个键关上：键跟着页面走，停在页面露出来的那条边上。
    func testMenuKeyClosesMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let key = app.buttons["solo.menu"], panel = app.descendants(matching: .any)["menu.panel"]
        XCTAssertTrue(key.waitForExistence(timeout: 20))
        XCTAssertEqual(key.label, "菜单")
        key.tap()
        waitFor("菜单键停在页面边上", timeout: 20) { abs(key.frame.midX - 348.3) < 1 }
        XCTAssertEqual(key.label, "关闭菜单")
        key.tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 4))
        XCTAssertEqual(key.frame.midX, 38, accuracy: 1)
        XCTAssertEqual(key.label, "菜单")

        // 直接在菜单上往左划也关得上，手指底下的那一行不算点。
        key.tap()
        XCTAssertTrue(app.buttons["menu.projects"].waitForExistence(timeout: 4))
        waitFor("菜单开好", timeout: 20) { abs(key.frame.midX - 348.3) < 1 }
        app.buttons["menu.projects"].swipeLeft()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 4))
        XCTAssertEqual(key.label, "菜单")
        app.terminate()

        let face = openFace("main-f2f")
        let more = face.buttons["f2f.more"], home = more.frame
        openFaceMenu(face)
        waitFor("商标键变成叉，还在手指底下", timeout: 20) { more.label == "关闭菜单" && abs(more.frame.midX - 348.3) < 1 }
        XCTAssertEqual(more.frame.midY, home.midY, accuracy: 1)
        save(face, "side-menu-from-brand-key.png")
        more.tap()
        XCTAssertTrue(face.descendants(matching: .any)["menu.panel"].waitForNonExistence(timeout: 4))
        XCTAssertEqual(more.frame.midX, home.midX, accuracy: 1)
        XCTAssertEqual(more.label, "更多")
    }

    /// 菜单里边打字边筛；点框里的叉，列表复原。
    func testMenuSearchFiltersList() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "side-menu-search", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let recents = app.buttons.matching(identifier: "menu.recent")
        func row(_ name: String) -> XCUIElement { recents.matching(NSPredicate(format: "label == %@", name)).firstMatch }
        XCTAssertTrue(row("港口提货").waitForExistence(timeout: 8), "折着的项目也打开")
        XCTAssertTrue(row("港口到货时间确认").exists)
        XCTAssertFalse(row("供应商报价沟通").exists)
        XCTAssertFalse(app.buttons["menu.archive"].exists, "筛的时候只剩筛出来的")
        XCTAssertFalse(app.buttons["menu.new"].isHittable, "搜索时「新建翻译」收走")
        app.buttons["menu.search.cancel"].tap()
        XCTAssertTrue(app.buttons["menu.archive"].waitForExistence(timeout: 4))
        XCTAssertTrue(row("供应商报价沟通").waitForExistence(timeout: 4))

        app.buttons["menu.search"].tap()
        let field = app.textFields["menu.search.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        waitFor("搜索框拉开") { field.isHittable }
        field.tap()
        field.typeText("zzz")
        XCTAssertTrue(app.staticTexts["没有找到「zzz」"].waitForExistence(timeout: 4))
        save(app, "side-menu-nothing.png")
    }

    /// 菜单里长按一条记录或一个项目：弹出几件能做的事，直接删；删项目不删里面的记录（2026-12-28）。
    func testMenuHoldRenamesAndDeletes() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "side-menu", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let recents = app.buttons.matching(identifier: "menu.recent")
        func row(_ name: String) -> XCUIElement { recents.matching(NSPredicate(format: "label == %@", name)).firstMatch }
        let french = row("法语")
        XCTAssertTrue(french.waitForExistence(timeout: 20))
        waitFor("菜单开好", timeout: 20) { french.isHittable }

        // 头一下按 3 秒：刚打开的 App 头一次碰会卡一下，按 1 秒时等它醒过来手指已经抬了，菜单没有机会弹（52775633971）。
        // 卡住时不能当成点开它，由 `RowOpenUITests.testALatePressOnARecordIsNotATap` 看。后面几下照旧按 1 秒。
        french.press(forDuration: 3)
        XCTAssertTrue(app.buttons["删除会话"].waitForExistence(timeout: 20), "长按弹出菜单")
        XCTAssertTrue(app.buttons["移到项目"].exists)
        XCTAssertTrue(app.buttons["分享会话"].exists)
        save(app, "menu-hold-record.png")
        app.buttons["编辑标题"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        field.typeText("巴黎问路")
        app.alerts.buttons["保存标题"].tap()
        let named = row("巴黎问路")
        XCTAssertTrue(named.waitForExistence(timeout: 4), "菜单里马上换成新名字")

        waitFor("弹窗收走", timeout: 20) { app.alerts.count == 0 && named.isHittable }
        named.press(forDuration: 1)
        XCTAssertTrue(app.buttons["删除会话"].waitForExistence(timeout: 4))
        app.buttons["删除会话"].tap()
        XCTAssertTrue(app.staticTexts["删除会话？"].waitForExistence(timeout: 4), "指着那一行再问一次")
        Thread.sleep(forTimeInterval: 0.6)
        save(app, "menu-hold-delete.png")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.4)).tap()
        waitFor("点旁边就不删", timeout: 20) { !app.staticTexts["删除会话？"].exists && named.isHittable }
        named.press(forDuration: 1)
        XCTAssertTrue(app.buttons["删除会话"].waitForExistence(timeout: 4))
        app.buttons["删除会话"].tap()
        XCTAssertTrue(app.staticTexts["删除会话？"].waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["删除会话"].firstMatch.tap()
        XCTAssertTrue(named.waitForNonExistence(timeout: 4), "从菜单里消失")

        let project = app.buttons["项目：海防港 · 进口"]
        XCTAssertFalse(row("港口提货").exists, "这个项目折着")
        waitFor("气泡收走", timeout: 20) { !app.staticTexts["删除会话？"].exists && project.isHittable }
        project.press(forDuration: 1)
        XCTAssertTrue(app.buttons["删除项目"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["在此项目新建翻译"].exists)
        XCTAssertTrue(app.buttons["编辑项目"].exists)
        save(app, "menu-hold-project.png")
        app.buttons["删除项目"].tap()
        XCTAssertTrue(app.staticTexts["删除项目？"].waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 0.6)
        save(app, "menu-hold-delete-project.png")
        app.buttons["删除项目"].firstMatch.tap()
        XCTAssertTrue(project.waitForNonExistence(timeout: 4))
        XCTAssertTrue(row("港口提货").waitForExistence(timeout: 4), "里面的记录回到「最近使用」")
        save(app, "menu-hold-after.png")
    }

    /// 正在进行的这一段排在「最近使用」第一行，点它就回到主屏。
    func testMenuListsOngoing() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "side-menu-solo-rec", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let ongoing = app.buttons["menu.ongoing"]
        XCTAssertTrue(ongoing.waitForExistence(timeout: 8))
        XCTAssertEqual(ongoing.label, "英语")
        XCTAssertEqual(ongoing.value as? String, "正在录音")
        ongoing.tap()
        XCTAssertTrue(app.descendants(matching: .any)["menu.panel"].waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["solo.menu"].isHittable)
    }

    /// 面对面时上半屏是对方的：在那边往右滑不开菜单，在我方这边才开。
    func testMenuSwipeOnlyWorksOnNearHalf() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-split-live", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.staticTexts["f2f.near.current"].waitForExistence(timeout: 8))
        func swipeRight(atHeight y: CGFloat) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: y)))
        }
        let panel = app.descendants(matching: .any)["menu.panel"]
        swipeRight(atHeight: 0.3)
        XCTAssertFalse(panel.waitForExistence(timeout: 2), "对方那半页往右滑，不该打开我的菜单")
        swipeRight(atHeight: 0.62)
        XCTAssertTrue(panel.waitForExistence(timeout: 4))
    }

    // MARK: - 设置首页和卡片式二级页（DECISIONS 2026-12-16）

    /// 菜单底部账户行进设置首页，各页能进能退。截图模式用示例数据，不联网。
    func testAccountCenterPages() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        app.buttons["菜单"].tap()
        let account = app.descendants(matching: .any)["menu.account"]
        XCTAssertTrue(account.waitForExistence(timeout: 10))
        account.tap()
        XCTAssertTrue(app.staticTexts["设置"].waitForExistence(timeout: 10))
        // 邮箱、剩余天数在可点的行里，系统会并进按钮的标签，按包含查。
        func labelled(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        XCTAssertTrue(labelled("preview@example.com").waitForExistence(timeout: 4))
        XCTAssertTrue(labelled("2 天剩余").exists)
        save(app, "account.png")

        app.descendants(matching: .any)["settings.logout"].tap()
        XCTAssertTrue(app.alerts["确认退出登录"].waitForExistence(timeout: 4))
        app.alerts.buttons["取消"].tap()

        // 订阅：打开选择方案页，关掉回到设置。
        app.descendants(matching: .any)["settings.subscription"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["plan.monthly"].waitForExistence(timeout: 4))
        save(app, "account-plans.png")
        app.buttons["plans.close"].tap()
        XCTAssertTrue(app.staticTexts["设置"].waitForExistence(timeout: 4))

        app.descendants(matching: .any)["settings.usage"].tap()
        XCTAssertTrue(app.navigationBars["用量"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["account.usageSummary"].waitForExistence(timeout: 4))
        // 热力图只给人看：点一格什么都不变（2026-12-27 Ralph 定）。
        let heatmap = app.descendants(matching: .any)["account.heatmap"]
        XCTAssertTrue(heatmap.waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["account.usageSummary"].label.contains("近 22 周"))
        // 「当前方案」2026-12-16 从用量页拿掉了，剩余天数只在设置首页。
        XCTAssertFalse(app.descendants(matching: .any)["account.remaining"].exists)
        save(app, "account-usage-push.png")
        waitUntilTappable()
        let still = heatmap.screenshot().pngRepresentation
        heatmap.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.62)).tap()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(heatmap.screenshot().pngRepresentation, still, "点格子不该冒出东西")

        // 详细统计：周 → 点周三的柱子进「日」→ 点常用语言里的中文 → 英语进那一天的语言对详情（画布 C 版）。
        app.descendants(matching: .any)["usage.details"].tap()
        XCTAssertTrue(app.navigationBars["用量统计"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["stats.navTitle"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.descendants(matching: .any)["stats.navTitle"].label, "本周")
        save(app, "usage-stats-push.png")
        app.descendants(matching: .any)["stats.bar.2"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["stats.hourChart"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["stats.navTitle"].label.contains("12月16日"))
        save(app, "usage-stats-day-push.png")
        let pairRow = app.descendants(matching: .any)["stats.lang.zh-en"]
        XCTAssertTrue(pairRow.waitForExistence(timeout: 4))
        pairRow.tap()
        XCTAssertTrue(app.navigationBars["中文 → 英语"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["lang.dayChart"].waitForExistence(timeout: 4))
        save(app, "usage-lang-day-push.png")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["用量统计"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["用量"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.descendants(matching: .any)["settings.security"].tap()
        XCTAssertTrue(app.navigationBars["安全"].waitForExistence(timeout: 4))
        // 退出登录只在设置首页底部。
        XCTAssertFalse(app.buttons["account.logout"].exists)
        app.descendants(matching: .any)["security.devices"].tap()
        XCTAssertTrue(app.navigationBars["登录设备"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["iPhone 16 Pro"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "device.detail").firstMatch.label, "本机，iOS")
        XCTAssertEqual(app.buttons.matching(identifier: "devices.signOut").count, 6)
        // 预览数据里退出一台：确认后从列表消失。
        app.buttons.matching(identifier: "devices.signOut").element(boundBy: 0).tap()
        let confirm = app.buttons["退出"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["THINKBOOK16P"].waitForNonExistence(timeout: 4))
        save(app, "devices-after-sign-out.png")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["安全"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.descendants(matching: .any)["settings.profile"].tap()
        XCTAssertTrue(app.navigationBars["个人资料"].waitForExistence(timeout: 4))
        let email = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "preview@example.com")).firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 4))
        let delete = app.buttons["account.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 4))
        delete.tap()
        let alert = app.alerts["确认删除账户"]
        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        // 用户名没输对，「永久删除」不能点。
        XCTAssertFalse(alert.buttons["永久删除"].isEnabled)
        alert.buttons["取消"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 关掉设置，从侧边菜单进存档。
        app.descendants(matching: .any)["settings.close"].tap()
        let archive = app.descendants(matching: .any)["menu.archive"]
        XCTAssertTrue(archive.waitForExistence(timeout: 4))
        archive.tap()
        XCTAssertTrue(app.buttons["港口提货"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["法语"].exists, "没起名的写语言")
    }

    /// 存档月历：进来选中今天，下面只列选中那天的记录；点别的日子就换，再点一次进时间轴。
    /// 示例数据的今天是 2026-12-05。
    func testArchiveMonthListsSelectedDay() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let today = app.buttons["archive.date.5"], other = app.buttons["archive.date.9"]
        let month = app.descendants(matching: .any)["archive.month"]
        XCTAssertTrue(today.waitForExistence(timeout: 8))
        XCTAssertTrue(today.isSelected, "进来选中今天")
        XCTAssertEqual(app.buttons.matching(identifier: "archive.record").count, 6)

        other.tap()
        XCTAssertTrue(app.staticTexts["这天没有记录"].waitForExistence(timeout: 4))
        XCTAssertTrue(other.isSelected)
        XCTAssertFalse(today.isSelected)
        XCTAssertTrue(month.exists, "点别的日子只是选中，不跳走")
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertFalse(app.buttons["港口提货"].exists)
        save(app, "archive-month-empty-day.png")

        today.tap()
        XCTAssertTrue(app.buttons["港口提货"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["共 6 次翻译"].exists, "第一下只选中")

        today.tap()
        XCTAssertTrue(app.staticTexts["共 6 次翻译"].waitForExistence(timeout: 4))
        app.buttons["archive.week.4"].tap()
        XCTAssertTrue(app.staticTexts["星期五 2026年12月4日"].waitForExistence(timeout: 4))
        app.buttons["archive.day.back"].tap()
        XCTAssertTrue(app.staticTexts["这天没有记录"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["archive.date.4"].isSelected, "回到月历，选中最后看的那天")

        // 从屏幕左边滑回来也一样，而且这一滑不会顺手翻一天。
        app.buttons["archive.date.4"].tap()
        XCTAssertTrue(app.staticTexts["星期五 2026年12月4日"].waitForExistence(timeout: 4))
        app.buttons["archive.week.3"].tap()
        XCTAssertTrue(app.staticTexts["星期四 2026年12月3日"].waitForExistence(timeout: 4))
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.004, dy: 0.6))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)))
        XCTAssertTrue(month.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["archive.date.3"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["archive.date.3"].isSelected, "滑回来也选中最后看的那天")
    }

    /// 存档：月历再点一次选中的今天，进单日时间轴，点日程块进记录详情，再一层层返回（Figma 20:1445 → 21:17104 → 20:3574）。
    func testArchiveMonthDayAndRecord() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let month = app.descendants(matching: .any)["archive.month"]
        XCTAssertTrue(month.waitForExistence(timeout: 8))
        XCTAssertEqual(month.label, "2026年12月")
        XCTAssertTrue(app.buttons["供应商报价沟通"].exists)
        XCTAssertEqual(app.buttons["法语"].value as? String, "面对面，12月5日 21:49，1 分钟")
        XCTAssertEqual(app.buttons["港口提货"].value as? String, "单向播报，12月5日 08:00，25 分钟")
        save(app, "archive-month.png")

        app.buttons["archive.date.5"].tap()
        XCTAssertTrue(app.staticTexts["共 6 次翻译"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["星期六 2026年12月5日"].exists)
        let event = app.buttons["archive.event.preview-port"]
        XCTAssertTrue(event.waitForExistence(timeout: 4))
        XCTAssertEqual(event.value as? String, "单向播报，09:05 – 09:50")
        save(app, "archive-day.png")

        // 日程区左右滑换日：往左到 12 月 6 日（没有记录），再往右回到 5 日。
        let pages = app.descendants(matching: .any)["archive.day.pages"]
        pages.swipeLeft()
        let movedToSunday = app.staticTexts["星期日 2026年12月6日"].waitForExistence(timeout: 4)
        let trace = app.descendants(matching: .any)["debug.pageSwipe"]
        let shownDate = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '星期'")).firstMatch
        if !movedToSunday {
            // 49764072340：滑完后连 archive.day.pages 都找不到（取 frame 就报错，诊断没印出来）。
            // 先看 App 还在不在前台（4 是前台，1 是没在跑：闪退），再印出当时整个界面树的开头（压成一行：CI 脚本只印带 error: 的那一行）。
            let state = app.state.rawValue
            let tree = state == 4 ? String(app.debugDescription.prefix(2500)).replacingOccurrences(of: "\n", with: " ⏎ ") : "（App 不在前台）"
            XCTFail("滑后没到 12 月 6 日｜App 状态 \(state)｜手势记录：\(trace.exists ? (trace.value as? String ?? "空") : "没有元素")｜显示：\(shownDate.exists ? shownDate.label : "无")｜pages \(pages.exists ? "\(pages.frame)" : "不在")｜界面：\(tree)")
            return
        }
        XCTAssertTrue(app.staticTexts["共 0 次翻译"].exists)
        save(app, "archive-day-next.png")
        pages.swipeRight()
        XCTAssertTrue(app.staticTexts["星期六 2026年12月5日"].waitForExistence(timeout: 4))
        XCTAssertTrue(event.waitForExistence(timeout: 4))

        event.tap()
        XCTAssertTrue(app.staticTexts["那我们周四下午去提柜。"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["港口到货时间确认"].exists)
        save(app, "archive-record.png")

        app.buttons["archive.record.back"].tap()
        XCTAssertTrue(app.staticTexts["共 6 次翻译"].waitForExistence(timeout: 4))
        app.buttons["archive.day.back"].tap()
        XCTAssertTrue(app.buttons["港口提货"].waitForExistence(timeout: 4))
    }

    /// 年视图（20:6332）：月历的年份胶囊进来，12 月有记录（白字），点「3月」回月历并换到 3 月。
    func testArchiveYearView() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let year = app.buttons["archive.year"]
        XCTAssertTrue(year.waitForExistence(timeout: 8))
        year.tap()
        let title = app.descendants(matching: .any)["archive.year.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        XCTAssertEqual(title.label, "2026年")
        XCTAssertTrue(app.buttons["archive.year.month.12"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["archive.year.month.12"].label, "12月，1 天有记录")
        XCTAssertEqual(app.buttons["archive.year.month.3"].label, "3月，没有记录")
        save(app, "archive-year-tap.png")

        app.buttons["archive.year.month.3"].tap()
        let month = app.descendants(matching: .any)["archive.month"]
        XCTAssertTrue(month.waitForExistence(timeout: 4))
        XCTAssertEqual(month.label, "2026年3月")
        waitUntilTappable()

        // 再进年视图，返回键回月历，月份不变。
        app.buttons["archive.year"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        app.buttons["archive.year.back"].tap()
        XCTAssertTrue(month.waitForExistence(timeout: 4))
        XCTAssertEqual(month.label, "2026年3月")
    }

    /// 月历翻到别的月，左下角出现「今天」；点一下回到这个月、选中今天，键收起来（画板 MonthBackToday）。
    func testArchiveMonthBackToToday() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let month = app.descendants(matching: .any)["archive.month"]
        let back = app.buttons["archive.month.today"]
        let today = app.buttons["archive.date.5"].firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 8))
        XCTAssertFalse(back.exists, "就在这个月，不用回")

        // 在这个月里点别的日子，也不出现。
        app.buttons["archive.date.9"].tap()
        XCTAssertTrue(app.staticTexts["这天没有记录"].waitForExistence(timeout: 4))
        XCTAssertFalse(back.exists)

        app.buttons["archive.year"].tap()
        XCTAssertTrue(app.buttons["archive.year.month.10"].waitForExistence(timeout: 4))
        app.buttons["archive.year.month.10"].tap()
        XCTAssertTrue(back.waitForExistence(timeout: 4))
        XCTAssertEqual(month.label, "2026年10月")
        Thread.sleep(forTimeInterval: 0.6)
        save(app, "archive-month-today-key.png")

        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 4))
        XCTAssertEqual(month.label, "2026年12月")
        XCTAssertTrue(today.isSelected, "回来选中今天")
        XCTAssertTrue(app.buttons["港口提货"].waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 0.6)
        save(app, "archive-month-today-back.png")
    }

    /// 项目（44:14714）：列表 → 项目页 → 记录详情，删除项目后记录还在；新建项目后直接进它的项目页。
    func testProjectsBrowseDeleteAndCreate() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "projects", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let rows = app.buttons.matching(identifier: "projects.row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("海防港 · 进口"))
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("3 条记录"))
        save(app, "projects-list.png")

        rows.element(boundBy: 0).tap()
        let records = app.buttons.matching(identifier: "project.record")
        XCTAssertTrue(records.firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(records.count, 3)
        XCTAssertTrue(app.buttons["project.languages"].label.contains("中文 ↔ 英语"))
        save(app, "project-page-tap.png")
        records.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["清关文件准备"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["archive.record.project"].exists)
        app.buttons["archive.record.back"].tap()

        app.buttons["project.more"].tap()
        app.buttons["删除项目"].firstMatch.tap()
        let confirm = app.buttons["删除项目"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("样品与质检"))

        app.buttons["projects.new"].tap()
        let name = app.textFields["project.editor.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        app.buttons["project.editor.save"].tap()
        // 名字是空的：不关弹卡。
        XCTAssertTrue(app.staticTexts["项目名称不能为空"].waitForExistence(timeout: 4))
        name.tap()
        name.typeText("日本客户")
        // 键盘弹着也要直接点得到「创建」「取消」（不用先往上滑）。
        XCTAssertTrue(app.buttons["project.editor.save"].isHittable)
        XCTAssertTrue(app.buttons["project.editor.cancel"].isHittable)
        save(app, "project-new-typing.png")
        app.buttons["project.editor.save"].tap()
        XCTAssertTrue(app.buttons["project.newTranslation"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons.matching(identifier: "project.record").count, 0)
    }

    /// 记录详情「…」→ 移到项目（21:8862）：移出、再移进另一个项目，项目标签跟着变。
    func testMoveRecordBetweenProjects() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "archive-record", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let tag = app.descendants(matching: .any)["archive.record.project"]
        XCTAssertTrue(tag.waitForExistence(timeout: 8))
        XCTAssertEqual(tag.label, "项目：海防港 · 进口")

        app.buttons["archive.more"].tap()
        app.buttons["移到项目"].tap()
        let out = app.buttons["move.out"]
        XCTAssertTrue(out.waitForExistence(timeout: 4))
        save(app, "archive-move-sheet.png")
        out.tap()
        XCTAssertTrue(tag.waitForNonExistence(timeout: 4))

        app.buttons["archive.more"].tap()
        app.buttons["移到项目"].tap()
        XCTAssertFalse(app.buttons["move.out"].waitForExistence(timeout: 2))
        let target = app.buttons.matching(identifier: "move.project").matching(NSPredicate(format: "label CONTAINS %@", "样品与质检")).firstMatch
        XCTAssertTrue(target.exists)
        target.tap()
        XCTAssertTrue(tag.waitForExistence(timeout: 4))
        XCTAssertEqual(tag.label, "项目：样品与质检")
    }

    /// 存档搜索页（21:12478 / 21:13456）：按标题、语言代号搜，按日期分组，点结果进记录详情，关闭回月历。
    func testArchiveSearch() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let search = app.buttons["archive.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        let field = app.textFields["archive.search.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        // 没输入时是月历（和设计稿一样）。
        XCTAssertTrue(app.buttons["供应商报价沟通"].exists)
        field.tap()
        field.typeText("港口")
        let count = app.descendants(matching: .any)["archive.search.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 4))
        XCTAssertEqual(count.label, "找到 2 条记录")
        XCTAssertTrue(app.buttons["港口提货"].exists)
        XCTAssertFalse(app.buttons["供应商报价沟通"].exists)
        save(app, "archive-search-typing.png")

        // 标题里没有、对话里有的，带出那一句；标题里就有的不带。
        XCTAssertFalse((app.buttons["港口提货"].value as? String ?? "").contains("对话里有"))
        field.clearAndType("海关")
        XCTAssertEqual(count.label, "找到 1 条记录")
        XCTAssertEqual(app.buttons["港口提货"].value as? String, "单向播报，12月5日 08:00，25 分钟，对话里有：海关最近查得比较严。")
        save(app, "archive-search-line.png")

        // 语言代号也能搜。
        field.clearAndType("KOR")
        XCTAssertTrue(app.buttons["样品质检反馈"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["港口提货"].exists)
        field.clearAndType("没有这个词")
        XCTAssertTrue(app.descendants(matching: .any)["archive.search.empty"].waitForExistence(timeout: 4))

        field.clearAndType("到货")
        app.buttons["港口到货时间确认"].tap()
        XCTAssertTrue(app.staticTexts["那我们周四下午去提柜。"].waitForExistence(timeout: 4))
        app.buttons["archive.record.back"].tap()
        XCTAssertTrue(count.waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "看完一条回来，不再弹键盘")
        app.buttons["archive.search.close"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["archive.month"].waitForExistence(timeout: 4))
    }

    /// 没给权限时点语音输入：要说明原因，并给「去设置」。刚在系统框里拒绝的那一下不追着提示。
    func testSearchDictationExplainsMissingPermission() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "archive-search", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let mic = app.buttons["archive.search.mic"]
        XCTAssertTrue(mic.waitForExistence(timeout: 8))
        mic.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for title in ["不允许", "Don’t Allow", "Don't Allow"] {
            let deny = springboard.buttons[title]
            if deny.waitForExistence(timeout: 3) {
                deny.tap()
                break
            }
        }
        let alert = app.alerts["还不能用语音输入"]
        if !alert.waitForExistence(timeout: 2) { mic.tap() }
        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        XCTAssertTrue(alert.buttons["去设置"].exists)
        save(app, "archive-search-mic-denied.png")
        alert.buttons["取消"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 4))
        XCTAssertEqual(mic.label, "语音输入")
    }

    /// 项目的默认语言：只列开通了的；选了对面那一种就两边对调。「重命名」直接能打字。
    func testProjectEditorSwapsLanguagesAndFocusesName() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "project-page", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let languages = app.buttons["project.languages"]
        XCTAssertTrue(languages.waitForExistence(timeout: 8))
        languages.tap()
        let source = app.buttons["project.editor.source"]
        let target = app.buttons["project.editor.target"]
        XCTAssertTrue(source.waitForExistence(timeout: 4))
        XCTAssertEqual(source.label, "我说，中文")
        source.tap()
        let english = app.buttons["英语"]
        XCTAssertTrue(english.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["日语"].exists, "没开通的语言不列出来")
        save(app, "project-editor-languages.png")
        english.tap()
        expectLabel(source, "我说，英语")
        XCTAssertEqual(target.label, "对方说，中文")
        app.buttons["project.editor.cancel"].tap()

        app.buttons["project.more"].tap()
        app.buttons["重命名"].tap()
        let name = app.textFields["project.editor.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        awaits(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: name)
        waitForAwaited(timeout: 4)
        save(app, "project-rename.png")
    }

    /// 登录（原来的邮箱页，`-LTScreen email` 直接画它）：键盘上的「下一项」到密码；键盘弹着也点得到登录键。现在的页面在 `SignUpUITests`。
    func testEmailLoginReturnKeyMovesToPassword() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "email", "-LTSignUp", "NO", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let identifier = app.textFields.firstMatch
        XCTAssertTrue(identifier.waitForExistence(timeout: 8))
        identifier.tap()
        identifier.typeText("someone@example.com\n")
        let password = app.secureTextFields.firstMatch
        awaits(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: password)
        waitForAwaited(timeout: 4)
        XCTAssertTrue(app.buttons["登录"].isHittable)
        save(app, "email-typing.png")
    }

    /// 历史列表（存档的列表键进来）：搜索、打开详情、删除后 5 秒内能撤销。
    func testHistorySearchDetailAndUndoDelete() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let solo = app.buttons["港口提货"]
        XCTAssertTrue(solo.waitForExistence(timeout: 8))
        save(app, "history.png")

        solo.tap()
        XCTAssertTrue(app.staticTexts["海关最近查得比较严。"].waitForExistence(timeout: 4))
        app.buttons["archive.record.back"].tap()

        app.buttons["archive.list"].tap()
        // 列表里每条是一个按键，名字是标题。
        func row(_ title: String) -> XCUIElement { app.buttons.matching(identifier: "history.row").matching(NSPredicate(format: "label == %@", title)).firstMatch }
        XCTAssertTrue(app.buttons["history.back"].waitForExistence(timeout: 4))
        XCTAssertTrue(row("港口提货").waitForExistence(timeout: 4))
        save(app, "history-list.png")
        row("港口提货").swipeLeft()
        app.buttons["删除会话"].tap()
        // 撤销只留 5 秒，先点它；不多查一遍，免得慢机器上来不及。
        let undo = app.buttons["history.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        undo.tap()
        XCTAssertTrue(row("港口提货").waitForExistence(timeout: 2))
        // 不撤销就真的没了。
        row("清关文件准备").swipeLeft()
        app.buttons["删除会话"].tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        XCTAssertFalse(row("清关文件准备").exists)

        // 搜索键进搜索页；语言名、代号也搜得到。
        app.buttons["archive.search"].tap()
        let search = app.textFields["archive.search.field"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        let found = app.buttons.matching(identifier: "archive.search.result")
        search.tap()
        search.typeText("洗手间")
        XCTAssertTrue(found.firstMatch.waitForExistence(timeout: 4), "对话里的一句也搜得到")
        XCTAssertFalse(found.matching(NSPredicate(format: "label == %@", "港口提货")).firstMatch.exists)
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        for word in ["韩语", "KOR", "korean"] {
            search.typeText(word)
            XCTAssertTrue(found.matching(NSPredicate(format: "label == %@", "样品质检反馈")).firstMatch.waitForExistence(timeout: 4), word)
            XCTAssertFalse(found.matching(NSPredicate(format: "label == %@", "港口提货")).firstMatch.exists, word)
            search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: word.count))
        }

        // 点开的是存档那一页记录详情，返回还在搜索页，再返回还在列表。
        search.typeText("韩语")
        found.matching(NSPredicate(format: "label == %@", "样品质检反馈")).firstMatch.tap()
        XCTAssertTrue(app.buttons["archive.more"].waitForExistence(timeout: 4))
        app.buttons["archive.record.back"].tap()
        XCTAssertTrue(found.firstMatch.waitForExistence(timeout: 4))
        app.buttons["archive.search.close"].tap()
        XCTAssertTrue(row("港口提货").waitForExistence(timeout: 4))
    }

    /// 切到面对面就是两只话筒，不用等开始；按话筒只管说话，录音键只管录音，互不带动（2026-12-25 Ralph 定）。
    func testFaceToFaceMicrophonesAreAlwaysThere() {
        // 弧形 15 秒没人碰才收：默认的 4 秒里，读到键的位置再点下去，弧形可能刚好收走，点到的是底栏（52526800210）。
        let app = launch(skipLogin: true, panelIdle: 15)
        let faceKey = app.descendants(matching: .any)["dial.mode.facetoface"]
        XCTAssertTrue(faceKey.waitForExistence(timeout: 8))
        faceKey.tap()
        XCTAssertTrue(app.buttons["f2f.mic.near"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["f2f.near.greeting"].firstMatch.exists, true)
        XCTAssertEqual(app.staticTexts["f2f.far.greeting"].firstMatch.exists, true)
        XCTAssertTrue(app.descendants(matching: .any)["f2f.targetCode"].waitForExistence(timeout: 23), "弧形放着不动会收成一条")
        Thread.sleep(forTimeInterval: 1)
        assertMicrophones(app, locked: false)
        save(app, "f2f-idle-mics.png")
        app.terminate()

        app.launchArguments = ["-LTScreen", "f2f-split-live", "-LTBarStays", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.buttons["f2f.mic.near"]
        let far = app.buttons["f2f.mic.far"]
        let record = app.buttons["f2f.record"]
        let nearBar = app.descendants(matching: .any)["f2f.near.bar"]
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        assertMicrophones(app, locked: false)
        let current = app.staticTexts["f2f.near.current"]
        XCTAssertEqual(current.label, "提单和装箱单都要准备好。")
        // 字号 22、行高 29；字往下挪 1.43 才在行的正中，读到的框连这一段一起算。
        XCTAssertEqual(current.frame.height, 30.43, accuracy: 0.7)
        for (mic, count) in [(far, 8), (near, 9)] {
            mic.press(forDuration: 0.8)
            XCTAssertTrue(waitForValue(nearBar, "从新到旧第 1 句，共 \(count) 句"), "这一下就算说话")
            XCTAssertFalse(app.staticTexts["f2f.clock"].exists, "按话筒不会开始录音")
            XCTAssertEqual(record.label, "开始录音")
        }
        assertMicrophones(app, locked: false)
    }

    /// 只轻点一下话筒：告诉人要按住，过两秒多回到问候语，不多出句子。
    func testTappingMicrophoneShowsHowToSpeak() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-0", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.buttons["f2f.mic.near"]
        let hint = app.staticTexts["f2f.near.hint"]
        let greeting = app.staticTexts["f2f.near.greeting"].firstMatch
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        XCTAssertTrue(greeting.waitForExistence(timeout: 4))
        near.tap()
        // `waitForExistence` 头一次要等一秒才看，这句只留两秒多，自己盯着。
        let deadline = Date().addingTimeInterval(2)
        while !hint.exists, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertTrue(hint.exists)
        XCTAssertTrue(greeting.waitForExistence(timeout: 6))
        XCTAssertFalse(app.descendants(matching: .any)["f2f.near.current"].exists, "没说话就没有句子")
    }

    /// 随时开始录音、随时停；录音中照样说话。停了自动存好，胶囊说一声就消失，存档里能回放。
    func testRecordingIsIndependentAndSaved() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-split-live", "-LTBarStays", "YES", "-LTNoticeIdle", "6",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.buttons["f2f.mic.near"]
        let record = app.buttons["f2f.record"]
        let clock = app.staticTexts["f2f.clock"]
        let nearBar = app.descendants(matching: .any)["f2f.near.bar"]
        XCTAssertTrue(record.waitForExistence(timeout: 8))
        XCTAssertFalse(clock.exists)
        record.tap()
        XCTAssertTrue(waitForLabel(record, "停止录音"))
        XCTAssertTrue(clock.waitForExistence(timeout: 4))
        assertMicrophones(app)
        near.press(forDuration: 0.8)
        XCTAssertTrue(waitForValue(nearBar, "从新到旧第 1 句，共 8 句"))
        XCTAssertEqual(record.label, "停止录音", "说完话录音还在继续")
        save(app, "f2f-recording.png")

        record.tap()
        XCTAssertTrue(waitForLabel(record, "开始录音"))
        XCTAssertTrue(clock.waitForNonExistence(timeout: 4))
        let capsule = app.descendants(matching: .any)["capsule.notice"].firstMatch
        XCTAssertTrue(capsule.waitForExistence(timeout: 2))
        XCTAssertEqual(app.descendants(matching: .any)["capsule.notice.text"].firstMatch.label, "录音已保存到本机")
        save(app, "f2f-recording-saved.png")
        XCTAssertTrue(capsule.waitForNonExistence(timeout: 12), "存好了只说一声")
        assertMicrophones(app, locked: false)
    }

    /// 录着音时从项目页「新建翻译」：录音停下、存好、清屏，不问。
    /// 2026-12-30 Ralph 改了规则（在项目里新建翻译「也自动存，不弹窗」）：原来先问「结束并保存」。
    func testNewTranslationInProjectSavesWhileRecording() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-split-live", "-LTKeyIdle", "60",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let record = app.buttons["f2f.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 8))
        record.tap()
        XCTAssertTrue(waitForLabel(record, "停止录音"))
        openFaceMenu(app)
        let projects = app.descendants(matching: .any)["menu.projects"]
        XCTAssertTrue(projects.waitForExistence(timeout: 4))
        projects.tap()
        let row = app.buttons.matching(identifier: "projects.row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        row.tap()
        let start = app.buttons["project.newTranslation"]
        XCTAssertTrue(start.waitForExistence(timeout: 4))
        start.tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 10), "项目页收走")
        XCTAssertTrue(waitForLabel(record, "开始录音"))
        XCTAssertFalse(app.buttons["结束并保存"].exists, "不弹窗")
        XCTAssertTrue(app.descendants(matching: .any)["f2f.near.bar"].waitForNonExistence(timeout: 4), "旧句子收掉了")
    }

    /// 录过音的记录有播放器：能播、能拖、能跳 15 秒，播完停在末尾。
    func testArchiveRecordingPlayback() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "archive-record", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let play = app.buttons["archive.player.play"]
        let elapsed = app.staticTexts["archive.player.elapsed"]
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        awaits(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: play)
        waitForAwaited(timeout: 12)
        XCTAssertEqual(elapsed.label, "0:00")
        play.tap()
        XCTAssertTrue(waitForLabel(play, "暂停"))
        awaits(for: NSPredicate(format: "label != %@", "0:00"), evaluatedWith: elapsed)
        waitForAwaited(timeout: 8)
        save(app, "archive-player-playing.png")
        if play.label == "暂停" { play.tap() }
        XCTAssertTrue(waitForLabel(play, "播放"))

        // 12 秒的示例：后退 15 秒回到开头，拖到正中是 6 秒左右，前进 15 秒到末尾。
        app.buttons["archive.player.back"].tap()
        XCTAssertTrue(waitForLabel(elapsed, "0:00"))
        let track = app.descendants(matching: .any)["archive.player.track"]
        track.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: track.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        awaits(for: NSPredicate { _, _ in ["0:05", "0:06"].contains(elapsed.label) }, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        app.buttons["archive.player.forward"].tap()
        XCTAssertTrue(waitForLabel(elapsed, "0:12"))
        XCTAssertEqual(play.label, "播放")
    }

    /// 刚切进面对面底部是弧形；点两边的语言名直接换那一边，再点一次收起。
    func testFaceToFaceArcAndLanguageNames() {
        let app = launch(skipLogin: true, panelIdle: 120)
        let faceKey = app.descendants(matching: .any)["dial.mode.facetoface"]
        XCTAssertTrue(faceKey.waitForExistence(timeout: 8))
        faceKey.tap()
        let name = app.descendants(matching: .any)["dial.selectedLanguage"]
        let near = app.buttons["f2f.near.language"]
        let far = app.buttons["f2f.far.language"]
        XCTAssertTrue(near.waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(name.isHittable, "弧形上没有语言环")
        XCTAssertTrue(app.descendants(matching: .any)["dial.selectedLetter"].exists)
        XCTAssertGreaterThan(near.frame.midY, far.frame.midY)
        XCTAssertLessThan(near.frame.midX, app.frame.midX)
        XCTAssertGreaterThan(far.frame.midX, app.frame.midX, "对方那一半是转过来的")
        save(app, "f2f-arc.png")

        far.tap()
        XCTAssertTrue(waitForLabel(name, "英语"))
        Thread.sleep(forTimeInterval: 1)
        save(app, "f2f-arc-open.png")
        near.tap()
        XCTAssertTrue(waitForLabel(name, "中文"))
        near.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4), "再点一次收起")
        XCTAssertTrue(app.descendants(matching: .any)["f2f.targetCode"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["f2f.near.greeting"].firstMatch.exists)
        save(app, "f2f-bar-greeting.png")
    }

    /// 还没开始翻译时面板也一样：放着不动 4 秒收成一条，点外面立刻收。
    func testIdleFaceToFacePanelCollapses() {
        let app = launch(skipLogin: true)
        let faceKey = app.descendants(matching: .any)["dial.mode.facetoface"]
        XCTAssertTrue(faceKey.waitForExistence(timeout: 8))
        faceKey.tap()
        let bar = app.descendants(matching: .any)["f2f.targetCode"]
        let name = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(bar.waitForExistence(timeout: 12), "刚切进来的弧形也会自己收")
        Thread.sleep(forTimeInterval: 1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 197.0 / 393, dy: 799.0 / 852)).tap()
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertFalse(app.descendants(matching: .any)["dial.targetCode"].isSelected, "点的不是语言名：两边都不亮")
        assertMicrophonesHittable(app)
        save(app, "f2f-idle-panel.png")
        XCTAssertTrue(name.waitForNonExistence(timeout: 12), "没人操作时自动收回")

        app.coordinate(withNormalizedOffset: CGVector(dx: 48.0 / 393, dy: 735.0 / 852)).tap()
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertEqual(name.label, "中文", "点左边改我方语言")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 2), "点外面收回")
    }

    private func assertMicrophonesHittable(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["f2f.mic.near"].isHittable)
        XCTAssertTrue(app.buttons["f2f.mic.far"].isHittable)
    }

    /// 两边各自的快速定位条：点一格跳到那一句，另一半不动；自己那半页也能直接拉。
    func testFaceToFacePositionBarsAreIndependent() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-split", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.staticTexts["f2f.near.current"]
        let far = app.staticTexts["f2f.far.current"]
        let nearBar = app.descendants(matching: .any)["f2f.near.bar"]
        let farBar = app.descendants(matching: .any)["f2f.far.bar"]
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        XCTAssertTrue(nearBar.exists)
        XCTAssertTrue(farBar.exists)
        XCTAssertTrue(app.staticTexts["f2f.clock"].exists)
        XCTAssertGreaterThan(nearBar.frame.midX, app.frame.width * 0.9)
        XCTAssertLessThan(farBar.frame.midX, app.frame.width * 0.1)
        let newestNear = "提单和装箱单都要准备好。"
        let newestFar = "Please prepare the bill of lading and the packing list."
        XCTAssertEqual(near.label, newestNear)
        XCTAssertEqual(far.label, newestFar)
        // 最新一句是我方说的：我方那半页有圆圈，对方那半页没有。
        XCTAssertEqual(near.value as? String, "自己说的")
        XCTAssertEqual(far.value as? String, "对方说的")

        // 格距 11。往中线拖 3 格是第 4 句：我方往上，对方往下。
        drag(nearBar, by: -33)
        expectLabel(near, "您好，请问这批货什么时候到港？")
        XCTAssertEqual(far.label, newestFar, "我方定位不能带动对方那一半")
        XCTAssertEqual(nearBar.value as? String, "从新到旧第 4 句，共 7 句")
        XCTAssertEqual(farBar.value as? String, "从新到旧第 1 句，共 7 句")
        save(app, "f2f-position-near.png")

        drag(farBar, by: 33)
        expectLabel(far, "Hello, when will this shipment arrive at the port?")
        expectLabel(near, "您好，请问这批货什么时候到港？")

        // 拖过头停在最新一句。
        drag(nearBar, by: 120)
        expectLabel(near, newestNear)
        expectLabel(far, "Hello, when will this shipment arrive at the port?")

        // 橙格对准当前句正中，往下 2 格是第 3 句，点一下就跳过去；再拖回来。
        let tick = near.frame.midY + 22 - nearBar.frame.minY
        nearBar.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0)).withOffset(CGVector(dx: 0, dy: tick)).tap()
        expectLabel(near, "预计下周三到达。")
        drag(nearBar, by: 120)
        expectLabel(near, newestNear)

        // 直接拉我方那半页，定位条跟着走，对方不动。
        let page = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.7))
        page.press(forDuration: 0.05, thenDragTo: page.withOffset(CGVector(dx: 0, dy: -90)))
        let moved = NSPredicate(format: "value != %@", "从新到旧第 1 句，共 7 句")
        awaits(for: moved, evaluatedWith: nearBar)
        waitForAwaited(timeout: 4)
        XCTAssertEqual(farBar.value as? String, "从新到旧第 4 句，共 7 句")
        // 像歌词：停下后，最前面那句就是放大的那句。
        XCTAssertNotEqual(near.label, newestNear)
        awaits(for: NSPredicate { _, _ in near.frame.height > 26 }, evaluatedWith: near)
        waitForAwaited(timeout: 4)
        save(app, "f2f-position-both.png")
    }

    /// 最早的一句、只有一句长的，底下没有别的句子，也要停在和平时一样的位置。
    func testLastSentenceRestsInTheSamePlace() {
        let app = XCUIApplication()
        let near = app.staticTexts["f2f.near.current"], far = app.staticTexts["f2f.far.current"]
        func frames(_ screen: String) -> (near: CGRect, far: CGRect) {
            app.launchArguments = ["-LTScreen", screen, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            XCTAssertTrue(near.waitForExistence(timeout: 8))
            Thread.sleep(forTimeInterval: 1.5)
            defer { app.terminate() }
            return (near.frame, far.frame)
        }
        // 对方那半是倒过来的，靠中线的一边是 maxY。
        let newest = frames("f2f-lines-24"), oldest = frames("f2f-lines-24-at23")
        XCTAssertEqual(oldest.near.minY, newest.near.minY, accuracy: 0.7, "我方最早一句")
        XCTAssertEqual(oldest.far.maxY, newest.far.maxY, accuracy: 0.7, "对方最早一句")
        let several = frames("f2f-lines-7-long"), only = frames("f2f-lines-1-long")
        XCTAssertEqual(only.near.maxY, several.near.maxY, accuracy: 0.7, "我方只有一句长的")
        XCTAssertEqual(only.far.minY, several.far.minY, accuracy: 0.7, "对方只有一句长的")
    }

    /// 高过半页的一句：最新的停在句尾；在句子里往回看，松手停在哪就是哪，不会被拉回开头。
    func testLongSentenceRestsAtItsEnd() {
        let app = XCUIApplication()
        let arguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchArguments = ["-LTScreen", "f2f-lines-7-long"] + arguments
        app.launch()
        let near = app.staticTexts["f2f.near.current"]
        let far = app.staticTexts["f2f.far.current"]
        let nearBar = app.descendants(matching: .any)["f2f.near.bar"]
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1.5)
        // 393×852 画板上：中线 386，正文从 22 起；半页高 312，最下面 84 渐隐，清楚的地方到 22 + 312 - 84 为止。
        let scale = app.frame.height / 852
        let start = (386 + 1 + 22) * scale, clearEnd = (386 + 1 + 22 + 312 - 84) * scale
        let height = near.frame.height
        XCTAssertGreaterThan(height, 250 * scale, "这一句要高过半页")
        func assertAtTail(_ message: String, line: UInt = #line) {
            XCTAssertLessThan(near.frame.maxY, clearEnd + 4, message, line: line)
            XCTAssertGreaterThan(near.frame.maxY, clearEnd - 32, message, line: line)
        }
        assertAtTail("最新一句停在句尾")
        XCTAssertEqual(nearBar.value as? String, "从新到旧第 1 句，共 7 句")
        save(app, "f2f-long-tail.png")

        // 往回翻一点，停在中间。
        let page = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.56))
        let tail = near.frame.minY
        page.press(forDuration: 0.05, thenDragTo: page.withOffset(CGVector(dx: 0, dy: 90)), withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1.5)
        let middle = near.frame.minY
        XCTAssertGreaterThan(middle, tail + 20, "翻得动")
        XCTAssertLessThan(middle, start - 10, "没有被拉回开头")
        XCTAssertEqual(near.frame.height, height, accuracy: 1, "字号不变")
        XCTAssertEqual(nearBar.value as? String, "从新到旧第 1 句，共 7 句", "还是这一句")
        save(app, "f2f-long-middle.png")

        // 往上翻过头一点，停在句尾；再翻才到下一句。
        page.press(forDuration: 0.05, thenDragTo: page.withOffset(CGVector(dx: 0, dy: tail - middle - 20)), withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1.5)
        assertAtTail("先停在句尾")
        page.withOffset(CGVector(dx: 0, dy: 60)).press(forDuration: 0.05, thenDragTo: page.withOffset(CGVector(dx: 0, dy: -110)),
                                                       withVelocity: .slow, thenHoldForDuration: 0.3)
        expectLabel(near, "需要提前准备哪些文件？")
        XCTAssertTrue(far.label.hasPrefix("This shipment"), "对方那半不动")

        // 拖回最新一句，又停在句尾。
        drag(nearBar, by: 60)
        awaits(for: NSPredicate(format: "value == %@", "从新到旧第 1 句，共 7 句"), evaluatedWith: nearBar)
        waitForAwaited(timeout: 4)
        Thread.sleep(forTimeInterval: 1)
        assertAtTail("回到最新一句的句尾")
        app.terminate()

        // 往回看的长句子，跳过去先停在开头。
        app.launchArguments = ["-LTScreen", "f2f-lines-7-longpast"] + arguments
        app.launch()
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        XCTAssertEqual(near.label, "提单和装箱单都要准备好。")
        drag(nearBar, by: -22)
        awaits(for: NSPredicate(format: "label BEGINSWITH %@", "这批货本来"), evaluatedWith: near)
        waitForAwaited(timeout: 4)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(near.frame.minY, start, accuracy: 6, "停在开头")
        save(app, "f2f-long-past.png")
        app.terminate()

        // 正在出字的一句，长过半页后一直看得到最新的字。
        app.launchArguments = ["-LTScreen", "f2f-lines-3-grow"] + arguments
        app.launch()
        awaits(for: NSPredicate(format: "label ENDSWITH %@", "第一时间打电话通知您。"), evaluatedWith: near)
        waitForAwaited(timeout: 25)
        Thread.sleep(forTimeInterval: 1.5)
        assertAtTail("跟着停在句尾")
        save(app, "f2f-long-grown.png")
    }

    /// 手指停住再抬手，字幕就停在手放开的地方；边动边松手才有惯性（2026-12-28 查出：停住再抬手也会自己滑走）。
    func testLongSentenceStaysWhereTheFingerStopped() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-7-long", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.staticTexts["f2f.near.current"]
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1.5)
        let page = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.56))
        let trace = app.descendants(matching: .any)["debug.roll"].firstMatch
        /// 拖 `dy`，停 `hold` 秒再抬手。`finger`、`atLift`：抬手那一刻手指（从系统认出拖动算起）和字幕各走了多少，App 自己记的；
        /// `moved`：抬手 1.5 秒后，屏幕上这句字幕一共挪了多少。
        func drag(_ dy: CGFloat, hold: TimeInterval) -> (finger: Double, atLift: Double, moved: Double) {
            let before = near.frame.minY
            page.press(forDuration: 0.05, thenDragTo: page.withOffset(CGVector(dx: 0, dy: dy)),
                       withVelocity: XCUIGestureVelocity(400), thenHoldForDuration: hold)
            Thread.sleep(forTimeInterval: 1.5)
            let moved = Double(near.frame.minY - before)
            let parts = (trace.value as? String ?? "").split(separator: " ").compactMap { Double($0) }
            print("ROLL 拖 \(dy)：\(parts)，最后 \(moved)")
            guard parts.count == 2 else {
                XCTFail("App 没收到这一下拖动")
                return (0, 0, moved)
            }
            return (parts[0], parts[1], moved)
        }
        // 刚开始拖的 10 到 21 点系统不给 App（2026-12-29 实测 23 次），多少看系统在哪一下认出来，所以不拿手指的总路程来比。
        for dy in [CGFloat(60), -40] {
            let step = drag(dy, hold: 0.5)
            XCTAssertGreaterThan(step.finger * (dy > 0 ? 1 : -1), 10, "方向对，真的拖动了")
            XCTAssertEqual(step.atLift, step.finger, accuracy: 1, "字幕跟着手指走")
            XCTAssertEqual(step.moved, step.atLift, accuracy: 1, "停在手放开的地方，抬手后不再动")
        }
        XCTAssertGreaterThan(drag(40, hold: 0).moved, 62, "边动边松手，还有惯性")
    }

    /// 按住说话会多出一句：在看最新的那一半跟着走，往回看的那一半不动，只提示有新句子。
    func testFaceToFaceNewSentenceWhileLookingBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-split-live", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.staticTexts["f2f.near.current"]
        let far = app.staticTexts["f2f.far.current"]
        let nearBar = app.descendants(matching: .any)["f2f.near.bar"]
        let farMic = app.buttons["f2f.mic.far"]
        XCTAssertTrue(near.waitForExistence(timeout: 8))

        // 一碰就松开不算说话。
        farMic.tap()
        XCTAssertEqual(nearBar.value as? String, "从新到旧第 1 句，共 7 句")

        drag(nearBar, by: -33)
        expectLabel(near, "您好，请问这批货什么时候到港？")
        farMic.press(forDuration: 0.8)
        expectLabel(far, "How many copies do we need?")
        expectLabel(near, "您好，请问这批货什么时候到港？")
        let unseen = NSPredicate(format: "value == %@", "从新到旧第 5 句，共 8 句，有新的句子")
        awaits(for: unseen, evaluatedWith: nearBar)
        waitForAwaited(timeout: 4)
        save(app, "f2f-unseen.png")

        nearBar.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0)).withOffset(CGVector(dx: 0, dy: 7)).tap()
        expectLabel(near, "一共需要几份？")
        let latest = NSPredicate(format: "value == %@", "从新到旧第 1 句，共 8 句")
        awaits(for: latest, evaluatedWith: nearBar)
        waitForAwaited(timeout: 4)

        app.buttons["f2f.mic.near"].press(forDuration: 0.8)
        expectLabel(near, "好的，我马上整理。")
        expectLabel(far, "OK, I will get them ready now.")
        save(app, "f2f-new-sentence.png")
    }

    /// 对话中底栏收成一条；点录音键和话筒以外的地方弹成完整转盘，点外面、按话筒、放着不动都会缩回。
    func testFaceToFacePanelExpandsAndCollapses() {
        let app = XCUIApplication()
        let arguments = ["-LTScreen", "f2f-split-live", "-LTBarStays", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchArguments = arguments + ["-LTPanelIdle", "120"]
        app.launch()
        let near = app.buttons["f2f.mic.near"]
        let far = app.buttons["f2f.mic.far"]
        let record = app.buttons["f2f.record"]
        let name = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        XCTAssertFalse(name.exists)
        func tapPage(_ x: CGFloat, _ y: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: x / 393, dy: y / 852)).tap()
        }

        // 点两个模式键中间：改对方语言。
        tapPage(197, 799)
        XCTAssertTrue(name.waitForExistence(timeout: 4), "点面板空白处弹出转盘")
        // 等弹簧停稳再量位置。
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(name.label, "英语")
        XCTAssertTrue(near.isHittable)
        XCTAssertTrue(record.isHittable)
        XCTAssertFalse(app.buttons["dial.record"].exists, "录音键只有一枚")
        XCTAssertFalse(app.buttons["dial.archive"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["f2f.targetCode"].exists)
        XCTAssertEqual(record.frame.midX, app.frame.width * 44.32 / 393, accuracy: 1)
        XCTAssertEqual(near.frame.midX, app.frame.width * 348.68 / 393, accuracy: 1)
        XCTAssertEqual(app.descendants(matching: .any)["f2f.mode.facetoface"].frame.midY,
                       app.frame.height * 720.78 / 852, accuracy: 1)
        save(app, "f2f-panel-open.png")

        // 对话中能换语言，换完转盘还在。
        app.descendants(matching: .any)["dial.letter.Z"].tap()
        let target = app.descendants(matching: .any)["dial.targetCode"]
        XCTAssertTrue(waitForLabel(target, "中文"), "选到另一侧正在用的语言，两侧对调")
        XCTAssertEqual(code(app.descendants(matching: .any)["dial.sourceCode"]), "USA")
        XCTAssertTrue(name.exists)

        // 点外面缩回。
        tapPage(120, 430)
        XCTAssertTrue(name.waitForNonExistence(timeout: 4), "点面板外面缩回")
        XCTAssertEqual(app.descendants(matching: .any)["f2f.targetCode"].label, "中文", "收成一条时写完整的语言名")
        XCTAssertEqual(app.descendants(matching: .any)["f2f.sourceCode"].label, "英语")
        XCTAssertFalse(app.descendants(matching: .any)["f2f.selectedLetter"].exists, "收成一条时没有字母条")
        save(app, "f2f-bar-names.png")

        // 点左边改我方语言；按住话筒立刻缩回，这一下照样算说话。
        tapPage(48, 735)
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertEqual(name.label, "英语")
        near.press(forDuration: 1)
        XCTAssertTrue(name.waitForNonExistence(timeout: 4), "开始说话就缩回")
        XCTAssertTrue(waitForValue(near, "按住说话"))
        assertMicrophones(app, locked: false)

        // 展开时开始录音：面板缩回一条，两只话筒还在。
        tapPage(197, 799)
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        // 点选中的语言名没有动作，面板不收。
        name.tap()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertTrue(name.exists)
        record.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 1)
        assertMicrophones(app)

        // 变形的半路停两帧给人看：弧、刻度、字母、按键要一起弯。
        for still in ["0.35", "0.65"] {
            app.terminate()
            app.launchArguments = arguments + ["-LTPanelProgress", still]
            app.launch()
            XCTAssertTrue(near.waitForExistence(timeout: 8))
            save(app, "f2f-panel-\(still).png")
        }

        // 放着不动，4 秒后自己缩回。
        app.terminate()
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        tapPage(197, 799)
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertTrue(name.waitForNonExistence(timeout: 12), "没人操作时自动缩回")
        waitFor("缩回以后对方话筒点得到", timeout: 10) { far.isHittable }
        assertMicrophones(app, locked: false)
    }

    /// 读一次屏慢的时候要九秒，到点时读到一半的那次会作废：画面早就对了也判没过
    /// （52534149179：锁 256.3 秒就锁上了，257 秒开始读，266 秒到点还没读完）。
    /// 跟系统的 `waitForExistence` 一样，到点再看最后一眼，不再多等。
    private func meets(_ predicate: NSPredicate, _ object: Any?, timeout: TimeInterval) -> Bool {
        if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: object)], timeout: timeout) == .completed { return true }
        if let element = object as? XCUIElement, !element.exists { return false }
        return predicate.evaluate(with: object)
    }

    private static var awaited: [(NSPredicate, Any?)] = []

    /// 记下等什么，由紧跟着的 `waitForAwaited` 去等。
    private func awaits(for predicate: NSPredicate, evaluatedWith object: Any?) { Self.awaited.append((predicate, object)) }

    private func waitForAwaited(timeout: TimeInterval, file: StaticString = #filePath, line: UInt = #line) {
        let all = Self.awaited
        Self.awaited = []
        XCTAssertEqual(all.count, 1, file: file, line: line)
        for (predicate, object) in all {
            XCTAssertTrue(meets(predicate, object, timeout: timeout), "等不到：\(predicate.predicateFormat)", file: file, line: line)
        }
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 10) -> Bool {
        meets(NSPredicate(format: "label == %@", label), element, timeout: timeout)
    }

    /// 锁正要出来的那一刻松手：锁照样收回去，两枚模式键都在。
    func testFaceToFaceLockGoesBackWhenReleasedAsItAppears() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-split-live", "-LTBarStays", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.buttons["f2f.mic.near"], broadcast = app.buttons["f2f.mode.broadcast"]
        XCTAssertTrue(near.waitForExistence(timeout: 30))
        for step in 0..<10 {
            let time = 0.26 + 0.02 * Double(step)
            near.press(forDuration: time)
            XCTAssertTrue(waitForValue(near, "按住说话"))
            XCTAssertTrue(broadcast.waitForExistence(timeout: 10), "按了 \(time) 秒松手，锁没收回去")
        }
    }

    /// 按住话筒往旁边的锁滑过去就锁住（我方往左，对方往右），松手也接着收；点锁、点话筒、按另一只话筒都结束这一句。
    /// 我方的锁出来时两枚模式键合成一枚，说完再分开。
    func testFaceToFaceLockTalk() {
        let app = XCUIApplication()
        // 要比 `save()` 最多等的 120 秒长得多：截图慢的那次，锁按设定自己先结束了（52500716893，截图用了 120.9 秒）。
        // 没人说话自己结束，由下面 `testFaceToFaceLockedTalkEndsWhenQuiet` 测。
        app.launchArguments = ["-LTScreen", "f2f-split-live", "-LTBarStays", "YES", "-LTTalkQuiet", "600",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.buttons["f2f.mic.near"], far = app.buttons["f2f.mic.far"]
        let nearLock = app.buttons["f2f.lock.near"], farLock = app.buttons["f2f.lock.far"]
        let locked = "已锁定，正在说"
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        XCTAssertFalse(nearLock.exists)

        // 没滑到头、上下滑、往反方向滑，松手都和平时一样结束。
        for (dx, dy) in [(-24, 0), (0, -70), (0, 40)] as [(CGFloat, CGFloat)] {
            push(near, by: dx, down: dy)
            XCTAssertTrue(waitForValue(near, "按住说话"))
            XCTAssertFalse(nearLock.exists)
        }
        expectLabel(app.staticTexts["f2f.near.current"], "好的，我马上整理。")
        push(far, by: -40)
        XCTAssertTrue(waitForValue(far, "按住说话"))
        XCTAssertFalse(farLock.exists)

        push(near, by: -70)
        XCTAssertTrue(waitForValue(near, locked), "松手以后还在收")
        XCTAssertTrue(nearLock.waitForExistence(timeout: 2))
        Thread.sleep(forTimeInterval: 0.8)
        let unit = app.frame.width / 393
        let face = app.descendants(matching: .any)["f2f.mode.facetoface"], broadcast = app.buttons["f2f.mode.broadcast"]
        XCTAssertEqual(nearLock.frame.midX, near.frame.midX - 92.49 * unit, accuracy: 1)
        XCTAssertEqual(nearLock.frame.midY, near.frame.midY, accuracy: 1)
        XCTAssertEqual(nearLock.frame.height, near.frame.height, accuracy: 1)
        XCTAssertEqual(face.frame.midX, 143.08 * unit, accuracy: 1, "两枚模式键合成白圈那一枚")
        XCTAssertEqual(far.value as? String, "按住说话", "锁住以后另一方恢复正常，一按就换人")
        XCTAssertFalse(broadcast.exists)
        save(app, "f2f-lock-near.png")
        nearLock.tap()
        XCTAssertTrue(waitForValue(near, "按住说话"), "点锁结束")
        XCTAssertTrue(nearLock.waitForNonExistence(timeout: 2))
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "点锁不会弹出转盘")
        XCTAssertTrue(broadcast.waitForExistence(timeout: 2))
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(face.frame.midX, 251.02 * unit, accuracy: 1, "说完再分开")
        assertMicrophones(app, locked: false)

        push(near, by: -70)
        XCTAssertTrue(waitForValue(near, locked))
        near.tap()
        XCTAssertTrue(waitForValue(near, "按住说话"), "点话筒结束")

        push(far, by: 70)
        XCTAssertTrue(waitForValue(far, locked))
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertEqual(farLock.frame.midX, far.frame.midX + 78, accuracy: 1)
        XCTAssertEqual(farLock.frame.midY, far.frame.midY, accuracy: 1)
        XCTAssertEqual(farLock.frame.height, far.frame.height, accuracy: 1)
        XCTAssertEqual(near.value as? String, "按住说话", "锁住以后另一方恢复正常，一按就换人")
        // 对方说话时，我方的两枚模式键不动。
        assertMicrophones(app)
        XCTAssertEqual(face.frame.midX, 251.02 * unit, accuracy: 1)
        save(app, "f2f-lock-far.png")
        // 另一方开口：锁着的一句结束，这一方接着说。
        push(near, by: -70)
        XCTAssertTrue(waitForValue(near, locked))
        XCTAssertEqual(far.value as? String, "按住说话")
        XCTAssertFalse(farLock.exists)
        near.tap()
        XCTAssertTrue(waitForValue(near, "按住说话"))
        assertMicrophones(app, locked: false)
    }

    /// 锁着话筒拉下通知中心再收回去：一直在收，不用重新锁。真的切到主屏幕才结束（2026-12-30 Ralph 定）。
    func testLockedTalkSurvivesNotificationCenter() {
        let app = XCUIApplication(), springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchArguments = ["-LTScreen", "f2f-split-live", "-LTTalkQuiet", "600", "-LTAwayCount", "YES",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.buttons["f2f.mic.near"], away = app.descendants(matching: .any)["debug.away"].firstMatch
        XCTAssertTrue(near.waitForExistence(timeout: 30))
        XCTAssertTrue(waitForValue(away, "盖住 0 切走 0 在", timeout: 20))
        push(near, by: -70)
        XCTAssertTrue(waitForValue(near, "已锁定，正在说"))

        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0))
        top.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.9)))
        // App 自己报真的被盖住了，不然这条测试等于没测。拉下来的途中，系统有时先报盖住、再报回来、又报盖住（52735173883 第 1 遍，
        // 图上通知中心确实拉下来了），所以不限报了几次；一次都没切走、现在不在前面，这两样不能少。
        let covered = meets(NSPredicate(format: "NOT value BEGINSWITH %@ AND value ENDSWITH %@", "盖住 0", " 切走 0 不在"), away, timeout: 20)
        save(app, "away-covered.png")
        print("AWAY 盖住后「\(away.value as? String ?? "没有")」\(away.label)")
        XCTAssertTrue(covered, "通知中心拉下来了：读到「\(away.value as? String ?? "没有")」，先后「\(away.label)」")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(near.value as? String, "已锁定，正在说", "盖住时还在收")
        let bottom = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.995))
        bottom.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
        let returned = meets(NSPredicate(format: "value ENDSWITH %@", " 切走 0 在"), away, timeout: 20)
        save(app, "away-returned.png")
        print("AWAY 收回后「\(away.value as? String ?? "没有")」\(away.label)")
        XCTAssertTrue(returned, "收回去了：读到「\(away.value as? String ?? "没有")」，先后「\(away.label)」")
        XCTAssertEqual(near.value as? String, "已锁定，正在说", "回来还锁着")
        XCTAssertTrue(app.buttons["f2f.lock.near"].exists)

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(meets(NSPredicate(format: "value CONTAINS %@ AND value ENDSWITH %@", "切走 1", " 在"), away, timeout: 20))
        XCTAssertTrue(waitForValue(near, "按住说话"), "真的切走就结束")
        XCTAssertTrue(app.buttons["f2f.lock.near"].waitForNonExistence(timeout: 4))
        print("AWAY 全程「\(away.value as? String ?? "没有")」\(away.label)")
    }

    /// 锁住以后一直没人说话：蓝边慢慢收短，收完自己结束。
    func testFaceToFaceLockedTalkEndsWhenQuiet() {
        let app = XCUIApplication()
        // 读一次屏慢的时候要九秒：设成 3 秒，还没读到「已锁定」就已经自己结束了（52534149179）。
        app.launchArguments = ["-LTScreen", "f2f-split-live", "-LTBarStays", "YES", "-LTTalkQuiet", "15",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.buttons["f2f.mic.near"]
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        push(near, by: -70)
        let locked = Date()
        XCTAssertTrue(waitForValue(near, "已锁定，正在说"))
        // 蓝边正收到一半的时候。
        Thread.sleep(forTimeInterval: max(0, 15 - Date().timeIntervalSince(locked)))
        save(app, "f2f-talk-ending.png")
        XCTAssertTrue(waitForValue(near, "按住说话", timeout: 12))
        // 收完那一刻锁还在往话筒后面退。
        XCTAssertTrue(app.buttons["f2f.lock.near"].waitForNonExistence(timeout: 2))
        XCTAssertTrue(near.isHittable)
    }

    /// 按住话筒再滑，`distance` 往右为正。
    private func push(_ mic: XCUIElement, by distance: CGFloat, down: CGFloat = 0) {
        let start = mic.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: distance, dy: down)))
    }

    private func drag(_ bar: XCUIElement, by distance: CGFloat) {
        let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)))
    }

    private func expectLabel(_ element: XCUIElement, _ label: String) {
        awaits(for: NSPredicate(format: "label == %@", label), evaluatedWith: element)
        waitForAwaited(timeout: 10)
    }

    /// 面对面的按键位置一直一样：左上角是对方话筒，右下角是我方话筒，录音键和模式键不动。
    /// `locked`：正在录音或正在说话，不能换模式。
    private func assertMicrophones(_ app: XCUIApplication, locked: Bool = true) {
        let record = app.buttons["f2f.record"]
        let near = app.buttons["f2f.mic.near"]
        let far = app.buttons["f2f.mic.far"]
        let broadcast = app.buttons["f2f.mode.broadcast"]
        let face = app.descendants(matching: .any)["f2f.mode.facetoface"]
        XCTAssertEqual(app.buttons.matching(identifier: "f2f.mic.near").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "f2f.mic.far").count, 1)
        // 转盘刚收起来，键还在走最后一小段：停稳了再看。
        waitFor("录音键和两枚话筒都点得到", timeout: 10) { record.isHittable && near.isHittable && far.isHittable }
        XCTAssertTrue(broadcast.exists)
        XCTAssertEqual(broadcast.isEnabled, !locked, "录音中、说话中不能换模式")
        XCTAssertTrue(face.exists)
        XCTAssertEqual(near.frame.midX, app.frame.width * 343.51 / 393, accuracy: 1)
        XCTAssertEqual(near.frame.midY, record.frame.midY, accuracy: 1)
        XCTAssertLessThan(face.frame.maxX, near.frame.minX)
        let menu = app.buttons["f2f.more"].frame
        XCTAssertEqual(far.frame.midY, 82, accuracy: 1)
        XCTAssertEqual(far.frame.height, menu.height, accuracy: 1)
        XCTAssertEqual(far.frame.width, 96, accuracy: 1)
        XCTAssertEqual(far.frame.minX, 16, accuracy: 1, "对方话筒在左上角")
        XCTAssertEqual(menu.maxX, app.frame.width - 16, accuracy: 1)
        XCTAssertGreaterThan(menu.minY, app.frame.midY, "菜单键在我方这半边，对方碰不到")
        XCTAssertLessThan(menu.maxY, app.frame.height - 151.438, "菜单键在底栏上面")
    }

    /// 松开只停止当前话筒的收音，不结束对话；结束以后两只话筒还在。
    func testFaceToFaceTurnTaking() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-split", "-LTBarStays", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.buttons["f2f.mic.near"]
        let far = app.buttons["f2f.mic.far"]
        XCTAssertTrue(near.waitForExistence(timeout: 8))
        XCTAssertTrue(far.exists)
        XCTAssertEqual(near.value as? String, "正在说")
        XCTAssertEqual(far.value as? String, "另一方正在说", "我方按着、没锁，对方按了没用")
        // 下半是中文（我方原文 + 对方的译文），上半是英文。
        XCTAssertTrue(app.staticTexts["提单和装箱单都要准备好。"].exists)
        XCTAssertTrue(app.staticTexts["需要提前准备哪些文件？"].exists)
        XCTAssertTrue(app.staticTexts["Please prepare the bill of lading and the packing list."].exists)
        XCTAssertTrue(app.staticTexts["What documents should be prepared in advance?"].exists)
        save(app, "f2f-split.png")

        near.press(forDuration: 0.35)
        XCTAssertTrue(waitForValue(near, "按住说话"))
        XCTAssertEqual(far.value as? String, "按住说话")
        // 两边都停了，录音还在继续。
        let record = app.buttons["f2f.record"]
        XCTAssertEqual(record.label, "停止录音")
        assertMicrophones(app)

        record.tap()
        XCTAssertTrue(waitForLabel(record, "开始录音"))
        assertMicrophones(app, locked: false)

        record.tap()
        XCTAssertTrue(waitForLabel(record, "停止录音"))
        assertMicrophones(app)
        XCTAssertEqual(near.value as? String, "按住说话")
        XCTAssertEqual(far.value as? String, "按住说话")
        XCTAssertEqual(record.label, "停止录音")
    }

    func testFaceToFaceUpperMicrophoneRelease() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-split-far", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let near = app.buttons["f2f.mic.near"]
        let far = app.buttons["f2f.mic.far"]
        XCTAssertTrue(far.waitForExistence(timeout: 8))
        assertMicrophones(app)
        XCTAssertEqual(far.value as? String, "正在说")
        XCTAssertEqual(near.value as? String, "另一方正在说", "对方按着、没锁，我方按了没用")
        // 手指滑开、在别处松开，也算松手（往右滑是锁定，所以往下）。
        let start = far.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.25, thenDragTo: start.withOffset(CGVector(dx: -20, dy: 160)))
        XCTAssertTrue(waitForValue(far, "按住说话"))
        XCTAssertEqual(near.value as? String, "按住说话")
        XCTAssertEqual(app.buttons["f2f.record"].label, "停止录音")
    }

    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 10) -> Bool {
        meets(NSPredicate(format: "value == %@", value), element, timeout: timeout)
    }

    func testEveryLanguageCodeIsFullyVisible() {
        let codes = [
            ("ar", "ARB"), ("pl", "POL"), ("de", "DEU"), ("ru", "RUS"), ("fr", "FRA"),
            ("fil", "PHL"), ("km", "KHM"), ("ko", "KOR"), ("nl", "NLD"), ("cs", "CZE"),
            ("lo", "LAO"), ("ms", "MYS"), ("my", "MMR"), ("pt", "PRT"), ("ja", "JPN"),
            ("sv", "SWE"), ("th", "THA"), ("tr", "TUR"), ("uk", "UKR"), ("es", "ESP"),
            ("el", "GRC"), ("it", "ITA"), ("hi", "IND"), ("id", "IDN"), ("en", "USA"),
            ("vi", "VNM"), ("zh", "CHN"),
        ]
        for (id, expected) in codes {
            let app = XCUIApplication()
            let sourceId = id == "en" ? "zh" : "en"
            let sourceCode = id == "en" ? "CHN" : "USA"
            app.launchArguments = ["-LTScreen", "main-dial", "-LTLanguage", id, "-LTSourceLanguage", sourceId,
                                   "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let pill = app.descendants(matching: .any)["dial.targetCode"]
            XCTAssertTrue(pill.waitForExistence(timeout: 8), id)
            XCTAssertEqual(code(pill), expected, id)
            // 胶囊按字的宽度算；最窄的 ITA 是 35。
            XCTAssertGreaterThan(pill.frame.width, 34, id)
            let source = app.descendants(matching: .any)["dial.sourceCode"]
            XCTAssertEqual(code(source), sourceCode, id)
            app.terminate()
        }
    }

    func testGreetingRemainsAfterMicrophoneDenial() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTArc", "-LTGreeting", "Good morning",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let greeting = app.descendants(matching: .any)["greeting"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["dial.record"].isEnabled, "麦克风没开，不能录音")
        let mic = app.buttons["solo.mic"]
        mic.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var denied = false
        for title in ["不允许", "Don’t Allow", "Don't Allow"] {
            let deny = springboard.buttons[title]
            if deny.waitForExistence(timeout: 2) {
                deny.tap()
                denied = true
                break
            }
        }
        XCTAssertTrue(greeting.waitForExistence(timeout: 4))
        app.buttons["菜单"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["menu.panel"].waitForExistence(timeout: 4))
        app.descendants(matching: .any)["menu.close"].tap()
        XCTAssertTrue(greeting.waitForExistence(timeout: 4))
        save(app, "greeting-mic-denied.png")
        // 真的拒绝以后切到面对面：两只话筒都是关着的，提示还在。
        guard denied else { return }
        XCTAssertEqual(mic.value as? String, "麦克风权限已关闭")
        XCTAssertEqual(mic.label, "开始翻译")
        app.descendants(matching: .any)["dial.mode.facetoface"].tap()
        for id in ["f2f.mic.near", "f2f.mic.far"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 4), id)
            XCTAssertEqual(app.buttons[id].value as? String, "麦克风权限已关闭", id)
        }
    }

    func testLongestLanguageNameIsNotTruncated() {
        for language in ["zh-Hans", "en"] {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", "main-dial", "-LTLanguage", "uk", "-LTSourceLanguage", "de",
                                   "-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "zh_CN"]
                + Self.allLanguages
            app.launch()
            let name = app.descendants(matching: .any)["dial.selectedLanguage"]
            XCTAssertTrue(name.waitForExistence(timeout: 8), language)
            XCTAssertEqual(name.label, language == "en" ? "Ukrainian" : "乌克兰语", language)
            XCTAssertFalse(name.label.contains("…"), language)
            XCTAssertEqual(code(app.descendants(matching: .any)["dial.targetCode"]), "UKR", language)
            XCTAssertEqual(code(app.descendants(matching: .any)["dial.sourceCode"]), "DEU", language)
            if language == "zh-Hans" { save(app, "pill-longest.png") }
            app.terminate()
        }
    }

    func testEnglishArcFollowsEnglishAlphabet() {
        let english: [(String, String, String, String)] = [
            ("en", "English", "E", "Dutch"),
            ("uk", "Ukrainian", "U", "Turkish"),
            ("hi", "Hindi", "H", "Greek"),
            ("de", "German", "G", "French"),
            ("es", "Spanish", "S", "Russian"),
        ]
        for (id, name, letter, neighbor) in english {
            let app = openDial(id: id, language: "en", locale: "en_US")
            let selected = app.descendants(matching: .any)["dial.selectedLanguage"]
            XCTAssertEqual(selected.label, name, id)
            XCTAssertEqual(app.descendants(matching: .any)["dial.selectedLetter"].label, letter, id)
            XCTAssertTrue(app.descendants(matching: .any)[neighbor].waitForExistence(timeout: 4), "\(id) 旁边应是 \(neighbor)")
            save(app, "dial-\(letter.lowercased())-selected-en.png")
            app.terminate()
        }
        let chinese: [(String, String, String, String, String)] = [
            ("en", "英语", "Y", "印尼语", "e"),
            ("uk", "乌克兰语", "W", "土耳其语", "u"),
            ("hi", "印地语", "Y", "意大利语", "h"),
            ("de", "德语", "D", "波兰语", "g"),
            ("es", "西班牙语", "X", "乌克兰语", "s"),
        ]
        for (id, name, letter, neighbor, file) in chinese {
            let app = openDial(id: id, language: "zh-Hans", locale: "zh_CN")
            let selected = app.descendants(matching: .any)["dial.selectedLanguage"]
            XCTAssertEqual(selected.label, name, id)
            XCTAssertEqual(app.descendants(matching: .any)["dial.selectedLetter"].label, letter, id)
            XCTAssertTrue(app.descendants(matching: .any)[neighbor].waitForExistence(timeout: 4), id)
            save(app, "dial-\(file)-selected-zh.png")
            app.terminate()
        }
    }

    func testTappingEveryLetterSelectsTheRightLanguage() {
        let chinese: [Character: String] = [
            "A": "ARB", "B": "POL", "C": "DEU", "D": "DEU", "E": "RUS", "F": "FRA",
            "G": "KHM", "H": "KOR", "I": "CZE", "J": "CZE", "K": "LAO", "L": "LAO",
            "M": "MYS", "N": "MYS", "O": "PRT", "P": "PRT", "Q": "JPN", "R": "JPN",
            "S": "THA", "T": "THA", "U": "THA", "V": "UKR", "W": "UKR", "X": "ESP",
            "Y": "ITA", "Z": "CHN",
        ]
        let english: [Character: String] = [
            "A": "ARB", "B": "MMR", "C": "CHN", "D": "NLD", "E": "USA", "F": "PHL",
            "G": "DEU", "H": "IND", "I": "IDN", "J": "JPN", "K": "KHM", "L": "LAO",
            "M": "MYS", "N": "MYS", "O": "POL", "P": "POL", "Q": "RUS", "R": "RUS",
            // 字母环两头不接：Y、Z 最近的是 V，不再绕到 A。
            "S": "ESP", "T": "THA", "U": "UKR", "V": "VNM", "W": "VNM", "X": "VNM",
            "Y": "VNM", "Z": "VNM",
        ]
        tapEveryLetter(language: "zh-Hans", locale: "zh_CN", expected: chinese)
        tapEveryLetter(language: "en", locale: "en_US", expected: english)
    }

    private func tapEveryLetter(language: String, locale: String, expected: [Character: String]) {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTArc", "-AppleLanguages", "(\(language))", "-AppleLocale", locale, "-LTPanelIdle", "120"]
            + Self.allLanguages
        app.launch()
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var remaining = Set(alphabet)
        var steps = 0
        while !remaining.isEmpty {
            steps += 1
            XCTAssertLessThan(steps, 80, "\(language) 字母点不完，还剩 \(remaining)")
            // 等转盘停稳：刚点完 V 会选中 W，半路上看到的 W 一会儿就不是能点的字母了。
            Thread.sleep(forTimeInterval: 0.4)
            let visible = remaining.filter { app.descendants(matching: .any)["dial.letter.\($0)"].exists }
            if let letter = visible.sorted().first {
                app.descendants(matching: .any)["dial.letter.\(letter)"].tap()
                let wanted = expected[letter]!
                let target = app.descendants(matching: .any)["dial.targetCode"]
                let deadline = Date().addingTimeInterval(4)
                while code(target) != wanted, Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }
                XCTAssertEqual(code(target), wanted, "\(language) 点 \(letter)")
                remaining.remove(letter)
            } else {
                let shown = alphabet.filter { app.descendants(matching: .any)["dial.letter.\($0)"].exists }
                let current = app.descendants(matching: .any)["dial.selectedLetter"].label
                let missing = remaining.min()!
                let toward = shown
                    .filter { String($0) != current }
                    .min { abs(Int($0.asciiValue!) - Int(missing.asciiValue!)) < abs(Int($1.asciiValue!) - Int(missing.asciiValue!)) }
                guard let advance = toward else {
                    XCTFail("\(language) 看不到还能点的字母，还剩 \(remaining)")
                    return
                }
                app.descendants(matching: .any)["dial.letter.\(advance)"].tap()
                _ = app.descendants(matching: .any)["dial.targetCode"].waitForExistence(timeout: 4)
            }
        }
        app.terminate()
    }

    private func openDial(id: String, language: String, locale: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main-dial", "-LTLanguage", id,
                               "-AppleLanguages", "(\(language))", "-AppleLocale", locale] + Self.allLanguages
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["dial.selectedLanguage"].waitForExistence(timeout: 8), id)
        return app
    }

    /// 面对面展开后拖字母环和单向转盘一样。
    /// 拖到一半圆牌也不能盖住旁边的名字：圆牌是取景框，名字从里面滑过去。
    func testFaceToFaceDialFollowsFinger() {
        let app = launch(skipLogin: true, allLanguages: true, panelIdle: 120)
        let faceKey = app.descendants(matching: .any)["dial.mode.facetoface"]
        XCTAssertTrue(faceKey.waitForExistence(timeout: 8))
        faceKey.tap()
        // 刚切进来是弧形，点对方代码直接长出语言环。
        let target = app.descendants(matching: .any)["dial.targetCode"]
        XCTAssertTrue(target.waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 0.6)
        target.tap()
        let name = app.descendants(matching: .any)["dial.selectedLanguage"]
        let letter = app.descendants(matching: .any)["dial.selectedLetter"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        // 等弹簧停稳，圆心才量得准。
        Thread.sleep(forTimeInterval: 1)
        // 字母环往后拖到头：停在 Z 的中文，外圈跟着到。
        dragAroundDial(app, radius: 200, from: 20, to: -20, holding: 0.6)
        awaits(for: NSPredicate { _, _ in letter.label == "Z" && name.label == "中文" }, evaluatedWith: nil)
        waitForAwaited(timeout: 4)

        let before = (name: name.label, letter: letter.label)
        dragAroundDial(app, radius: 266, from: -18, to: 18)
        awaits(for: NSPredicate { _, _ in name.label != before.name }, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        save(app, "f2f-ring-drag.png")

        dragAroundDial(app, radius: 200, from: -25, to: 25)
        awaits(for: NSPredicate { _, _ in letter.label != before.letter }, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        save(app, "f2f-letter-drag.png")
    }

    /// 面对面：从转盘切过去，展开、点字母、换到源语言，再切回单向翻译。
    func testFaceToFaceRoundTrip() {
        let app = launch(skipLogin: true, allLanguages: true, panelIdle: 120)
        let faceKey = app.descendants(matching: .any)["dial.mode.facetoface"]
        XCTAssertTrue(faceKey.waitForExistence(timeout: 8))
        faceKey.tap()

        // 点外面，弧形收成一条。
        XCTAssertTrue(app.staticTexts["f2f.near.greeting"].firstMatch.waitForExistence(timeout: 4), "面对面空闲时问候语要在")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.62)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["f2f.targetCode"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLetter"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["f2f.selectedLetter"].exists)
        Thread.sleep(forTimeInterval: 1)
        save(app, "f2f-idle.png")

        app.descendants(matching: .any)["f2f.targetCode"].tap()
        let name = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertEqual(name.label, "英语")
        XCTAssertLessThan(app.buttons["dial.swap"].frame.width, 60, "对调键只占自己那一小块")

        // 中文界面点 X：拼音顺序里 X 的第一种是西班牙语。
        let target = app.descendants(matching: .any)["dial.targetCode"]
        app.descendants(matching: .any)["dial.letter.X"].tap()
        awaits(for: NSPredicate { _, _ in name.label == "西班牙语" && self.code(target) == "ESP" }, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        save(app, "f2f-letter-x.png")

        // 点左边换去改源语言，转盘转到中文。
        app.descendants(matching: .any)["dial.sourceCode"].tap()
        XCTAssertTrue(waitForLabel(name, "中文"))
        save(app, "f2f-panel-source.png")

        // 收起，回到单向：底栏不变，目标语言保持西班牙语。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4))
        app.descendants(matching: .any)["f2f.mode.broadcast"].tap()
        XCTAssertTrue(app.buttons["dial.record"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.descendants(matching: .any)["f2f.targetCode"].label, "西班牙语")
        XCTAssertFalse(app.descendants(matching: .any)["f2f.selectedLetter"].exists)
        XCTAssertFalse(app.buttons["f2f.mic.near"].exists)
        XCTAssertFalse(app.buttons["f2f.mic.far"].exists)
        save(app, "f2f-back-to-dial.png")
    }

    /// 语言环首尾相接：从最后一种（中文）点到第一种（阿拉伯语）只转一格。看不到动画，只查落点和旁边的名字都对。
    func testDialCrossesTheSeam() {
        let app = openDial(id: "ar", language: "zh-Hans", locale: "zh_CN")
        let name = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertEqual(name.label, "阿拉伯语")
        dragAroundDial(app, radius: 266, from: -10, to: 10)
        awaits(for: NSPredicate { _, _ in name.label != "阿拉伯语" }, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        save(app, "dial-seam.png")
    }

    // MARK: - 置灰（默认四种：中、英、法、越）

    /// 中文界面：没开通的名称是灰的（无障碍值「未开通」），点了不变；点没开通语言的字母不会选中它。
    func testDisabledLanguagesAreGrayAndNotSelectable() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTArc", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + ["-LTPanelIdle", "120"] + Self.defaultFour
        app.launch()
        let target = app.descendants(matching: .any)["dial.targetCode"]
        let source = app.descendants(matching: .any)["dial.sourceCode"]
        let letter = app.descendants(matching: .any)["dial.selectedLetter"]
        XCTAssertTrue(target.waitForExistence(timeout: 8))
        XCTAssertEqual(code(target), "USA")
        XCTAssertEqual(code(source), "CHN")

        // X 下面只有西班牙语、希腊语，都没开通：去最近的有开通语言的字母 Y，取英语（已是目标，不变）。
        app.descendants(matching: .any)["dial.letter.X"].tap()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(code(target), "USA")
        XCTAssertEqual(letter.label, "Y")
        // W（乌克兰语）同理。
        app.descendants(matching: .any)["dial.letter.W"].tap()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(code(target), "USA")

        // 点字母时转盘已经展开；再点一次「英语」反而会收起来。
        let indonesian = app.descendants(matching: .any)["印尼语"]
        XCTAssertTrue(indonesian.waitForExistence(timeout: 4))
        XCTAssertEqual(indonesian.value as? String, "未开通")
        save(app, "dial-disabled-open.png")
        indonesian.tap()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(code(target), "USA", "点灰色的印尼语不能选中")
        let vietnamese = app.descendants(matching: .any)["越南语"]
        XCTAssertTrue(vietnamese.exists)
        XCTAssertNotEqual(vietnamese.value as? String, "未开通")

        // Z 是中文（源语言）：照旧对调。
        app.descendants(matching: .any)["dial.letter.Z"].tap()
        let swapped = NSPredicate { _, _ in self.code(source) == "USA" && self.code(target) == "CHN" }
        awaits(for: swapped, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        app.descendants(matching: .any)["dial.swap"].tap()
        let back = NSPredicate { _, _ in self.code(source) == "CHN" && self.code(target) == "USA" }
        awaits(for: back, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
    }

    /// 拖动停在没开通的语言上，顺着拖动方向跳到下一种已开通的：从英语往回拖一格，跳过印尼语……一直到法语。
    func testDisabledDragSkipsToNextEnabled() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTArc", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + ["-LTPanelIdle", "120"] + Self.defaultFour
        app.launch()
        let target = app.descendants(matching: .any)["dial.targetCode"]
        XCTAssertTrue(target.waitForExistence(timeout: 8))
        target.tap()
        let name = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertEqual(name.label, "英语")
        // 沿外圈顺时针绕约 36°（约 3 格），往回。
        // 停在英语往回的任何一个没开通的语言上，都会顺着方向跳到法语，所以拖几格结果都一样。
        dragAroundDial(app, radius: 266, from: -18, to: 18)
        let landed = NSPredicate { _, _ in self.code(target) == "FRA" && name.label == "法语" }
        awaits(for: landed, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        save(app, "dial-disabled-drag.png")
    }

    /// 英文界面：开通的字母是 C(Chinese) E(English) F(French) V(Vietnamese)。
    /// 点 D：C、E 一样近，取后面的 E → English。点 G（German 没开通）→ 最近的 F → French。
    func testDisabledLetterTieTakesLaterLetter() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main-dial-disabled", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let target = app.descendants(matching: .any)["dial.targetCode"]
        let letter = app.descendants(matching: .any)["dial.selectedLetter"]
        XCTAssertTrue(target.waitForExistence(timeout: 8))
        XCTAssertEqual(code(target), "FRA")
        XCTAssertEqual(letter.label, "F")
        save(app, "dial-disabled-en.png")

        app.descendants(matching: .any)["dial.letter.D"].tap()
        let tie = NSPredicate { _, _ in self.code(target) == "USA" && letter.label == "E" }
        awaits(for: tie, evaluatedWith: nil)
        waitForAwaited(timeout: 4)

        app.descendants(matching: .any)["dial.letter.G"].tap()
        let nearest = NSPredicate { _, _ in self.code(target) == "FRA" && letter.label == "F" }
        awaits(for: nearest, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
    }

    /// 面对面的面板：灰色名称点不了；拖过去会跳过没开通的。
    func testDisabledFaceToFacePanelSkips() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTArc", "-LTPanelIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            + Self.defaultFour
        app.launch()
        let faceKey = app.descendants(matching: .any)["dial.mode.facetoface"]
        XCTAssertTrue(faceKey.waitForExistence(timeout: 8))
        faceKey.tap()
        let bar = app.descendants(matching: .any)["dial.targetCode"]
        XCTAssertTrue(bar.waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 0.6)
        bar.tap()
        let name = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 1)
        // X 没有开通的语言：去 Y 的英语，不变。
        app.descendants(matching: .any)["dial.letter.X"].tap()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(name.label, "英语")

        let indonesian = app.descendants(matching: .any)["印尼语"]
        XCTAssertTrue(indonesian.waitForExistence(timeout: 4))
        XCTAssertEqual(indonesian.value as? String, "未开通")
        save(app, "f2f-disabled-panel.png")
        indonesian.tap()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(name.label, "英语", "点灰色的印尼语不能选中")

        dragAroundDial(app, radius: 266, from: -18, to: 18)
        XCTAssertTrue(waitForLabel(name, "法语"))
        save(app, "f2f-disabled-step.png")
    }

    /// 截图模式里固定是早上的第一句。
    private static let morning = "早上好"

    /// 两侧的三字母代码：旁白读语言名，代码放在值里。
    private func code(_ element: XCUIElement) -> String { element.value as? String ?? "" }

    /// 转盘机制的回归测试（R6 验收清单：字母序、同字母取第一个、空字母取最近）用 27 种全开，
    /// 和置灰无关。只在 DEBUG 包里生效。置灰行为由下面 `testDisabled…` 用默认四种单独测。
    private static let allLanguages = ["-LTSpeechLanguages", "all"]
    private static let defaultFour = ["-LTSpeechLanguages", "zh,en,fr,vi"]

    /// 绕转盘圆心拖动。角度 0° 在正上方、顺时针为正，半径用 393 画板单位。
    /// 圆心按选中字母圆片推：画板里圆片中心 (197.00, 624.27)，圆心 (196.50, 822.0)。
    /// XCUITest 只会走直线，弦的中点离圆心近一点（36° 时约 0.95 倍），仍在同一个环带里；
    /// 判断是哪个环只看按下的位置。
    private func dragAroundDial(_ app: XCUIApplication, radius: CGFloat, from: CGFloat, to: CGFloat,
                                holding: TimeInterval = 0) {
        let chip = app.descendants(matching: .any)["dial.selectedLetter"].frame
        let unit = app.frame.width / 393
        let center = CGPoint(x: chip.midX + (196.5 - 197.0) * unit, y: chip.midY + (822.0 - 624.27) * unit)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func point(_ degrees: CGFloat) -> XCUICoordinate {
            let radians = degrees * .pi / 180
            return origin.withOffset(CGVector(dx: center.x + radius * unit * sin(radians),
                                              dy: center.y - radius * unit * cos(radians)))
        }
        point(from).press(forDuration: 0.1, thenDragTo: point(to), withVelocity: .default, thenHoldForDuration: holding)
    }

    /// `panelIdle`：面对面面板几秒没人碰才收起；截图慢，要连着操作面板的测试放长。
    private func launch(skipLogin: Bool, allLanguages: Bool = false, panelIdle: Int? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        if let panelIdle { app.launchArguments += ["-LTPanelIdle", "\(panelIdle)"] }
        if skipLogin { app.launchArguments += ["-skipLogin", "-LTArc"] }
        if allLanguages { app.launchArguments += Self.allLanguages }
        app.launch()
        return app
    }

    // MARK: - 用量和统计的加载（2026-12-28 Ralph：照画板做）

    private func openUsage(_ screen: String, _ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        return app
    }

    private func wait(_ element: XCUIElement, _ format: String, _ text: String, timeout: TimeInterval, _ message: String) {
        XCTAssertTrue(meets(NSPredicate(format: format, text), element, timeout: timeout), message)
    }

    /// 用量页：等的时候、到了、取不到，「查看详细统计」都在同一个位置。
    func testUsageKeepsItsPlaceWhileLoading() {
        var tops: [CGFloat] = []
        for fails in [false, true] {
            let app = openUsage("account-usage", ["-LTUsageWait", "20", "-LTWaitFails", fails ? "YES" : "NO"])
            let details = app.descendants(matching: .any)["usage.details"].firstMatch
            let summary = app.descendants(matching: .any)["account.usageSummary"].firstMatch
            XCTAssertTrue(details.waitForExistence(timeout: 8))
            XCTAssertTrue(summary.label.contains("正在加载"), summary.label)
            tops.append(details.frame.minY)
            if fails {
                XCTAssertTrue(app.staticTexts["usage.failed"].waitForExistence(timeout: 45))
                save(app, "usage-failed.png")
            } else {
                save(app, "usage-loading.png")
                wait(summary, "label CONTAINS %@", "Credits", timeout: 45, "数据到了要换成数字")
                save(app, "usage-loaded.png")
            }
            tops.append(details.frame.minY)
            app.terminate()
        }
        for top in tops { XCTAssertEqual(top, tops[0], accuracy: 0.5, "\(tops)") }
    }

    /// 用量页「本期用量」的几种样子（2026-12-28 Ralph：照这个改）。
    func testUsageShowsCreditsOfThisPeriod() {
        let cases: [(kind: String, label: String, plans: Bool, file: String)] = [
            ("42", "Pro，已用 42%，共 300 Credits，用了 126，1月18日 到期", false, "usage-credits-42.png"),
            ("85", "Pro，已用 85%，共 300 Credits，用了 255，1月18日 到期", false, "usage-credits-85.png"),
            ("92", "Pro，已用 92%，共 300 Credits，用了 276，1月18日 到期", true, "usage-credits-92.png"),
            ("100", "Pro，已用完，共 300 Credits，用了 300，1月18日 到期", true, "usage-credits-100.png"),
            ("none", "订阅，1月18日 到期", false, "usage-credits-none.png"),
            ("unlimited", "不限量账户，不限量，本期已用 412 Credits，1月18日 到期", false, "usage-credits-unlimited.png"),
            ("expired", "订阅，已过期，12月16日 22:00 已到期", false, "usage-credits-expired.png"),
        ]
        for item in cases {
            let app = openUsage("account-usage", ["-LTQuota", item.kind])
            let plan = app.descendants(matching: .any)["usage.plan"].firstMatch
            XCTAssertTrue(plan.waitForExistence(timeout: 8), item.kind)
            XCTAssertEqual(plan.label, item.label)
            XCTAssertTrue(app.staticTexts["使用记录"].exists)
            XCTAssertTrue(app.staticTexts["本期用量"].exists)
            XCTAssertEqual(app.buttons["usage.plans"].exists, item.plans, item.kind)
            Thread.sleep(forTimeInterval: 1.5)
            save(app, item.file)
            app.terminate()
        }
    }

    /// 选择方案页开着时服务器改了数：说明和卡片直接换；没有上限的写「不限量」。
    func testPlansFollowTheServer() {
        let app = openUsage("plans", ["-LTPlansAfter", "20"])
        let summary = app.descendants(matching: .any)["plan.summary"].firstMatch
        let card = app.descendants(matching: .any)["plan.card.pro"].firstMatch
        let next = app.descendants(matching: .any)["plan.card.max"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 8))
        XCTAssertEqual(summary.label, "按月付费 · 每月 300 Credits · 离线语言包")
        XCTAssertEqual(card.label, "300 Credits")
        XCTAssertEqual(next.label, "600 Credits")
        save(app, "plans-built-in.png")
        wait(summary, "label == %@", "按月付费 · 每月 600 Credits · 离线语言包", timeout: 40, "说明要跟着换")
        XCTAssertEqual(card.label, "600 Credits")
        XCTAssertEqual(next.label, "不限量")
        app.swipeLeft()
        wait(summary, "label == %@", "按月付费 · 不限量 · 离线语言包", timeout: 6, "滑到 Max")
        save(app, "plans-unlimited.png")
    }

    /// 1 Credit 从 60 秒变成 30 秒：用量页的已用、上限和总数一起翻倍，百分比不变。
    func testUsageFollowsTheRate() {
        let app = openUsage("account-usage", ["-LTQuota", "42", "-LTPlansAfter", "25"])
        let plan = app.descendants(matching: .any)["usage.plan"].firstMatch
        let summary = app.descendants(matching: .any)["account.usageSummary"].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 8))
        XCTAssertEqual(plan.label, "Pro，已用 42%，共 300 Credits，用了 126，1月18日 到期")
        let before = number(summary.label)
        XCTAssertGreaterThan(before, 0, summary.label)
        wait(plan, "label == %@", "Pro，已用 42%，共 600 Credits，用了 252，1月18日 到期", timeout: 40, "用量要跟着换")
        // 往下取整，可能多 1。
        XCTAssertTrue((before * 2...before * 2 + 1).contains(number(summary.label)), "\(before) → \(summary.label)")
    }

    /// 统计页开着时换算变了：大数字、刻度一起换。
    func testStatsFollowTheRate() {
        let (app, _, top, _) = openDay14(["-LTPlansAfter", "45", "-LTDayWait", "0.1"])
        let headline = app.descendants(matching: .any)["stats.headline"].firstMatch
        XCTAssertTrue(headline.label.contains("Credits"), headline.label)
        let before = number(headline.label), oldTop = number(top.label)
        save(app, "stats-rate-60.png")
        wait(headline, "label != %@", headline.label, timeout: 70, "大数字要跟着换")
        // 四舍五入，最多差 1。
        XCTAssertLessThanOrEqual(abs(number(headline.label) - before * 2), 1, "\(before) → \(headline.label)")
        XCTAssertGreaterThan(number(top.label), oldTop)
        save(app, "stats-rate-30.png")
    }

    /// 「… 1,234 Credits」里的数；刻度只有数字，就是它自己。
    private func number(_ label: String) -> Int {
        let range = label.range(of: "[0-9][0-9,]*(?= Credit)", options: .regularExpression)
        return Int((range.map { String(label[$0]) } ?? label).replacingOccurrences(of: ",", with: "")) ?? 0
    }

    /// 快用完时的「看套餐」打开选择方案页，关掉还在用量页。
    func testUsagePlansKeyOpensPlans() {
        let app = openUsage("account-usage", ["-LTQuota", "92"])
        let key = app.buttons["usage.plans"].firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 8))
        waitUntilTappable()
        XCTAssertEqual(key.frame.height, 44, accuracy: 0.5)
        key.tap()
        XCTAssertTrue(app.buttons["plans.close"].waitForExistence(timeout: 6), "要打开选择方案")
        waitUntilTappable()
        app.buttons["plans.close"].tap()
        XCTAssertTrue(key.waitForExistence(timeout: 6))
    }

    /// 统计页翻到没取过的一周：等的时候「常用语言」还在、点不动，到了换成新数字，位置不变。
    func testStatsKeepOldWeekUntilTheNewOneArrives() {
        let app = openUsage("usage-stats", ["-LTStatsWait", "25"])
        let headline = app.descendants(matching: .any)["stats.headline"].firstMatch
        let title = app.descendants(matching: .any)["stats.navTitle"].firstMatch
        let languages = app.staticTexts["常用语言"].firstMatch
        let row = app.descendants(matching: .any)["stats.lang.zh-en"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let old = headline.label, top = languages.frame.minY, spot = row.frame
        app.buttons["上一周"].tap()
        XCTAssertEqual(title.label, "上周")
        wait(headline, "label CONTAINS %@", "正在加载", timeout: 4, "旁白不读旧数字")
        XCTAssertTrue(languages.exists)
        XCTAssertEqual(languages.frame.minY, top, accuracy: 0.5)
        save(app, "usage-stats-waiting.png")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: spot.midX, dy: spot.midY)).tap()
        XCTAssertTrue(headline.label.contains("正在加载"), "要在数据到之前点")
        XCTAssertFalse(app.navigationBars["中文 → 英语"].waitForExistence(timeout: 1.5), "等的时候点不动")
        wait(headline, "NOT label CONTAINS %@", "正在加载", timeout: 45, "数据到了要换")
        XCTAssertTrue(headline.label.contains("Credits"), headline.label)
        XCTAssertNotEqual(headline.label, old)
        XCTAssertEqual(languages.frame.minY, top, accuracy: 0.5)
        save(app, "usage-stats-arrived.png")
        row.tap()
        XCTAssertTrue(app.navigationBars["中文 → 英语"].waitForExistence(timeout: 6))
    }

    /// 连着快翻两周：后翻的先到，先翻的那周晚到也不会盖上来。
    func testStatsFlippingTwoWeeksDoesNotMix() {
        let app = openUsage("usage-stats", ["-LTStatsWait", "20"])
        let headline = app.descendants(matching: .any)["stats.headline"].firstMatch
        XCTAssertTrue(app.descendants(matching: .any)["stats.lang.zh-en"].firstMatch.waitForExistence(timeout: 8))
        let started = Date()
        app.buttons["上一周"].tap()
        app.buttons["上一周"].tap()
        XCTAssertTrue(app.staticTexts["常用语言"].exists)
        wait(headline, "NOT label CONTAINS %@", "正在加载", timeout: 40, "再上一周要到")
        let shown = headline.label
        Thread.sleep(forTimeInterval: max(0, 24 - Date().timeIntervalSince(started)))
        XCTAssertEqual(headline.label, shown, "晚到的上一周盖上来了")
        app.buttons["下一周"].tap()
        wait(headline, "NOT label CONTAINS %@", "正在加载", timeout: 4, "上一周已经取过，马上换")
        XCTAssertNotEqual(headline.label, shown)
    }

    /// 取不到：旧数字不留。
    func testStatsDropOldNumbersWhenTheWeekFails() {
        let app = openUsage("usage-stats", ["-LTStatsWait", "6", "-LTWaitFails", "YES"])
        let headline = app.descendants(matching: .any)["stats.headline"].firstMatch
        XCTAssertTrue(app.descendants(matching: .any)["stats.lang.zh-en"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["上一周"].tap()
        wait(headline, "label CONTAINS %@", "—", timeout: 20, "取不到就写「—」")
        // 旧的内容用 0.2 秒淡出。
        XCTAssertTrue(app.staticTexts["常用语言"].waitForNonExistence(timeout: 2))
        save(app, "usage-stats-failed.png")
    }

    /// 示例数据：12 月 14 日的刻度是 20，13、12 日没有用量（10），11 日是 80。
    private func openDay14(_ extra: [String]) -> (app: XCUIApplication, chart: XCUIElement, top: XCUIElement, back: XCUIElement) {
        let app = openUsage("usage-stats", extra)
        let chart = app.descendants(matching: .any)["stats.hourChart"].firstMatch, top = app.descendants(matching: .any)["stats.hourTop"].firstMatch
        XCTAssertTrue(app.buttons["stats.mode.day"].waitForExistence(timeout: 8))
        app.buttons["stats.mode.day"].tap()
        let back = app.buttons["前一天"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 4))
        back.tap()
        back.tap()
        wait(top, "label == %@", "20", timeout: 8, "14 日的刻度")
        return (app, chart, top, back)
    }

    /// 换天（2026-12-28 Ralph 定）：没到之前刻度不动，到了才换；没有用量的那天回到 10。
    func testStatsKeepOldHourScaleUntilTheNewDayArrives() {
        let (app, chart, top, back) = openDay14(["-LTDayWait", "25"])
        back.tap()
        wait(chart, "value CONTAINS %@", "正在加载", timeout: 4, "13 日还没到")
        XCTAssertEqual(top.label, "20", "没到之前留着旧刻度")
        save(app, "usage-day-waiting.png")
        XCTAssertEqual(chart.value as? String, "正在加载", "要在数据到之前看")
        XCTAssertEqual(top.label, "20")
        wait(chart, "NOT value CONTAINS %@", "正在加载", timeout: 45, "13 日要到")
        wait(top, "label == %@", "10", timeout: 4, "没有用量，不留旧刻度")
        save(app, "usage-day-arrived.png")
    }

    /// 快速连点三天：只认最后一天；中间那两天晚到也不盖上来。
    func testStatsFlippingDaysOnlyCountsTheLast() {
        let (_, chart, top, back) = openDay14(["-LTDayWait", "50"])
        let started = Date()
        for _ in 1...3 { back.tap() }
        wait(chart, "value CONTAINS %@", "正在加载", timeout: 4, "11 日还没到")
        XCTAssertEqual(top.label, "20")
        wait(top, "label == %@", "80", timeout: 60, "11 日到了")
        Thread.sleep(forTimeInterval: max(0, 58 - Date().timeIntervalSince(started)))
        XCTAssertEqual(top.label, "80", "晚到的 13、12 日盖上来了")
    }

    /// 那天取不到：旧刻度不留，再往前翻也不会又冒出来。
    func testStatsDropOldHourScaleWhenTheDayFails() {
        let (_, chart, top, back) = openDay14(["-LTDayWait", "8", "-LTWaitFails", "YES"])
        back.tap()
        wait(top, "label == %@", "10", timeout: 25, "取不到就不留旧刻度")
        XCTAssertFalse((chart.value as? String)?.contains("正在加载") ?? true)
        back.tap()
        wait(chart, "value CONTAINS %@", "正在加载", timeout: 4, "12 日还没到")
        XCTAssertEqual(top.label, "10")
    }

    // MARK: - 打开 App（2026-12-27 Ralph 定）

    /// 登录着打开：开场放完直接是主页，底部是一条，话筒点得到。
    func testOpeningLandsOnHome() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTOpening", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let mic = app.buttons["solo.mic"]
        XCTAssertTrue(mic.waitForExistence(timeout: 12))
        awaits(for: NSPredicate { _, _ in mic.isHittable }, evaluatedWith: nil)
        waitForAwaited(timeout: 8)
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLetter"].exists, "一打开就是一条，不是弧形")
        XCTAssertFalse(app.buttons["通过 Apple 继续"].exists)
        Thread.sleep(forTimeInterval: 3)
        save(app, "opening-home.png")
        // 从后台回来，停在哪就是哪。
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
        app.activate()
        XCTAssertTrue(mic.waitForExistence(timeout: 2))
        XCTAssertTrue(mic.isHittable, "从后台回来不再放开场")
    }

    /// 没登录打开：开场放完停在登录页，去邮箱登录再回来，还是登录页。
    func testLoginPageAndEmail() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "welcome", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let apple = app.buttons["通过 Apple 继续"], email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(apple.waitForExistence(timeout: 12))
        awaits(for: NSPredicate { _, _ in apple.isEnabled && apple.isHittable && email.isHittable }, evaluatedWith: nil)
        waitForAwaited(timeout: 8)
        XCTAssertEqual(app.descendants(matching: .any)["welcome.phrase"].label, "听懂每个人")
        Thread.sleep(forTimeInterval: 2)
        save(app, "login-page.png")
        // 点标志换一种语言，左右滑那句话也换；旁白读的一直是手机的语言。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 302.0 / 852)).tap()
        Thread.sleep(forTimeInterval: 1.6)
        save(app, "login-page-tapped.png")
        let line = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 475.0 / 852))
        line.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 475.0 / 852)))
        Thread.sleep(forTimeInterval: 1.6)
        save(app, "login-page-swiped.png")
        XCTAssertEqual(app.descendants(matching: .any)["welcome.phrase"].label, "听懂每个人")

        email.tap()
        XCTAssertTrue(app.staticTexts["用邮箱继续"].waitForExistence(timeout: 4))
        app.buttons["返回"].firstMatch.tap()
        XCTAssertTrue(apple.waitForExistence(timeout: 4))
        awaits(for: NSPredicate { _, _ in apple.isHittable }, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
    }

    /// 点进邮箱登录马上返回：登录页接着动，不会停住（停住的话再点登录也进不去）。
    func testLoginPageKeepsMovingAfterQuickReturn() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "welcome", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let email = app.buttons["通过邮箱继续"], phrase = app.descendants(matching: .any)["welcome.phrase"]
        XCTAssertTrue(email.waitForExistence(timeout: 20))
        waitFor("登录页放完", timeout: 20) { email.isHittable }
        let back = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 38, dy: 82))
        for turn in 1...2 {
            email.tap()
            back.tap()
            if !phrase.waitForExistence(timeout: 4) { app.buttons["返回"].firstMatch.tap() }
            waitFor("第 \(turn) 次回到登录页", timeout: 20) { email.isHittable }
            Thread.sleep(forTimeInterval: 1)
            let before = phrase.screenshot().pngRepresentation
            waitFor("第 \(turn) 次：那句话接着换", timeout: 20) { phrase.screenshot().pngRepresentation != before }
        }
    }

    /// 退出登录以后直接是登录页，不再放开场；登录按钮马上点得到。
    func testSigningOutShowsLoginPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTOpenSettings", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let leave = app.descendants(matching: .any)["settings.logout"]
        XCTAssertTrue(leave.waitForExistence(timeout: 15))
        leave.tap()
        let alert = app.alerts["确认退出登录"]
        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        alert.buttons["退出登录"].tap()
        let apple = app.buttons["通过 Apple 继续"]
        XCTAssertTrue(apple.waitForExistence(timeout: 6))
        awaits(for: NSPredicate { _, _ in apple.isHittable }, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        save(app, "login-after-signout.png")
    }

    // MARK: - 单向翻译（2026-12-26 Ralph 定）

    /// 看淡出用：查一次界面要占住 App 的主线程，边等边查，淡出就画不动，等的东西反而更晚走
    /// （2026-12-28 实测：主线程没被占住时 0.8～1.4 秒走完，占住时 7～13 秒）。所以先不查，3 秒后只查一次。
    private func isGoneInThreeSeconds(_ element: XCUIElement) -> Bool {
        Thread.sleep(forTimeInterval: 3)
        return !element.exists
    }

    /// 麦克风点一下开始、再点一下结束；开着才能录音，关麦时录音一起停。听着、录着的时候不能换模式。
    func testSoloMicrophoneAndRecording() {
        let app = XCUIApplication()
        // 话筒开了底栏会自己沉，这里看的是底栏上的键，让它留着；沉下去的样子在 `SoloFocusUITests`。
        app.launchArguments = ["-LTScreen", "main", "-LTBarStays", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let mic = app.buttons["solo.mic"], record = app.buttons["dial.record"]
        let face = app.buttons["dial.mode.facetoface"], greeting = app.descendants(matching: .any)["greeting"]
        let current = app.descendants(matching: .any)["solo.current"].firstMatch
        XCTAssertTrue(mic.waitForExistence(timeout: 8))
        XCTAssertEqual(mic.label, "开始翻译")
        XCTAssertFalse(record.isEnabled, "麦克风没开，不能录音")
        XCTAssertTrue(face.isEnabled)

        mic.tap()
        XCTAssertTrue(waitForLabel(mic, "停止翻译"))
        XCTAssertTrue(greeting.waitForNonExistence(timeout: 4))
        XCTAssertTrue(record.isEnabled)
        XCTAssertFalse(face.isEnabled, "听着的时候不能换模式")
        XCTAssertTrue(current.waitForExistence(timeout: 8))

        record.tap()
        let clock = app.descendants(matching: .any)["solo.clock"].firstMatch
        XCTAssertTrue(clock.waitForExistence(timeout: 4))
        XCTAssertEqual(record.label, "停止录音")
        // 只停录音，接着翻。
        record.tap()
        XCTAssertTrue(isGoneInThreeSeconds(clock))
        XCTAssertEqual(mic.label, "停止翻译")

        // 关麦，录音一起停。
        record.tap()
        XCTAssertTrue(clock.waitForExistence(timeout: 4))
        mic.tap()
        XCTAssertTrue(waitForLabel(mic, "开始翻译"))
        XCTAssertTrue(isGoneInThreeSeconds(clock))
        XCTAssertFalse(record.isEnabled)
        XCTAssertTrue(face.isEnabled)
        XCTAssertTrue(current.exists, "字幕还在")
        save(app, "solo-stopped.png")

        // 换到面对面再回来，字幕收掉，回到问候语。
        face.tap()
        XCTAssertTrue(app.staticTexts["f2f.near.greeting"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["f2f.mode.broadcast"].waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 2)
        app.buttons["f2f.mode.broadcast"].tap()
        XCTAssertTrue(greeting.waitForExistence(timeout: 4))
        XCTAssertFalse(current.exists)
    }

    /// 定位条固定在屏幕中部：点一格往回看一句，拖到底是最新；往回看时新句子进来，画面不动，只亮小点。
    func testSoloPositionBar() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "solo-lines-24", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let bar = app.descendants(matching: .any)["solo.bar"].firstMatch
        let current = app.descendants(matching: .any)["solo.current"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 8))
        XCTAssertEqual(bar.frame.midY, 426, accuracy: 1)
        XCTAssertEqual(bar.frame.maxX, 393, accuracy: 1)
        XCTAssertTrue(waitForValue(bar, "从新到旧第 1 句，共 24 句"))
        // 最新一句的底停在底栏上面 20。
        XCTAssertEqual(current.frame.maxY, 64 + 637 - 20, accuracy: 5)

        // 往上三格是更早的第 4 句。
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5 - 33.0 / 300)).tap()
        XCTAssertTrue(waitForValue(bar, "从新到旧第 4 句，共 24 句"))
        Thread.sleep(forTimeInterval: 1.5)
        // 看旧的时底栏收着，多露出 76。
        XCTAssertEqual(current.frame.maxY, 64 + 637 - 20 + 76, accuracy: 5)
        save(app, "solo-bar-tap.png")

        // 往下拖看更早的，和直接拉正文的方向一样。
        drag(bar, by: 110)
        awaits(for: NSPredicate { _, _ in (bar.value as? String).map { $0.contains("第 13 句") || $0.contains("第 14 句") || $0.contains("第 15 句") } == true },
                    evaluatedWith: nil)
        waitForAwaited(timeout: 4)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.6)).press(forDuration: 0.05, thenDragTo:
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.1)))
        awaits(for: NSPredicate { _, _ in (bar.value as? String)?.contains("第 14 句") == false }, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
    }

    /// 来回甩字幕，松手后滑行时不能卡住：甩完还点得动、停得下来。
    func testFlickingSubtitlesNeverHangs() {
        for (screen, id) in [("solo-lines-24", "solo.bar"), ("f2f-lines-24", "f2f.near.bar")] {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", screen, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let bar = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 8))
            let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: screen.hasPrefix("solo") ? 0.6 : 0.72))
            let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: screen.hasPrefix("solo") ? 0.2 : 0.54))
            for round in 0..<4 {
                for (from, to) in [(high, low), (low, high)] {
                    let began = Date()
                    from.press(forDuration: 0.05, thenDragTo: to)
                    // 卡死时测试要等满 60 秒才放弃。
                    XCTAssertLessThan(Date().timeIntervalSince(began), 30, "\(screen) 第 \(round) 轮卡住了")
                }
            }
            app.terminate()
        }
    }

    /// 往回看的时候又来了新句子：正在看的不动，定位条说有新的；点右下的圆键回到最新。
    func testSoloNewSentenceWhileLookingBack() {
        let app = XCUIApplication()
        // 一屏放不下才有定位条，所以从 24 句开始；没人碰 8 秒会自己回最新，这里先不让它回。
        app.launchArguments = ["-LTScreen", "solo-lines-24", "-LTHomeWait", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let bar = app.descendants(matching: .any)["solo.bar"].firstMatch
        let current = app.descendants(matching: .any)["solo.current"].firstMatch
        XCTAssertTrue(app.buttons["solo.mic"].waitForExistence(timeout: 8))
        app.buttons["solo.mic"].tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["solo.down"].exists, "正在看最新一句，没有圆键")
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5 - 55.0 / 300)).tap()
        let looked = NSPredicate { _, _ in (bar.value as? String)?.hasPrefix("从新到旧第 1 句") == false }
        awaits(for: looked, evaluatedWith: nil)
        // 测试机慢时光读一次屏幕就要一两秒，等短了会误报。
        waitForAwaited(timeout: 10)
        let label = current.label
        awaits(for: NSPredicate { _, _ in (bar.value as? String)?.contains("有新的句子") == true }, evaluatedWith: nil)
        waitForAwaited(timeout: 15)
        XCTAssertEqual(current.label, label, "新句子不能把正在看的顶走")
        save(app, "solo-unseen.png")
        app.buttons["solo.mic"].tap()
        XCTAssertTrue(app.buttons["solo.down"].waitForExistence(timeout: 4))
        app.buttons["solo.down"].tap()
        awaits(for: NSPredicate { _, _ in (bar.value as? String)?.hasPrefix("从新到旧第 1 句") == true }, evaluatedWith: nil)
        waitForAwaited(timeout: 4)
    }

    /// 定位条上写着第几句、一共几句。
    private func place(_ bar: XCUIElement) -> (index: Int, count: Int) {
        let numbers = (bar.value as? String ?? "").split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        return numbers.count < 2 ? (0, 0) : (numbers[0], numbers[1])
    }

    /// 开始说话，再拖定位条往回翻几句。顺序不能反：点话筒会先滑回最新一句。
    private func speakThenLookBack(_ app: XCUIApplication, _ bar: XCUIElement) {
        let mic = app.buttons["solo.mic"], pitch = app.frame.height / 852 * 11
        XCTAssertTrue(mic.waitForExistence(timeout: 8))
        mic.tap()
        XCTAssertTrue(waitForLabel(mic, "停止翻译"))
        waitFor("滑回最新一句") { self.place(bar).index == 1 }
        let finger = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        finger.press(forDuration: 0.1, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: 6 * pitch)), withVelocity: .slow, thenHoldForDuration: 0.5)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertGreaterThan(place(bar).index, 3, "没翻回去")
    }

    /// 往回看时手指按在字幕上不放，来了几句新的，正在看的那句不动（2026-12-28）。
    func testSoloNewSentenceUnderFinger() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "solo-lines-24", "-LTHomeWait", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let bar = app.descendants(matching: .any)["solo.bar"].firstMatch
        let current = app.descendants(matching: .any)["solo.current"].firstMatch
        speakThenLookBack(app, bar)
        let before = place(bar), label = current.label
        let finger = current.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        finger.press(forDuration: 0.2, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: 8)), withVelocity: .slow, thenHoldForDuration: 8)
        Thread.sleep(forTimeInterval: 1.5)
        let after = place(bar)
        XCTAssertGreaterThan(after.count, before.count + 1, "按着的时候没来新句子")
        XCTAssertEqual(current.label, label, "手指按着时新句子不能把正在看的顶走")
        XCTAssertEqual(after.index - before.index, after.count - before.count)
        save(app, "solo-finger-new.png")
    }

    /// 慢慢拖定位条，途中来了新句子：手指走几格就是几句，不多不少，也不自己滑到最新（2026-12-28）。
    func testSoloNewSentenceWhileScrubbing() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "solo-lines-14", "-LTHomeWait", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let bar = app.descendants(matching: .any)["solo.bar"].firstMatch
        let pitch = app.frame.height / 852 * 11
        speakThenLookBack(app, bar)
        let before = place(bar)
        let finger = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        finger.press(forDuration: 0.1, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: 5 * pitch)), withVelocity: XCUIGestureVelocity(8),
                     thenHoldForDuration: 0.5)
        Thread.sleep(forTimeInterval: 1.5)
        let after = place(bar)
        XCTAssertGreaterThan(after.count, before.count + 1, "拖着的时候没来新句子")
        // 句子多到拖半页（260）翻不到最早一句时，手指走得更短就换一句（`PositionBar.step`）；24 句以内都是一格一句。
        // 拖起来那一刻有几句，在拖之前和拖之后数到的中间。
        func steps(_ count: Int) -> Int { Int((5 * max(1, Double(count - 1) * 11 / 260)).rounded()) }
        let moved = after.index - before.index - (after.count - before.count)
        XCTAssertGreaterThanOrEqual(moved, steps(before.count), "\(before) → \(after)")
        XCTAssertLessThanOrEqual(moved, steps(after.count), "\(before) → \(after)")
        save(app, "solo-scrub-new.png")
    }

    /// 单向的胶囊在右上角原地出来（2026-12-31 起没有缩放键），离屏幕边 16、离菜单键不少于 12；录音时间在底下，和它互不影响。
    func testSoloCapsuleAtTheEdge() {
        func open(_ screen: String) -> XCUIApplication {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", screen, "-LTNoticeIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)["solo.clock"].firstMatch.waitForExistence(timeout: 8), screen)
            return app
        }
        let plain = open("solo-lines-7-rec")
        XCTAssertEqual(plain.descendants(matching: .any)["solo.clock"].firstMatch.frame.midX, 196.5, accuracy: 1)
        XCTAssertEqual(plain.descendants(matching: .any)["solo.clock"].firstMatch.frame.midY, 735.5, accuracy: 1)
        plain.terminate()

        let app = open("solo-lines-7-rec-offline")
        let capsule = app.descendants(matching: .any)["capsule.notice"].firstMatch
        XCTAssertTrue(capsule.waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 1.5)
        let menu = app.buttons["菜单"].frame
        XCTAssertEqual(capsule.frame.maxX, 377, accuracy: 1)
        XCTAssertEqual(capsule.frame.midY, menu.midY, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(capsule.frame.minX - menu.maxX, 11.5)
        XCTAssertFalse(app.buttons["solo.zoom"].exists, "缩放键拿掉了")
        save(app, "solo-capsule-edge.png")
    }

    /// 单向的专注：往回翻字幕，面板沉下去，左边留录音键、右边留话筒；点一下空白处回来。往下划面板不进。
    func testSoloFocus() {
        let app = XCUIApplication()
        // 7 句一屏放得下，往下拉一点照样收。
        app.launchArguments = ["-LTScreen", "solo-lines-7", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let raise = app.buttons["solo.raise"], record = app.buttons["dial.record"], mic = app.buttons["solo.mic"]
        let current = app.descendants(matching: .any)["solo.current"].firstMatch
        XCTAssertTrue(mic.waitForExistence(timeout: 8))
        XCTAssertTrue(current.waitForExistence(timeout: 4))
        XCTAssertFalse(raise.exists, "底栏在的时候没有")
        let home = mic.frame, line = current.frame
        app.pullSolo()
        waitFor("话筒变成长条") { abs(mic.frame.width - 96) < 1 }
        XCTAssertEqual(mic.frame.maxX, 377, accuracy: 1)
        XCTAssertEqual(mic.frame.height, 44, accuracy: 1)
        XCTAssertEqual(record.frame.midX, 38, accuracy: 1)
        XCTAssertEqual(record.frame.midY, mic.frame.midY, accuracy: 1)
        XCTAssertTrue(record.isHittable)
        XCTAssertTrue(mic.isHittable)
        XCTAssertFalse(app.buttons["dial.mode.facetoface"].isHittable, "底栏沉下去了")
        XCTAssertEqual(raise.label, "显示底部面板")
        XCTAssertEqual(current.frame.maxY - line.maxY, 76, accuracy: 2, "字幕往下铺 76")
        save(app, "solo-focus.png")
        app.tapToRaise()
        waitFor("回到平时") { abs(mic.frame.midX - home.midX) < 1 && abs(mic.frame.width - home.width) < 1 }
        XCTAssertEqual(current.frame.maxY, line.maxY, accuracy: 2)
        XCTAssertTrue(app.buttons["dial.record"].isHittable)

        let strip = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 196, dy: 735))
        strip.press(forDuration: 0.05, thenDragTo: strip.withOffset(CGVector(dx: 0, dy: 105)), withVelocity: .slow, thenHoldForDuration: 0.4)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(mic.frame.width, home.width, accuracy: 1, "往下划不进专注")
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "也不展开转盘")
    }

    /// 换模式的半路又点回去：停在原来那一边，菜单键、话筒、问候语都只有一份。
    func testSwitchingBackHalfway() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let greeting = app.descendants(matching: .any)["greeting"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 8))
        let menu = app.buttons["菜单"].frame
        app.buttons["dial.mode.facetoface"].tap()
        app.buttons["f2f.mode.broadcast"].tap()
        XCTAssertTrue(app.buttons["solo.mic"].waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertTrue(greeting.exists)
        XCTAssertFalse(app.buttons["f2f.mic.far"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == '菜单'")).count, 1)
        XCTAssertEqual(app.buttons["菜单"].frame.midX, menu.midX, accuracy: 0.5)
        save(app, "switch-back-halfway.png")

        app.buttons["dial.mode.facetoface"].tap()
        XCTAssertTrue(app.buttons["f2f.mic.far"].waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertFalse(greeting.exists)
        XCTAssertEqual(app.buttons["f2f.more"].frame.midX, 355, accuracy: 1)
        XCTAssertFalse(app.buttons["菜单"].exists, "面对面的菜单收在商标键里")
        save(app, "switch-to-face.png")
    }

    /// 麦克风权限关着：两只话筒一起变暗，按话筒、按录音键都不开始，只把收起来的提示重新展开。
    func testMicrophonesDimWhenPermissionIsOff() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main-notice-denied", "-LTNoticeIdle", "3",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let action = app.buttons["capsule.notice.action"]
        let circle = app.descendants(matching: .any)["capsule.notice.circle"].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 8))
        XCTAssertEqual(action.label, "去设置")
        for id in ["f2f.mic.near", "f2f.mic.far"] {
            XCTAssertEqual(app.buttons[id].value as? String, "麦克风权限已关闭", id)
        }
        for id in ["f2f.mic.near", "f2f.mic.far", "f2f.record"] {
            XCTAssertTrue(circle.waitForExistence(timeout: 8), id)
            if id == "f2f.mic.near" { save(app, "main-notice-denied-circle.png") }
            app.buttons[id].tap()
            XCTAssertTrue(action.waitForExistence(timeout: 4), id)
            XCTAssertTrue(app.staticTexts["f2f.near.greeting"].firstMatch.exists, "没有开始翻译，问候语还在")
            XCTAssertFalse(app.staticTexts["f2f.clock"].exists, "没有开始录音")
        }
    }

    /// 提示胶囊（Figma 20:5920）：图标 + 文字 + 白色按键，和菜单键一样高、同一行；单向播报右边距 16。
    /// 连接中没有按键；点文字看错误代码；面对面的在我方这边、底栏上面 12、商标键左边 12。
    /// 用量从 App 状态一路接到胶囊；后端有了用量接口，换掉的只是数字从哪来。
    func testUsageReachesTheCapsule() {
        for (percent, text) in [("85", "剩余用量不多"), ("90", "用量即将用完"), ("50", nil as String?)] {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", "main-f2f", "-LTUsagePercent", percent, "-LTNoticeIdle", "60",
                                   "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let label = app.descendants(matching: .any)["capsule.notice.text"].firstMatch
            if let text {
                XCTAssertTrue(label.waitForExistence(timeout: 8), percent)
                XCTAssertEqual(label.label, text)
                XCTAssertEqual(app.buttons["capsule.notice.action"].label, "查看")
            } else {
                XCTAssertTrue(app.buttons["f2f.more"].waitForExistence(timeout: 8))
                XCTAssertFalse(label.exists, "没到 80% 不提醒")
            }
            app.terminate()
        }
    }

    func testNoticeCapsule() {
        func open(_ screen: String) -> (app: XCUIApplication, capsule: XCUIElement) {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", screen, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let capsule = app.descendants(matching: .any)["capsule.notice"].firstMatch
            XCTAssertTrue(capsule.waitForExistence(timeout: 8), screen)
            return (app, capsule)
        }
        let connecting = open("main-notice-connecting").app
        XCTAssertEqual(connecting.descendants(matching: .any)["capsule.notice.text"].firstMatch.label, "正在连接")
        XCTAssertFalse(connecting.buttons["capsule.notice.action"].exists)
        connecting.terminate()

        // 对话中：胶囊在底栏上面，对话还在，按「知道了」只收掉胶囊。
        let f2f = open("main-notice-f2f")
        let action = f2f.app.buttons["capsule.notice.action"]
        let key = f2f.app.buttons["f2f.more"].frame
        XCTAssertEqual(key.maxX, 377, accuracy: 1)
        XCTAssertEqual(f2f.capsule.frame.maxX, key.minX - 12, accuracy: 1)
        XCTAssertEqual(f2f.capsule.frame.midY, key.midY, accuracy: 1)
        XCTAssertEqual(f2f.capsule.frame.height, 44, accuracy: 0.5)
        XCTAssertEqual(f2f.capsule.frame.maxY, 852 - 151.438 - 12, accuracy: 1)
        XCTAssertEqual(action.label, "知道了")
        save(f2f.app, "main-notice-f2f-split.png")
        action.tap()
        XCTAssertTrue(f2f.capsule.waitForNonExistence(timeout: 4))
        XCTAssertTrue(f2f.app.buttons["f2f.mic.near"].exists, "对话还在，话筒还在")
        f2f.app.terminate()

        for (screen, text, action) in [("main-notice-mic", "麦克风权限已关闭", "去设置"),
                                       ("main-notice-error", "翻译服务启动失败", "知道了")] {
            let (app, capsule) = open(screen)
            // 先冒出一个圆，再往左拉长。
            Thread.sleep(forTimeInterval: 1)
            let menu = app.buttons["菜单"].frame
            XCTAssertEqual(capsule.frame.height, menu.height, accuracy: 0.5, screen)
            XCTAssertEqual(capsule.frame.midY, menu.midY, accuracy: 0.5, screen)
            XCTAssertEqual(capsule.frame.maxX, 321, accuracy: 0.5, screen)
            XCTAssertEqual(app.descendants(matching: .any)["capsule.notice.text"].firstMatch.label, text)
            XCTAssertEqual(app.buttons["capsule.notice.action"].label, action)
            if screen == "main-notice-error" {
                app.buttons["capsule.notice.text"].tap()
                let alert = app.alerts[text]
                XCTAssertTrue(alert.waitForExistence(timeout: 4))
                XCTAssertTrue(alert.staticTexts["错误代码：QWEN_SESSION_REJECTED"].exists)
                alert.buttons["好"].tap()
                XCTAssertTrue(capsule.exists, "看完原因，胶囊还在")
            }
            app.terminate()
        }

        // 没人碰就收成 44 的圆，还在同一个右边距；点一下再展开。用完了一直展开。
        for (screen, collapses) in [("main-notice-usage80", true), ("main-notice-offline", true), ("main-notice-usage100", false)] {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", screen, "-LTNoticeIdle", "3", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let action = app.buttons["capsule.notice.action"]
            let circle = app.descendants(matching: .any)["capsule.notice.circle"].firstMatch
            XCTAssertTrue(action.waitForExistence(timeout: 8), screen)
            guard collapses else {
                Thread.sleep(forTimeInterval: 5)
                XCTAssertTrue(action.isHittable, screen)
                app.terminate()
                continue
            }
            XCTAssertTrue(circle.waitForExistence(timeout: 8), screen)
            Thread.sleep(forTimeInterval: 0.8)
            XCTAssertEqual(circle.frame.width, 44, accuracy: 0.5, screen)
            XCTAssertEqual(circle.frame.height, 44, accuracy: 0.5, screen)
            XCTAssertEqual(circle.frame.maxX, 321, accuracy: 1, screen)
            save(app, "\(screen)-circle.png")
            circle.tap()
            XCTAssertTrue(action.waitForExistence(timeout: 4), screen)
            // 点别处立刻收，不用等。
            app.staticTexts["f2f.near.greeting"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.2)).tap()
            XCTAssertTrue(circle.waitForExistence(timeout: 2), "\(screen) 点别处就收成圆")
            app.terminate()
        }
    }

    /// 几种状态一起来：一次只显示一个，点掉一个下一个再出来，红的先、黄的最后。
    func testNoticesTakeTurns() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main-notice-queue", "-LTNoticeIdle", "60",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let text = app.descendants(matching: .any)["capsule.notice.text"].firstMatch
        let capsule = app.descendants(matching: .any)["capsule.notice"].firstMatch
        let action = app.buttons["capsule.notice.action"]
        let circle = app.descendants(matching: .any)["capsule.notice.circle"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 8))
        XCTAssertTrue(waitForLabel(text, "录音未完整保存"))
        // 红的没点掉，点别处只收成圆，后面的不出来。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.65)).tap()
        XCTAssertTrue(circle.waitForExistence(timeout: 4))
        XCTAssertEqual(circle.label, "录音未完整保存")
        circle.tap()
        for (current, next) in [("录音未完整保存", "部分记录未保存"), ("部分记录未保存", "翻译响应超时")] {
            XCTAssertTrue(waitForLabel(text, current))
            XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "capsule.notice").count, 1, "一次只有一个")
            waitUntilTappable()
            action.tap()
            XCTAssertTrue(waitForLabel(text, next), "点掉\(current)以后")
        }
        XCTAssertEqual(capsule.frame.maxX, app.buttons["f2f.more"].frame.minX - 12, accuracy: 1)
        waitUntilTappable()
        action.tap()
        XCTAssertTrue(capsule.waitForNonExistence(timeout: 4))
    }

    /// 云端历史满了：黄色的胶囊和说明，点「去清理」进存档，回来不再弹；历史页底下说新的还没同步（画板第 25 条）。
    func testCloudFullKeepsSaving() {
        let app = XCUIApplication()
        let full = ["-LTUnsynced", "126", "-LTCloudFull", "YES", "-LTNoticeIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchArguments = ["-LTScreen", "main-f2f"] + full
        app.launch()
        let text = app.descendants(matching: .any)["capsule.notice.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 8))
        XCTAssertTrue(waitForLabel(text, "云端历史已满"))
        waitUntilTappable()
        save(app, "cloudfull-capsule.png")
        text.tap()
        let alert = app.alerts["云端历史已满"]
        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        XCTAssertTrue(alert.staticTexts["新的文字照常保存在这台手机里，只是还没同步到云端。删除一些旧记录后，会自动补上。"].exists)
        Thread.sleep(forTimeInterval: 1)
        save(app, "cloudfull-explain.png")
        alert.buttons["好"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 4))
        app.buttons["capsule.notice.action"].tap()
        let close = app.buttons["archive.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 6))
        waitUntilTappable()
        XCTAssertFalse(app.descendants(matching: .any)["capsule.notice"].firstMatch.exists, "同一次满不再弹")
        app.terminate()

        app.launchArguments = ["-LTScreen", "archive-list"] + full
        app.launch()
        let card = app.descendants(matching: .any)["history.full"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertTrue(card.label.contains("云端历史已满") && card.label.contains("新的还没同步，删除一些旧记录后会自动补上。"), card.label)
        let footer = app.staticTexts["记录保存在本机。"]
        for _ in 0..<4 where !footer.waitForExistence(timeout: 4) || !footer.isHittable { app.swipeUp() }
        XCTAssertTrue(footer.isHittable)
        Thread.sleep(forTimeInterval: 1)
        save(app, "cloudfull-list.png")
    }

    /// 还有文字没同步时退出登录，先说清楚有几句；没有录音就不提录音；都同步了还是原来的弹窗。
    func testSignOutWarnsAboutUnsyncedText() {
        let app = XCUIApplication()
        func open(_ extra: [String]) {
            app.terminate()
            app.launchArguments = ["-LTScreen", "account", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
            app.launch()
            let row = app.descendants(matching: .any)["settings.logout"]
            XCTAssertTrue(row.waitForExistence(timeout: 8))
            row.tap()
        }
        let warning = app.descendants(matching: .any)["signout.unsynced"].firstMatch
        let lost = "126 句翻译尚未同步"
        func says(_ text: String) -> Bool {
            warning.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
        }
        open(["-LTUnsynced", "126", "-LTNoRecordings", "YES"])
        XCTAssertTrue(warning.waitForExistence(timeout: 4))
        XCTAssertTrue(says(lost))
        XCTAssertTrue(says("退出将永久删除这些翻译。"))
        Thread.sleep(forTimeInterval: 1)
        save(app, "signout-unsynced-plain.png")

        open(["-LTUnsynced", "126"])
        XCTAssertTrue(warning.waitForExistence(timeout: 4))
        XCTAssertTrue(says(lost))
        XCTAssertTrue(says("退出将永久删除这些翻译和录音。"))
        XCTAssertLessThan(warning.buttons["取消"].frame.midX, warning.buttons["仍然退出"].frame.midX)
        Thread.sleep(forTimeInterval: 1)
        save(app, "signout-unsynced.png")
        warning.buttons["取消"].tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout: 4))
        app.descendants(matching: .any)["settings.logout"].tap()
        XCTAssertTrue(warning.waitForExistence(timeout: 4), "取消了，文字都还在")
        warning.buttons["仍然退出"].tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout: 4))
        // 记录清掉了，没有东西可丢，回到原来的弹窗。
        Thread.sleep(forTimeInterval: 1)
        app.descendants(matching: .any)["settings.logout"].tap()
        XCTAssertTrue(app.alerts["确认退出登录"].waitForExistence(timeout: 4))
    }

    /// 没权限点不掉，收成圆让后面的先出来；都点掉以后它再变回圆，按话筒重新展开。
    func testMicrophoneNoticeStepsAside() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main-notice-queue-mic", "-LTNoticeIdle", "60",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let text = app.descendants(matching: .any)["capsule.notice.text"].firstMatch
        let action = app.buttons["capsule.notice.action"]
        let circle = app.descendants(matching: .any)["capsule.notice.circle"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 8))
        XCTAssertTrue(waitForLabel(text, "麦克风权限已关闭"))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.65)).tap()
        XCTAssertTrue(waitForLabel(text, "录音未完整保存"))
        XCTAssertEqual(app.buttons["f2f.mic.near"].value as? String, "麦克风权限已关闭", "显示着别的，话筒还是暗的")
        // 显示着别的时候按话筒，也先把原因说出来。
        app.buttons["f2f.mic.near"].tap()
        XCTAssertTrue(waitForLabel(text, "麦克风权限已关闭"))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.65)).tap()
        XCTAssertTrue(waitForLabel(text, "录音未完整保存"), "没点掉的还在")
        waitUntilTappable()
        action.tap()
        XCTAssertTrue(waitForLabel(text, "部分记录未保存"))
        waitUntilTappable()
        action.tap()
        XCTAssertTrue(circle.waitForExistence(timeout: 4))
        XCTAssertEqual(circle.label, "麦克风权限已关闭")
        app.buttons["f2f.mic.near"].tap()
        XCTAssertTrue(waitForLabel(text, "麦克风权限已关闭"))
    }

    /// 转盘展开时胶囊跟着弧弯、菜单键顺着弧往下；弯着也点得到，点胶囊不会把转盘收回去。
    func testNoticeBendsWithDial() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main-notice-dial", "-LTPanelIdle", "60",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let capsule = app.descendants(matching: .any)["capsule.notice"].firstMatch
        let text = app.buttons["capsule.notice.text"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 8))
        let menu = app.buttons["f2f.more"].frame
        XCTAssertEqual(menu.midX, 355, accuracy: 1)
        XCTAssertEqual(menu.midY, 563.8, accuracy: 1)
        // 弧顶的外沿：圆盘顶 593，语言名 39.8，空 12，胶囊 44。
        XCTAssertEqual(capsule.frame.minY, 593 - 39.8 - 12 - 44, accuracy: 1.5)
        XCTAssertLessThan(capsule.frame.maxX, menu.maxX)
        save(app, "main-notice-dial-bent.png")
        text.tap()
        let alert = app.alerts["翻译响应超时"]
        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        alert.buttons["好"].tap()
        XCTAssertTrue(app.buttons["capsule.notice.action"].isHittable)
        XCTAssertEqual(app.buttons["f2f.more"].frame.midY, 563.8, accuracy: 1, "点胶囊，转盘还开着")
        // 收成一条以后，两个回到底栏上面。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap()
        awaits(for: NSPredicate { _, _ in abs(app.buttons["f2f.more"].frame.midY - 667) < 1 }, evaluatedWith: nil)
        waitForAwaited(timeout: 6)
    }

    // MARK: - 商标键和专注界面（2026-12-27）

    /// 胶囊刚冒出来的第 1 秒点不动，免得误触。
    // MARK: - 翻译卡和主页胶囊（画板「自定义」）

    private func openWithCards(_ count: Int, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTCards", "\(count)", "-LTPanelIdle", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            + Self.allLanguages + extra
        app.launch()
        return app
    }

    private func capsule(_ app: XCUIApplication, _ pair: String) -> XCUIElement { app.descendants(matching: .any)["capsule.\(pair)"].firstMatch }

    /// 点胶囊直接换语言，不开面板；在底栏上左右划什么都不发生；面板打开时胶囊让开，收起后回来。
    func testCardCapsulesOnHome() {
        let app = openWithCards(8, ["-LTCapsuleRest", "600"])
        let first = capsule(app, "zh-en"), second = capsule(app, "zh-ja")
        XCTAssertTrue(first.waitForExistence(timeout: 12), "有两张以上的卡，主页要有胶囊")
        XCTAssertTrue(first.isSelected)
        save(app, "cards-home.png")
        let target = app.descendants(matching: .any)["f2f.targetCode"].firstMatch
        second.tap()
        waitFor("点胶囊直接换", timeout: 20) { target.label == "日语" && second.isSelected }
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "不开面板")
        save(app, "cards-picked.png")

        let window = app.windows.firstMatch.frame, bar = app.coordinate(withNormalizedOffset: .zero)
        let y = target.frame.midY
        bar.withOffset(CGVector(dx: window.width * 0.6, dy: y)).press(forDuration: 0.05, thenDragTo: bar.withOffset(CGVector(dx: window.width * 0.35, dy: y)))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(target.label, "日语", "底栏上左右划不换卡")
        bar.withOffset(CGVector(dx: window.width * 0.4, dy: y)).press(forDuration: 0.05, thenDragTo: bar.withOffset(CGVector(dx: window.width * 0.65, dy: y)))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(target.label, "日语", "往右划也不换")
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "也不开面板")

        target.tap()
        XCTAssertTrue(app.descendants(matching: .any)["dial.selectedLanguage"].waitForExistence(timeout: 4))
        waitFor("面板打开，胶囊让开", timeout: 20) { !second.exists }
        save(app, "cards-panel.png")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).tap()
        waitFor("面板收起，胶囊回来", timeout: 20) { second.exists && second.isSelected }
        save(app, "cards-back.png")
    }

    /// 面板连着开、关，胶囊还没走完又要回来：最后都完整地停在原位，点得到。
    func testCapsulesSurviveRapidChanges() {
        // 停着别流：截图要十几秒，等点下去时「日语」已经流到屏幕外了。
        let app = openWithCards(5, ["-LTStartMode", "face_to_face", "-LTCapsuleRest", "600"])
        let first = capsule(app, "zh-en")
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        let target = app.descendants(matching: .any)["f2f.targetCode"].firstMatch, dial = app.descendants(matching: .any)["dial.selectedLanguage"]
        let away = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)), strip = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        for _ in 0..<3 {
            strip.tap()
            away.tap()
        }
        waitFor("面板收着", timeout: 20) { !dial.exists }
        strip.tap()
        XCTAssertTrue(dial.waitForExistence(timeout: 6), "底栏确实点得开面板")
        away.tap()
        waitFor("连着开关以后，面板收着，胶囊回来", timeout: 20) { !dial.exists && first.exists && first.isHittable }
        save(app, "cards-rapid.png")
        // 「日语」右边一截压在商标键下面，读屏把它报在最左边；这里像手指一样点它露出来的那一截。
        first.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: 48, dy: 0)).tap()
        waitFor("还点得到", timeout: 20) { target.label == "日语" }
    }

    /// 单向换到面对面：单向的两行先出去，再进来一行；马上点回来也不留下旧的，点得到。
    func testCardsFollowTheMode() {
        let app = openWithCards(8, ["-LTCapsuleRest", "600"])
        let first = capsule(app, "zh-en"), screen = app.windows.firstMatch.frame
        func rows() -> Set<Int> {
            Set(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'capsule.zh-'")).allElementsBoundByIndex
                .map(\.frame).filter { $0.maxX > 1 && $0.minX < screen.maxX - 1 }.map { Int($0.midY.rounded()) })
        }
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        waitFor("单向两行", timeout: 20) { rows().count == 2 }
        app.descendants(matching: .any)["dial.mode.facetoface"].firstMatch.tap()
        waitFor("面对面一行，选中的还是那张", timeout: 20) { rows().count == 1 && first.isSelected && app.buttons["f2f.more"].exists }
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "面板没开过")
        save(app, "cards-mode-face.png")
        // 去了马上回：最后停在单向，还是两行。
        app.descendants(matching: .any)["f2f.mode.broadcast"].firstMatch.tap()
        waitFor("回到单向，两行", timeout: 20) { rows().count == 2 && app.buttons["solo.menu"].exists }
        // 换过去以后这两个键的名字会变，先记下在屏幕上哪里。
        func spot(_ name: String) -> XCUICoordinate {
            let frame = app.descendants(matching: .any)[name].firstMatch.frame
            return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
        }
        let there = spot("dial.mode.facetoface"), back = spot("dial.mode.broadcast")
        there.tap()
        back.tap()
        waitFor("连着点两下，停在单向", timeout: 20) { rows().count == 2 && app.buttons["solo.menu"].exists }
        save(app, "cards-mode-back.png")
    }

    /// 面对面里消息和翻译卡在同一行：消息展开时整行让开，这时开、关面板也不乱；收成圆以后卡回来，点卡时圆一直在。
    func testNoticeAndCardsShareTheRow() {
        let app = openWithCards(5, ["-LTStartMode", "face_to_face", "-LTUsagePercent", "85", "-LTNoticeIdle", "120", "-LTCapsuleRest", "600"])
        let text = app.descendants(matching: .any)["capsule.notice.text"].firstMatch, circle = app.descendants(matching: .any)["capsule.notice.circle"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 20), "用量快用完要提醒")
        let first = capsule(app, "zh-en"), screen = app.windows.firstMatch.frame
        func isBack() -> Bool { first.exists && first.frame.minX >= 0 && first.frame.maxX < screen.width - 60 }
        waitFor("消息展开着，那一行让开", timeout: 20) { !isBack() }
        save(app, "cards-notice-open.png")

        let target = app.descendants(matching: .any)["f2f.targetCode"].firstMatch, dial = app.descendants(matching: .any)["dial.selectedLanguage"]
        target.tap()
        XCTAssertTrue(dial.waitForExistence(timeout: 6), "消息开着也打得开面板")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap()
        waitFor("面板收起，消息收成圆，卡回到原位", timeout: 20) { !dial.exists && circle.exists && isBack() }
        save(app, "cards-notice-circle.png")

        first.press(forDuration: 1.2)
        XCTAssertTrue(circle.exists, "手指按过卡，圆还在")
        // 「日语」右边压在圆和商标键下面，读屏把它报在最左边；像手指一样点它露出来的那一截。
        first.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: 48, dy: 0)).tap()
        waitFor("换得了", timeout: 20) { target.label == "日语" }
        XCTAssertTrue(circle.exists)
        // 圆没有收回去再出来过，不用等，点一下就展开。
        circle.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 4), "点圆又展开")
        save(app, "cards-notice-again.png")
    }

    /// 转盘上选了还没有卡的一对：最前面多一枚带加号的，点一下存成卡。
    func testUnsavedPairCanBeSavedFromHome() {
        let app = openWithCards(3, ["-LTCapsuleRest", "600"])
        XCTAssertTrue(capsule(app, "zh-en").waitForExistence(timeout: 12))
        let target = app.descendants(matching: .any)["f2f.targetCode"].firstMatch
        target.tap()
        let language = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(language.waitForExistence(timeout: 6))
        app.descendants(matching: .any)["dial.letter.X"].firstMatch.tap()
        waitFor("换成 X 开头的", timeout: 20) { language.label != "英语" }
        let name = language.label
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).tap()
        let plus = app.descendants(matching: .any)["capsule.save"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 8), "没有卡的一对要有加号")
        save(app, "cards-loose.png")
        // 胶囊一直在飘，截图那几秒里它可能已经飘出去了，等它转回来再点。
        let screen = app.windows.firstMatch.frame
        waitFor("飘一圈会回来，整个露在屏幕里", timeout: 60) {
            guard let frame = try? plus.snapshot().frame else { return false }
            return frame.minX > 12 && frame.maxX < screen.width - 12
        }
        plus.tap()
        waitFor("存好以后没有加号", timeout: 20) { !plus.exists }
        XCTAssertEqual(target.label, name)
        save(app, "cards-saved.png")

        // 飘出屏幕时加号也会「不在」，到「自定义」里数一数才算真的存了。
        openCustomPage(app)
        waitFor("多了一张卡", timeout: 20) { self.customCards(app) == 4 }
    }

    /// 刚从虚线那枚存成卡，又到「自定义」里删掉：回到主页它不再冒出来，语言回到第一张卡。
    func testDeletedCardDoesNotComeBack() {
        let app = openWithCards(3, ["-LTCapsuleRest", "600"])
        XCTAssertTrue(capsule(app, "zh-en").waitForExistence(timeout: 12))
        let target = app.descendants(matching: .any)["f2f.targetCode"].firstMatch
        target.tap()
        let language = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(language.waitForExistence(timeout: 6))
        app.descendants(matching: .any)["dial.letter.X"].firstMatch.tap()
        waitFor("换成 X 开头的", timeout: 20) { language.label != "英语" }
        let name = language.label
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).tap()
        let plus = app.descendants(matching: .any)["capsule.save"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 8))
        let screen = app.windows.firstMatch.frame
        waitFor("加号露在屏幕里", timeout: 60) {
            guard let frame = try? plus.snapshot().frame else { return false }
            return frame.minX > 12 && frame.maxX < screen.width - 12
        }
        plus.tap()
        waitFor("存好了", timeout: 20) { !plus.exists }

        openCustomPage(app)
        let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'custom.card.'"))
        waitFor("多了一张卡", timeout: 20) { cards.count == 4 }
        let known = ["custom.card.zh-en", "custom.card.zh-ja", "custom.card.zh-ko"]
        guard let added = cards.allElementsBoundByIndex.map(\.identifier).first(where: { !known.contains($0) }) else { return XCTFail("找不到新存的那张") }
        let card = app.descendants(matching: .any)[added].firstMatch
        // 后面的卡只露出顶上一条，抓那一条。
        let at = card.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.12))
        at.press(forDuration: 0.01, thenDragTo: at.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 2500, thenHoldForDuration: 0)
        waitFor("删掉了", timeout: 20) { cards.count == 3 }

        app.buttons["settings.back"].tap()
        let close = app.descendants(matching: .any)["settings.close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        waitUntilTappable()
        close.tap()
        waitUntilTappable()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        waitFor("回到主页，语言换回第一张卡", timeout: 20) { self.capsule(app, "zh-en").exists && target.exists && target.label != name }
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(plus.exists, "没有虚线那枚")
        XCTAssertFalse(app.descendants(matching: .any)["capsule." + added.dropFirst("custom.card.".count)].firstMatch.exists, "删掉的卡不再出来")
        save(app, "cards-deleted.png")
    }

    /// 打开方式选了面对面：一打开就是面对面，胶囊只有一行。
    func testStartsFaceToFaceWithCards() {
        let app = openWithCards(5, ["-LTStartMode", "face_to_face"])
        XCTAssertTrue(app.descendants(matching: .any)["f2f.mic.far"].firstMatch.waitForExistence(timeout: 12))
        XCTAssertTrue(capsule(app, "zh-en").waitForExistence(timeout: 6))
        save(app, "cards-face.png")
    }

    /// 快甩一下也算滑过线：最后一段和松手并成一次送来时，按松手的位置算（2026-12-28 录像里卡片停在半路）。
    func testFastSwipeDeletesCard() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "custom", "-LTCards", "4", "-LTDeckLog", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'custom.card.'"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 20))
        waitUntilTappable()
        XCTAssertEqual(cards.count, 4)
        let at = cards.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3))
        at.press(forDuration: 0.01, thenDragTo: at.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 2500, thenHoldForDuration: 0)
        let end = Date().addingTimeInterval(20)
        while cards.count != 3, Date() < end { Thread.sleep(forTimeInterval: 0.3) }
        // 没删掉时要看得出手指被认成了什么（52775633971 那次没留下）。
        XCTAssertEqual(cards.count, 3, "甩过线就删掉：\(app.descendants(matching: .any)["debug.deck"].firstMatch.value as? String ?? "没有")")
    }

    /// 甩得一样快，但没到删除线：不删，停在露出垃圾桶。
    func testFastSwipeShortOfLineKeepsCard() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "custom", "-LTCards", "4", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'custom.card.'"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 20))
        waitUntilTappable()
        let card = cards.element(boundBy: 0), home = card.frame.minX
        let at = card.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3))
        at.press(forDuration: 0.01, thenDragTo: at.withOffset(CGVector(dx: -150, dy: 0)), withVelocity: 2500, thenHoldForDuration: 0)
        waitFor("露出垃圾桶", timeout: 20) { abs(card.frame.minX - (home - 64)) < 1 }
        XCTAssertEqual(cards.count, 4, "没过线不删")
    }

    /// 设置里的「自定义」：换打开方式，点一张设为默认，左滑删除，添加一张；回到主页马上跟着变。
    func testCustomPage() {
        let app = openWithCards(3)
        XCTAssertTrue(capsule(app, "zh-en").waitForExistence(timeout: 12))
        app.descendants(matching: .any)["solo.menu"].tap()
        let account = app.descendants(matching: .any)["menu.account"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 6))
        waitUntilTappable()
        account.tap()
        let row = app.descendants(matching: .any)["settings.custom"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        row.tap()
        func card(_ pair: String) -> XCUIElement { app.descendants(matching: .any)["custom.card.\(pair)"].firstMatch }
        XCTAssertTrue(card("zh-en").waitForExistence(timeout: 6))
        // 整屏一页（2026-12-28 Ralph），顶上几个键照画板自己画；点返回键回到设置。
        XCTAssertEqual(app.buttons["custom.add"].frame.midY, app.buttons["settings.back"].frame.midY, accuracy: 0.5)
        XCTAssertEqual(app.buttons["settings.back"].frame.minX, 16, accuracy: 0.5)
        XCTAssertEqual(app.windows.firstMatch.frame.maxX - app.buttons["custom.add"].frame.maxX, 16, accuracy: 0.5)
        waitUntilTappable()
        app.buttons["settings.back"].tap()
        XCTAssertTrue(card("zh-en").waitForNonExistence(timeout: 4), "点返回键回设置")
        waitUntilTappable()
        row.tap()
        XCTAssertTrue(card("zh-en").waitForExistence(timeout: 6))
        waitUntilTappable()
        save(app, "custom-page.png")

        app.descendants(matching: .any)["custom.mode.facetoface"].firstMatch.tap()
        waitFor("换成面对面", timeout: 20) { app.descendants(matching: .any)["custom.mode.facetoface"].firstMatch.isSelected }

        let ja = card("zh-ja")
        ja.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.12)).tap()
        waitFor("点一张就是默认", timeout: 20) { ja.isSelected && ja.frame.minY < card("zh-en").frame.minY }
        waitUntilTappable()
        save(app, "custom-default.png")

        let ko = card("zh-ko")
        let grip = ko.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.12))
        grip.press(forDuration: 0.02, thenDragTo: grip.withOffset(CGVector(dx: -110, dy: 0)))
        Thread.sleep(forTimeInterval: 0.8)
        save(app, "custom-swiped.png")
        grip.withOffset(CGVector(dx: 40, dy: 0)).tap()
        waitFor("删掉一张", timeout: 20) { !ko.exists }

        app.descendants(matching: .any)["custom.add"].firstMatch.tap()
        let done = app.descendants(matching: .any)["custom.save"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        waitUntilTappable()
        save(app, "custom-add.png")
        done.tap()
        waitFor("添加了一张", timeout: 20) { app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'custom.card.'")).count == 3 }
        waitUntilTappable()
        save(app, "custom-added.png")

        // 一层一层退回主页：胶囊跟着这边的卡变。
        app.buttons["settings.back"].tap()
        let close = app.descendants(matching: .any)["settings.close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        waitUntilTappable()
        close.tap()
        waitUntilTappable()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        waitFor("主页的胶囊跟着变", timeout: 20) { self.capsule(app, "zh-ja").exists && !self.capsule(app, "zh-ko").exists }
        save(app, "custom-home.png")
    }

    /// 满 12 张：底下有小字，点加号也不出添加窗口（2026-12-27 Ralph 定）。
    /// 添加窗口往下拉过一半再松手：自己收回小窗，不停在半路；还能再打开。
    func testAddWindowClosesWhenPulledPastHalf() {
        let app = openWithCards(3)
        XCTAssertTrue(capsule(app, "zh-en").waitForExistence(timeout: 12))
        openCustomPage(app)
        let small = app.buttons["custom.window"], save = app.descendants(matching: .any)["custom.save"].firstMatch
        // 拉到剩三分之一。
        let far = (small.frame.minY - 70) * 0.65
        for speed in [XCUIGestureVelocity.slow, .fast] {
            app.descendants(matching: .any)["custom.add"].firstMatch.tap()
            XCTAssertTrue(save.waitForExistence(timeout: 4))
            waitUntilTappable()
            let top = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
            top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: far)), withVelocity: speed,
                      thenHoldForDuration: speed == .slow ? 0.5 : 0)
            XCTAssertTrue(small.waitForExistence(timeout: 4), "松手后收回小窗")
            XCTAssertTrue(save.waitForNonExistence(timeout: 4))
            waitUntilTappable()
            self.save(app, "custom-pulled.png")
        }
    }

    func testCustomPageStopsAtTwelve() {
        let app = openWithCards(12)
        XCTAssertTrue(capsule(app, "zh-en").waitForExistence(timeout: 12))
        openCustomPage(app)
        XCTAssertEqual(customCards(app), 12)
        let add = app.descendants(matching: .any)["custom.add"].firstMatch, window = app.descendants(matching: .any)["custom.save"].firstMatch
        XCTAssertFalse(window.exists)
        if add.exists, add.isHittable { add.tap() }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(window.exists, "满了就不出添加窗口")
        XCTAssertTrue(app.descendants(matching: .any)["custom.full"].firstMatch.waitForExistence(timeout: 4), "底下说明满了")
        save(app, "custom-full.png")
    }

    private func customCards(_ app: XCUIApplication) -> Int {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'custom.card.'")).count
    }

    /// 单向主页 → 菜单 → 账户 → 自定义。
    private func openCustomPage(_ app: XCUIApplication) {
        app.descendants(matching: .any)["solo.menu"].tap()
        let account = app.descendants(matching: .any)["menu.account"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 6))
        waitUntilTappable()
        account.tap()
        let row = app.descendants(matching: .any)["settings.custom"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["custom.add"].firstMatch.waitForExistence(timeout: 6))
        waitUntilTappable()
    }

    private func waitUntilTappable() { Thread.sleep(forTimeInterval: 1.2) }

    /// 转盘开着时点菜单键：一下就开，转盘同时收走。
    func testMenuOpensWhileDialIsOpen() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "solo-lines-7", "-LTPanelIdle", "10", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let key = app.buttons["solo.menu"], strip = app.descendants(matching: .any)["f2f.targetCode"]
        let dial = app.descendants(matching: .any)["dial.selectedLanguage"], panel = app.descendants(matching: .any)["menu.panel"]
        XCTAssertTrue(strip.waitForExistence(timeout: 20))
        // 真的点开转盘，马上点菜单键：一下就开，转盘一起收走。
        for turn in 1...2 {
            strip.tap()
            XCTAssertTrue(dial.waitForExistence(timeout: 4), "第 \(turn) 次点开转盘")
            key.tap()
            waitFor("第 \(turn) 次：转盘开着点菜单键，一下就开", timeout: 20) { abs(key.frame.midX - 348.3) < 1 }
            key.tap()
            XCTAssertTrue(panel.waitForNonExistence(timeout: 4))
            XCTAssertFalse(dial.exists, "转盘收着")
        }
        // 放着等它自己收起来，再点也一样。
        strip.tap()
        XCTAssertTrue(dial.waitForExistence(timeout: 4))
        XCTAssertTrue(dial.waitForNonExistence(timeout: 25))
        key.tap()
        waitFor("转盘自己收起以后也能开", timeout: 20) { abs(key.frame.midX - 348.3) < 1 }
    }

    /// 点偏到菜单键圆角外面一点（方框的左上角）也打得开（2026-12-28：偶尔点不开就是点在了这里）。
    func testMenuKeyTakesTapsJustOutside() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "solo-lines-7", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let key = app.buttons["solo.menu"]
        XCTAssertTrue(key.waitForExistence(timeout: 20))
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 17.5, dy: 61.5)).tap()
        waitFor("菜单开好", timeout: 20) { abs(key.frame.midX - 348.3) < 1 }
    }

    /// 单向、面对面各从专注、收成一条、转盘展开打开菜单：直接让开，不先退回收成一条；关上以后还是原来的样子（转盘收着）。
    func testMenuOpensFromEveryState() {
        for screen in ["solo-lines-7-focus", "solo-lines-7", "solo-lines-7-dial"] {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", screen, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let key = app.buttons["solo.menu"], mic = app.buttons["solo.mic"], panel = app.descendants(matching: .any)["menu.panel"]
            XCTAssertTrue(key.waitForExistence(timeout: 20), screen)
            let isFocused = screen.hasSuffix("focus"), home = mic.frame
            if screen.hasSuffix("dial") { save(app, "menu-before-\(screen).png") }
            key.tap()
            if screen.hasSuffix("dial") { save(app, "menu-just-\(screen).png") }
            waitFor("\(screen)：菜单开好", timeout: 20) { abs(key.frame.midX - 348.3) < 1 }
            if isFocused { XCTAssertEqual(mic.frame.minX - home.minX, 310.3, accuracy: 1, "专注的样子原样让开") }
            save(app, "menu-from-\(screen).png")
            key.tap()
            XCTAssertTrue(panel.waitForNonExistence(timeout: 4), screen)
            XCTAssertEqual(app.buttons["solo.raise"].exists, isFocused, screen)
            if isFocused {
                XCTAssertEqual(mic.frame.width, 96, accuracy: 1)
                // 专注时从字幕那里往右划也打得开。
                let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 90, dy: 420))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 240, dy: 0)))
                XCTAssertTrue(panel.waitForExistence(timeout: 4))
                waitFor("划开", timeout: 20) { abs(key.frame.midX - 348.3) < 1 }
                key.tap()
                XCTAssertTrue(panel.waitForNonExistence(timeout: 4))
                XCTAssertTrue(app.buttons["solo.raise"].exists, "还是专注")
            } else {
                XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "转盘收着")
                XCTAssertTrue(app.buttons["dial.record"].isHittable)
            }
            app.terminate()
        }
        for screen in ["f2f-lines-7-focus", "f2f-lines-7", "f2f-lines-7-dial"] {
            let app = openFace(screen), more = app.buttons["f2f.more"], panel = app.descendants(matching: .any)["menu.panel"]
            let isFocused = screen.hasSuffix("focus")
            openFaceMenu(app)
            waitFor("\(screen)：商标键停在页面边上", timeout: 20) { more.label == "关闭菜单" && abs(more.frame.midX - 348.3) < 1 }
            XCTAssertEqual(more.frame.midY, isFocused ? 799 : 667, accuracy: 1, screen)
            save(app, "menu-from-\(screen).png")
            more.tap()
            XCTAssertTrue(panel.waitForNonExistence(timeout: 4), screen)
            XCTAssertEqual(more.frame.midX, isFocused ? 38 : 355, accuracy: 1, screen)
            XCTAssertEqual(more.frame.midY, isFocused ? 799 : 667, accuracy: 1, screen)
            XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "转盘收着")
            app.terminate()
        }
    }

    /// 面对面的菜单收在商标键里：先展开，再点菜单。
    private func openFaceMenu(_ app: XCUIApplication) {
        app.buttons["f2f.more"].tap()
        XCTAssertTrue(app.buttons["f2f.key.menu"].waitForExistence(timeout: 4))
        app.buttons["f2f.key.menu"].tap()
    }

    private func openFace(_ screen: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-LTKeyIdle", "60", "-LTNoticeIdle", screen.hasSuffix("-circle") ? "0.5" : "60"] + extra
            + ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["f2f.mic.near"].waitForExistence(timeout: 8), screen)
        return app
    }

    /// 等一个数走到位：动画停了没有。
    private func waitFor(_ message: String, timeout: TimeInterval = 6, _ isTrue: @escaping () -> Bool) {
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in isTrue() }, object: nil)
        guard XCTWaiter().wait(for: [expected], timeout: timeout) != .completed else { return }
        // 读一次位置就要一两秒，到点时读到一半的那次会作废（52526800210：键已经停好还是判没过）。
        // 跟系统的 `waitForExistence` 一样，到点再看最后一眼，不再多等。
        if isTrue() { return }
        // 差多少写进日志：每个键这时候在哪、多大。
        let keys = XCUIApplication().buttons.allElementsBoundByIndex.prefix(20).map { "\($0.identifier)「\($0.label)」\($0.frame)" }
        XCTFail(message + "；" + keys.joined(separator: "；"))
    }

    // MARK: - 跳转检查（2026-12-28）

    /// 连着测试用的假服务器打开（App/TestServer.swift）：登录着，走真的登录、重新登录、买套餐。
    private func openTestServer(face: Bool, _ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTServer", "YES", "-LTStartMode", face ? "face_to_face" : "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        waitForMain(app, face: face)
        return app
    }

    private func waitForMain(_ app: XCUIApplication, face: Bool) {
        let key = app.buttons[face ? "f2f.more" : "solo.menu"]
        XCTAssertTrue(key.waitForExistence(timeout: 40), "进主屏")
        waitFor("主屏能点", timeout: 40) { key.isHittable }
    }

    private func openMenu(_ app: XCUIApplication, face: Bool) {
        if face { openFaceMenu(app) } else { app.buttons["solo.menu"].tap() }
        XCTAssertTrue(app.descendants(matching: .any)["menu.panel"].waitForExistence(timeout: 10), "菜单打开")
        let account = app.descendants(matching: .any)["menu.account"].firstMatch
        waitFor("菜单开好", timeout: 20) { account.exists && account.isHittable }
    }

    private func closeMenu(_ app: XCUIApplication) {
        let key = app.descendants(matching: .any)["menu.close"].firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 10), "回到菜单")
        waitFor("菜单能点了", timeout: 10) { key.isHittable }
        key.tap()
        XCTAssertTrue(app.descendants(matching: .any)["menu.panel"].waitForNonExistence(timeout: 10), "菜单关掉")
    }

    /// 菜单里「新建翻译」：直接存好，等菜单收走。
    /// 2026-12-30 Ralph 改了规则（「当前的也要自动保留啊」）：原来先问「结束并保存」，现在不问。
    private func endAndSave(_ app: XCUIApplication, face: Bool) {
        openMenu(app, face: face)
        app.buttons["menu.new"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["menu.panel"].waitForNonExistence(timeout: 10), "存好就收菜单")
        XCTAssertFalse(app.buttons["结束并保存"].exists, "不弹窗")
    }

    private func onScreen(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// 菜单里每条记录是哪种模式，排好序。
    private func recordKinds(_ app: XCUIApplication) -> [String] {
        app.buttons.matching(identifier: "menu.recent").allElementsBoundByIndex
            .map { ($0.value as? String ?? "").contains("面对面") ? "面对面" : "单向" }.sorted()
    }

    /// 菜单开着：去设置点「退出登录」，看它说有几句会丢；没有就是 nil。看完点「取消」。
    private func countLostOnSignOut(_ app: XCUIApplication) -> Int? {
        app.descendants(matching: .any)["menu.account"].firstMatch.tap()
        let row = app.descendants(matching: .any)["settings.logout"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        for _ in 0..<3 where !row.isHittable { app.swipeUp() }
        waitUntilTappable()
        row.tap()
        let warning = app.descendants(matching: .any)["signout.unsynced"].firstMatch
        guard warning.waitForExistence(timeout: 6) else { return nil }
        let title = warning.staticTexts.matching(NSPredicate(format: "label CONTAINS '句翻译尚未同步'")).firstMatch
        let count = title.exists ? Int(title.label.prefix { $0.isNumber }) : nil
        warning.buttons["取消"].tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout: 6))
        return count
    }

    /// 登录过期 → 重新登录 → 主屏回到默认模式，另一种模式没存的句子还在：结束这一段要存得进去。
    func testReloginKeepsUnsavedFaceLines() { relogin(leaving: "face", line: "第一句面对面", kind: "面对面", count: 3, startsInFace: false) }
    func testReloginKeepsUnsavedSoloLines() { relogin(leaving: "solo", line: "第一句单向", kind: "单向", count: 2, startsInFace: true) }

    private func relogin(leaving leftover: String, line: String, kind: String, count: Int, startsInFace face: Bool) {
        let app = openTestServer(face: face, ["-LTLeftover", leftover, "-LTFailure", "登录已过期，请重新登录"])
        let action = app.buttons["capsule.notice.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 20))
        XCTAssertEqual(action.label, "重新登录")
        waitUntilTappable()
        action.tap()
        let email = app.buttons["通过邮箱继续"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "回到登录页")
        waitFor("登录页能点", timeout: 20) { email.isHittable }
        openEmailPage(app)
        app.textFields["邮箱"].tap()
        app.textFields["邮箱"].typeText("tester@example.com")
        signInByCode(app)
        // 系统可能问要不要存密码。
        for place in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            for title in ["以后", "Not Now"] where place.buttons[title].exists { place.buttons[title].tap() }
        }
        waitForMain(app, face: face)
        XCTAssertTrue(onScreen(app, line).waitForExistence(timeout: 10), "\(leftover)：句子还在屏幕上")
        endAndSave(app, face: face)
        openMenu(app, face: face)
        XCTAssertEqual(recordKinds(app), [kind], "\(leftover)：存成一条，模式不变")
        XCTAssertEqual(countLostOnSignOut(app), count, "\(leftover)：一句不少，也不重复")
        app.terminate()
    }

    /// 不管现在是哪种模式，屏幕上留着的每一句都只存一次；定好要放的项目，两段都放进去。
    func testEndingSavesEveryLineOnce() {
        for (leftover, face, kinds, count) in [("face", true, ["面对面"], 3), ("solo", false, ["单向"], 2),
                                               ("both", true, ["单向", "面对面"], 5), ("both", false, ["单向", "面对面"], 5)] {
            let name = "\(leftover) 在\(face ? "面对面" : "单向")"
            let app = openTestServer(face: face, ["-LTLeftover", leftover, "-LTLeftoverProject", "pending"])
            endAndSave(app, face: face)
            openMenu(app, face: face)
            XCTAssertEqual(recordKinds(app), kinds.sorted(), name)
            // 收起这个项目，外面就一条都不剩。
            app.buttons["menu.fold"].tap()
            waitFor("\(name)：都在项目里", timeout: 10) { app.buttons.matching(identifier: "menu.recent").count == 0 }
            XCTAssertEqual(countLostOnSignOut(app), count, "\(name)：句数")
            app.terminate()
        }
    }

    /// 另一种模式留下的句子还没存，就点「在此项目新建翻译」：先存在外面，不混进这个项目。
    func testLeftoverLinesStayOutOfTheNextProject() {
        let app = openTestServer(face: false, ["-LTLeftover", "face", "-LTLeftoverProject", "empty"])
        openMenu(app, face: false)
        app.buttons["menu.projectHeader"].firstMatch.tap()
        let start = app.buttons["project.newTranslation"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        waitUntilTappable()
        start.tap()
        // 2026-12-30 Ralph 改了规则：直接存好，不问。
        XCTAssertTrue(start.waitForNonExistence(timeout: 10), "项目页收走")
        XCTAssertFalse(app.buttons["结束并保存"].exists, "不弹窗")
        waitUntilTappable()
        openMenu(app, face: false)
        XCTAssertEqual(recordKinds(app), ["面对面"], "存下来了")
        XCTAssertFalse(app.buttons["menu.fold"].exists, "项目里还是空的")
    }

    /// 屏幕上翻好、还没存的句子，退出登录也会丢：算进「… 句翻译尚未同步」。
    func testSignOutCountsLinesStillOnScreen() {
        for (leftover, count) in [("solo", 2), ("face", 3), ("both", 5)] {
            let app = openTestServer(face: false, ["-LTLeftover", leftover])
            openMenu(app, face: false)
            XCTAssertEqual(countLostOnSignOut(app), count, leftover)
            app.buttons["settings.close"].tap()
            XCTAssertTrue(onScreen(app, leftover == "face" ? "第一句面对面" : "第一句单向").waitForExistence(timeout: 10), "取消了，句子还在")
            app.terminate()
        }
        // 什么都没说过：还是原来的弹窗。
        let app = openTestServer(face: false, [])
        openMenu(app, face: false)
        XCTAssertNil(countLostOnSignOut(app))
        XCTAssertTrue(app.alerts["确认退出登录"].waitForExistence(timeout: 6))
    }

    /// 在设置里买完套餐：「订阅」那行、「套餐已到期」「即将到期」马上跟着变；和套餐无关的失败留着。
    func testBuyingClearsExpiredPlan() { buy(plan: "expired", failure: "套餐已到期，续订后可以继续翻译", before: "套餐已到期", after: nil) }
    func testBuyingClearsEndingPlan() { buy(plan: "ending", failure: "", before: "试用即将到期", after: nil) }
    func testBuyingKeepsOtherFailures() { buy(plan: "ending", failure: "已在另一台设备开始翻译", before: "已转至其他设备", after: "已转至其他设备") }

    private func buy(plan: String, failure: String, before: String, after: String?) {
        let app = openTestServer(face: false, ["-LTPlan", plan] + (failure.isEmpty ? [] : ["-LTFailure", failure]))
        let text = app.descendants(matching: .any)["capsule.notice.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 25), before)
        XCTAssertTrue(waitForLabel(text, before, timeout: 20), before)
        openMenu(app, face: false)
        app.descendants(matching: .any)["menu.account"].firstMatch.tap()
        let row = app.descendants(matching: .any)["settings.subscription"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        waitFor("\(before)：先写着试用", timeout: 15) { row.label.contains("试用") }
        waitUntilTappable()
        row.tap()
        let buy = app.buttons["选择 Pro"]
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
        waitUntilTappable()
        buy.tap()
        XCTAssertTrue(app.buttons["当前方案"].waitForExistence(timeout: 10), "买成了")
        app.buttons["plans.close"].tap()
        waitFor("\(before)：回到设置，「订阅」那行换了", timeout: 15) { row.exists && !row.label.contains("试用") }
        waitUntilTappable()
        app.buttons["settings.close"].tap()
        // 关掉设置先回到菜单，菜单还盖着主屏：不关掉它，提示在不在都看不到。
        closeMenu(app)
        let circle = app.descendants(matching: .any)["capsule.notice.circle"].firstMatch
        if let after {
            if !text.exists, circle.waitForExistence(timeout: 10) { circle.tap() }
            XCTAssertTrue(text.waitForExistence(timeout: 10), "不是套餐的事，不能一起清掉")
            XCTAssertEqual(text.label, after)
        } else {
            Thread.sleep(forTimeInterval: 2)
            XCTAssertTrue(text.waitForNonExistence(timeout: 10), "\(before)：买完就不提醒了")
            XCTAssertFalse(circle.exists, "\(before)：收成的小圆也不能留着")
        }
        app.terminate()
    }

    /// 在月历、年视图上左右滑：手指起落都在同一格里，也只翻页，不算点了那一格。
    private func dragInside(_ cell: XCUIElement, by distance: CGFloat, _ speed: XCUIGestureVelocity) {
        let frame = cell.frame, from = distance > 0 ? frame.minX + 2 : frame.maxX - 2
        let start = XCUIApplication().coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: from, dy: frame.midY))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: distance, dy: 0)), withVelocity: speed, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 1.2)
    }

    private func openScreen(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        return app
    }

    private func swipeTrace(_ app: XCUIApplication) -> String {
        // 记录从旧到新，只印最后一段，免得最要紧的那几个数被截掉。
        (app.descendants(matching: .any)["debug.pageSwipe"].firstMatch.value as? String).map { String($0.suffix(150)) } ?? "没有记录"
    }

    func testSwipingYearsDoesNotOpenAMonth() {
        let app = openScreen("archive-year")
        let year = app.descendants(matching: .any)["archive.year.title"]
        XCTAssertTrue(year.waitForExistence(timeout: 20))
        waitUntilTappable()
        for (speed, name) in [(XCUIGestureVelocity.slow, "慢"), (.default, "中"), (.fast, "快")] {
            for (distance, label) in [(CGFloat(-80), "2027年"), (80, "2026年")] {
                dragInside(app.buttons["archive.year.month.5"], by: distance, speed)
                XCTAssertTrue(year.exists, "年视图\(name)滑 \(distance)：滑完进了月历｜\(swipeTrace(app))")
                XCTAssertEqual(year.label, label, "年视图\(name)滑 \(distance)：没翻页｜\(swipeTrace(app))")
            }
        }
    }

    func testSwipingMonthsDoesNotPickADay() {
        let app = openScreen("history")
        let month = app.descendants(matching: .any)["archive.month"]
        XCTAssertTrue(month.waitForExistence(timeout: 20))
        waitUntilTappable()
        for (speed, name) in [(XCUIGestureVelocity.slow, "慢"), (.default, "中"), (.fast, "快"), (.fast, "快 2"), (.fast, "快 3")] {
            // 5 日选中着，点一下就会进时间轴；9 日没选中，点一下会选中它。
            for day in ["5", "9"] {
                dragInside(app.buttons["archive.date.\(day)"], by: 52, speed)
                XCTAssertTrue(month.exists, "月历\(name)滑 \(day) 日：滑完进了时间轴｜\(swipeTrace(app))")
                XCTAssertEqual(month.label, "2026年11月", "月历\(name)滑 \(day) 日：没翻页｜\(swipeTrace(app))")
                dragInside(app.buttons["archive.date.17"], by: -52, speed)
                XCTAssertTrue(month.exists, "月历\(name)往回滑：滑完进了时间轴｜\(swipeTrace(app))")
                XCTAssertEqual(month.label, "2026年12月", "月历\(name)往回滑：没翻页｜\(swipeTrace(app))")
                XCTAssertTrue(app.buttons["archive.date.5"].isSelected, "月历\(name)滑 \(day) 日：选中的还是 5 日｜\(swipeTrace(app))")
            }
        }
        // 拦的只是滑，点照样管用。
        app.buttons["archive.date.9"].tap()
        waitFor("点一下还是选中") { app.buttons["archive.date.9"].isSelected }
    }

    /// 从菜单点开一条别的月的记录再返回：一次就回到菜单，滚到的地方不变，不经过月历。从「翻译存档」进来还是今天。
    /// 2026-12-29 Ralph 改了规则：原来是落到那条记录的那天，这一条跟着改写。
    func testBackFromMenuRecordLandsOnItsDay() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "side-menu", "-LTRich", "YES", "-LTOldRecords", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let row = app.buttons.matching(identifier: "menu.recent").matching(NSPredicate(format: "value CONTAINS '11月'")).firstMatch
        XCTAssertTrue(app.buttons.matching(identifier: "menu.recent").firstMatch.waitForExistence(timeout: 20))
        let panel = app.descendants(matching: .any)["menu.panel"].firstMatch
        let bottom = app.buttons["menu.new"].frame.minY - 60
        for _ in 0..<6 where !(row.exists && row.isHittable && row.frame.maxY < bottom) {
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 150, dy: 620))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -260)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertTrue(row.isHittable, "找得到 11 月的一条")
        waitUntilTappable()
        let place = row.frame
        row.tap()
        let back = app.buttons["archive.record.back"], month = app.descendants(matching: .any)["archive.month"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        waitUntilTappable()
        XCTAssertEqual(back.frame.width, 44, accuracy: 1, "返回键只有箭头，不写日期")
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 10))
        XCTAssertFalse(month.exists, "不经过月历")
        waitUntilTappable()
        XCTAssertTrue(panel.exists && row.isHittable, "一次就回到打开的菜单")
        XCTAssertEqual(row.frame.minY, place.minY, accuracy: 1, "滚到的地方不变")
        XCTAssertEqual(row.frame.minX, place.minX, accuracy: 1, "那一行没有错开")
        let archive = app.descendants(matching: .any)["menu.archive"].firstMatch
        for _ in 0..<4 where !archive.isHittable { app.swipeDown() }
        waitUntilTappable()
        archive.tap()
        XCTAssertTrue(month.waitForExistence(timeout: 10))
        XCTAssertEqual(month.label, "2026年12月", "正常进来还是这个月")
        XCTAssertTrue(app.buttons["archive.date.5"].isSelected, "选中今天")
    }

    /// 「用量已用完」点文字有说明，不管是翻译失败来的，还是查到用量来的。
    func testUsedUpNoticeExplains() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main", "-LTUsagePercent", "100", "-LTNoticeIdle", "60",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let text = app.descendants(matching: .any)["capsule.notice.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 20))
        XCTAssertTrue(waitForLabel(text, "用量已用完"))
        waitUntilTappable()
        text.tap()
        let alert = app.alerts["用量已用完"]
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        XCTAssertTrue(alert.staticTexts["当前账户没有可用时长"].exists)
    }

    /// 存档、项目、设置盖着主屏时，「录音已保存到本机」先等着：回来还看得到，看过了自己消失。
    func testSavedNoticeWaitsUnderPages() {
        let app = openFace("f2f-split-live", ["-LTNoticeIdle", "6"])
        let record = app.buttons["f2f.record"]
        let text = app.descendants(matching: .any)["capsule.notice.text"].firstMatch
        for (page, close) in [("menu.archive", "archive.close"), ("menu.projects", "projects.close"), ("menu.account", "settings.close")] {
            record.tap()
            XCTAssertTrue(waitForLabel(record, "停止录音"), page)
            Thread.sleep(forTimeInterval: 1.5)
            record.tap()
            XCTAssertTrue(waitForLabel(record, "开始录音"), page)
            openMenu(app, face: true)
            app.descendants(matching: .any)[page].firstMatch.tap()
            let key = app.buttons[close]
            XCTAssertTrue(key.waitForExistence(timeout: 10), page)
            Thread.sleep(forTimeInterval: 8)
            key.tap()
            XCTAssertTrue(key.waitForNonExistence(timeout: 10), page)
            // 从哪一页出来都先回到菜单，菜单也盖着主屏；关掉菜单才算回来（2026-12-28 Ralph 定）。
            closeMenu(app)
            XCTAssertTrue(text.waitForExistence(timeout: 5), "\(page)：回来还要看得到")
            XCTAssertEqual(text.label, "录音已保存到本机", page)
            XCTAssertTrue(text.waitForNonExistence(timeout: 20), "\(page)：看过了自己消失")
            waitUntilTappable()
        }
    }

    /// 搜索页的月历跟着最后看的那天走；第二次看的还是同一天，也要跟着选中。
    func testSearchMonthFollowsTheSameDayAgain() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let search = app.buttons["archive.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap()
        XCTAssertTrue(app.textFields["archive.search.field"].waitForExistence(timeout: 10))
        let five = app.buttons["archive.date.5"], four = app.buttons["archive.date.4"]
        XCTAssertTrue(five.waitForExistence(timeout: 10))
        func look(_ turn: Int) {
            waitUntilTappable()
            // 第一下选中（已经选中的直接进去）。
            if !five.isSelected {
                five.tap()
                waitFor("第 \(turn) 次选中 5 日") { five.isSelected }
            }
            five.tap()
            XCTAssertTrue(app.buttons["archive.week.4"].waitForExistence(timeout: 10))
            waitUntilTappable()
            app.buttons["archive.week.4"].tap()
            XCTAssertTrue(app.staticTexts["星期五 2026年12月4日"].waitForExistence(timeout: 10))
            app.buttons["archive.day.back"].tap()
            XCTAssertTrue(four.waitForExistence(timeout: 10))
            waitFor("第 \(turn) 次回来选中 4 日", timeout: 10) { four.isSelected }
        }
        look(1)
        look(2)
    }

    /// 连点两下返回只退一页。
    func testDoubleTappingBackLeavesOnePageInArchive() {
        let app = openScreen("history")
        let today = app.buttons["archive.date.5"], event = app.buttons["archive.event.preview-port"]
        let back = app.buttons["archive.record.back"], day = app.buttons["archive.day.back"]
        XCTAssertTrue(today.waitForExistence(timeout: 20))
        waitUntilTappable()
        today.tap()
        for turn in 1...4 {
            XCTAssertTrue(event.waitForExistence(timeout: 10), "第 \(turn) 次")
            waitUntilTappable()
            event.tap()
            XCTAssertTrue(back.waitForExistence(timeout: 10))
            waitUntilTappable()
            back.doubleTap()
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(day.exists && day.isHittable, "第 \(turn) 次：连点两下返回，要停在时间轴")
        }
    }

    func testDoubleTappingBackLeavesOnePageInProjects() {
        let app = openScreen("project-page"), back = app.buttons["archive.record.back"]
        let row = app.buttons.matching(identifier: "project.record").firstMatch, project = app.buttons["project.back"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        for turn in 1...4 {
            waitUntilTappable()
            row.tap()
            XCTAssertTrue(back.waitForExistence(timeout: 10))
            waitUntilTappable()
            back.doubleTap()
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(project.exists && project.isHittable, "第 \(turn) 次：连点两下返回，要停在项目页")
        }
    }

    /// 先从菜单看过一条旧记录，再从胶囊点「去清理」：停在存档首页。
    func testCleanUpOpensArchiveHomeAfterARecord() {
        let app = openFace("main-f2f", ["-LTUnsynced", "126", "-LTCloudFull", "YES", "-LTOldRecords", "YES"])
        openMenu(app, face: true)
        app.buttons.matching(identifier: "menu.recent").firstMatch.tap()
        let back = app.buttons["archive.record.back"], close = app.buttons["archive.close"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        waitUntilTappable()
        // 从菜单点开的，返回一次就回到菜单（2026-12-29 起不再经过月历）。
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 10))
        XCTAssertFalse(close.exists, "不经过月历")
        waitUntilTappable()
        closeMenu(app)
        // 开过菜单，胶囊已经收成圆，点一下才展开。
        let circle = app.buttons["capsule.notice.circle"], action = app.buttons["capsule.notice.action"]
        XCTAssertTrue(circle.waitForExistence(timeout: 10))
        waitUntilTappable()
        circle.tap()
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        XCTAssertEqual(action.label, "去清理")
        waitUntilTappable()
        action.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 10), "停在存档首页")
        XCTAssertFalse(back.exists, "不是上次那条记录")
        waitUntilTappable()
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
        waitUntilTappable()
        XCTAssertFalse(app.descendants(matching: .any)["capsule.notice"].firstMatch.exists, "同一次满不再弹")
    }

    /// 胶囊的按键真的按一下：去哪、回来以后胶囊还在不在。「重新登录」见 testReloginKeepsUnsavedFaceLines。
    func testNoticeKeysGoWhereTheySay() {
        func open(_ failure: String, _ title: String) -> (app: XCUIApplication, action: XCUIElement, capsule: XCUIElement) {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", "main-failed", "-LTFailure", failure, "-LTNoticeIdle", "60",
                                   "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let action = app.buttons["capsule.notice.action"]
            XCTAssertTrue(action.waitForExistence(timeout: 20), failure)
            XCTAssertEqual(action.label, title)
            waitUntilTappable()
            return (app, action, app.descendants(matching: .any)["capsule.notice"].firstMatch)
        }
        // 在此继续、重新开始：真的重新开始听，胶囊收走。
        for (failure, title) in [("已在另一台设备开始翻译", "在此继续"), ("翻译已结束", "重新开始")] {
            let (app, action, capsule) = open(failure, title)
            action.tap()
            XCTAssertTrue(capsule.waitForNonExistence(timeout: 10), "\(title)：胶囊收走")
            waitFor("\(title)：开始听了", timeout: 10) { app.buttons["solo.mic"].label.contains("停止") }
            app.terminate()
        }
        // 查看：进用量页，回来收成圆留着。
        for failure in ["套餐已到期，续订后可以继续翻译", "当前账户没有可用时长"] {
            let (app, action, _) = open(failure, "查看")
            let circle = app.descendants(matching: .any)["capsule.notice.circle"].firstMatch
            action.tap()
            let close = app.buttons["usage.close"]
            XCTAssertTrue(app.staticTexts["用量"].firstMatch.waitForExistence(timeout: 10), "\(failure)：进用量页")
            XCTAssertTrue(close.waitForExistence(timeout: 10))
            waitUntilTappable()
            save(app, "notice-usage-page.png")
            close.tap()
            XCTAssertTrue(circle.waitForExistence(timeout: 10), "\(failure)：回来还在，收成圆")
            app.terminate()
        }
        // 去设置：打开系统设置，没改就回来，胶囊还在。
        let (app, action, _) = open("麦克风权限已关闭", "去设置")
        action.tap()
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: 20), "打开系统设置")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'capsule.notice'")).firstMatch
            .waitForExistence(timeout: 10), "回来胶囊还在")
    }

    /// 点商标键展开缩放、菜单两个小键，隔 12；再点、点别处、久了没人碰都会收起。
    func testBrandKeyFansOut() {
        let app = openFace("main-f2f")
        let more = app.buttons["f2f.more"], turn = app.buttons["f2f.key.switch"], menu = app.buttons["f2f.key.menu"]
        XCTAssertEqual(more.label, "更多")
        more.tap()
        XCTAssertTrue(turn.waitForExistence(timeout: 4))
        XCTAssertEqual(more.label, "收起")
        XCTAssertFalse(app.buttons["f2f.key.zoom"].exists, "白色缩放键拿掉了")
        XCTAssertFalse(app.buttons["f2f.key.record"].exists, "平时录音键在底栏上")
        waitFor("小键到位") { abs(turn.frame.midX - (more.frame.midX - 112)) < 1 && abs(menu.frame.midX - (more.frame.midX - 56)) < 1 }
        XCTAssertEqual(turn.frame.midY, more.frame.midY, accuracy: 1)
        XCTAssertEqual(menu.frame.midY, more.frame.midY, accuracy: 1)
        XCTAssertEqual(turn.label, "换成短频快")
        save(app, "f2f-key-fan.png")
        more.tap()
        XCTAssertTrue(turn.waitForNonExistence(timeout: 4), "再点一下收起")

        more.tap()
        XCTAssertTrue(turn.waitForExistence(timeout: 4))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.62)).tap()
        XCTAssertTrue(turn.waitForNonExistence(timeout: 4), "点别处就收起")

        openFaceMenu(app)
        XCTAssertTrue(app.descendants(matching: .any)["menu.panel"].waitForExistence(timeout: 4))
        app.terminate()

        let quick = XCUIApplication()
        // 点完到第一次读屏要两秒多，设成 2 秒时读的已经是收好的样子（52526800210）。
        quick.launchArguments = ["-LTScreen", "main-f2f", "-LTKeyIdle", "6", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        quick.launch()
        XCTAssertTrue(quick.buttons["f2f.more"].waitForExistence(timeout: 8))
        quick.buttons["f2f.more"].tap()
        XCTAssertTrue(quick.buttons["f2f.key.menu"].waitForExistence(timeout: 4))
        XCTAssertTrue(quick.buttons["f2f.key.menu"].waitForNonExistence(timeout: 8), "没人碰就自己收")
    }

    /// 小键开着时点「单向」：小键收起、同时换模式，不用点第二下；再换回来是收好的平时的样子。
    func testSwitchingWithKeysOpen() {
        let app = openFace("main-f2f")
        let more = app.buttons["f2f.more"], turn = app.buttons["f2f.key.switch"]
        let home = more.frame
        more.tap()
        XCTAssertTrue(turn.waitForExistence(timeout: 4))
        app.buttons["f2f.mode.broadcast"].tap()
        XCTAssertTrue(app.buttons["solo.menu"].waitForExistence(timeout: 4), "点一下就换")
        XCTAssertTrue(more.waitForNonExistence(timeout: 4), "单向没有商标键")
        XCTAssertFalse(turn.exists)
        waitFor("单向的菜单键能点") { app.buttons["solo.menu"].isHittable }
        XCTAssertFalse(app.buttons["solo.raise"].exists, "切过来底栏都在")
        XCTAssertEqual(app.buttons["solo.menu"].frame.width, 44, accuracy: 1)

        app.buttons["dial.mode.facetoface"].tap()
        XCTAssertTrue(more.waitForExistence(timeout: 4))
        waitFor("商标键长好") { abs(more.frame.midX - home.midX) < 0.5 && abs(more.frame.width - home.width) < 0.5 }
        XCTAssertEqual(more.label, "更多")
        XCTAssertFalse(turn.exists)
        XCTAssertFalse(app.buttons["solo.raise"].exists)
    }

    /// 点缩放键进专注：面板、录音键、模式键都不在，商标键到左下角，我方话筒和对方那枚一样大；再点一次回来。
    func testFocusBySliding() {
        let app = openFace("f2f-lines-7")
        let more = app.buttons["f2f.more"], near = app.buttons["f2f.mic.near"], far = app.buttons["f2f.mic.far"]
        let home = more.frame, mic = near.frame
        app.slideIntoFocus()
        waitFor("商标键到左下角") { abs(more.frame.midX - 38) < 1 }
        XCTAssertEqual(more.frame.midY, 798.88, accuracy: 1)
        XCTAssertEqual(near.frame.midY, more.frame.midY, accuracy: 1)
        XCTAssertEqual(near.frame.maxX, 377, accuracy: 1)
        XCTAssertEqual(near.frame.width, 96, accuracy: 1)
        XCTAssertEqual(near.frame.height, far.frame.height, accuracy: 1)
        XCTAssertFalse(app.buttons["f2f.record"].isHittable, "底栏沉下去了")
        XCTAssertFalse(app.buttons["f2f.mode.broadcast"].isHittable)
        save(app, "f2f-focus.png")

        more.tap()
        let menu = app.buttons["f2f.key.menu"], record = app.buttons["f2f.key.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 4), "专注时小键里多一个录音键")
        waitFor("小键到位") { abs(record.frame.midX - 150) < 1 }
        XCTAssertEqual(menu.frame.midX, 94, accuracy: 1)
        XCTAssertFalse(app.buttons["f2f.key.zoom"].exists, "专注里只有菜单和录音")
        XCTAssertFalse(app.buttons["f2f.key.switch"].exists, "换用法只在底栏在的时候有")
        XCTAssertEqual(record.label, "开始录音")
        save(app, "f2f-focus-fan.png")
        more.tap()
        XCTAssertTrue(record.waitForNonExistence(timeout: 4))
        XCTAssertEqual(app.buttons["f2f.raise"].label, "退出专注")
        app.tapToRaise()
        waitFor("商标键回到右边") { abs(more.frame.midX - home.midX) < 1 }
        XCTAssertEqual(more.frame.midY, home.midY, accuracy: 1)
        XCTAssertEqual(near.frame.midX, mic.midX, accuracy: 1)
        XCTAssertEqual(near.frame.width, mic.width, accuracy: 1)
        XCTAssertTrue(app.buttons["f2f.record"].isHittable)
    }

    /// 录音时间在面板正中；进专注就装进键里，键拉长到和话筒一样大；小键展开时改由录音小键装着，胶囊收成的圆排在它右边。
    func testRecordingTimeMovesIntoKeys() {
        let app = openFace("f2f-lines-7-rec")
        let more = app.buttons["f2f.more"], clock = app.staticTexts["f2f.clock"], record = app.buttons["f2f.key.record"]
        XCTAssertTrue(clock.waitForExistence(timeout: 4))
        XCTAssertEqual(clock.frame.midX, 196.5, accuracy: 1)
        XCTAssertEqual(clock.frame.midY, 735.5, accuracy: 1)
        app.slideIntoFocus()
        waitFor("商标键拉长，停到左边") { abs(more.frame.width - 96) < 1 && abs(more.frame.minX - 16) < 1 }
        XCTAssertEqual(more.value as? String, "录音时长 3分12秒")
        XCTAssertFalse(clock.exists, "只在一个地方读")
        save(app, "f2f-focus-recording.png")
        more.tap()
        XCTAssertTrue(record.waitForExistence(timeout: 4))
        waitFor("录音小键拉长") { abs(record.frame.width - 96) < 1 }
        XCTAssertEqual(record.label, "停止录音")
        XCTAssertEqual(record.value as? String, "录音时长 3分12秒")
        XCTAssertEqual(more.frame.width, 44, accuracy: 1, "商标键缩回圆")
        save(app, "f2f-focus-recording-fan.png")
        app.terminate()

        let circle = openFace("f2f-lines-7-focus-rec-usage90-circle").buttons["capsule.notice.circle"]
        XCTAssertTrue(circle.waitForExistence(timeout: 8))
        waitFor("圆排在时间右边，隔 12") { abs(circle.frame.minX - 124) < 1 }
        XCUIApplication().terminate()

        let solo = XCUIApplication()
        solo.launchArguments = ["-LTScreen", "solo-lines-7-focus-rec", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        solo.launch()
        let key = solo.buttons["dial.record"]
        XCTAssertTrue(key.waitForExistence(timeout: 8))
        XCTAssertEqual(key.value as? String, "录音时长 3分12秒")
        XCTAssertFalse(solo.descendants(matching: .any)["solo.clock"].exists)
    }

    /// 翻译进行中不能换语言：单向话筒开着时点面板没有反应，停下来才能打开转盘。
    func testLanguagesStayPutWhileTranslating() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main", "-LTPanelIdle", "60", "-LTBarStays", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let mic = app.buttons["solo.mic"], name = app.descendants(matching: .any)["dial.selectedLanguage"]
        XCTAssertTrue(mic.waitForExistence(timeout: 8))
        mic.tap()
        XCTAssertTrue(waitForLabel(mic, "停止翻译"))
        let strip = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 197, dy: 735))
        strip.tap()
        XCTAssertFalse(name.waitForExistence(timeout: 2), "话筒开着，转盘打不开")
        mic.tap()
        XCTAssertTrue(waitForLabel(mic, "开始翻译"))
        strip.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 4), "停下来就能换")
        mic.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4), "一开始就收起转盘")
    }

    /// 按住商标键往上推，松手就进专注；没推到位松手什么都不做。
    func testHoldingOpensAllTheKeys() {
        let app = openFace("f2f-lines-7")
        let more = app.buttons["f2f.more"], menu = app.buttons["f2f.key.menu"], home = more.frame
        let start = more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.8)
        XCTAssertTrue(menu.waitForExistence(timeout: 4), "按住就全部展开，松手留着给人点")
        XCTAssertTrue(app.buttons["f2f.key.switch"].exists)
        more.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 4))

        // 往上推：老的进专注的办法，现在什么都不选。
        start.press(forDuration: 0.8, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -56)), withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(more.frame.midX, home.midX, accuracy: 1, "没进专注")
        XCTAssertTrue(app.buttons["f2f.record"].isHittable, "底栏还在")
        XCTAssertTrue(menu.exists)
        more.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 4))

        start.press(forDuration: 0.8, thenDragTo: start.withOffset(CGVector(dx: -56, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.descendants(matching: .any)["menu.panel"].waitForExistence(timeout: 4), "不抬手滑到菜单，松手就开")
    }

    /// 收成一条的面板往上、往下划都不做事（Ralph 2026-12-27 去掉）；点一下才展开。
    func testPanelIgnoresVerticalDrags() {
        let app = openFace("f2f-lines-7")
        let more = app.buttons["f2f.more"], home = more.frame
        let strip = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 196, dy: 735))
        for dy in [105.0, -120] {
            strip.press(forDuration: 0.05, thenDragTo: strip.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow, thenHoldForDuration: 0.4)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(more.frame.midX, home.midX, accuracy: 1)
            XCTAssertEqual(more.frame.midY, home.midY, accuracy: 1)
        }
    }

    /// 专注时提示由商标键自己变成胶囊；展开着小键时来提示要等，收起以后才出来。
    func testNoticeInFocus() {
        let app = openFace("f2f-lines-7-focus-timeout")
        let capsule = app.descendants(matching: .any)["capsule.notice"].firstMatch
        let action = app.buttons["capsule.notice.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 8))
        XCTAssertEqual(capsule.frame.minX, 16, accuracy: 1)
        XCTAssertEqual(capsule.frame.midY, 798.88, accuracy: 1)
        XCTAssertLessThanOrEqual(capsule.frame.maxX, app.buttons["f2f.mic.near"].frame.minX - 11, "不碰到话筒")
        save(app, "f2f-focus-notice.png")
        waitUntilTappable()
        action.tap()
        XCTAssertTrue(capsule.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["f2f.more"].isHittable, "胶囊收回去又是商标键")
        app.terminate()

        // 平时：胶囊开着，点商标键先让它收回，再长小键；收起小键胶囊回来。
        let face = openFace("f2f-lines-7-timeout")
        let notice = face.descendants(matching: .any)["capsule.notice"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        face.buttons["f2f.more"].tap()
        XCTAssertTrue(face.buttons["f2f.key.menu"].waitForExistence(timeout: 4))
        XCTAssertTrue(notice.waitForNonExistence(timeout: 4), "小键展开时胶囊等着")
        face.buttons["f2f.more"].tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 6), "收起以后胶囊再出来")
    }

    /// 测试进程是沙箱，自己调不了 simctl。写一个请求，让 CI 脚本在沙箱外截整屏。
    /// 得到的是 1179×2556，不复制最后一列。
    private func save(_ app: XCUIApplication, _ name: String) {
        // CI 分组并行时每组一个请求目录（scripts/ci-uitest.sh 用 TEST_RUNNER_LT_SHARD 传组号）。
        let shard = ProcessInfo.processInfo.environment["LT_SHARD"] ?? "0"
        let requests = shotDir.appendingPathComponent(".requests-\(shard)")
        try? FileManager.default.createDirectory(at: requests, withIntermediateDirectories: true)
        let done = requests.appendingPathComponent("\(name).done")
        let request = requests.appendingPathComponent("\(name).req")
        try? FileManager.default.removeItem(at: done)
        FileManager.default.createFile(atPath: request.path, contents: Data())
        // 8 秒在慢的 CI 机器上偶尔不够（49768158618 dial-disabled-drag.png），
        // 15 秒也偶尔不够（49811663262 account-plans.png），30 秒也有一次（51825455075 dial-disabled-open.png）。
        // 几组同时跑时 60 秒也有一次（52109106077 cards-rapid.png）。
        let deadline = Date().addingTimeInterval(120)
        while !FileManager.default.fileExists(atPath: done.path), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
        let url = shotDir.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url), data.count >= 24 else {
            XCTFail("截图失败 \(name)")
            return
        }
        let width = data[16..<20].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let height = data[20..<24].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        XCTAssertEqual(width, 1179, "\(name) 宽是 \(width)")
        XCTAssertEqual(height, 2556, "\(name) 高是 \(height)")
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension XCUIElement {
    /// 清掉输入框里原来的字再输入。
    func clearAndType(_ text: String) {
        tap()
        if let current = value as? String, !current.isEmpty, current != placeholderValue {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}

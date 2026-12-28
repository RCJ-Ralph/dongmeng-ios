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

    /// 翻月有兜底：没停在要去的月会送回去。只看最后的标题会漏掉，这里数一数用没用过兜底。
    private func assertNoMiss(_ app: XCUIApplication, line: UInt = #line) {
        let trace = part(app, "debug.pageSwipe")
        XCTAssertEqual(trace.label, "左右滑记录，没停准 0 次", "翻月滑过了头，靠兜底送回来的｜\((trace.value as? String ?? "").suffix(500))", line: line)
    }

    /// 刚打开：日期格就是标题那个月的。2026 年 12 月 1 日是星期二，1926 年的是星期三。
    private func assertOnDecember(_ app: XCUIApplication, _ name: String = "刚打开", line: UInt = #line) {
        let title = part(app, "archive.month"), day = part(app, "archive.date.1")
        XCTAssertEqual(title.label, "2026年12月", name, line: line)
        XCTAssertGreaterThan(day.frame.minY, title.frame.maxY, name, line: line)
        XCTAssertLessThan(day.frame.minY, title.frame.maxY + 70, "\(name)：日期格不是 2026 年 12 月的", line: line)
        XCTAssertEqual(day.frame.midX, 1.5 * app.frame.width / 7, accuracy: 4, "\(name)：1 号不在星期二", line: line)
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
            if row == "menu.archive" { assertOnDecember(app, "从菜单打开") }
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
            part(app, "solo.zoom").tap()
            Thread.sleep(forTimeInterval: 2)
            shoot("greeting-focus-\(cards)")
            XCTAssertLessThan(words.frame.midY, size.height / 2, "专注时不低于屏幕正中")
            app.terminate()
        }
    }

    /// 月历上下滚换月，标题跟着换；年历和月历互相放大缩小，录像看。
    func testMonthsScrollAndZoomWithYear() {
        let app = open(["-LTScreen", "history", "-LTRich", "YES"])
        let month = part(app, "archive.month")
        XCTAssertTrue(month.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 3)
        shoot("month-start")
        print("TRACE 一打开 \(part(app, "debug.pageSwipe").value as? String ?? "")")
        assertOnDecember(app)
        XCTAssertTrue(part(app, "archive.date.5").isSelected)
        // 标题写哪个月，露出来的就是哪个月：1 号一直在第一行，列也对。
        let first = part(app, "archive.date.1"), line = first.frame.midY, cell = app.frame.width / 7
        XCTAssertLessThan(line, part(app, "archive.date.7").frame.midY)
        func atRest(_ column: Int, _ name: String) {
            // 放大的动画还在走时先等它停。
            for _ in 0..<12 where abs(first.frame.midY - line) > 1.5 { Thread.sleep(forTimeInterval: 0.5) }
            XCTAssertEqual(first.frame.midY, line, accuracy: 1.5, "\(name)：1 号不在第一行")
            XCTAssertEqual(first.frame.midX, (CGFloat(column) + 0.5) * cell, accuracy: 4, "\(name)：1 号不在星期\(column + 1)")
        }
        atRest(1, "一打开")
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: 300))
        // 拉到位再停住才松手，不带惯性：查的是「拉过一个月就停在上个月」。只停 0.1 秒时，松手还带着速度，系统照惯性多走一个月（停点在 10 月中间，52336704379）。
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 300)), withVelocity: .default, thenHoldForDuration: 0.6)
        Thread.sleep(forTimeInterval: 2)
        shoot("month-pulled")
        print("TRACE 往下拉 \((part(app, "debug.pageSwipe").value as? String ?? "").suffix(600))")
        XCTAssertEqual(month.label, "2026年11月", "往下拉到上个月｜\((part(app, "debug.pageSwipe").value as? String).map { String($0.suffix(700)) } ?? "没有记录")")
        atRest(6, "往下拉到上个月")
        // 正常拖完自己就停在整月，用不着再补一次。
        XCTAssertFalse((part(app, "debug.pageSwipe").value as? String ?? "").contains("align"), "拖完又补滚了一次")
        let up = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: 560))
        up.press(forDuration: 0.05, thenDragTo: up.withOffset(CGVector(dx: 0, dy: -300)), withVelocity: .default, thenHoldForDuration: 0.6)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(month.label, "2026年12月", "往上推回来")
        atRest(1, "往上推回来")
        for (name, column) in [("2026.12", 1), ("2026.3", 6), ("2026.11", 6)] {
            part(app, "archive.year").tap()
            let cell = part(app, "archive.year.month.\(name)")
            XCTAssertTrue(cell.waitForExistence(timeout: 10), name)
            Thread.sleep(forTimeInterval: 1.5)
            shoot("year-\(name)")
            cell.tap()
            Thread.sleep(forTimeInterval: 1.5)
            shoot("month-\(name)")
            print("TRACE 点 \(name) \((part(app, "debug.pageSwipe").value as? String ?? "").suffix(300))")
            XCTAssertEqual(month.label, name.replacingOccurrences(of: ".", with: "年") + "月")
            atRest(column, name)
        }
        part(app, "archive.year").tap()
        Thread.sleep(forTimeInterval: 1.5)
        part(app, "archive.year.back").tap()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(month.label, "2026年11月", "点返回，回到原来的月")
        assertNoMiss(app)
    }

    /// 年历、月历互相放大缩小走到一半时，两边的「5」要叠在一起：过圆心那一竖条里，橙色只有一个圆那么高。
    func testZoomLinesUpHalfway() throws {
        for screen in ["history", "archive-year"] {
            let app = open(["-LTScreen", screen, "-LTRich", "YES", "-LTArchiveZoom", "0.5"])
            let start = part(app, screen == "history" ? "archive.year" : "archive.year.month.2026.12")
            XCTAssertTrue(start.waitForExistence(timeout: 30), screen)
            Thread.sleep(forTimeInterval: 3)
            if screen == "history" { assertOnDecember(app) }
            start.tap()
            Thread.sleep(forTimeInterval: 2)
            shoot("zoom-half-\(screen)")
            let picture = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage), wide = app.frame.width
            let scale = CGFloat(picture.width) / wide, u = wide / 532
            // 迷你十二月在 360，月历星期六那一格的中心在 418；放大 76/21 倍，走到一半。
            let still = 360 * (76.0 / 21) / (76.0 / 21 - 1), x = (still + (418 - still) * pow(76.0 / 21, -0.5)) * u
            let strip = try XCTUnwrap(picture.cropping(to: CGRect(x: (x * scale).rounded(), y: 0, width: 1, height: CGFloat(picture.height))))
            let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: picture.height, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(strip, in: CGRect(x: 0, y: 0, width: 1, height: CGFloat(picture.height)))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            let orange = (0..<picture.height).filter { Int(bytes[$0 * 4]) - Int(bytes[$0 * 4 + 2]) > 40 }
            let top = try XCTUnwrap(orange.first, "\(screen)：没找到橙色的圆"), bottom = try XCTUnwrap(orange.last)
            let tall = CGFloat(bottom - top + 1) / scale
            XCTAssertGreaterThan(tall, 10, screen)
            XCTAssertLessThan(tall, 40, "\(screen)：两个圆没叠上，橙色从 \(top) 到 \(bottom)")
            app.terminate()
        }
    }

    private func slide(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat, by move: CGVector, _ speed: XCUIGestureVelocity = .default) {
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(move), withVelocity: speed, thenHoldForDuration: 0)
    }

    /// 年历里从右边那一列起手左右滑换年，底下的月历不跟着翻：点返回还是原来的月。
    func testYearSwipesLeaveTheMonthAlone() {
        let app = open(["-LTScreen", "history", "-LTRich", "YES"])
        let month = part(app, "archive.month")
        XCTAssertTrue(month.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(month.label, "2026年12月")
        part(app, "archive.year").tap()
        let title = part(app, "archive.year.title.2026")
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        let rest = title.frame.minY
        for year in [2026, 2027] {
            let cell = part(app, "archive.year.month.\(year).12")
            XCTAssertTrue(cell.waitForExistence(timeout: 10), "\(year)")
            Thread.sleep(forTimeInterval: 1.5)
            slide(app, cell.frame.maxX - 4, cell.frame.midY, by: CGVector(dx: -90, dy: 0))
            Thread.sleep(forTimeInterval: 1.5)
            let next = part(app, "archive.year.title.\(year + 1)")
            XCTAssertTrue(next.exists, "滑到 \(year + 1) 年")
            XCTAssertEqual(next.frame.minY, rest, accuracy: 1.5, "没停在 \(year + 1) 年")
        }
        part(app, "archive.year.back").tap()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(month.label, "2026年12月", "点返回，还是原来的月")
        assertNoMiss(app)
    }

    /// 在下面的记录上横着滑：上面不翻月，也不打开记录。
    func testSwipingRecordsKeepsTheMonth() {
        let app = open(["-LTScreen", "history", "-LTRich", "YES"])
        let month = part(app, "archive.month")
        XCTAssertTrue(month.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 3)
        // 十二月五行，日期格到最后一行为止；记录在它下面。
        let y = part(app, "archive.date.31").frame.maxY + 90
        XCTAssertLessThan(y, app.frame.height - 60)
        for move in [CGFloat(-140), 140] {
            slide(app, 200, y, by: CGVector(dx: move, dy: 0))
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(month.exists, "没有打开记录")
            XCTAssertEqual(month.label, "2026年12月", "滑 \(move)")
        }
        // 日期格上照旧换月。
        slide(app, 300, 300, by: CGVector(dx: -140, dy: 0))
        Thread.sleep(forTimeInterval: 1.5)
        let trace = part(app, "debug.pageSwipe").value as? String ?? ""
        print("TRACE 左滑一次 \(trace.suffix(600))")
        XCTAssertEqual(month.label, "2027年1月", "\(trace.suffix(500))")
        assertNoMiss(app)
    }

    /// 换月的路上接着上下滚：停下来时，标题那个月的日期格就在眼前。
    func testScrollingRightAfterATurnKeepsTitleAndDays() {
        let app = open(["-LTScreen", "history", "-LTRich", "YES"])
        let month = part(app, "archive.month")
        XCTAssertTrue(month.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 3)
        assertOnDecember(app)
        let line = part(app, "archive.date.1").frame.midY
        for (turn, move) in [CGFloat(260), -260, 120].enumerated() {
            slide(app, 300, 300, by: CGVector(dx: -140, dy: 0), .fast)
            slide(app, 200, 330, by: CGVector(dx: 0, dy: move), .fast)
            Thread.sleep(forTimeInterval: 2.5)
            let trace = part(app, "debug.pageSwipe").value as? String ?? ""
            if turn == 0 { XCTAssertTrue(trace.contains("month 2027-1"), "左滑没翻到 1 月｜\(trace)") }
            let day = part(app, "archive.date.1")
            XCTAssertTrue(day.exists, "\(month.label)")
            XCTAssertEqual(day.frame.midY, line, accuracy: 1.5, "\(month.label)：1 号不在第一行｜\(trace)")
        }
    }

    /// 甩着滚：停在哪个月不限，停下来一定是整月，标题和格子是同一个月。
    func testFlingingMonthsStopsOnTheTitlesMonth() throws {
        let app = open(["-LTScreen", "history", "-LTRich", "YES"])
        let month = part(app, "archive.month")
        XCTAssertTrue(month.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 3)
        assertOnDecember(app)
        let line = part(app, "archive.date.1").frame.midY, cell = app.frame.width / 7
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        var seen: Set<String> = [month.label]
        for (turn, move) in [CGFloat(160), 260, -120, -260, -260, 200].enumerated() {
            slide(app, 200, move > 0 ? 290 : 470, by: CGVector(dx: 0, dy: move), .fast)
            Thread.sleep(forTimeInterval: 3)
            let title = month.label, trace = (part(app, "debug.pageSwipe").value as? String ?? "").suffix(500)
            seen.insert(title)
            let number = title.split { !$0.isNumber }.compactMap { Int($0) }
            XCTAssertEqual(number.count, 2, title)
            guard number.count == 2, let start = calendar.date(from: DateComponents(year: number[0], month: number[1], day: 1)) else { continue }
            let column = (calendar.component(.weekday, from: start) - 2 + 7) % 7, day = part(app, "archive.date.1")
            print("TRACE 甩 \(turn)：\(title) \(trace)")
            XCTAssertEqual(day.frame.midY, line, accuracy: 1.5, "第 \(turn) 下，\(title)：没停在整月｜\(trace)")
            XCTAssertEqual(day.frame.midX, (CGFloat(column) + 0.5) * cell, accuracy: 4, "第 \(turn) 下，\(title)：格子不是这个月的｜\(trace)")
        }
        XCTAssertGreaterThan(seen.count, 2, "甩了几下都没换过月，这次没查到东西")
        assertNoMiss(app)
    }

    /// 旁白只读得到眼前这个月的日期：不多、不重复，换了月也一样，而且点得到。
    func testOnlyTheShownMonthIsReadable() {
        let app = open(["-LTScreen", "history", "-LTRich", "YES"])
        let month = part(app, "archive.month")
        XCTAssertTrue(month.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 3)
        assertOnDecember(app)
        func check(_ name: String, _ count: Int, _ prefix: String) {
            XCTAssertEqual(month.label, name)
            let days = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'archive.date.'"))
            XCTAssertEqual(days.count, count, "\(name)：读得到的日期个数")
            XCTAssertEqual(days.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).count, count, "\(name)：混进了别的月")
            let ninth = app.buttons["archive.date.9"]
            XCTAssertTrue(ninth.isHittable, "\(name)：9 日点不到")
        }
        check("2026年12月", 31, "12月")
        slide(app, 300, 300, by: CGVector(dx: 140, dy: 0))
        Thread.sleep(forTimeInterval: 2)
        check("2026年11月", 30, "11月")
        slide(app, 300, 300, by: CGVector(dx: -140, dy: 0))
        Thread.sleep(forTimeInterval: 2)
        check("2026年12月", 31, "12月")
        app.buttons["archive.date.9"].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.buttons["archive.date.9"].isSelected, "点了 9 日要选中")
        assertNoMiss(app)
    }

    /// 一直开着过了年底：标题、日期格、记录一起换到 1 月。
    func testStayingOpenPastNewYear() {
        let app = open(["-LTScreen", "history", "-LTRich", "YES", "-LTNewYear", "15"])
        let month = part(app, "archive.month")
        XCTAssertTrue(month.waitForExistence(timeout: 30))
        for _ in 0..<60 where month.label != "2027年1月" { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertEqual(month.label, "2027年1月")
        Thread.sleep(forTimeInterval: 1.5)
        let day = part(app, "archive.date.1")
        XCTAssertTrue(day.isSelected, "选中新的今天")
        // 星期行以下就是第一行：1 号的格子紧跟在标题下面，不是留在下一屏。
        XCTAssertGreaterThan(day.frame.minY, month.frame.maxY)
        XCTAssertLessThan(day.frame.minY, month.frame.maxY + 70, "日期格还停在 12 月")
        XCTAssertEqual(day.frame.midX, 4.5 * app.frame.width / 7, accuracy: 4, "2027 年 1 月 1 日是星期五")
        shoot("month-new-year")
        assertNoMiss(app)
    }

    /// 在单日页里从 12 月 1 日翻到 11 月 30 日再返回：月历停在 11 月，不弹回 12 月。
    func testComingBackFromAnotherMonthsDay() {
        let app = open(["-LTScreen", "history", "-LTRich", "YES"])
        let month = part(app, "archive.month"), first = part(app, "archive.date.1")
        XCTAssertTrue(month.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 3)
        assertOnDecember(app)
        let line = first.frame.midY
        first.tap()
        Thread.sleep(forTimeInterval: 0.8)
        first.tap()
        let pages = part(app, "archive.day.pages")
        XCTAssertTrue(pages.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        pages.swipeRight()
        XCTAssertTrue(app.staticTexts["星期一 2026年11月30日"].waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 1.5)
        part(app, "archive.day.back").tap()
        XCTAssertTrue(month.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(month.label, "2026年11月")
        XCTAssertTrue(part(app, "archive.date.30").isSelected, "选中最后看的那天")
        XCTAssertEqual(first.frame.midY, line, accuracy: 1.5, "格子没停在 11 月")
        XCTAssertEqual(first.frame.midX, 6.5 * app.frame.width / 7, accuracy: 4, "2026 年 11 月 1 日是星期日")
        shoot("month-back-from-day")
        assertNoMiss(app)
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

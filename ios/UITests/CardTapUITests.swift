import XCTest

/// 语言卡、状态胶囊的点按（2026-12-29）。
final class CardTapUITests: XCTestCase {
    private func open(_ extra: [String]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTCards", "5", "-LTStartMode", "face_to_face", "-LTPanelIdle", "120", "-LTKeyIdle", "60", "-LTCapsuleRest", "600",
                               "-LTSpeechLanguages", "all", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        return app
    }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func waitFor(_ message: String, timeout: TimeInterval = 20, _ isTrue: @escaping () -> Bool) {
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in isTrue() }, object: nil)
        // 到点再看最后一眼：读到一半的那次会作废。
        XCTAssertTrue(XCTWaiter().wait(for: [expected], timeout: timeout) == .completed || isTrue(), message)
    }

    /// 第二张露出来的那一截。读屏给它的框是占位的，从第一张的右边量。
    private func second(_ app: XCUIApplication, _ first: CGRect, _ dx: CGFloat = 34) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: first.maxX + dx, dy: first.midY))
    }

    /// 小键开着时卡是淡的，主角是小键：第一下只收小键，卡亮回来以后再点才换。
    func testKeysCloseFirst() {
        let app = open([])
        let first = any(app, "capsule.zh-en"), target = any(app, "f2f.targetCode"), menu = app.buttons["f2f.key.menu"]
        XCTAssertTrue(first.waitForExistence(timeout: 30))
        waitFor("卡停稳") { first.isHittable }
        let card = second(app, first.frame), before = target.label
        app.buttons["f2f.more"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        card.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5), "先收小键")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(target.label, before)
        card.tap()
        waitFor("再点才换") { target.label != before }
    }

    /// 卡往回飞，停在离原位还差 5% 的地方：点得到。还差一半：点不到。
    func testCardsCanBeTappedJustBeforeTheyLand() {
        var app = open([])
        XCTAssertTrue(any(app, "capsule.zh-en").waitForExistence(timeout: 30))
        waitFor("卡停稳") { self.any(app, "capsule.zh-en").isHittable }
        let frame = any(app, "capsule.zh-en").frame
        app.terminate()
        for (halt, counts) in [("0.05", true), ("0.5", false)] {
            app = open(["-LTCardHalt", halt])
            let target = any(app, "f2f.targetCode")
            XCTAssertTrue(target.waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 6)
            let before = target.label
            XCTAssertFalse(any(app, "capsule.zh-en").exists, "还没停稳，读不到")
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            picture.name = "card-halt-\(halt)"
            picture.lifetime = .keepAlways
            add(picture)
            second(app, frame, 20).tap()
            if counts {
                waitFor("快到位了就点得到") { target.label != before }
            } else {
                Thread.sleep(forTimeInterval: 2)
                XCTAssertEqual(target.label, before, "还远着，点不到")
            }
            app.terminate()
        }
    }

    /// 收起转盘马上点卡，连着几次：最后换成了点的那张，卡都在原位，没有两张一起亮。
    func testTappingRightAfterTheDialCloses() {
        let app = open([])
        let first = any(app, "capsule.zh-en"), target = any(app, "f2f.targetCode"), dial = any(app, "dial.selectedLanguage")
        XCTAssertTrue(first.waitForExistence(timeout: 30))
        waitFor("卡停稳") { first.isHittable }
        let frame = first.frame, away = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)), card = second(app, frame)
        for _ in 0..<3 {
            target.tap()
            XCTAssertTrue(dial.waitForExistence(timeout: 6))
            Thread.sleep(forTimeInterval: 1)
            away.tap()
            card.tap()
            waitFor("卡都回来了") { !dial.exists && first.exists }
            Thread.sleep(forTimeInterval: 1.5)
            let lit = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'capsule.zh-'")).allElementsBoundByIndex.filter(\.isSelected)
            XCTAssertEqual(lit.count, 1, "只有一张亮着")
        }
    }

    /// 「自定义」里的卡叠。
    private func openDeck(_ extra: [String]) -> (app: XCUIApplication, cards: XCUIElementQuery) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "custom", "-LTCards", "7", "-LTDeckLog", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'custom.card.'"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 30))
        waitFor("能点") { cards.firstMatch.isHittable }
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(cards.count, 7)
        return (app, cards)
    }

    private func deck(_ app: XCUIApplication) -> String { any(app, "debug.deck").value as? String ?? "没有" }

    /// 快甩一张卡，手指刚按下 App 就卡住 0.5 秒：照样是甩掉，不能当成按住（52775633971：甩完卡片一动不动）。
    func testFastSwipeDeletesWhileThePhoneIsBusy() {
        let (app, cards) = openDeck(["-LTDeckStall", "0.5"])
        for turn in 1...5 {
            let at = cards.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3))
            at.press(forDuration: 0.01, thenDragTo: at.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 2500, thenHoldForDuration: 0)
            let end = Date().addingTimeInterval(20)
            while cards.count != 7 - turn, Date() < end { Thread.sleep(forTimeInterval: 0.3) }
            XCTAssertEqual(cards.count, 7 - turn, "第 \(turn) 次甩掉：\(deck(app))")
            Thread.sleep(forTimeInterval: 1)
        }
        print("DECK 卡住时快甩 \(deck(app))")
    }

    /// 真的按住了再往左拖：是拿起来，不是左滑，拖多远都不删。App 卡不卡都一样。
    func testHoldingThenDraggingSidewaysKeepsTheCard() {
        for stall in ["0", "0.5"] {
            let (app, cards) = openDeck(["-LTDeckStall", stall])
            let at = cards.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3)), home = cards.element(boundBy: 0).frame
            for turn in 1...2 {
                at.press(forDuration: 1.2, thenDragTo: at.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 1200, thenHoldForDuration: 0.1)
                Thread.sleep(forTimeInterval: 2)
                let text = deck(app)
                XCTAssertEqual(cards.count, 7, "卡 \(stall) 秒，第 \(turn) 次：\(text)")
                XCTAssertTrue(text.contains("拿起") && !text.contains("滑"), "卡 \(stall) 秒，第 \(turn) 次：\(text)")
                XCTAssertEqual(cards.element(boundBy: 0).frame.minX, home.minX, accuracy: 1, "放回原位")
            }
            print("DECK 卡 \(stall) 秒按住再拖 \(deck(app))")
            app.terminate()
        }
    }

    /// 左滑到一半，松手没送到 App，卡片停在半路；过一会儿点别处，那一下接在了滑动后面，看着像一步滑过了删除线。不能删，弹回去。
    /// 同样的距离，没停过、一口气滑过去的，照样删。
    func testATapAfterALostReleaseDoesNotDelete() {
        let (app, cards) = openDeck(["-LTDeckLeap", "-200"])
        let card = cards.element(boundBy: 0), home = card.frame
        let at = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: home.minX + home.width * 0.8, dy: home.minY + home.height * 0.3))
        func swipe(hold: TimeInterval) {
            at.press(forDuration: 0.01, thenDragTo: at.withOffset(CGVector(dx: -80, dy: 0)), withVelocity: 600, thenHoldForDuration: hold)
        }
        swipe(hold: 2)
        Thread.sleep(forTimeInterval: 4)
        let text = deck(app)
        print("DECK 松手没送到 \(text)")
        XCTAssertTrue(text.contains("滑完-2"), "那一下真的接上了：\(text)")
        XCTAssertEqual(cards.count, 7, "接错的那一下不删：\(text)")
        XCTAssertEqual(card.frame.minX, home.minX, accuracy: 1, "弹回原处")
        swipe(hold: 0)
        waitFor("一口气滑过线照样删") { cards.count == 6 }
        print("DECK 一口气滑过线 \(deck(app))")
    }

    /// 垃圾桶露着、App 卡住：在它上面短短划一下、按久了才松，都不是点，不能删。真的点一下才删。
    func testOnlyARealTapOnTheBinDeletes() {
        let (app, cards) = openDeck(["-LTHoldStall", "1.5"])
        let card = cards.element(boundBy: 0), home = card.frame
        let bin = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: home.maxX - 22, dy: home.midY))
        func show() {
            Thread.sleep(forTimeInterval: 2)
            if abs(card.frame.minX - (home.minX - 64)) >= 1 {
                let at = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: home.maxX - 72, dy: home.minY + home.height * 0.3))
                at.press(forDuration: 0.01, thenDragTo: at.withOffset(CGVector(dx: -150, dy: 0)), withVelocity: 2500, thenHoldForDuration: 0)
            }
            waitFor("露出垃圾桶") { abs(card.frame.minX - (home.minX - 64)) < 1 }
        }
        show()
        bin.press(forDuration: 0, thenDragTo: bin.withOffset(CGVector(dx: 0, dy: -30)), withVelocity: 1_500, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(cards.count, 7, "划一下不删：\(deck(app))")
        show()
        bin.press(forDuration: 1)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(cards.count, 7, "按久了不删：\(deck(app))")
        show()
        bin.tap()
        waitFor("真的点一下就删") { cards.count == 6 }
        print("DECK 垃圾桶 \(deck(app))")
    }

    /// App 卡住时划胶囊那一行，整个滑动只在松手里才有：是划，不是点，语言不能换。同一处、同样卡着，真的点一下照样换。
    func testALateSwipeOnTheCardsIsNotATap() {
        for swipes in [false, true] {
            let app = open(["-LTHoldStall", "1.5", "-LTLateMoves", "YES"])
            let first = any(app, "capsule.zh-en"), target = any(app, "f2f.targetCode")
            XCTAssertTrue(first.waitForExistence(timeout: 30))
            waitFor("卡停稳") { first.isHittable }
            let at = second(app, first.frame), before = target.label
            if swipes {
                at.press(forDuration: 0, thenDragTo: at.withOffset(CGVector(dx: -40, dy: 0)), withVelocity: 1_500, thenHoldForDuration: 0)
                Thread.sleep(forTimeInterval: 4)
                XCTAssertEqual(target.label, before, "划一下，语言不能换")
            } else {
                at.tap()
                waitFor("真的点一下就换") { target.label != before }
            }
            app.terminate()
        }
    }

    /// 胶囊收成圆，按下后 App 卡 0.6 秒才处理到松手：点一下照样展开。
    func testNoticeCircleOpensWhenThePhoneIsBusy() {
        let app = open(["-LTUsagePercent", "85", "-LTNoticeIdle", "4", "-LTNoticeStall", "0.6", "-LTNoticeLog", "YES"])
        defer { print("NOTICE 触摸 \(any(app, "debug.notice").value as? String ?? "没有")") }
        let text = any(app, "capsule.notice.text"), circle = any(app, "capsule.notice.circle")
        XCTAssertTrue(text.waitForExistence(timeout: 30))
        for turn in 1...3 {
            XCTAssertTrue(circle.waitForExistence(timeout: 20), "第 \(turn) 次收成圆")
            Thread.sleep(forTimeInterval: 1.5)
            circle.tap()
            let isOpen = text.waitForExistence(timeout: 3.5)
            XCTAssertTrue(isOpen, "第 \(turn) 次点开。触摸记录：\(isOpen ? "" : any(app, "debug.notice").value as? String ?? "没有")")
        }
    }
}

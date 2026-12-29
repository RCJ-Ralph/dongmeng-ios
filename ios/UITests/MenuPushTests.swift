import XCTest

/// 面对面、有翻译卡时开菜单：那一行跟着「×」往左退，一路都不碰到它（画板「菜单键 · 推着走」）。
final class MenuPushTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private func open(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTStartMode", "face_to_face", "-LTCards", "4", "-LTPanelIdle", "120", "-LTKeyIdle", "60", "-LTCapsuleRest", "600",
                               "-LTSpeechLanguages", "all", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["f2f.more"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 3)
    }

    private var cards: XCUIElementQuery { app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'capsule.' AND identifier != 'capsule.save'")) }

    private func openMenu() {
        app.buttons["f2f.more"].tap()
        XCTAssertTrue(app.buttons["f2f.key.menu"].waitForExistence(timeout: 5))
        app.buttons["f2f.key.menu"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["menu.close"].waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// 「×」四周一圈（离边 2–5）有没有比页面亮的东西：有就是压着翻译卡。圈的上下两头不会有卡，拿来当页面的底色。
    private func touching(_ name: String) throws -> Int {
        let shot = XCUIScreen.main.screenshot()
        let picture = XCTAttachment(screenshot: shot)
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
        let image = try XCTUnwrap(shot.image.cgImage), key = app.buttons["f2f.more"].frame, screen = app.windows.firstMatch.frame
        let width = image.width, height = image.height, scale = CGFloat(width) / screen.width, radius: CGFloat = 22
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        func light(_ angle: Double, _ away: CGFloat) -> Int {
            let x = Int((key.midX + (radius + away) * CGFloat(cos(angle))) * scale), y = Int((key.midY + (radius + away) * CGFloat(sin(angle))) * scale)
            guard x >= 0, x < width, y >= 0, y < height else { return 0 }
            let at = (y * width + x) * 4
            return max(Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]))
        }
        let degrees = Double.pi / 180
        let page = [80.0, 90, 100, 260, 270, 280].map { light($0 * degrees, 5) }.sorted()[3]
        var count = 0
        for side in [0.0, 180] {
            for angle in stride(from: -40.0, through: 40, by: 2) {
                for away in [2.0, 3, 4, 5] where light((side + angle) * degrees, CGFloat(away)) > page + 4 { count += 1 }
            }
        }
        print("PUSH \(name)：键 \(key)，底色 \(page)，碰到 \(count)")
        return count
    }

    /// 开到两成、一半、八成停住：都不碰。
    func testCardsStayClearOfTheKeyOnTheWay() throws {
        for part in ["0.2", "0.5", "0.8"] {
            open(["-LTMenuHalt", part])
            openMenu()
            XCTAssertEqual(try touching("push-\(part)"), 0, "开到 \(part)")
            app.terminate()
        }
    }

    /// 停稳了也不碰，那一行读不到；从半路往回拖、从头关上，都回到原位、点得到。
    func testCardsComeBackWhenTheMenuCloses() throws {
        for part in ["0", "0.5"] {
            open(["-LTMenuHalt", part])
            let before = cards.allElementsBoundByIndex.map { $0.identifier + " \($0.frame.integral)" }
            XCTAssertGreaterThanOrEqual(before.count, 2)
            openMenu()
            XCTAssertEqual(try touching("open-\(part)"), 0, "开到 \(part)，0 是停稳")
            if part == "0" {
                let key = app.buttons["f2f.more"].frame
                for card in cards.allElementsBoundByIndex { XCTAssertFalse(card.frame.intersects(key), "停稳时 \(card.identifier) 和「×」叠着") }
                XCTAssertEqual(cards.count, 0, "停稳时读不到翻译卡")
            }
            if part == "0" {
                app.buttons["f2f.more"].tap()
            } else {
                // 停在半路：手指按住页面往回拖。
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.4))
                from.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.4)), withVelocity: .default, thenHoldForDuration: 0.3)
            }
            XCTAssertTrue(app.descendants(matching: .any)["menu.close"].waitForNonExistence(timeout: 8))
            Thread.sleep(forTimeInterval: 1.5)
            let after = cards.allElementsBoundByIndex.map { $0.identifier + " \($0.frame.integral)" }
            print("PUSH 关上后 \(after)")
            XCTAssertEqual(before, after, "回到原位")
            // 第二张只露出一截，系统给的框是占位的左边角：照手指的点法，点第一张右边露出来的那一截。
            let first = try XCTUnwrap(cards.allElementsBoundByIndex.first { $0.isSelected }), name = first.identifier
            first.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: 30, dy: 0)).tap()
            Thread.sleep(forTimeInterval: 1.5)
            let picked = cards.allElementsBoundByIndex.filter { $0.isSelected }.map(\.identifier)
            print("PUSH 点了右边那张，选中 \(picked)")
            XCTAssertEqual(picked.count, 1)
            XCTAssertNotEqual(picked.first, name, "关上后点得到右边那张")
            app.terminate()
        }
    }
}

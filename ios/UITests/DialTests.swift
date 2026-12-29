import XCTest

/// 转盘：拖完停在正中那个，不跳到手指底下那个；两边的代码不挪位；中英文界面都一样。
final class DialTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private func open(_ screen: String = "main-dial", language: String = "zh-Hans", _ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "zh_CN",
                               "-LTSpeechLanguages", "all"] + extra
        app.launch()
        XCTAssertTrue(part("dial.selectedLanguage").waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1)
    }

    private func part(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var target: String { part("dial.targetCode").value as? String ?? "" }
    private var source: String { part("dial.sourceCode").value as? String ?? "" }

    /// 角度 0° 在正上方，顺时针为正，半径是 393 画板单位。
    private func drag(_ radius: CGFloat, _ from: CGFloat, _ to: CGFloat, hold: TimeInterval = 0) {
        let unit = app.frame.width / 393, origin = app.coordinate(withNormalizedOffset: .zero)
        func point(_ degrees: CGFloat) -> XCUICoordinate {
            let a = degrees * .pi / 180
            return origin.withOffset(CGVector(dx: (196.5 + radius * sin(a)) * unit, dy: (822 - radius * cos(a)) * unit))
        }
        point(from).press(forDuration: 0.1, thenDragTo: point(to), withVelocity: .default, thenHoldForDuration: hold)
        Thread.sleep(forTimeInterval: 1.2)
    }

    /// 从 `from` 拖到 `to`，应该停在 `code`；错的时候一起写出手指底下是哪个。
    private func lands(_ name: String, radius: CGFloat, _ from: CGFloat, _ to: CGFloat, hold: TimeInterval = 0, on code: String, letter: String,
                       language: String = "zh-Hans") {
        open(language: language)
        drag(radius, from, to, hold: hold)
        let got = "\(target) \(part("dial.selectedLetter").label) \(part("dial.selectedLanguage").label)"
        print("LAND \(name)：应该 \(code) \(letter)，实际 \(got)，左边 \(source)")
        XCTAssertEqual(target, code, name)
        XCTAssertEqual(part("dial.selectedLetter").label, letter, name)
        XCTAssertEqual(source, "CHN", name)
        app.terminate()
    }

    /// 一格字母 8.5°。中文从 Y（英语）开始往回拖。
    func testLetterRingStopsUnderThePointerInChinese() {
        lands("按着 V 往回 6 格", radius: 200, -25.5, 25.5, on: "THA", letter: "T")
        lands("按着 W 往回 4 格", radius: 200, -17, 17, on: "THA", letter: "T")
        lands("按着 X 往回 2 格", radius: 200, -8.5, 8.5, on: "UKR", letter: "W")
        lands("按着 X 往回 2 格，停一下再松", radius: 200, -8.5, 8.5, hold: 0.8, on: "UKR", letter: "W")
        lands("按着正中的圆片往回 3 格", radius: 200, 0, 25.5, on: "UKR", letter: "W")
    }

    /// 英文从 E（English）开始往后拖。
    func testLetterRingStopsUnderThePointerInEnglish() {
        lands("按着 H 往后 6 格", radius: 200, 25.5, -25.5, on: "KHM", letter: "K", language: "en")
        lands("按着 G 往后 4 格", radius: 200, 17, -17, on: "IDN", letter: "I", language: "en")
        lands("按着 F 往后 2 格", radius: 200, 8.5, -8.5, on: "DEU", letter: "G", language: "en")
        lands("按着 F 往后 2 格，停一下再松", radius: 200, 8.5, -8.5, hold: 0.8, on: "DEU", letter: "G", language: "en")
    }

    /// 取证：不同距离、停多久，松手时那一天的点按到没到。只记，不判。
    func testWeekProbe() {
        for dx in [CGFloat(0), 6, 14, 20, 26, 36, 60, -26, -60] {
            for hold in [0.0, 0.2, 0.8] {
                app = XCUIApplication()
                app.launchArguments = ["-LTScreen", "archive-day", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
                app.launch()
                guard app.buttons["archive.week.3"].waitForExistence(timeout: 30) else { print("WEEK 没打开"); continue }
                Thread.sleep(forTimeInterval: 1)
                let from = app.buttons["archive.week.3"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: XCUIGestureVelocity(200), thenHoldForDuration: hold)
                Thread.sleep(forTimeInterval: 1.2)
                let shown = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '星期' AND label CONTAINS '年'")).firstMatch.label
                let trace = app.descendants(matching: .any)["debug.pageSwipe"].firstMatch
                print("WEEK 滑\(dx) 停\(hold)：\(shown)｜\(trace.exists ? (trace.value as? String ?? "空") : "没有记录元素")")
                app.terminate()
            }
        }
    }

    /// 存档单日页的日期行：按在某一天上左右滑，停一下再松手，只翻一周，不会当成点了那一天；没滑够就回到原来那天。
    func testHoldingAfterAWeekSwipeDoesNotPickTheDay() {
        for (name, dx, day) in [("往右滑够", CGFloat(60), "星期六 2026年11月28日"), ("往左滑够", -60, "星期六 2026年12月12日"),
                                ("没滑够", 26, "星期六 2026年12月5日")] {
            app = XCUIApplication()
            app.launchArguments = ["-LTScreen", "archive-day", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            XCTAssertTrue(app.buttons["archive.week.3"].waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 1)
            let from = app.buttons["archive.week.3"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: XCUIGestureVelocity(200), thenHoldForDuration: 0.8)
            Thread.sleep(forTimeInterval: 1.2)
            let shown = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '星期' AND label CONTAINS '年'")).firstMatch.label
            print("WEEK \(name)：应该 \(day)，实际 \(shown)")
            XCTAssertEqual(shown, day, name)
            app.terminate()
        }
    }

    /// 松手时主线程正忙，点按晚半秒才送来：还是停在拖到的那格，不会变成点了手指底下的字母、名字。接着真的点一下照样管用。
    func testLateTapAfterADragIsIgnored() {
        func late(_ name: String, _ radius: CGFloat, _ from: CGFloat, _ to: CGFloat, _ code: String, _ letter: String, _ language: String) {
            open(language: language, ["-LTDialStall", "0.6"])
            drag(radius, from, to, hold: 0.8)
            Thread.sleep(forTimeInterval: 1.5)
            print("LAND \(name)：应该 \(code) \(letter)，实际 \(target) \(part("dial.selectedLetter").label)")
            XCTAssertEqual(target, code, name)
            XCTAssertEqual(part("dial.selectedLetter").label, letter, name)
        }
        late("字母环，松手后卡住", 200, 8.5, -8.5, "DEU", "G", "en")
        part("dial.letter.I").tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(part("dial.selectedLetter").label, "I", "拖完再点字母")
        app.terminate()
        late("语言环，松手后卡住", 258, -25, -14, "IDN", "Y", "zh-Hans")
        app.terminate()
    }

    /// 外圈小幅拖：手指底下是隔一个的名字，应该停在相邻那个。
    func testNameRingStopsUnderThePointer() {
        lands("按着中文往后一格", radius: 258, 24, 15, on: "VNM", letter: "Y")
        lands("按着印地语往回一格", radius: 258, -25, -14, on: "IDN", letter: "Y")
        lands("按着印地语往回一格，停一下再松", radius: 258, -25, -14, hold: 0.8, on: "IDN", letter: "Y")
    }

    /// 中文 ↔ 阿拉伯语跨接缝：拖过去、拖回来、点过去，字母都对；换过一排以后字母照样点得到。
    /// 淡出淡入的样子在录像里看，几步的时间打在记录里。
    func testLettersTradeRowsAtTheSeam() {
        open("main-dial", ["-LTLanguage", "ar", "-LTSourceLanguage", "fr"])
        func step(_ name: String, _ code: String?, _ letter: String, _ body: () -> Void) {
            print("SEAM \(name) \(Date().timeIntervalSince1970)")
            body()
            Thread.sleep(forTimeInterval: 1)
            if let code { XCTAssertEqual(target, code, name) }
            XCTAssertEqual(part("dial.selectedLetter").label, letter, name)
        }
        XCTAssertEqual(part("dial.selectedLetter").label, "A")
        step("拖回中文", "CHN", "Z") { drag(258, -6.5, 6.5) }
        step("拖到一半停住再松手", "ARB", "A") { drag(258, 4, -4, hold: 1) }
        step("点中文", "CHN", "Z") { app.buttons["中文"].firstMatch.tap() }
        step("点阿拉伯语", "ARB", "A") { app.buttons["阿拉伯语"].firstMatch.tap() }
        step("点中文，再来一次", "CHN", "Z") { app.buttons["中文"].firstMatch.tap() }
        XCTAssertTrue(part("dial.letter.Y").isHittable, "换过一排，字母还点得到")
        step("点 Y", nil, "Y") { part("dial.letter.Y").tap() }
        app.terminate()
    }

    /// 拖、点、对调、换边、收起再打开：录像里量两边的代码挪没挪，转盘每一帧有没有跳。
    func testSidesStayPutWhileTheDialTurns() {
        for language in ["zh-Hans", "en"] {
            open("main-f2f-dial", language: language)
            func step(_ name: String, _ body: () -> Void) {
                print("STEP \(language) \(name) \(Date().timeIntervalSince1970)")
                body()
                Thread.sleep(forTimeInterval: 1)
            }
            let left = part("dial.sourceCode"), right = part("dial.targetCode")
            let home = (left.frame, right.frame)
            func still(_ name: String) {
                XCTAssertEqual(left.frame.midX, home.0.midX, accuracy: 2, name)
                XCTAssertEqual(left.frame.midY, home.0.midY, accuracy: 2.5, name)
                XCTAssertEqual(right.frame.midX, home.1.midX, accuracy: 2, name)
                XCTAssertEqual(right.frame.midY, home.1.midY, accuracy: 2.5, name)
            }
            step("外圈往回拖") { drag(258, -10, 26) }
            still("外圈往回拖")
            step("外圈往后拖") { drag(258, 26, -20) }
            step("字母往回拖") { drag(200, 0, 30) }
            step("字母往后拖") { drag(200, 0, -30) }
            still("拖完")
            for i in 1...3 { step("对调\(i)") { part("dial.swap").tap() } }
            still("对调三次")
            step("换到左边") { left.tap() }
            step("左边拖外圈") { drag(258, -10, 26) }
            step("换到右边") { right.tap() }
            still("换边")
            step("收起") { right.tap() }
            step("打开") { part("f2f.targetCode").tap() }
            still("收起再打开")
            app.terminate()
        }
    }
}

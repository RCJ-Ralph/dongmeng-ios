import XCTest

/// 性能小窗：平时关着，设置页最下面打开；停在最底边不挡键；复制出去的只有每秒的数（2026-12-30 Jason 定）。
final class PerfPanelUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args + ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// 复制的那份和小窗读的是同一份。只许有这几样，多一个字都不行。
    private func check(_ text: String) {
        let lines = text.components(separatedBy: "\n")
        XCTAssertGreaterThanOrEqual(lines.count, 3, text)
        XCTAssertNotNil(lines[0].range(of: #"^LiveTrans \S+（\S+） \S+ iOS [0-9.]+ 最高 \d+ 帧$"#, options: .regularExpression), lines[0])
        XCTAssertEqual(lines[1], "时间 帧 掉帧 CPU 发热")
        for line in lines.dropFirst(2) {
            XCTAssertNotNil(line.range(of: #"^\d\d:\d\d:\d\d \d+ \d+ \d+% (正常|偏热|很热|过热)( 省电)?$"#, options: .regularExpression), line)
        }
    }

    func testOpensFromSettings() {
        let app = launch(["-LTScreen", "account", "-LTPerf", "YES"])
        XCTAssertTrue(element(app, "settings.logout").waitForExistence(timeout: 30))
        // 在最下面：划到底。
        for _ in 0..<3 { app.swipeUp() }
        let toggle = element(app, "perf.toggle"), strip = element(app, "debug.perf"), copy = element(app, "perf.copy")
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        // 上次没关掉的先关上。
        func flip() {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -39, dy: 0)).tap()
            sleep(1)
        }
        if toggle.value as? String == "1" { flip() }
        XCTAssertFalse(strip.exists, "平时关着")
        XCTAssertFalse(copy.exists)
        flip()
        XCTAssertTrue(strip.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "value CONTAINS '%'"), evaluatedWith: strip)], timeout: 20)
        check(strip.value as? String ?? "")
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        if !copy.isHittable { app.swipeUp() }
        copy.tap()
        flip()
        XCTAssertTrue(strip.waitForNonExistence(timeout: 10), "关上就没了")
    }

    /// 面对面底栏上的键照样点得到，小窗在它们下面。
    func testStaysBelowTheKeys() {
        let app = launch(["-LTScreen", "main-f2f", "-perfPanel", "YES"])
        let strip = element(app, "debug.perf"), key = app.buttons["f2f.more"]
        XCTAssertTrue(strip.waitForExistence(timeout: 30))
        XCTAssertTrue(key.waitForExistence(timeout: 10))
        let mic = element(app, "f2f.mic.near")
        XCTAssertTrue(mic.exists)
        XCTAssertGreaterThanOrEqual(strip.frame.minY, mic.frame.maxY - 1, "压在话筒键上了")
        key.tap()
        XCTAssertTrue(app.buttons["f2f.key.menu"].waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "value CONTAINS '%'"), evaluatedWith: strip)], timeout: 20)
        check(strip.value as? String ?? "")
    }
}

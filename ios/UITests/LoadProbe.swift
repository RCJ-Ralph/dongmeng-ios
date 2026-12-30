import XCTest

/// 只量不判：滑 60 句字幕、念译文泛蓝光时，App 自己用掉多少处理器时间。改前改后各跑几次再比。
final class LoadProbe: XCTestCase {
    private func open(_ screen: String, wait id: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-LTKeyIdle", "120", "-LTPanelIdle", "300", "-LTTalkQuiet", "300",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.staticTexts[id].firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 4)
        return app
    }

    private func scroll(_ screen: String, _ id: String, at y: CGFloat, down first: CGFloat) {
        let app = open(screen, wait: id)
        let spot = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: y))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTCPUMetric(application: app), XCTClockMetric()], options: options) {
            for way in [first, first, -first, -first] {
                spot.press(forDuration: 0.05, thenDragTo: spot.withOffset(CGVector(dx: 0, dy: way)), withVelocity: 900, thenHoldForDuration: 0)
                Thread.sleep(forTimeInterval: 1.2)
            }
        }
    }

    private func rest(_ screen: String, _ id: String) {
        let app = open(screen, wait: id)
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTCPUMetric(application: app)], options: options) { Thread.sleep(forTimeInterval: 10) }
    }

    func testScrollFaceToFace() { scroll("f2f-lines-60", "f2f.near.current", at: 0.62, down: 140) }
    func testScrollSolo() { scroll("solo-lines-60", "solo.current", at: 0.4, down: 200) }
    func testGlow() { rest("f2f-lines-7-duo-voice", "f2f.near.current") }
    /// 同一屏，没有蓝光：蓝光花了多少就是两个相减。
    func testNoGlow() { rest("f2f-lines-7-duo", "f2f.near.current") }
}

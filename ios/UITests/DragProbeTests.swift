import XCTest

/// 取证：和 testLongSentenceStaysWhereTheFingerStopped 一样的头两下，重开 App 跑 12 遍，只打印不判断。
final class DragProbeTests: XCTestCase {
    func testDragTwelveTimes() {
        for round in 1...12 {
            let app = XCUIApplication()
            app.launchArguments = ["-LTScreen", "f2f-lines-7-long", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            app.launch()
            let near = app.staticTexts["f2f.near.current"]
            XCTAssertTrue(near.waitForExistence(timeout: 60))
            Thread.sleep(forTimeInterval: 1.5)
            let page = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.56))
            var moved: [CGFloat] = []
            for dy in [CGFloat(60), -40] {
                let before = near.frame.minY
                page.press(forDuration: 0.05, thenDragTo: page.withOffset(CGVector(dx: 0, dy: dy)),
                           withVelocity: XCUIGestureVelocity(400), thenHoldForDuration: 0.5)
                Thread.sleep(forTimeInterval: 1.5)
                moved.append(near.frame.minY - before)
            }
            print("DRAG 第 \(round) 遍：往下拖 60 走了 \(moved[0])，往上拖 40 走了 \(moved[1])")
        }
    }
}

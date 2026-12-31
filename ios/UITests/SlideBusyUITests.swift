import XCTest

/// App 忙的时候，手指的动作攒在一起才到（53037974075：晚了半秒，对方拖 120 点，字一点没动）。
/// 按下以后让 App 卡 0.6 秒，一整下拖动都落在里面，每一下都重新打开。字要补到手指底下，停住再抬也要认得出来。
final class SlideBusyUITests: XCTestCase {
    private static let latest = "从新到旧第 1 句，共 24 句"

    private func open(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-24", "-LTSlide", "fall", "-LTSlideStall", "0.6", "-LTNoticeIdle", "60",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        XCTAssertTrue(app.staticTexts["f2f.near.current"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    private func value(_ app: XCUIApplication, _ name: String) -> String {
        app.descendants(matching: .any)[name].firstMatch.value as? String ?? ""
    }

    /// 停稳了 App 才交出这一下的记录。
    private func record(_ app: XCUIApplication, _ name: String) -> String {
        let end = Date().addingTimeInterval(20)
        while Date() < end {
            let text = value(app, name)
            if !text.isEmpty { return text }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return ""
    }

    private func drag(_ app: XCUIApplication, from: CGFloat, by dy: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.2)
    }

    /// 对方那半，10 次都要翻。再各开 10 次不补的来对照，只印出来：不补时翻不了几次，才说明这样卡真的能弄出那个毛病。
    func testFarSideTurnsWhenBusy() {
        continueAfterFailure = true
        for extra in [[], ["-LTSlideCatch", "NO"]] as [[String]] {
            let name = extra.isEmpty ? "补" : "不补"
            var still = 0
            for turn in 1...10 {
                let app = open(extra)
                drag(app, from: 0.24, by: 120)
                let text = record(app, "debug.slide.far"), place = value(app, "f2f.far.bar")
                print("SLIDEBUSY 对方 \(name) \(turn)：\(place) \(text.isEmpty ? "没有记录" : text)")
                if place == Self.latest { still += 1 }
                if extra.isEmpty {
                    XCTAssertFalse(text.isEmpty, "第 \(turn) 次要记到")
                    XCTAssertTrue(place.hasPrefix("从新到旧第 "), "第 \(turn) 次读到了停在哪：\(place)")
                    XCTAssertNotEqual(place, Self.latest, "第 \(turn) 次真的翻了")
                    XCTAssertFalse(text.contains("没停住"), "第 \(turn) 次停住再抬手，认得出")
                }
                app.terminate()
            }
            print("SLIDEBUSY 对方 \(name) 一共 10 次：没翻 \(still)")
        }
    }

    /// 我这半，5 次：字翻了、底栏收了，补完以后字一直在手指底下。
    func testNearSideFollowsWhenBusy() {
        continueAfterFailure = true
        for turn in 1...5 {
            let app = open([])
            drag(app, from: 0.76, by: -170)
            let text = record(app, "debug.slide"), place = value(app, "f2f.near.bar")
            print("SLIDEBUSY 我方 \(turn)：\(place)\n\(text)")
            let parts = (text.split(separator: "\n").first ?? "").split(separator: " ").compactMap { Double($0) }
            XCTAssertTrue(place.hasPrefix("从新到旧第 "), "第 \(turn) 次读到了停在哪：\(place)")
            XCTAssertNotEqual(place, Self.latest, "第 \(turn) 次真的翻了")
            if parts.count == 12 {
                XCTAssertLessThanOrEqual(parts[1], 1, "第 \(turn) 次字一直在手指底下")
                XCTAssertEqual(parts[7], 1, accuracy: 0.01, "第 \(turn) 次底栏收好")
                XCTAssertEqual(parts[8], 1, accuracy: 0.01)
            } else {
                XCTFail("第 \(turn) 次没记到：\(text.prefix(80))")
            }
            app.terminate()
        }
    }
}

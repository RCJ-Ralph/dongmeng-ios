import XCTest

/// 面对面「滑一滑就专注」第 1 步的小试验：手指按着字幕时底栏、中线一起动，字还 1:1 跟手吗。
/// App 自己在每次画面排好以后记一笔（debug.slide），不靠截图、不靠测试这边的钟。
final class SlideFocusUITests: XCTestCase {
    /// `worst`：按着的时候字幕和手指最多差多少；`jump`：相邻两次之间一下跳了多少。
    /// `held…`：抬手那一刻；`last…`：抬手 1.2 秒以后。1 是收完、中线到底。
    private struct Trace {
        var count = 0.0, worst = 0.0, jump = 0.0, finger = 0.0, text = 0.0
        var heldSink = 0.0, heldFocus = 0.0, lastSink = 0.0, lastFocus = 0.0
    }

    private func open(_ mode: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-24", "-LTSlide", mode, "-LTNoticeIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.staticTexts["f2f.near.current"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    private func value(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any)["debug.slide"].firstMatch.value as? String ?? ""
    }

    /// 在 `from`（屏高的几分之几）按下，拖 `dy`，停 `hold` 秒再抬手。
    private func drag(_ app: XCUIApplication, from: CGFloat, by dy: CGFloat, speed: CGFloat, hold: TimeInterval, _ name: String) -> Trace {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: from))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)),
                    withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: hold)
        Thread.sleep(forTimeInterval: 2)
        let text = value(app)
        print("SLIDE \(name)：\(text)")
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "slide-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
        let parts = (text.split(separator: "\n").first ?? "").split(separator: " ").compactMap { Double($0) }
        guard parts.count == 9 else {
            XCTFail("\(name)：App 没记到这一下拖动：\(text.prefix(80))")
            return Trace()
        }
        return Trace(count: parts[0], worst: parts[1], jump: parts[2], finger: parts[3], text: parts[4],
                     heldSink: parts[5], heldFocus: parts[6], lastSink: parts[7], lastFocus: parts[8])
    }

    /// 慢慢推上去再停住抬手，然后慢慢拉回来。
    private func pushAndPull(_ mode: String) {
        let app = open(mode)
        let up = drag(app, from: 0.76, by: -170, speed: 160, hold: 0.8, "\(mode)-推")
        XCTAssertGreaterThan(up.count, 20, "按着的时候一直有在记")
        XCTAssertLessThan(up.finger, -130, "真的推了")
        XCTAssertLessThanOrEqual(up.worst, 1, "字一直在手指底下")
        XCTAssertLessThanOrEqual(up.jump, 1, "没有哪一下跳开")
        XCTAssertEqual(up.heldSink, 1, accuracy: 0.01, "推满 110，底栏收完")
        XCTAssertEqual(up.heldFocus, mode == "fall" ? 1 : 0, accuracy: 0.02, "中线：照画板的按着就走，退路的等松手")
        XCTAssertEqual(up.lastSink, 1, accuracy: 0.01)
        XCTAssertEqual(up.lastFocus, 1, accuracy: 0.01, "松手以后收着")

        // 只往回拉一百来点，不拉到头，免得碰到回弹。
        let down = drag(app, from: 0.56, by: 130, speed: 160, hold: 0.8, "\(mode)-拉")
        XCTAssertGreaterThan(down.finger, 90, "真的拉了")
        XCTAssertLessThanOrEqual(down.worst, 1, "字一直在手指底下")
        XCTAssertLessThanOrEqual(down.jump, 1, "没有哪一下跳开")
        XCTAssertLessThan(down.heldSink, 0.5, "底栏跟着回来")
        XCTAssertEqual(down.lastSink, 0, accuracy: 0.01)
        XCTAssertEqual(down.lastFocus, 0, accuracy: 0.01, "松手以后底栏在")
    }

    func testTextStaysUnderTheFinger() { pushAndPull("fall") }

    func testTextStaysUnderTheFingerWhenTheLineWaits() { pushAndPull("wait") }

    /// 快快一甩：没推满也收；往回一甩就回来。
    func testFlick() {
        let app = open("fall")
        let up = drag(app, from: 0.72, by: -90, speed: 900, hold: 0, "甩上去")
        XCTAssertLessThanOrEqual(up.worst, 1, "字一直在手指底下")
        XCTAssertEqual(up.lastSink, 1, accuracy: 0.01, "收好")
        XCTAssertEqual(up.lastFocus, 1, accuracy: 0.01)
        let down = drag(app, from: 0.56, by: 90, speed: 900, hold: 0, "甩回来")
        XCTAssertEqual(down.lastSink, 0, accuracy: 0.01, "回来了")
        XCTAssertEqual(down.lastFocus, 0, accuracy: 0.01)
    }

    /// 对方翻他那半，我这边一点都不动。
    func testFarSideDoesNotMoveTheBar() {
        let app = open("fall")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 120)), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.2)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertNotEqual(app.descendants(matching: .any)["f2f.far.bar"].firstMatch.value as? String, "从新到旧第 1 句，共 24 句", "对方真的翻了")
        XCTAssertEqual(value(app), "", "我这半没人碰")
        XCTAssertTrue(app.buttons["f2f.mic.near"].isHittable)
        XCTAssertEqual(app.descendants(matching: .any)["f2f.near.bar"].firstMatch.value as? String, "从新到旧第 1 句，共 24 句")
    }
}

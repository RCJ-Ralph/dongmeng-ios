import XCTest

/// 面对面「滑一滑就专注」第 1 步的小试验：手指按着字幕时底栏、中线一起动，字还 1:1 跟手吗。
/// App 自己在每次画面排好以后记一笔（debug.slide），不靠截图、不靠测试这边的钟。
final class SlideFocusUITests: XCTestCase {
    /// `worst`：按着的时候字幕和手指最多差多少；`jump`：相邻两次之间一下跳了多少。
    /// `held…`：抬手那一刻；`last…`：抬手以后全停稳。1 是收完、中线到底。
    /// `turned`：抬手以后整块字来回走了多少；`lineTurned`：停下来看的那一句来回走了多少，-1 是没量到，只在轻甩的两条里判；`pace`：按着时相邻两帧隔几毫秒。
    /// `slip`：松手后 App 带着字走时，画出来的滚动位置和 App 写进去的最多差多少，-1 是没带过，也只在轻甩的两条里判。别的只印出来，不判。
    private struct Trace {
        var count = 0.0, worst = 0.0, jump = 0.0, finger = 0.0, text = 0.0
        var heldSink = 0.0, heldFocus = 0.0, lastSink = 0.0, lastFocus = 0.0, turned = 0.0, pace = 0.0, lineTurned = 0.0, slip = 0.0
    }

    /// `dots`：每句放一个看不见的小块，量它真的画在哪（`SlideDots`）。
    private func open(_ mode: String, dots: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-24", "-LTSlide", mode, "-LTSlideDots", dots ? "YES" : "NO", "-LTNoticeIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.staticTexts["f2f.near.current"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    private func value(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any)["debug.slide"].firstMatch.value as? String ?? ""
    }

    /// App 抬手 1.5 秒以后才写好对方那半的记录，忙的时候更晚，所以等到有字再读，最多 10 秒。
    /// 和 `old` 一样就是上一下留下的：这一下 App 连手指按下都没收到。
    private func farRecord(_ app: XCUIApplication, after old: String) -> String {
        let element = app.descendants(matching: .any)["debug.slide.far"].firstMatch
        let end = Date().addingTimeInterval(10)
        var text = ""
        while Date() < end {
            text = element.value as? String ?? ""
            if !text.isEmpty, text != old { return text }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return ""
    }

    /// 在 `from`（屏高的几分之几）按下，拖 `dy`，停 `hold` 秒再抬手。
    private func drag(_ app: XCUIApplication, from: CGFloat, by dy: CGFloat, speed: CGFloat, hold: TimeInterval, _ name: String) -> Trace {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: from))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)),
                    withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: hold)
        // 停稳了 App 才交出记录，按下时先清空，所以读到的一定是这一下的。
        let end = Date().addingTimeInterval(20)
        var text = value(app)
        while text.isEmpty, Date() < end {
            Thread.sleep(forTimeInterval: 0.3)
            text = value(app)
        }
        print("SLIDE \(name)：\(text)")
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "slide-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
        let parts = (text.split(separator: "\n").first ?? "").split(separator: " ").compactMap { Double($0) }
        guard parts.count == 13 else {
            XCTFail("\(name)：App 没记到这一下拖动：\(text.prefix(80))")
            return Trace()
        }
        return Trace(count: parts[0], worst: parts[1], jump: parts[2], finger: parts[3], text: parts[4],
                     heldSink: parts[5], heldFocus: parts[6], lastSink: parts[7], lastFocus: parts[8], turned: parts[9], pace: parts[10], lineTurned: parts[11], slip: parts[12])
    }

    /// 慢慢推上去再停住抬手，然后慢慢拉回来。
    /// 租来的机器一秒只画几帧（52966111188：0.7 秒的一推只记到 4 到 6 次），所以推得慢、停得久，让每一下都有二十帧以上可看。
    /// 每秒 40 点还是不够：52975335637 里什么都不带的对照，手指动着时也平均 456 毫秒才一帧，4 秒多只有 10 帧。
    /// 所以数帧数的那一下改成每秒 8 点，二十帧的线不动；每秒 40 点的照样推一遍，一帧跨得大，字也不许离开手指。
    private func pushAndPull(_ mode: String) {
        let app = open(mode)
        let up = drag(app, from: 0.76, by: -170, speed: 8, hold: 4, "\(mode)-推")
        XCTAssertGreaterThan(up.count, 20, "按着的时候一直有在记")
        XCTAssertLessThan(up.finger, -130, "真的推了")
        XCTAssertLessThanOrEqual(up.worst, 1, "字一直在手指底下")
        XCTAssertLessThanOrEqual(up.jump, 1, "没有哪一下跳开")
        XCTAssertEqual(up.heldSink, 1, accuracy: 0.01, "推满 110，底栏收完")
        XCTAssertEqual(up.heldFocus, mode == "fall" ? 1 : 0, accuracy: 0.02, "中线：照画板的按着就走，退路的等松手")
        XCTAssertEqual(up.lastSink, 1, accuracy: 0.01)
        XCTAssertEqual(up.lastFocus, 1, accuracy: 0.01, "松手以后收着")

        // 只往回拉一百来点，不拉到头，免得碰到回弹。
        let down = drag(app, from: 0.56, by: 130, speed: 8, hold: 4, "\(mode)-拉")
        XCTAssertGreaterThan(down.finger, 90, "真的拉了")
        XCTAssertLessThanOrEqual(down.worst, 1, "字一直在手指底下")
        XCTAssertLessThanOrEqual(down.jump, 1, "没有哪一下跳开")
        XCTAssertLessThan(down.heldSink, 0.5, "底栏跟着回来")
        XCTAssertEqual(down.lastSink, 0, accuracy: 0.01)
        XCTAssertEqual(down.lastFocus, 0, accuracy: 0.01, "松手以后底栏在")

        // 五倍快再推一遍：帧数少，每一帧跨得大。
        let fast = drag(app, from: 0.76, by: -170, speed: 40, hold: 4, "\(mode)-快推")
        XCTAssertLessThan(fast.finger, -130, "真的推了")
        XCTAssertLessThanOrEqual(fast.worst, 1, "字一直在手指底下")
        XCTAssertLessThanOrEqual(fast.jump, 1, "没有哪一下跳开")
        XCTAssertEqual(fast.heldSink, 1, accuracy: 0.01, "推满 110，底栏收完")
        XCTAssertEqual(fast.heldFocus, mode == "fall" ? 1 : 0, accuracy: 0.02)
        XCTAssertEqual(fast.lastFocus, 1, accuracy: 0.01, "松手以后收着")
    }

    func testTextStaysUnderTheFinger() { pushAndPull("fall") }

    func testTextStaysUnderTheFingerWhenTheLineWaits() { pushAndPull("wait") }

    /// 对照：同一台机器上只滑字幕，底栏、中线都不带。看一秒画几帧、松手以后字怎么停，才分得清是机器慢还是新加的东西重。
    func testPlainScrollForComparison() {
        let app = open("plain")
        let up = drag(app, from: 0.76, by: -170, speed: 8, hold: 4, "对照-推")
        XCTAssertGreaterThan(up.count, 20, "按着的时候一直有在记")
        XCTAssertLessThanOrEqual(up.worst, 1, "字一直在手指底下")
        XCTAssertEqual(up.lastSink, 0, accuracy: 0.01, "底栏不动")
        _ = drag(app, from: 0.56, by: 130, speed: 8, hold: 4, "对照-拉")
        app.terminate()
        _ = drag(open("plain", dots: true), from: 0.72, by: -90, speed: 900, hold: 0, "对照-甩上去")
    }

    /// 快快一甩：没推满也收；往回一甩就回来。
    func testFlick() {
        let app = open("fall", dots: true)
        let up = drag(app, from: 0.72, by: -90, speed: 900, hold: 0, "甩上去")
        XCTAssertLessThanOrEqual(up.worst, 1, "字一直在手指底下")
        XCTAssertEqual(up.lastSink, 1, accuracy: 0.01, "收好")
        XCTAssertEqual(up.lastFocus, 1, accuracy: 0.01)
        let down = drag(app, from: 0.56, by: 90, speed: 900, hold: 0, "甩回来")
        XCTAssertEqual(down.lastSink, 0, accuracy: 0.01, "回来了")
        XCTAssertEqual(down.lastFocus, 0, accuracy: 0.01)
    }

    /// 轻轻一甩，只滑出去一两句：惯性带着字往上，中线带着字往下，合起来只往一边走。
    func testShortFlickGoesOneWay() {
        let app = open("fall", dots: true)
        let up = drag(app, from: 0.72, by: -40, speed: 220, hold: 0, "轻甩上去")
        XCTAssertEqual(up.lastSink, 1, accuracy: 0.01, "收好")
        XCTAssertEqual(up.lastFocus, 1, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(up.lineTurned, 0, "量到了正在看的那句")
        XCTAssertLessThanOrEqual(up.lineTurned, 1, "正在看的那句没有冲过去再退回来")
        XCTAssertLessThanOrEqual(up.slip, 1, "App 带到哪，字就画在哪，没被摆到别处")
        XCTAssertNotEqual(app.descendants(matching: .any)["f2f.near.bar"].firstMatch.value as? String, "从新到旧第 1 句，共 24 句", "真的翻了")
    }

    /// 先推上去几句停好，再往回轻轻一甩：惯性带着字往下，中线带着字往上，合起来也只往一边走。
    func testShortFlickBackGoesOneWay() {
        let app = open("fall", dots: true)
        let up = drag(app, from: 0.76, by: -130, speed: 40, hold: 1, "推上去")
        XCTAssertEqual(up.lastSink, 1, accuracy: 0.01, "收好")
        let back = drag(app, from: 0.6, by: 40, speed: 220, hold: 0, "轻甩回来")
        XCTAssertEqual(back.lastSink, 0, accuracy: 0.01, "底栏回来了")
        XCTAssertEqual(back.lastFocus, 0, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(back.lineTurned, 0, "量到了正在看的那句")
        XCTAssertLessThanOrEqual(back.lineTurned, 1, "正在看的那句没有冲过去再退回来")
        XCTAssertLessThanOrEqual(back.slip, 1, "App 带到哪，字就画在哪，没被摆到别处")
    }

    /// 对方翻他那半，我这边一点都不动。
    func testFarSideDoesNotMoveTheBar() {
        let app = open("fall")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 120)), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.2)
        Thread.sleep(forTimeInterval: 1.5)
        let far = app.descendants(matching: .any)["f2f.far.bar"].firstMatch, place = far.value as? String
        XCTAssertNotEqual(place, "从新到旧第 1 句，共 24 句", "对方真的翻了")
        if place == "从新到旧第 1 句，共 24 句" {
            // 52975335637 没翻动，第一次又翻动了。记下是晚到还是没到；上面已经算没过，这里不改。
            let picture = XCTAttachment(screenshot: app.screenshot())
            (picture.name, picture.lifetime) = ("slide-对方没翻", .keepAlways)
            add(picture)
            Thread.sleep(forTimeInterval: 5)
            print("SLIDEFAR 再等 5 秒：\(far.value as? String ?? "")")
        }
        // 上面判完了才印，翻没翻都印。印完才拖下一下：再按下时 App 会把上一下的记录清掉。
        var record = farRecord(app, after: "")
        print("SLIDEFAR 第一下（每秒 300 点）：\(place ?? "") \(record.isEmpty ? "没有记录" : record)")
        // 再拖两下，只印出来好比：一样快的、慢五倍的。上面那一下没翻照样算没过。
        for speed: CGFloat in [300, 60] {
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 120)), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0.2)
            let next = farRecord(app, after: record)
            let now = far.value as? String ?? ""
            print("SLIDEFAR 再拖一下（每秒 \(Int(speed)) 点）：\(now) \(next.isEmpty ? "没有记录" : next)")
            if !next.isEmpty { record = next }
        }
        XCTAssertEqual(value(app), "", "我这半没人碰")
        XCTAssertTrue(app.buttons["f2f.mic.near"].isHittable)
        XCTAssertEqual(app.descendants(matching: .any)["f2f.near.bar"].firstMatch.value as? String, "从新到旧第 1 句，共 24 句")
    }
}

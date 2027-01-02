import XCTest

/// App 忙的时候，手指的动作攒在一起才到（53037974075：晚了半秒，对方拖 120 点，字一点没动）。
/// 按下以后让 App 卡 0.6 秒，一整下拖动都落在里面，每一下都重新打开。字要补到手指底下，停住再抬也要认得出来。
final class SlideBusyUITests: XCTestCase {
    private static let latest = "从新到旧第 1 句，共 24 句"

    private func open(_ extra: [String], stall: String = "0.6") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-24", "-LTSlide", "fall", "-LTSlideStall", stall, "-LTNoticeIdle", "60",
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

    /// `isEager`：一按下就走，走得快。第一批送到的动作里手指已经过了 10 点，后面的又接着到：
    /// 53048599221、53037974075 里没翻的都是这样，系统把走过的全算成 0。
    private func drag(_ app: XCUIApplication, from: CGFloat, by dy: CGFloat, isEager: Bool = false) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
        start.press(forDuration: isEager ? 0.01 : 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)),
                    withVelocity: XCUIGestureVelocity(isEager ? 900 : 300), thenHoldForDuration: 0.2)
    }

    /// 对方那半，10 次都要翻。再各开 10 次不补的来对照，只印出来：不补时翻不了几次，才说明这样卡真的能弄出那个毛病。
    func testFarSideTurnsWhenBusy() { turnTheFarSide(isEager: false) }

    /// 同上，一按下就快快拖：更容易弄出「全算成 0」。
    func testFarSideTurnsWhenTheFirstBatchRunsAhead() { turnTheFarSide(isEager: true) }

    private func turnTheFarSide(isEager: Bool) {
        continueAfterFailure = true
        for extra in [[], ["-LTSlideCatch", "NO"]] as [[String]] {
            let name = (isEager ? "快拖 " : "") + (extra.isEmpty ? "补" : "不补")
            var still = 0
            for turn in 1...10 {
                let app = open(extra)
                drag(app, from: 0.24, by: 120, isEager: isEager)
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
            if parts.count == 13 {
                XCTAssertLessThanOrEqual(parts[1], 1, "第 \(turn) 次字一直在手指底下")
                XCTAssertEqual(parts[7], 1, accuracy: 0.01, "第 \(turn) 次底栏收好")
                XCTAssertEqual(parts[8], 1, accuracy: 0.01)
            } else {
                XCTFail("第 \(turn) 次没记到：\(text.prefix(80))")
            }
            app.terminate()
        }
    }

    /// 上面那条整下拖动和抬手都落在卡住的那段里，按着时只画得到一帧，量不出贴不贴手指（53048599221）。
    /// 这里只卡 0.3 秒、拖 500 点，卡完手指还在走。从按下那一刻量：系统平时丢掉起步的 10 点，漏了不到 20 点也不补，
    /// 所以最多差 20 点，而且要一直差同样多。不补的 5 次来对照，只印出来。
    /// 停 1.5 秒再抬：53056805302 里只停 0.2 秒，卡完以后第一帧要等 0.45 到 0.74 秒才画出来，手指已经抬了，5 次里 4 次量不够 3 帧。
    func testNearSideFollowsWhenTheFirstBatchRunsAhead() {
        continueAfterFailure = true
        for extra in [[], ["-LTSlideCatch", "NO"]] as [[String]] {
            let name = extra.isEmpty ? "补" : "不补"
            for turn in 1...5 {
                let app = open(extra, stall: "0.3")
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
                start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -500)),
                            withVelocity: XCUIGestureVelocity(700), thenHoldForDuration: 1.5)
                let text = record(app, "debug.slide"), place = value(app, "f2f.near.bar")
                let drift = text.components(separatedBy: "从按下算：").last ?? ""
                print("SLIDEBUSY 我方 快拖 \(name) \(turn)：\(place) 从按下算 \(drift)\n\(text)")
                let parts = drift.split(separator: ",").compactMap { Double($0) }
                if extra.isEmpty {
                    XCTAssertTrue(place.hasPrefix("从新到旧第 "), "第 \(turn) 次读到了停在哪：\(place)")
                    XCTAssertNotEqual(place, Self.latest, "第 \(turn) 次真的翻了")
                    if parts.count == 3 {
                        XCTAssertGreaterThanOrEqual(parts[0], 3, "第 \(turn) 次按着时至少量到 3 帧")
                        XCTAssertLessThanOrEqual(max(abs(parts[1]), abs(parts[2])), 20.5, "第 \(turn) 次字在手指底下")
                        XCTAssertLessThanOrEqual(parts[2] - parts[1], 1, "第 \(turn) 次一直跟着手指")
                    } else {
                        XCTFail("第 \(turn) 次没记到：\(text.prefix(80))")
                    }
                }
                app.terminate()
            }
        }
    }
}

import XCTest

/// 两个没查清的毛病都出在刚打开后的头几下，所以每一下都重新打开 App：
/// 对方那半拖了没翻（52975335637、52997615117，编译过的五次里两次）；快甩回来又跳回两句，停在第 3 句（53008272611，一次）。
/// 同一个 App 里连着甩 40 下一次都没错（53017806444）。没记到的另外数，也算没过。每一下的记录都印出来。
final class SlideFreshUITests: XCTestCase {
    /// 一份最多做 60 分钟：整台机器两小时就被收走，那样前面的记录一条都拿不到。没做到的次数照样算没过。
    private static let limit: TimeInterval = 3600
    private static let latest = "从新到旧第 1 句，共 24 句"

    /// 和 `SlideFocusUITests` 打开的一样。没打开回 nil。
    private func open() -> XCUIApplication? {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-24", "-LTSlide", "fall", "-LTNoticeIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        guard app.staticTexts["f2f.near.current"].waitForExistence(timeout: 20) else { return nil }
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    private func value(_ app: XCUIApplication, _ name: String) -> String {
        app.descendants(matching: .any)[name].firstMatch.value as? String ?? ""
    }

    /// 停稳了 App 才交出这一下的记录。和上一下一样，就是 App 没收到这一下。
    private func record(_ app: XCUIApplication, _ name: String, after old: String = "") -> String {
        let end = Date().addingTimeInterval(20)
        while Date() < end {
            let text = value(app, name)
            if !text.isEmpty, text != old { return text }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return ""
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        (picture.name, picture.lifetime) = (name, .keepAlways)
        add(picture)
    }

    /// 打开，只拖一下对方那半，位置、距离、速度、等多久都和 `testFarSideDoesNotMoveTheBar` 第一下一样。80 次。
    func testFarSideTurnsOnTheFirstDrag() {
        continueAfterFailure = true
        // 手指停了 0.2 秒才抬，App 要认得出「停住了」。53037974075 查清了：系统把停着的那段并进最后一步。改好以后一次都不许认错。
        var still: [String] = [], missed: [String] = [], unsure: [String] = []
        let end = Date().addingTimeInterval(Self.limit)
        for turn in 1...80 {
            guard Date() < end else {
                missed.append("第 \(turn) 次到第 80 次没做到，时间用完了")
                break
            }
            guard let app = open() else {
                missed.append("第 \(turn) 次没打开")
                continue
            }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 120)), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.2)
            Thread.sleep(forTimeInterval: 1.5)
            let place = value(app, "f2f.far.bar")
            // 先判再读记录：等记录要时间，晚到的也算没翻。
            let text = record(app, "debug.slide.far")
            print("SLIDEFRESH 对方 \(turn)：\(place) \(text.isEmpty ? "没有记录" : text)")
            if text.contains("没停住") { unsure.append("\(turn)") }
            if place == Self.latest {
                still.append("第 \(turn) 次")
                keep(app, "fresh-far-\(turn)")
                print("SLIDEFRESH 对方 \(turn) 没翻，现在：\(value(app, "f2f.far.bar"))")
            } else if place.isEmpty || text.isEmpty {
                missed.append("第 \(turn) 次")
            }
            app.terminate()
        }
        print("SLIDEFRESH 对方 一共 80 次：没翻 \(still.count)，没记到 \(missed.count)：\(missed.joined(separator: "、"))；没认出停住 \(unsure.count)：\(unsure.joined(separator: "、"))")
        XCTAssertEqual(still, [], "对方拖一下就翻")
        XCTAssertEqual(unsure, [], "停住再抬手，都认得出")
        XCTAssertEqual(missed, [], "每一下都要记到")
    }

    /// 打开，甩上去，甩回来，位置、距离、速度都和 `testFlick` 一样。停的要是松手时算好的那一句。60 次。
    func testFirstFlicksStopWhereTheyWereGoing() {
        continueAfterFailure = true
        var wrong: [String] = [], missed: [String] = []
        let end = Date().addingTimeInterval(Self.limit)
        for turn in 1...60 {
            guard Date() < end else {
                missed.append("第 \(turn) 次到第 60 次没做到，时间用完了")
                break
            }
            guard let app = open() else {
                missed.append("第 \(turn) 次没打开")
                continue
            }
            var last = ""
            for (name, from, dy) in [("甩上去", 0.72, -90.0), ("甩回来", 0.56, 90.0)] {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: from))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: XCUIGestureVelocity(900), thenHoldForDuration: 0)
                let text = record(app, "debug.slide", after: last)
                if !text.isEmpty { last = text }
                let place = value(app, "f2f.near.bar")
                print("SLIDEFRESH 甩 \(turn) \(name)：\(place)\n\(text)")
                guard let aim = firstAim(text), let stop = sentence(place) else {
                    missed.append("第 \(turn) 次\(name)")
                    continue
                }
                if aim != stop {
                    wrong.append("第 \(turn) 次\(name)该停第 \(aim) 句，停在第 \(stop) 句")
                    keep(app, "fresh-flick-\(turn)-\(name)")
                }
            }
            app.terminate()
        }
        print("SLIDEFRESH 甩 一共 60 次、120 下：停错 \(wrong.count)，没记到 \(missed.count)：\((wrong + missed).joined(separator: "、"))")
        XCTAssertEqual(wrong, [], "松手时算好停哪句，就停哪句")
        XCTAssertEqual(missed, [], "每一下都要记到")
    }

    /// 松手那一问带着速度；滚动区变大变小时系统也会问，那时速度可能是 0。
    private func firstAim(_ text: String) -> Int? {
        let title = "问停在哪："
        guard let line = text.components(separatedBy: "\n").first(where: { $0.hasPrefix(title) }) else { return nil }
        for answer in line.dropFirst(title.count).components(separatedBy: " ") {
            let parts: [String] = answer.components(separatedBy: ",")
            if parts.count == 3, let speed = Double(parts[2]), speed != 0 { return Int(parts[1]) }
        }
        return nil
    }

    /// 「从新到旧第 3 句，共 24 句」里的 3。
    private func sentence(_ place: String) -> Int? {
        guard let from = place.range(of: "第 "), let to = place.range(of: " 句") else { return nil }
        return Int(place[from.upperBound..<to.lowerBound])
    }
}

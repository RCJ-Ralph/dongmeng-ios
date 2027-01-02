import XCTest

/// 松手以后字该停在哪一句，就停在哪一句。
/// 53008272611 里快甩回来，字离最新一句还差 13 点时一帧里跳回两句，停在第 3 句；另外几次都停在最新一句。
/// 四次里才碰到一次，所以反复甩 20 个来回，每一下都印出来。
final class SlideFlickUITests: XCTestCase {
    func testFlickBackStopsWhereItWasGoing() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "f2f-lines-24", "-LTSlide", "fall", "-LTNoticeIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.staticTexts["f2f.near.current"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1.5)
        var wrong: [String] = []
        var last = ""
        for round in 1...20 {
            for (name, from, dy) in [("甩上去", 0.72, -90.0), ("甩回来", 0.56, 90.0)] {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: from))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: XCUIGestureVelocity(900), thenHoldForDuration: 0)
                let record = settled(app, after: last)
                last = record.isEmpty ? last : record
                let place = app.descendants(matching: .any)["f2f.near.bar"].firstMatch.value as? String ?? ""
                print("SLIDEFLICK \(round) \(name)：\(place)\n\(record)")
                // 松手那一刻系统问停在哪，App 答的是第几句；中途不管谁再叫它，都该停在那里。
                guard let aim = firstAim(record), let stop = sentence(place) else {
                    wrong.append("第 \(round) 次\(name)没记到")
                    continue
                }
                if aim != stop { wrong.append("第 \(round) 次\(name)该停第 \(aim) 句，停在第 \(stop) 句") }
            }
        }
        print("SLIDEFLICK 停错 \(wrong.count) 次：\(wrong.joined(separator: "；"))")
        XCTAssertEqual(wrong, [], "松手时算好停哪句，就停哪句")
    }

    /// 停稳了 App 才交出这一下的记录。和上一下一样，就是 App 没收到这一下。
    private func settled(_ app: XCUIApplication, after old: String) -> String {
        let element = app.descendants(matching: .any)["debug.slide"].firstMatch
        let end = Date().addingTimeInterval(20)
        while Date() < end {
            if let text = element.value as? String, !text.isEmpty, text != old { return text }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return ""
    }

    private func firstAim(_ record: String) -> Int? {
        let title = "问停在哪："
        guard let line = record.components(separatedBy: "\n").first(where: { $0.hasPrefix(title) }) else { return nil }
        // 滚动区变大变小时系统也会问，那时速度是 0；松手那一问带着速度。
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

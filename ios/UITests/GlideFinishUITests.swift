import XCTest

/// 字幕停稳、App 自己对齐的那一小段里又甩一下，而且 App 正卡着：字要留在第二下甩到的地方，不能拽回原来那句。
final class GlideFinishUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testFaceToFaceFlickIsNotPulledBack() {
        // 我方这半：往上推看更早的，往下拉回最新。
        check(screen: "f2f-lines-24", bar: "f2f.near.bar", older: (0.72, 0.58), newer: (0.58, 0.72))
    }

    /// 单向停下时已经正好停在一句上，不再另外对齐；自己滑的是点圆键回最新。往回滑的途中又往旧的甩一下，字不能接着滑回最新。
    /// 单向最新一句在底下，往下甩是看更早的。
    func testSoloFlickIsNotPulledBack() {
        let app = XCUIApplication()
        // 点圆键以后滑 12 秒，甩第二下赶得上；每次按下 App 先卡 0.6 秒。
        app.launchArguments = ["-LTScreen", "solo-lines-24", "-LTHomeWait", "120", "-LTGlideLong", "12", "-LTSlideStall", "0.6",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let bar = app.descendants(matching: .any)["solo.bar"].firstMatch, down = app.buttons["solo.down"]
        XCTAssertTrue(bar.waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any)["debug.glide"].firstMatch.waitForExistence(timeout: 5))
        for round in 1...6 {
            for _ in 0..<3 { flick(app, (0.35, 0.5)) }
            XCTAssertTrue(down.waitForExistence(timeout: 5), "翻到旧的，圆键出来")
            // 等它停稳，免得把停下时补的那一点也数进去。
            Thread.sleep(forTimeInterval: 3)
            let old = bar.value as? String ?? "", before = counts(app)
            XCTAssertFalse(old.hasPrefix("从新到旧第 1 句"), "先翻到了更早的")
            down.tap()
            let limit = Date().addingTimeInterval(5)
            while counts(app).began == before.began, Date() < limit { Thread.sleep(forTimeInterval: 0.1) }
            XCTAssertGreaterThan(counts(app).began, before.began, "点了圆键，字自己往最新滑")
            flick(app, (0.35, 0.5))
            Thread.sleep(forTimeInterval: 15)
            let landed = bar.value as? String ?? "", after = counts(app)
            print("GLIDE solo-lines-24 第 \(round) 轮：\(old) → \(landed)，手来过 \(after.reread - before.reread) 次")
            XCTAssertFalse(landed.hasPrefix("从新到旧第 1 句"), "途中又往旧的甩走了，不能再滑回最新")
            if after.reread > before.reread { return }
        }
        XCTFail("六轮都没赶上它自己滑的途中，这条什么也没验到")
    }

    /// 自己滑了几次，途中手来过几次。
    private func counts(_ app: XCUIApplication) -> (began: Int, reread: Int) {
        let trace = app.descendants(matching: .any)["debug.glide"].firstMatch
        let parts = (trace.value as? String ?? "").split(separator: " ").compactMap { Int($0) }
        return parts.count == 2 ? (parts[0], parts[1]) : (0, 0)
    }

    private func flick(_ app: XCUIApplication, _ way: (CGFloat, CGFloat)) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: way.0))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: way.1)),
                   withVelocity: 900, thenHoldForDuration: 0)
    }

    private func check(screen: String, bar id: String, older: (CGFloat, CGFloat), newer: (CGFloat, CGFloat)) {
        let app = XCUIApplication()
        // 对准的那一次推迟到 12 秒以后，甩第二下赶得上；每次按下 App 先卡 0.6 秒，后面的动作攒在一起到。
        app.launchArguments = ["-LTScreen", screen, "-LTGlideLong", "12", "-LTSlideStall", "0.6", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let bar = app.descendants(matching: .any)[id].firstMatch
        let trace = app.descendants(matching: .any)["debug.glide"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 15))
        XCTAssertTrue(trace.waitForExistence(timeout: 5))
        func counts() -> (began: Int, reread: Int) {
            let parts = (trace.value as? String ?? "").split(separator: " ").compactMap { Int($0) }
            return parts.count == 2 ? (parts[0], parts[1]) : (0, 0)
        }
        func flick(_ way: (CGFloat, CGFloat)) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: way.0))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: way.1)),
                       withVelocity: 900, thenHoldForDuration: 0)
        }
        // 挤没挤在一帧里由系统定，不是每次都碰得上：最多六轮，碰上一次就够。每一轮都不许拽回去。
        for round in 1...6 {
            let before = counts()
            flick(older)
            let limit = Date().addingTimeInterval(10)
            while counts().began == before.began, Date() < limit { Thread.sleep(forTimeInterval: 0.1) }
            XCTAssertGreaterThan(counts().began, before.began, "停下后自己对齐")
            let old = bar.value as? String ?? ""
            XCTAssertFalse(old.hasPrefix("从新到旧第 1 句"), "先翻到了更早的")
            flick(newer)
            Thread.sleep(forTimeInterval: 15)
            let landed = bar.value as? String ?? "", after = counts()
            print("GLIDE \(screen) 第 \(round) 轮：\(old) → \(landed)，手来过 \(after.reread - before.reread) 次")
            XCTAssertNotEqual(landed, old, "第二下甩走了，不能又回到原来那句")
            if after.reread > before.reread { return }
        }
        XCTFail("六轮都没碰上动作挤在一起，这条什么也没验到")
    }
}

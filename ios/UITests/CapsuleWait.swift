import XCTest

/// 等「重新登录」胶囊能点，几份测试共用。等多久、怎么算没过都和各份原来一样，一个字没放宽。
/// 53270144733 的 pet 有一次 20 秒都说点不到，那一刻没留下画面，分不清是开屏没走完、真的盖着，还是只有测试工具这么说。
/// 所以等不到时把现场记下来，再用手指真的点一下，记进没进登录页。点得进去也照样算没过。
/// App 要带 `-LTPageProbe YES`。
extension XCTestCase {
    /// `seconds`、`pause`、`looksOnceMore`（到点再看最后一眼）照各份原来的写法给。
    func waitForCapsule(_ app: XCUIApplication, _ action: XCUIElement, _ seconds: TimeInterval, every pause: TimeInterval = 0.1,
                        looksOnceMore: Bool = false, line: UInt = #line, also: () -> String = { "" }) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if action.isHittable { return }
            Thread.sleep(forTimeInterval: pause)
        }
        if looksOnceMore, action.isHittable { return }
        let story = stuckCapsule(app, action)
        print("CAPSULE 没好 \(story)")
        XCTFail("等不到：胶囊能点。\(story)\(also())", line: line)
    }

    private func stuckCapsule(_ app: XCUIApplication, _ action: XCUIElement) -> String {
        keepCapsule(app, "capsule-stuck")
        let probe = app.descendants(matching: .any)["debug.page"].firstMatch
        let page: String = probe.exists ? probe.value as? String ?? "" : "没有 debug.page"
        guard action.exists else { return "胶囊没了；\(page)" }
        let frame = action.frame, window = app.windows.firstMatch.frame
        var story = "胶囊 \(frame) 能用 \(action.isEnabled) 窗口 \(window)；\(page)"
        guard frame.width > 0, window.intersects(frame) else { return story + "\n胶囊不在屏幕里，手指没点" }
        action.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let isIn = app.buttons["通过邮箱继续"].waitForExistence(timeout: 8)
        story += "\n手指真的点一下：\(isIn ? "进了登录页" : "没反应")"
        keepCapsule(app, "capsule-stuck-tapped")
        return story
    }

    private func keepCapsule(_ app: XCUIApplication, _ name: String) {
        // 画面先拍，树要读好几秒。
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot()), tree = XCTAttachment(string: app.debugDescription)
        (picture.name, tree.name) = (name, name + "-tree")
        for each in [picture, tree] {
            each.lifetime = .keepAlways
            add(each)
        }
    }
}

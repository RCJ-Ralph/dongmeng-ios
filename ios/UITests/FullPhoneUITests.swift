import XCTest

/// 手机空间写满时录音。要先挂好一个小盘，不然会说「没查成」：
/// `hdiutil create -size 48m -fs APFS -volname LTFull full.dmg && hdiutil attach full.dmg -mountpoint /tmp/LTFull`
final class FullPhoneUITests: XCTestCase {
    /// 写不下就停、说一声；已录的放得了，后面说的存得下。
    func testWhatWasRecordedStillPlays() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTEchoCheck", "YES", "-LTEchoCall", "full", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["允许", "好", "Allow", "OK"])).firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let report = app.staticTexts["debug.echo"]
        XCTAssertTrue(report.waitForExistence(timeout: 30))
        let ended = NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "查完了", "没查成")
        expectation(for: ended, evaluatedWith: report)
        waitForExpectations(timeout: 180)
        let text = report.label
        print("ECHO 空间满了 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["写不下就停，说一声", "已录的都能放", "存档写得下", "重新打开，满以后说的还在"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }
}

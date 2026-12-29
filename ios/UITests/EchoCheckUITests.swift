import XCTest

/// 面对面外放时的回声消除：接线对不对。模拟器听不出消得干不干净，那要在真手机上试。
final class EchoCheckUITests: XCTestCase {
    func testSpeechAndMicrophoneShareOneEngine() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTEchoCheck", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["允许", "好", "Allow", "OK"])).firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let report = app.staticTexts["debug.echo"]
        XCTAssertTrue(report.waitForExistence(timeout: 30))
        let ended = NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "查完了", "没查成")
        expectation(for: ended, evaluatedWith: report)
        waitForExpectations(timeout: 160)
        print("ECHO \(report.label)")
        for part in ["没开话筒先放一段：是", "消回声：开", "收到声音：是", "放完：是", "停播后还在收：是", "关话筒接着放：是", "开话筒接着放：是"] {
            XCTAssertTrue(report.label.contains(part), "\(part)。实际：\(report.label)")
        }
    }
}

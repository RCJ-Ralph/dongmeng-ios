import XCTest

/// 面对面外放时的回声消除：接线对不对。模拟器听不出消得干不干净，那要在真手机上试。
final class EchoCheckUITests: XCTestCase {
    /// 每次换新引擎（2）和在原来的引擎上接着开（3），看话筒的引擎要开几回才稳。只记，不判。
    func testHowOftenTheEngineStops() {
        for round in 1...9 {
            for level in round < 9 ? ["3"] : ["2"] { print("ECHO 第\(round)遍 做法\(level) \(check(["-LTEchoFix", level]))") }
        }
    }

    func testSpeechAndMicrophoneShareOneEngine() {
        let text = check()
        print("ECHO \(text)")
        for part in ["消回声：开", "收到声音：是", "放完：是", "停播后还在收：是", "关话筒接着放：是", "开话筒接着放：是", "4 秒都念了：是", "最后还消着：是"] {
            XCTAssertTrue(text.contains(part), "\(part)。实际：\(text)")
        }
    }

    /// 念到一半来电话：停掉没念完的，挂断以后不突然接着念，话筒接着收，新的一句照常念。
    func testACallStopsTheSpeech() {
        print("ECHO 来电话，不停掉的旧做法 \(check(["-LTEchoCall", "YES", "-LTCallKeeps", "YES"]))")
        let text = check(["-LTEchoCall", "YES"])
        print("ECHO 来电话 \(text)")
        for place in ["自己的引擎", "话筒的引擎"] {
            XCTAssertTrue(text.contains("\(place)：先在念是，打断就停是，挂断不接着念是"), "\(place)。实际：\(text)")
        }
        XCTAssertTrue(text.contains("挂断后话筒还在收：是"), text)
        XCTAssertFalse(text.contains("新的一句念完：否"), text)
    }

    private func check(_ extra: [String] = []) -> String {
        let app = XCUIApplication()
        app.launchArguments = ["-LTEchoCheck", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["允许", "好", "Allow", "OK"])).firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let report = app.staticTexts["debug.echo"]
        XCTAssertTrue(report.waitForExistence(timeout: 30))
        let ended = NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "查完了", "没查成")
        expectation(for: ended, evaluatedWith: report)
        waitForExpectations(timeout: 120)
        return report.label
    }
}

import XCTest

/// 只取证：打开主页点一下菜单键，看菜单开没开。App 自己记收没收到这一下。
final class TapTests: XCTestCase {
    func testMenuKey() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTCards", "3", "-LTPanelIdle", "120", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
                               "-LTSpeechLanguages", "all"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["capsule.zh-en"].firstMatch.waitForExistence(timeout: 12))
        app.descendants(matching: .any)["solo.menu"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["menu.account"].firstMatch.waitForExistence(timeout: 6))
    }
}

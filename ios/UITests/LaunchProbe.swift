import XCTest

/// 只量，不判：登录成功到主页这一段，底下的主页有没有在打字。改前改后都量。
final class LaunchProbe: XCTestCase {
    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func wait(_ seconds: TimeInterval = 30, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !isDone() { Thread.sleep(forTimeInterval: 0.1) }
    }

    func testLogin() {
        for mode in ["solo", "face_to_face"] {
            for way in ["Apple", "邮箱"] {
                let app = XCUIApplication()
                app.launchArguments = ["-LTServer", "YES", "-LTStartMode", mode, "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTHandLog", "YES", "-LTMarkLanding", "YES",
                                       "-LTFailure", "登录已过期，请重新登录", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
                app.launch()
                let action = app.buttons["capsule.notice.action"]
                guard action.waitForExistence(timeout: 40) else { print("LOGIN \(mode) \(way)：没有提示胶囊"); continue }
                wait { action.isHittable }
                Thread.sleep(forTimeInterval: 1)
                action.tap()
                let apple = app.buttons["通过 Apple 继续"], email = app.buttons["通过邮箱继续"]
                guard apple.waitForExistence(timeout: 20) else { print("LOGIN \(mode) \(way)：没到登录页"); continue }
                wait { apple.isHittable }
                Thread.sleep(forTimeInterval: 2)
                if way == "Apple" {
                    apple.tap()
                } else {
                    email.tap()
                    let name = app.textFields.firstMatch, password = app.secureTextFields.firstMatch
                    _ = name.waitForExistence(timeout: 10)
                    name.tap()
                    name.typeText("tester")
                    password.tap()
                    password.typeText("not-a-real-one\n")
                }
                Thread.sleep(forTimeInterval: 8)
                for place in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
                    for title in ["以后", "Not Now"] where place.buttons[title].exists { place.buttons[title].tap() }
                }
                _ = part(app, "debug.hand").waitForExistence(timeout: 20)
                let beats = (part(app, "debug.hand").value as? String ?? "").split(separator: " ").map { $0.split(separator: "@") }
                let from = beats.lastIndex { $0[0] == "launch.success" } ?? 0
                let zero = beats.isEmpty ? 0 : Int(beats[from][1]) ?? 0
                print("LOGIN \(mode) \(way)：\(beats[from...].map { "\($0[0])@\((Int($0[1]) ?? 0) - zero)" }.joined(separator: " "))")
                app.terminate()
            }
        }
    }
}

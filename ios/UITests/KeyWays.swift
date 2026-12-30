import XCTest

/// 只量，不判：点返回的几种收法轮着来，每种五次；存档搜索的叉照旧和先收轮着来，各五次。
final class KeyWays: XCTestCase {
    private func launch(_ args: [String]) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = args + ["-LTKeyboardLog", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        return app
    }

    private func report(_ app: XCUIApplication, _ marks: [String], _ zero: String) {
        let all = (app.descendants(matching: .any)["debug.keyboard"].firstMatch.value as? String ?? "").split(separator: " ").map { $0.split(separator: "@").map(String.init) }
        guard let from = all.lastIndex(where: { marks.contains($0[0]) }), let start = all[from...].first(where: { zero.isEmpty || $0[0] == zero }) else { return print("WAY 没记到") }
        let base = Int(start[1]) ?? 0, work = Int(start[2]) ?? 0
        let lift = all[..<from].last { $0[0] == "抬" }.flatMap { Int($0[1]) }.map { $0 - base } ?? 0
        var words: [String] = []
        for mark in all[(from + 1)...] {
            let time = (Int(mark[1]) ?? 0) - base, more = Int(mark[2]) ?? 0
            var word = "\(mark[0])\(time)"
            if ["走", "转", "帧"].contains(mark[0]) { word += "/\(more - work)" }
            if mark[0] == "放" { word += "/\(more)" }
            words.append(word)
        }
        print("WAY \(all[from][0]) 抬\(lift) \(words.joined(separator: " "))")
    }

    private func waitKeyboard(_ app: XCUIApplication) {
        let end = Date().addingTimeInterval(15)
        while Date() < end, !app.keyboards.firstMatch.exists { Thread.sleep(forTimeInterval: 0.1) }
        Thread.sleep(forTimeInterval: 1.5)
    }

    func testBack() {
        let app = launch(["-LTServer", "YES", "-LTStartMode", "solo", "-LTNoticeIdle", "60", "-LTKeyIdle", "60", "-LTFailure", "登录已过期，请重新登录"])
        let action = app.buttons["capsule.notice.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 40))
        Thread.sleep(forTimeInterval: 2)
        action.tap()
        let email = app.buttons["通过邮箱继续"]
        for _ in 1...20 {
            XCTAssertTrue(email.waitForExistence(timeout: 20))
            Thread.sleep(forTimeInterval: 1)
            email.tap()
            waitKeyboard(app)
            app.buttons["返回"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 3.5)
            report(app, ["甲", "乙", "丙", "丁"], "返回")
        }
    }

    func testSearch() {
        let app = launch(["-LTScreen", "history"])
        for _ in 1...10 {
            XCTAssertTrue(app.buttons["archive.search"].firstMatch.waitForExistence(timeout: 20))
            app.buttons["archive.search"].firstMatch.tap()
            waitKeyboard(app)
            app.buttons["archive.search.close"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 3)
            report(app, ["照旧", "先收"], "")
        }
    }
}

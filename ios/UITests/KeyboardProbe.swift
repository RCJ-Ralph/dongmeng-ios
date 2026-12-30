import XCTest

/// 只量，不判：几处输入框关掉时，从手指抬起到键盘开始落隔了多久。改前改后都量，每处两次。
final class KeyboardProbe: XCTestCase {
    private func open(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-LTKeyboardLog", "YES", "-LTKeyIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        return app
    }

    private func close(_ app: XCUIApplication, _ what: String, _ key: XCUIElement) {
        let end = Date().addingTimeInterval(8)
        while Date() < end, !app.keyboards.firstMatch.exists { Thread.sleep(forTimeInterval: 0.1) }
        Thread.sleep(forTimeInterval: 1.5)
        let isUp = app.keyboards.firstMatch.exists
        guard key.exists else { return print("PROBE \(what)：没找到那枚键") }
        key.tap()
        Thread.sleep(forTimeInterval: 3)
        let all = (app.descendants(matching: .any)["debug.keyboard"].firstMatch.value as? String ?? "").split(separator: " ").map { $0.split(separator: "@").map(String.init) }
        guard let last = all.lastIndex(where: { $0[0] == "抬" }) else { return print("PROBE \(what)：没记到手指") }
        let zero = Int(all[last][1]) ?? 0
        print("PROBE \(what)：键盘\(isUp ? "在" : "不在") \(all[last...].map { "\($0[0])\((Int($0[1]) ?? 0) - zero)" }.joined(separator: " ")) 最后\(app.keyboards.count == 0 ? "收了" : "还在")")
    }

    func testClosing() {
        var app = open("history")
        for _ in 1...2 {
            _ = app.buttons["archive.search"].waitForExistence(timeout: 20)
            app.buttons["archive.search"].firstMatch.tap()
            _ = app.textFields["archive.search.field"].waitForExistence(timeout: 10)
            close(app, "存档搜索的叉", app.buttons["archive.search.close"])
        }
        app.terminate()

        app = open("project-page")
        for id in ["project.editor.cancel", "project.editor.save", "project.editor.cancel", "project.editor.save"] {
            _ = app.buttons["project.more"].waitForExistence(timeout: 20)
            app.buttons["project.more"].firstMatch.tap()
            app.buttons["重命名"].firstMatch.tap()
            _ = app.textFields["project.editor.name"].waitForExistence(timeout: 10)
            close(app, id, app.buttons[id])
        }
        app.terminate()

        app = open("side-menu")
        for turn in 1...4 {
            _ = app.buttons["menu.search"].waitForExistence(timeout: 20)
            app.buttons["menu.search"].firstMatch.tap()
            _ = app.textFields["menu.search.field"].waitForExistence(timeout: 10)
            if turn % 2 == 1 {
                close(app, "菜单搜索的叉", app.buttons["menu.search.cancel"])
            } else {
                close(app, "搜着关菜单", app.descendants(matching: .any)["menu.close"].firstMatch)
                app.buttons["solo.menu"].firstMatch.tap()
                Thread.sleep(forTimeInterval: 2)
            }
        }
    }
}

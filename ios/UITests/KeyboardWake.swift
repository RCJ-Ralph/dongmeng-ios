import XCTest

/// 不是测试，不算进名单，过不过都不管：新开的模拟器头一回真的打字，系统键盘要先启动，字可能 20 多秒才到
/// （53243783872 的 signup：打完约 20.7 秒字才到；另一次 22.1 秒；同一份里后面再打字都没这么慢）。
/// 开测前由 `ci-watch.sh` 的 `wake` 单独跑一次：在系统「设置」的搜索框里打几个字，等字到了就走。不打开我们的 App。
/// 等不到也不报错，正式的测试照旧判，那边的等待时间和判断一个没动。
final class KeyboardWake: XCTestCase {
    func testWakeTheKeyboard() {
        continueAfterFailure = true
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        guard let box = searchBox(settings) else {
            // 找不到就把这一屏有什么记下来，好改。
            print("WAKE 没叫醒：设置里没找到搜索框")
            print(settings.debugDescription)
            settings.terminate()
            return
        }
        // 点了不一定就拿到光标（53270144733 的 login2、signup：直接打字就失败了）。先等光标或键盘真的出来，没出来再点，最多五次。
        var taps = 0, isReady = false
        while !isReady, taps < 5 {
            if box.exists, box.isHittable { box.tap() }
            taps += 1
            let end = Date().addingTimeInterval(12)
            while !isReady, Date() < end {
                isReady = box.exists && box.value(forKey: "hasKeyboardFocus") as? Bool == true || settings.keyboards.firstMatch.exists
                if !isReady { Thread.sleep(forTimeInterval: 0.3) }
            }
        }
        guard isReady else {
            print("WAKE 没叫醒：点了 \(taps) 次，光标和键盘都没出来")
            print(settings.debugDescription)
            settings.terminate()
            return
        }
        let isUp = settings.keyboards.firstMatch.exists, start = Date()
        box.typeText("wifi")
        var took: TimeInterval?
        // 最多等 60 秒，从开始打字算起。
        while Date().timeIntervalSince(start) < 60 {
            if (box.value as? String)?.lowercased().contains("wifi") == true {
                took = Date().timeIntervalSince(start)
                break
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        let result: String = took.map { String(format: "字 %.1f 秒到", $0) } ?? "60 秒字还没到"
        print("WAKE \(took == nil ? "没叫醒" : "叫醒了")：点了 \(taps) 次，键盘\(isUp ? "在" : "没看到")，\(result)")
        settings.terminate()
    }

    /// 各版系统放的地方不一样：有的直接在，有的要先点一下「搜索」，有的要往下拉。
    private func searchBox(_ settings: XCUIApplication) -> XCUIElement? {
        let box = settings.searchFields.firstMatch
        if box.waitForExistence(timeout: 15), box.isHittable { return box }
        for name in ["Search", "搜索"] where settings.buttons[name].firstMatch.exists {
            settings.buttons[name].firstMatch.tap()
            if box.waitForExistence(timeout: 5), box.isHittable { return box }
        }
        settings.swipeDown()
        return box.waitForExistence(timeout: 5) && box.isHittable ? box : nil
    }
}

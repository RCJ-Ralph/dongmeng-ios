import XCTest

/// 记录详情里的「更新整段」：正在合成的时候点了「整段」，合成好以后播放器里要换成新的。
final class FreshWholeUITests: XCTestCase {
    func testUpdatedWholeReachesThePlayer() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // 三段：12、6、4 秒。整段是前两段拼的（18 秒），更新以后是三段（22 秒）。
        app.launchArguments = ["-LTScreen", "archive-record", "-LTTakes", "YES", "-LTJoined", "YES", "-LTJoinStall", "15",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let join = app.buttons["archive.takes.join"], whole = app.buttons["archive.take.all"]
        let play = app.buttons["archive.player.play"], track = app.descendants(matching: .any)["archive.player.track"]
        XCTAssertTrue(whole.waitForExistence(timeout: 90), "先有一份旧的整段")
        XCTAssertTrue(wait(60) { join.exists && join.label == "更新整段" && join.isEnabled }, "三段都压好了，能更新")
        for _ in 0..<4 where !join.isHittable {
            app.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 3)
        }
        XCTAssertTrue(join.isHittable && whole.isHittable, "两个都点得到")
        join.tap()
        // 还在合成，点「整段」：放的是旧的那份。
        whole.tap()
        XCTAssertTrue(wait(5) { play.label == "暂停" }, "放起来了")
        XCTAssertTrue(whole.label.contains("少了新的"), "这时还没合成好：\(whole.label)")
        XCTAssertLessThan(length(track), 20, "放的是旧的")
        let before = position(track)
        XCTAssertTrue(wait(60) { whole.label.contains("第 1 至 3 段") }, "合成好了：\(whole.label)")
        // 合成好了：播放器里也是新的，位置接着，没有从头来，也没有停。
        XCTAssertTrue(wait(5) { length(track) >= 20 }, "播放器里还是旧的那份：\(track.value ?? "")")
        XCTAssertGreaterThanOrEqual(position(track), before, "没有从头来")
        XCTAssertEqual(play.label, "暂停", "没有停")
    }

    /// 「9秒，共 18秒」：前面是放到哪，后面是一共多长。这里的录音都不满一分钟。
    private func numbers(_ track: XCUIElement) -> [Int] {
        (track.value as? String ?? "").split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    }
    private func position(_ track: XCUIElement) -> Int { numbers(track).first ?? -1 }
    private func length(_ track: XCUIElement) -> Int { numbers(track).last ?? -1 }

    private func wait(_ seconds: TimeInterval, until isTrue: () -> Bool) -> Bool {
        let limit = Date().addingTimeInterval(seconds)
        while Date() < limit {
            if isTrue() { return true }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return isTrue()
    }
}

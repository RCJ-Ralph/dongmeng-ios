import XCTest

/// 每种按法清清楚楚震了几下（2026-12-29 整套手感）。模拟器没有震动，数的是 App 里 `Hand` 记下来的那份：叫什么、什么时候。
/// 模拟器放不了一小段的震动，所以每一下都应该退回系统震动，不能一下都没有。
final class HandUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private struct Beat {
        let name: String
        /// 毫秒。
        let at: Int
        let how: String
    }

    private func open(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = arguments + ["-LTHandLog", "YES", "-LTKeyIdle", "60", "-LTPanelIdle", "120",
                                           "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["debug.hand"].waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
    }

    private func beats() -> [Beat] {
        let text = app.descendants(matching: .any)["debug.hand"].value as? String ?? ""
        return text.split(separator: " ").compactMap {
            let parts = $0.split(separator: "@")
            guard parts.count == 3, let at = Int(parts[1]) else { return nil }
            return Beat(name: String(parts[0]), at: at, how: String(parts[2]))
        }
    }

    /// 做一件事，返回它带出来的每一下。阻力、跳过的格子、打字不算「一下」。
    @discardableResult
    private func felt(_ what: String, wait: TimeInterval = 1.5, _ action: () -> Void) -> [String] {
        let before = beats().count
        action()
        Thread.sleep(forTimeInterval: wait)
        let all = Array(beats().dropFirst(before))
        print("HAND \(what)：\(all.map { "\($0.name)@\($0.at - (all.first?.at ?? 0))" }.joined(separator: " "))")
        let taps = all.filter { !$0.name.contains(".") && $0.name != "typing" }
        XCTAssertTrue(taps.allSatisfy { $0.how == "系统" }, "\(what)：模拟器放不了一小段，要退回系统震动")
        return taps.map(\.name)
    }

    private func names(since count: Int) -> [String] { beats().dropFirst(count).map(\.name) }
    private var more: XCUIElement { app.buttons["f2f.more"] }
    private func middle(_ element: XCUIElement) -> XCUICoordinate { element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }

    // MARK: - 圆键

    /// ＋、×、专注、菜单：手指一按下就一下，一次按只一下。
    func testRoundKeysAreFeltOnce() {
        open(["-LTScreen", "f2f-lines-7"])
        XCTAssertEqual(felt("点＋") { more.tap() }, ["key"])
        XCTAssertEqual(felt("点×收起") { more.tap() }, ["key"])
        XCTAssertEqual(felt("点＋") { more.tap() }, ["key"])
        XCTAssertEqual(felt("再点×收起") { more.tap() }, ["key"])
        app.slideIntoFocus()
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertLessThan(more.frame.midX, 60, "进了专注")
        XCTAssertEqual(felt("专注里点＋") { more.tap() }, ["key"])
        XCTAssertEqual(felt("专注里点×收起") { more.tap() }, ["key"])
        XCTAssertEqual(felt("点空处，底栏回来", wait: 2.5) { app.tapToRaise() }, ["key"])
        XCTAssertGreaterThan(more.frame.midX, 300, "退出来了")
        XCTAssertEqual(felt("点＋") { more.tap() }, ["key"])
        XCTAssertEqual(felt("点菜单", wait: 2.5) { app.buttons["f2f.key.menu"].tap() }, ["key"])
        XCTAssertEqual(more.label, "关闭菜单")
        XCTAssertEqual(felt("点×关菜单", wait: 2.5) { more.tap() }, ["key"])
    }

    /// 震在按下那一刻，不是松手：按住 0.8 秒，那一下在松手前早就来了。
    func testKeyIsFeltOnPressNotOnRelease() {
        open(["-LTScreen", "main"])
        // 模式键排在后面：按完就到面对面去了。
        for name in ["solo.menu", "dial.mode.facetoface"] {
            let before = beats().count
            middle(app.buttons[name]).press(forDuration: 1.2)
            let lifted = Int(ProcessInfo.processInfo.systemUptime * 1000)
            Thread.sleep(forTimeInterval: 2.5)
            let new = beats().dropFirst(before).filter { !$0.name.contains(".") && $0.name != "typing" }
            XCTAssertEqual(new.map(\.name), ["key"], name)
            if let first = new.first {
                print("HAND \(name)：震在松手前 \(lifted - first.at) 毫秒")
                XCTAssertGreaterThan(lifted - first.at, 900, "\(name) 要一按下就震")
            }
            if name == "solo.menu" { XCTAssertEqual(felt("单向关菜单", wait: 2.5) { app.buttons[name].tap() }, ["key"]) }
        }
    }

    /// 滑出键外又滑回来松手：还是一下。
    func testSlidingBackDoesNotRepeat() {
        open(["-LTScreen", "main"])
        let key = middle(app.buttons["solo.menu"])
        XCTAssertEqual(felt("滑出去松手", wait: 2) {
            key.press(forDuration: 0.3, thenDragTo: key.withOffset(CGVector(dx: 0, dy: 200)))
        }, ["key"])
    }

    /// 语言名、底栏、模式键。
    func testLanguageAndModeKeys() {
        open(["-LTScreen", "main-f2f"])
        XCTAssertEqual(felt("点我方语言名，转盘展开") { app.buttons["f2f.near.language"].tap() }, ["key"])
        XCTAssertEqual(felt("换一边") { app.buttons["f2f.far.language"].tap() }.first, "dial")
        app.terminate()
        open(["-LTScreen", "main-f2f"])
        XCTAssertEqual(felt("点底栏，转盘展开") {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width / 2, dy: 735 * app.frame.height / 852)).tap()
        }, ["key"])
        app.terminate()
        open(["-LTScreen", "main"])
        XCTAssertEqual(felt("点模式键", wait: 2.5) { app.buttons["dial.mode.facetoface"].tap() }, ["key"])
    }

    // MARK: - 推进专注

    func testHoldingAndSlidingIsFeltOnce() {
        open(["-LTScreen", "f2f-lines-7"])
        XCTAssertEqual(felt("按住再松手，展开") { middle(more).press(forDuration: 0.9) }, ["key"])
        XCTAssertEqual(felt("点×收起") { more.tap() }, ["key"])
        var count = beats().count
        XCTAssertEqual(felt("按住往上推，什么都没选", wait: 2.5) {
            let start = middle(more)
            start.press(forDuration: 0.8, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -56)), withVelocity: .slow, thenHoldForDuration: 0.4)
        }, ["key"])
        XCTAssertEqual(names(since: count), ["key"], "没有阻力，也没有过线那一下")
        XCTAssertGreaterThan(more.frame.midX, 300, "没进专注")
        XCTAssertEqual(felt("再点×收起") { more.tap() }, ["key"])
        count = beats().count
        XCTAssertEqual(felt("一下滑到菜单", wait: 2.5) {
            let start = middle(more)
            start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: -56, dy: 0)), withVelocity: 600, thenHoldForDuration: 0.3)
        }, ["key"])
        XCTAssertEqual(names(since: count), ["key"], "滑到哪个松手选哪个，不多震")
        XCTAssertEqual(more.label, "关闭菜单")
    }

    /// 从「＋」滑到菜单小键再松手：按下那一下，松手不震。
    func testSlidingToASmallKey() {
        open(["-LTScreen", "main-f2f"])
        XCTAssertEqual(felt("从＋滑到菜单键", wait: 2.5) {
            let start = middle(more)
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -56, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.4)
        }, ["key"])
        XCTAssertEqual(more.label, "关闭菜单")
    }

    /// 滑动打开菜单：不震（原来「过一半」有一下，2026-12-29 去掉）。
    func testSwipingTheMenuOpenIsSilent() {
        open(["-LTScreen", "main-f2f"])
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.62))
        XCTAssertEqual(felt("划开菜单", wait: 2.5) {
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 250, dy: 0)), withVelocity: 500, thenHoldForDuration: 0)
        }, [])
        XCTAssertTrue(app.descendants(matching: .any)["menu.close"].exists)
    }

    // MARK: - 说话

    func testTalking() {
        open(["-LTScreen", "f2f-split-live", "-LTTalkQuiet", "120"])
        let near = app.buttons["f2f.mic.near"], start = middle(near)
        XCTAssertEqual(felt("按住说一句", wait: 2) { start.press(forDuration: 1) }, ["talk", "up"])
        let count = beats().count
        XCTAssertEqual(felt("按住滑去锁", wait: 1) {
            start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: -70, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.1)
        }, ["talk", "lock"])
        XCTAssertEqual(names(since: count), ["talk", "lock.pull", "lock.stop", "lock"], "越滑越紧，扣上就停")
        XCTAssertEqual(felt("点话筒结束", wait: 2) { near.tap() }, ["up"])
        XCTAssertEqual(felt("滑一半松手", wait: 2) {
            start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: -24, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.1)
        }, ["talk", "up"])
        XCTAssertEqual(beats().last { $0.name.hasPrefix("lock.") }?.name, "lock.stop", "松手就没有阻力了")
    }

    /// 锁住以后一直没人说话，自己结束：代替原来那一下，不是多一下。
    func testQuietEndIsItsOwnFeel() {
        open(["-LTScreen", "f2f-split-live", "-LTTalkQuiet", "3"])
        let near = app.buttons["f2f.mic.near"], start = middle(near)
        XCTAssertEqual(felt("锁住，等它自己结束", wait: 14) {
            start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: -70, dy: 0)))
        }, ["talk", "lock", "fade"])
    }

    func testSoloMic() {
        open(["-LTScreen", "main"])
        XCTAssertEqual(felt("单向开始") { app.buttons["solo.mic"].tap() }, ["talk"])
        XCTAssertEqual(felt("单向停下") { app.buttons["solo.mic"].tap() }, ["up"])
    }

    /// 单向往回翻（2026-12-31 定）：底栏收过一半震一下，点空处回来一下，点回到最新的键一下；话筒开了自己沉的那次不震。
    func testSoloSlidingIsFelt() {
        open(["-LTScreen", "solo-lines-24"])
        XCTAssertEqual(felt("往回翻，底栏收", wait: 2) { app.pullSolo() }, ["barDown"])
        XCTAssertEqual(felt("点空处，底栏回来", wait: 2) { app.tapToRaise() }, ["barUp"])
        XCTAssertEqual(felt("再翻", wait: 2) { app.pullSolo() }, ["barDown"])
        XCTAssertEqual(felt("回到最新", wait: 2) { app.buttons["solo.down"].tap() }, ["dial"])
        XCTAssertEqual(felt("开话筒，底栏自己沉", wait: 3) { app.buttons["solo.mic"].tap() }, ["talk"])
    }

    // MARK: - 转盘

    /// 慢慢转每格一下；飞快地来回转每秒最多 25 下，停手以后不补。
    func testDialPace() {
        open(["-LTScreen", "main-dial", "-LTSpeechLanguages", "all"])
        // 外圈：圆心 (196.5, 822)、半径 258，393 画板单位，和 DialTests 一样。
        let unit = app.frame.width / 393
        func point(_ degrees: Double) -> XCUICoordinate {
            let angle = degrees * .pi / 180
            return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: (196.5 + 258 * sin(angle)) * unit, dy: (822 - 258 * cos(angle)) * unit))
        }
        let slow = felt("慢慢转", wait: 2) { point(16).press(forDuration: 0.1, thenDragTo: point(-16), withVelocity: .slow, thenHoldForDuration: 0.4) }
        XCTAssertGreaterThanOrEqual(slow.count, 2)
        XCTAssertTrue(slow.allSatisfy { ["dial", "letter"].contains($0) }, "\(slow)")

        let before = beats().count
        for _ in 0..<3 {
            point(24).press(forDuration: 0.01, thenDragTo: point(-24), withVelocity: 5000, thenHoldForDuration: 0)
            point(-24).press(forDuration: 0.01, thenDragTo: point(24), withVelocity: 5000, thenHoldForDuration: 0)
        }
        let lifted = Int(ProcessInfo.processInfo.systemUptime * 1000)
        Thread.sleep(forTimeInterval: 3)
        let all = beats().dropFirst(before), ticks = all.filter { ["dial", "letter"].contains($0.name) }.map(\.at)
        print("HAND 飞快地转：\(ticks.count) 下，跳过 \(all.filter { $0.name.hasSuffix(".skip") }.count) 格")
        XCTAssertGreaterThan(ticks.count, 3)
        for tick in ticks {
            XCTAssertLessThanOrEqual(ticks.filter { $0 >= tick && $0 < tick + 1000 }.count, 25)
        }
        XCTAssertTrue(ticks.allSatisfy { $0 < lifted + 1000 }, "停手以后不补")
    }

    func testSwap() {
        open(["-LTScreen", "main-dial"])
        XCTAssertEqual(felt("对调") { app.buttons["dial.swap"].tap() }, ["swap"])
    }

    // MARK: - 中线

    func testMidline() {
        open(["-LTScreen", "f2f-lines-7-three"])
        let line = app.descendants(matching: .any)["f2f.midline"], tall = app.frame.height / 852
        func pull(_ distance: CGFloat) {
            let start = line.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance * tall)), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.3)
        }
        XCTAssertEqual(felt("往下拉 60") { pull(60) }, ["line"])
        XCTAssertEqual(felt("拉过正中") { pull(-100) }, ["line", "middle"])
        let count = beats().count
        XCTAssertEqual(felt("拉到头") { pull(-400) }, ["line", "taut"])
        XCTAssertTrue(names(since: count).contains("taut.pull"), "拉过头有阻力")
        XCTAssertEqual(beats().last { $0.name.hasPrefix("taut.") }?.name, "taut.stop", "松手就没有了")
        XCTAssertEqual(felt("连点两下回正中", wait: 2) {
            line.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).doubleTap()
        }, ["line", "line", "home"])
    }

    // MARK: - 打开 App

    /// 登录着打开：开场只有「落到话筒」那一下，自己冒出来的都不震。
    func testOpeningIsFeltOnce() {
        open(["-skipLogin", "-LTOpening"])
        Thread.sleep(forTimeInterval: 5)
        let felt = beats().filter { $0.name != "typing" }, all = felt.map(\.name)
        print("HAND 开场：\(all)")
        XCTAssertEqual(all, ["land"])
        XCTAssertEqual(felt.first?.how, "系统×0.75", "登录着打开，落下轻一点")
    }

    /// 打开 App，等橙点落下（要等换语言的，等到换完），再等几秒，看这一路每一下：落下以前的，落下以后的。
    private func opening(_ mode: String, newWords: String? = nil) -> (before: [String], after: [String], wordsFirst: Bool?) {
        open(["-skipLogin", "-LTOpening", "-LTStartMode", mode] + (newWords.map { ["-LTNewWords", $0] } ?? []))
        let end = Date().addingTimeInterval(30)
        while Date() < end {
            let now = beats().map(\.name)
            if now.contains("land"), newWords == nil || now.contains("test.words") { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        Thread.sleep(forTimeInterval: 5)
        let all = beats()
        let first = all.first?.at ?? 0
        print("HAND 开屏 \(mode) 换语言\(newWords ?? "无")：\(all.map { "\($0.name)@\($0.at - first)" }.joined(separator: " "))")
        guard let land = all.firstIndex(where: { $0.name == "land" }) else {
            XCTFail("橙点没落下")
            return ([], [], nil)
        }
        let words = all.firstIndex { $0.name == "test.words" }
        func names(_ part: ArraySlice<Beat>) -> [String] { part.map(\.name).filter { !$0.hasPrefix("test.") } }
        return (names(all[..<land]), names(all[(land + 1)...]), words.map { $0 < land })
    }

    /// 登录着打开，从头到尾只有橙点落下那一下，打字也算：主页垫在开屏底下，问候语不能在那里打（2026-12-30 Jason：「感觉在乱震」）。
    func testNothingIsFeltUnderTheOpening() {
        for mode in ["solo", "face_to_face"] {
            let felt = opening(mode)
            XCTAssertEqual(felt.before, [], "\(mode)：落下以前")
            XCTAssertEqual(felt.after, [], "\(mode)：落下以后，问候语已经是整句")
        }
    }

    /// 系统的分词词典读得很慢时，开屏照样放完：垫在底下的问候语不用在主线程上等它（52840656791 停了一分多钟）。
    /// 开关让主线程每分一次词停 60 秒；`open` 等主页的 30 秒没有改。
    func testOpeningDoesNotWaitForTheDictionary() {
        for mode in ["solo", "face_to_face"] {
            open(["-skipLogin", "-LTOpening", "-LTStartMode", mode, "-LTWordsWait", "60"])
            let end = Date().addingTimeInterval(30)
            while Date() < end, !beats().contains(where: { $0.name == "land" }) { Thread.sleep(forTimeInterval: 0.2) }
            XCTAssertEqual(beats().map(\.name), ["land"], "\(mode)：橙点要落下，别的都不震")
            app.terminate()
        }
    }

    /// 开屏放到一半换了语言：直接换成整句，当时不震，落下以后也不接着打。
    func testNewWordsUnderTheOpeningAreNotTyped() {
        for mode in ["solo", "face_to_face"] {
            let felt = opening(mode, newWords: "opening")
            XCTAssertEqual(felt.wordsFirst, true, "\(mode)：要在落下以前换")
            XCTAssertEqual(felt.before, [], "\(mode)：落下以前")
            XCTAssertEqual(felt.after, [], "\(mode)：落下以后")
        }
    }

    /// 开屏放完以后换语言，问候语照旧一个字一个字打出来，每个字轻轻一下。
    func testNewWordsAfterTheOpeningAreTyped() {
        for mode in ["solo", "face_to_face"] {
            let felt = opening(mode, newWords: "after")
            XCTAssertEqual(felt.wordsFirst, false, "\(mode)：要在落下以后换")
            XCTAssertEqual(felt.before, [], "\(mode)：落下以前")
            let isTyped = felt.after.count > 2
            XCTAssertGreaterThan(felt.after.count, 2, "\(mode)：落下以后要打字")
            XCTAssertEqual(Set(felt.after), ["typing"], "\(mode)：只有打字")
            // 上面已经算没过了。再多看 20 秒，只为写明那几个字是晚到还是没到（52860728584 的 extras）。
            if !isTyped {
                Thread.sleep(forTimeInterval: 20)
                let all = beats(), first = all.first?.at ?? 0
                XCTFail("\(mode) 又看了 20 秒，从 \(first) 起：\(all.map { "\($0.name)@\($0.at - first)@\($0.how)" }.joined(separator: " "))")
            }
        }
    }
}

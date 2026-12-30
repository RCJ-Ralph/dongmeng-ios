import XCTest

/// 设置里的「单向翻译念出译文」。译音由 `-LTVoiceFeed` 一直送，走的是真的播放器。
final class SoloVoiceUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private var row: XCUIElement { app.descendants(matching: .any)["settings.soloVoice"].firstMatch }
    private var probe: XCUIElement { app.descendants(matching: .any)["debug.voice"].firstMatch }
    private var isOn: Bool { (row.value as? String) == "1" }

    private func open(_ kind: String) {
        app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTOpenSettings", "-LTVoiceFeed", kind, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        // 记录刚出现时是空的，还没量过；量出第一次才算开始。等到了什么由 `expect` 去查。
        let measured = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "听"), object: probe)
        XCTAssertEqual(XCTWaiter().wait(for: [measured], timeout: 30), .completed, "译音记录一直是空的")
        Thread.sleep(forTimeInterval: 2)
    }

    private func flip() {
        row.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -39, dy: 0)).tap()
        Thread.sleep(forTimeInterval: 1)
    }

    private func shoot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// 连着看 3 秒，一次都不能变。
    private func expect(_ state: String, _ note: String) {
        var seen: [String] = []
        for _ in 0..<6 {
            seen.append(probe.value as? String ?? "读不到")
            Thread.sleep(forTimeInterval: 0.5)
        }
        print("VOICE \(note)：\(seen)")
        XCTAssertEqual(Set(seen), [state], note)
    }

    func testTurningItOffStopsTheVoiceAndIsRemembered() {
        open("solo")
        XCTAssertTrue(isOn, "默认打开")
        expect("在念，没在听", "开着：念，外放时停下收音")
        shoot("voice-on")
        flip()
        XCTAssertFalse(isOn, "关掉了")
        expect("没念，在听", "正念着时关掉：马上停，接着听")
        shoot("voice-off")
        app.terminate()
        open("solo")
        XCTAssertFalse(isOn, "重开还是关着")
        expect("没念，在听", "重开以后收到译音也不念")
        flip()
        XCTAssertTrue(isOn)
        expect("在念，没在听", "再打开又念")
    }

    func testFaceToFaceStillSpeaks() {
        open("face")
        XCTAssertTrue(isOn, "默认打开")
        expect("在念，在听", "开着")
        flip()
        XCTAssertFalse(isOn)
        expect("在念，在听", "关掉以后面对面照念")
        flip()
        XCTAssertTrue(isOn, "放回默认")
    }
}

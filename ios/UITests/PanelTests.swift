import XCTest

/// 真机反馈（2026-12-28）：面板展开、收起没有过渡；点了胶囊以后转盘选不了别的语言。
final class PanelTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private func part(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var isOpen: Bool { part("dial.selectedLanguage").exists }

    private func open(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-skipLogin", "-LTCards", "9", "-LTPanelIdle", "120", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
        XCTAssertTrue(part("capsule.zh-vi").waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 5)
    }

    private func step(_ name: String, _ body: () -> Void) {
        print("STEP \(name) \(Date().timeIntervalSince1970)")
        body()
        Thread.sleep(forTimeInterval: 2)
    }

    private func openAndClose(_ name: String, _ extra: [String]) {
        open(extra)
        for i in 1...2 {
            step("\(name) 打开\(i)") { part("f2f.targetCode").tap() }
            XCTAssertTrue(isOpen, "\(name) 打开\(i)")
            step("\(name) 收起\(i)") { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap() }
            XCTAssertFalse(isOpen, "\(name) 收起\(i)")
        }
        step("\(name) 点胶囊") { part("capsule.zh-vi").tap() }
        step("\(name) 点胶囊后打开") { part("f2f.targetCode").tap() }
        step("\(name) 点胶囊后收起") { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap() }
        app.terminate()
    }

    func testPanelMovesSolo() { openAndClose("单向 跳过开场", ["-LTSpeechLanguages", "zh,en,fr,vi"]) }
    func testPanelMovesSoloAfterOpening() { openAndClose("单向 真开场", ["-LTOpening", "-LTSpeechLanguages", "zh,en,fr,vi"]) }
    func testPanelMovesFaceAfterOpening() { openAndClose("面对面 真开场", ["-LTOpening", "-LTStartMode", "face_to_face", "-LTSpeechLanguages", "zh,en,fr,vi"]) }

    /// 点胶囊换成越南语，打开转盘，再点、拖几下。只记录停在哪。
    private func choose(_ name: String, _ languages: String, _ extra: [String] = []) {
        open(["-LTSpeechLanguages", languages] + extra)
        let unit = app.frame.width / 393, origin = app.coordinate(withNormalizedOffset: .zero)
        func point(_ radius: CGFloat, _ degrees: CGFloat) -> XCUICoordinate {
            let a = degrees * .pi / 180
            return origin.withOffset(CGVector(dx: (196.5 + radius * sin(a)) * unit, dy: (822 - radius * cos(a)) * unit))
        }
        func now(_ what: String) {
            Thread.sleep(forTimeInterval: 1.2)
            print("PICK \(name) \(what)：\(part("dial.sourceCode").value as? String ?? "?") \(part("dial.targetCode").value as? String ?? "?")")
        }
        func fresh() {
            if isOpen { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap(); Thread.sleep(forTimeInterval: 1.5) }
            part("capsule.zh-vi").tap()
            Thread.sleep(forTimeInterval: 1.5)
            part("f2f.targetCode").tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
        fresh(); now("刚打开")
        point(200, -17).tap(); now("点字母 T")
        fresh(); point(200, 25.5).tap(); now("点字母 Y")
        fresh(); point(200, 0).press(forDuration: 0.1, thenDragTo: point(200, 25.5)); now("字母往回拖 3 格")
        fresh(); point(258, -14).tap(); now("点左边的名字")
        fresh(); point(258, 0).press(forDuration: 0.1, thenDragTo: point(258, 14)); now("名字往回拖一格")
        XCTAssertTrue(part("dial.targetCode").exists)
        app.terminate()
    }

    func testChooseAfterCapsuleWithFour() { choose("只开 4 种", "zh,en,fr,vi") }
    func testChooseAfterCapsuleWithAll() { choose("全开", "all") }
    func testChooseAfterCapsuleFaceWithFour() { choose("面对面 只开 4 种", "zh,en,fr,vi", ["-LTStartMode", "face_to_face"]) }
}

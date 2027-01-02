import XCTest

/// 单向「滑一滑就专注」（2026-12-31 定稿，画板「单向滑动专注」）。规则本身在核心包里测，这里看接得对不对。
final class SoloFocusUITests: XCTestCase {
    private var app: XCUIApplication!
    /// 底栏收着才有的一块（旁白点它就回来）。
    private var raise: XCUIElement { app.buttons["solo.raise"] }
    private var recordKey: XCUIElement { app.buttons["dial.record"] }
    private var face: XCUIElement { app.buttons["dial.mode.facetoface"] }
    private var mic: XCUIElement { app.buttons["solo.mic"] }
    private var down: XCUIElement { app.buttons["solo.down"] }
    private var bar: XCUIElement { app.descendants(matching: .any)["solo.bar"].firstMatch }
    private var current: XCUIElement { app.descendants(matching: .any)["solo.current"].firstMatch }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func open(_ screen: String, _ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-LTNoticeIdle", "60", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + more
        app.launch()
        XCTAssertTrue(mic.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(raise.exists, "一开始底栏在")
    }

    private func wait(_ what: String, timeout: TimeInterval = 15, _ isTrue: () -> Bool) {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if isTrue() { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(isTrue(), what)
    }

    private func isLowered(_ what: String, timeout: TimeInterval = 15) {
        XCTAssertTrue(raise.waitForExistence(timeout: timeout), what)
        wait("\(what)：模式键跟着底栏沉下去了") { !face.isHittable }
        XCTAssertTrue(mic.isHittable, "\(what)：话筒还在")
        XCTAssertTrue(recordKey.exists, "\(what)：录音键还在")
    }

    private func isRaised(_ what: String) {
        XCTAssertTrue(raise.waitForNonExistence(timeout: 15), what)
        wait(what) { face.isHittable }
    }

    /// 正在看第几句，一共几句。
    private var place: (index: Int, count: Int) {
        let numbers = (bar.value as? String ?? "").split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        return numbers.count < 2 ? (0, 0) : (numbers[0], numbers[1])
    }

    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "solo-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }

    // MARK: - 底栏

    /// 往回翻就收，点空白处回来，正在看的还是那一句。
    func testLookingBackLowersTheBar() {
        open("solo-lines-24")
        app.pullSolo()
        isLowered("往回翻就收")
        let old = place
        XCTAssertGreaterThan(old.index, 1)
        shot("lowered")
        app.tapToRaise()
        isRaised("点空白处回来")
        XCTAssertEqual(place.index, old.index, "底栏回来，字不跟着翻")
        shot("raised")
    }

    /// 翻回最新一句，底栏跟着回来。
    func testBackAtTheLatestRaisesTheBar() {
        open("solo-lines-24")
        app.pullSolo()
        isLowered("往回翻就收")
        app.pullSolo(from: 300, by: 260)
        for _ in 0..<4 where place.index > 1 { app.pullSolo(from: 620, by: -420) }
        XCTAssertEqual(place.index, 1)
        isRaised("回到最新一句就回来")
    }

    /// 在空白处快点两下：底栏回来，第二下不落到刚回来的横条上，转盘不开、模式不换。
    func testTwoTapsDoNotOpenTheDial() {
        open("solo-lines-24")
        app.pullSolo()
        isLowered("往回翻就收")
        app.board(170, 799).doubleTap()
        isRaised("点空白处回来")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.descendants(matching: .any)["dial.selectedLanguage"].exists, "转盘没开")
        XCTAssertTrue(mic.exists, "还在单向")
    }

    /// 开了话筒底栏自己沉；叫出来 4 秒没碰再收；停下来就回来。
    func testListeningLowersTheBar() {
        open("solo-lines-24")
        mic.tap()
        isLowered("开了话筒自己沉")
        shot("listening")
        app.tapToRaise()
        XCTAssertTrue(raise.waitForNonExistence(timeout: 3.5), "点空白处叫得出来")
        isLowered("过一会儿没碰，又收了")
        mic.tap()
        isRaised("停下来就回来")
    }

    /// 开着旁白：说话时底栏不自己沉，念的是没断过的原句；用手收了以后，「显示底部面板」这一块能叫它回来。
    func testSpokenModeKeepsTheBar() {
        open("solo-lines-24", ["-LTAside", "YES"])
        XCTAssertFalse(current.label.contains("\u{2028}"), "旁白念原句")
        mic.tap()
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(raise.exists, "开着旁白不自己沉")
        mic.tap()
        app.pullSolo()
        XCTAssertTrue(raise.waitForExistence(timeout: 10))
        XCTAssertEqual(raise.label, "显示底部面板")
        XCTAssertTrue(raise.isHittable)
        raise.tap()
        isRaised("点它就回来")
    }

    // MARK: - 回到最新

    /// 右下的圆键：离开最新一句才有，点一下回去，底栏跟着回来。
    func testDownKeyGoesToTheLatest() {
        open("solo-lines-24")
        XCTAssertFalse(down.exists, "正在看最新一句，没有圆键")
        app.pullSolo()
        XCTAssertTrue(down.waitForExistence(timeout: 10))
        isLowered("往回翻就收")
        wait("圆键停好") { abs(down.frame.midX - 357) < 1 }
        // 画的是 40，能点的是 44。底边离话筒顶 12。
        XCTAssertEqual(down.frame.width, 44, accuracy: 1)
        XCTAssertEqual(mic.frame.minY - (down.frame.maxY - 2), 12, accuracy: 1.5)
        XCTAssertEqual(down.label, "回到最新一句")
        shot("down")
        // 53199416058 里点得着，落点却算成 (-1, -1)。只记，不判。
        print("SOLODOWN 旁白摸得到：\(down.isHittable)")
        down.tap()
        wait("回到最新") { place.index == 1 }
        XCTAssertTrue(down.waitForNonExistence(timeout: 5), "到了就没有了")
        isRaised("底栏跟着回来")
    }

    /// 一直在听，停在旧的地方没碰屏幕，又来了新句子：到点自己回最新。没有新句子、没在听，都不回。
    func testGoesHomeByItself() {
        open("solo-lines-24", ["-LTHomeWait", "3"])
        app.pullSolo()
        Thread.sleep(forTimeInterval: 5)
        XCTAssertGreaterThan(place.index, 1, "没在听，不自己回")
        down.tap()
        wait("回到最新") { place.index == 1 }
        mic.tap()
        wait("开始听了") { mic.label == "停止翻译" }
        Thread.sleep(forTimeInterval: 1)
        app.pullSolo()
        XCTAssertTrue(down.waitForNonExistence(timeout: 20), "到点自己回去")
        wait("停在最新一句", timeout: 5) { place.index == 1 }
    }

    /// 到点以前又来了好几句：回去停在最新那句，不被拽回原来看的旧句子。
    /// 一直来新句子的话，下一句一到字又会滑到最新，把毛病盖住；所以来满 6 句就不再来，等齐了才到点。
    func testGoesHomeToTheNewestOfMany() {
        open("solo-lines-24", ["-LTHomeWait", "30", "-LTFeed", "6"])
        mic.tap()
        wait("开始听了") { mic.label == "停止翻译" }
        app.pullSolo()
        XCTAssertTrue(down.waitForExistence(timeout: 10))
        let count = place.count
        XCTAssertGreaterThan(place.index, 1, "停在旧的地方")
        wait("六句都来了", timeout: 30) { place.count == 30 }
        XCTAssertGreaterThanOrEqual(place.count, count + 2, "停下来以后又来了两句以上")
        XCTAssertGreaterThan(place.index, 1, "还没到点")
        XCTAssertTrue(down.waitForNonExistence(timeout: 60), "到点自己回去")
        wait("回去停在最新一句", timeout: 5) { place.index == 1 }
        for _ in 0..<5 {
            Thread.sleep(forTimeInterval: 0.4)
            XCTAssertEqual(place.index, 1, "过一会儿还在最新一句")
        }
        XCTAssertEqual(place.count, 30)
        shot("home-newest")
    }

    // MARK: - 字一路连着走

    /// App 自己在每次画面排好以后记一笔（debug.slide），停稳了才交出来。`old`：上一下留下的。
    private func record(after old: String, _ name: String) -> (text: String, numbers: [Double]) {
        let element = app.descendants(matching: .any)["debug.slide"].firstMatch
        let end = Date().addingTimeInterval(20)
        var text = ""
        while Date() < end {
            text = element.value as? String ?? ""
            if !text.isEmpty, text != old { break }
            Thread.sleep(forTimeInterval: 0.3)
        }
        print("SLIDE 单向\(name)：\(text)")
        let numbers = (text.split(separator: "\n").first ?? "").split(separator: " ").compactMap { Double($0) }
        XCTAssertEqual(numbers.count, 13, "\(name)：App 没记到：\(text.prefix(80))")
        return (text, numbers)
    }

    /// 倒数第二个是正在看的那句来回走了多少，最后一个是 App 带到的地方和画出来的最多差多少（-1 是 App 没带）。和面对面那几条判的一样。
    private func goesOneWay(_ numbers: [Double], _ name: String) {
        guard numbers.count == 13 else { return }
        XCTAssertGreaterThanOrEqual(numbers[11], 0, "\(name)：量到了正在看的那句")
        XCTAssertLessThanOrEqual(numbers[11], 1, "\(name)：正在看的那句没有走过去再退回来")
        XCTAssertLessThanOrEqual(numbers[12], 1, "\(name)：App 带到哪，字就画在哪，没被摆到别处")
    }

    /// 轻轻一甩翻到旧的，再轻轻甩回来：底栏跟着收、跟着放，字只往一边走。
    func testShortFlickGoesOneWay() {
        open("solo-lines-24", ["-LTSlide", "fall", "-LTSlideDots", "YES"])
        app.board(157, 300).press(forDuration: 0.05, thenDragTo: app.board(157, 340), withVelocity: 220, thenHoldForDuration: 0)
        let up = record(after: "", "轻甩翻旧")
        XCTAssertGreaterThan(place.index, 1, "真的翻了")
        isLowered("往回翻就收")
        goesOneWay(up.numbers, "轻甩翻旧")
        app.board(157, 500).press(forDuration: 0.05, thenDragTo: app.board(157, 460), withVelocity: 220, thenHoldForDuration: 0)
        let back = record(after: up.text, "轻甩回来")
        isRaised("甩回来底栏就回来")
        goesOneWay(back.numbers, "轻甩回来")
    }

    /// 底栏已经收着，再轻轻一甩：底栏不动，字也要真的翻过去，不能退回原来那句。
    /// 开场停在第 6 句，它和再旧一句隔 70，手指只拖 40：系统不给惯性时离得最近的还是第 6 句。
    func testShortFlickTurnsWhileTheBarIsDown() {
        app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "solo-lines-24-at5", "-LTNoticeIdle", "60", "-LTSlide", "fall", "-LTSlideDots", "YES",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(mic.waitForExistence(timeout: 30))
        isLowered("开场就停在旧的")
        let opened = record(after: "", "开场停在第 6 句")
        XCTAssertEqual(place.index, 6, "开场停在第 6 句")
        app.board(157, 300).press(forDuration: 0.05, thenDragTo: app.board(157, 340), withVelocity: 220, thenHoldForDuration: 0)
        let up = record(after: opened.text, "收着再轻甩")
        XCTAssertGreaterThan(place.index, 6, "收着也真的翻了")
        isLowered("底栏还收着")
        goesOneWay(up.numbers, "收着再轻甩")
    }

    /// 点圆键回最新：底栏一边升，字一边滑，字也一路连着走。
    func testDownKeyGoesOneWay() {
        open("solo-lines-24", ["-LTSlide", "fall", "-LTSlideDots", "YES"])
        app.pullSolo()
        isLowered("往回翻就收")
        let pull = record(after: "", "慢慢翻旧")
        XCTAssertTrue(down.waitForExistence(timeout: 10))
        down.tap()
        let home = record(after: pull.text, "点圆键")
        wait("回到最新") { place.index == 1 }
        goesOneWay(home.numbers, "点圆键")
        XCTAssertGreaterThanOrEqual(home.numbers.last ?? -1, 0, "这一下是 App 带着滑的")
    }

    /// 长的一句里快甩：松手时排版还是上一次的，也要从滚动区真的在的地方算，惯性到哪就停哪。
    /// 照上一次的算，会以为手指还在这一句外面，往旧的停到句尾 172，往新的停回开头 72。
    func testFastFlickInALongSentenceStopsWhereItGlides() {
        open("solo-lines-7", ["-LTCarryCheck", "YES"])
        let check = app.descendants(matching: .any)["debug.carry"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        XCTAssertEqual(check.value as? String, "单向往旧 150，单向往新 100，面对面往旧 150，面对面往新 100")
    }

    // MARK: - 换句

    /// 一句占的高度是几行原文、几行译文。大字 21/26（很长时 23），小字 18/20。只管中文原文、英文译文。
    /// 原来差 1 点以内就算，可字画的时候整段挪了半截行高（`SubtitleStyle`），量到的总比行高加起来矮 0.8 到 1.2 点：
    /// 2 行原文 4 行译文该是 137，量到 135.9，认成了 3 行 3 行的 135（53199416058）。把挪的那截算进去，差半点以内才算。
    private func rows(_ height: CGFloat, isLarge: Bool) -> [[Int]] {
        // 字体自带的行高：中文是字号的 1.448 倍，英文 1.26 倍。
        func shift(_ size: CGFloat, _ line: CGFloat, _ ratio: CGFloat) -> CGFloat { (size * ratio - line) / 2 }
        let source: (size: CGFloat, line: CGFloat) = isLarge ? (15, 21) : (13, 18)
        let translations: [(size: CGFloat, line: CGFloat)] = isLarge ? [(20, 26), (17, 23)] : [(15, 20)]
        let gap: CGFloat = isLarge ? 3 : 1
        var all: [[Int]] = []
        for translation in translations {
            let moved: CGFloat = shift(translation.size, translation.line, 1.26) - shift(source.size, source.line, 1.448)
            for above in 1...4 {
                for below in 1...8 {
                    let tall: CGFloat = CGFloat(above) * source.line + gap + CGFloat(below) * translation.line + moved
                    if abs(tall - height) < 0.5 { all.append([above, below]) }
                }
            }
        }
        return all
    }

    /// 这一句的原文、译文各断成几行、真的画成几行，App 自己量的（`SoloBreakTrace`）。还没量到是 nil。
    private func breaks(_ label: String, isLarge: Bool) -> (asked: [Int], drawn: [Int])? {
        let notes = (app.descendants(matching: .any)["debug.breaks"].firstMatch.value as? String ?? "").split(separator: "\n")
        var asked: [Int] = [], drawn: [Int] = []
        for kind in ["原文", "译文"] {
            for note in notes {
                let parts: [String] = note.split(separator: "｜").map(String.init)
                guard parts.count == 5, parts[0] == kind, parts[1] == (isLarge ? "大" : "小"), label.contains(parts[4]),
                      let one = Int(parts[2]), let two = Int(parts[3]) else { continue }
                asked.append(one)
                drawn.append(two)
            }
        }
        return asked.count == 2 ? (asked, drawn) : nil
    }

    /// 四种文字各看一次：大字收成小字，还是那几行，断在原来的地方；收的途中拍一张给人看。
    func testBreaksStayWhenShrinking() {
        for language in ["en", "zh", "ar", "th"] {
            open("solo-lines-3-words", ["-LTLanguage", language, "-LTBarStays", "YES", "-LTBreaks", "YES"])
            let label = current.label
            wait("\(language)：量到了大字几行") { breaks(label, isLarge: true) != nil }
            guard let large = breaks(label, isLarge: true) else { return }
            let tall = current.frame.height
            print("BREAKS \(language) 大字 断成 \(large.asked) 画成 \(large.drawn) 高 \(tall)")
            XCTAssertEqual(large.drawn, large.asked, "\(language)：大字照断好的行画，没有多折")
            if language == "en" { XCTAssertEqual(rows(tall, isLarge: true), [large.drawn], "高度 \(tall) 也对得上") }
            shot("breaks-\(language)-large")
            mic.tap()
            wait("\(language)：来了新的一句") { current.label != label }
            shot("breaks-\(language)-moving")
            let old = app.descendants(matching: .any).matching(identifier: "solo.line")
                .matching(NSPredicate(format: "label == %@", label)).firstMatch
            XCTAssertTrue(old.waitForExistence(timeout: 10))
            mic.tap()
            Thread.sleep(forTimeInterval: 1.5)
            wait("\(language)：量到了小字几行") { breaks(label, isLarge: false) != nil }
            guard let small = breaks(label, isLarge: false) else { return }
            let short = old.frame.height
            print("BREAKS \(language) 小字 断成 \(small.asked) 画成 \(small.drawn) 高 \(short)")
            XCTAssertEqual(small.drawn, large.drawn, "\(language)：大字、小字行数要一样")
            XCTAssertEqual(small.asked, large.asked, "\(language)：断在原来的地方")
            if language == "en" { XCTAssertEqual(rows(short, isLarge: false), [small.drawn], "高度 \(short) 也对得上") }
            shot("breaks-\(language)-small")
            app.terminate()
        }
    }

    /// 往回看时来了新句子：正在看的那句在屏幕上一点不动，只有圆键变亮。
    func testReadingStaysPutWhenNewOnesCome() {
        open("solo-lines-24", ["-LTHomeWait", "120"])
        mic.tap()
        isLowered("开了话筒自己沉")
        app.pullSolo()
        XCTAssertTrue(down.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        let label = current.label, spot = current.frame, count = place.count
        for _ in 0..<12 {
            XCTAssertEqual(current.label, label)
            XCTAssertEqual(current.frame.minY, spot.minY, accuracy: 1, "正在看的不能动")
            XCTAssertEqual(current.frame.height, spot.height, accuracy: 0.5, "字号也不变")
            Thread.sleep(forTimeInterval: 0.4)
        }
        wait("来了新句子") { place.count > count + 1 }
        XCTAssertEqual(current.frame.minY, spot.minY, accuracy: 1)
        shot("new-below")
    }

    /// 往回翻只变亮，不变大：翻过去的每一句，在看和没在看一样高。
    func testLookingBackNeverResizes() {
        open("solo-lines-24")
        app.pullSolo()
        isLowered("往回翻就收")
        let label = current.label, height = current.frame.height
        XCTAssertFalse(rows(height, isLarge: false).isEmpty, "往回看的是小字：\(height)")
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5 - 22.0 / 300)).tap()
        wait("换了一句") { current.label != label }
        let old = app.descendants(matching: .any).matching(identifier: "solo.line")
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
        if old.exists { XCTAssertEqual(old.frame.height, height, accuracy: 0.5) }
        XCTAssertFalse(rows(current.frame.height, isLarge: false).isEmpty, "换到的也是小字")
        shot("look-back")
    }
}

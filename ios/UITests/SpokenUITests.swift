import XCTest

/// 旁白念什么：图片不念内部文件名，只是好看的箭头不念。画面不判。
final class SpokenUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    /// 会员卡、设备、国旗都是图片资源：没写明是装饰，旁白会念出文件名（CardPro、DeviceIPhone）。
    func testPicturesAreNotReadAsFileNames() {
        for (screen, sign) in [("plans", "plan.monthly"), ("account-devices", "account.device")] {
            let app = open(screen)
            XCTAssertTrue(part(app, sign).waitForExistence(timeout: 20), screen)
            Thread.sleep(forTimeInterval: 1)
            let named = app.descendants(matching: .any).matching(NSPredicate(
                format: "label BEGINSWITH 'Card' OR label BEGINSWITH 'Device' OR label BEGINSWITH 'Brand' OR label BEGINSWITH 'Flags/'"))
            let names = named.allElementsBoundByIndex.map(\.label)
            print("SPOKEN \(screen) 图片名 \(names)")
            XCTAssertEqual(names, [], "\(screen)：旁白会念出图片的文件名")
            app.terminate()
        }
    }

    /// 统计页比上周多时，箭头是转过来的「向下」图标：旁白不能念成向下。用量那几行的箭头也不念。
    func testArrowsAreNotRead() {
        var app = open("usage-stats")
        let row = part(app, "stats.lang.zh-en"), headline = part(app, "stats.headline")
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        print("SPOKEN 统计 \(headline.label) | \(row.label)")
        XCTAssertTrue(NSPredicate(format: "SELF MATCHES %@", ".*Credits?[,，、 ]*比(上周|前一周)[多少] [0-9]+%").evaluate(with: headline.label), headline.label)
        XCTAssertTrue(NSPredicate(format: "SELF MATCHES %@", ".*Credits?").evaluate(with: row.label), row.label)
        app.terminate()

        app = open("account-usage")
        let details = part(app, "usage.details")
        XCTAssertTrue(details.waitForExistence(timeout: 20))
        print("SPOKEN 用量 \(details.label)")
        XCTAssertEqual(details.label, "查看详细统计")
    }

    private func open(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", screen, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        return app
    }

    private func part(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
}

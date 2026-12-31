import XCTest

/// 关掉带输入框的一页，键盘和它一起走（2026-12-30 Jason：「键盘会延迟落下」，搜索的叉有同样的慢半拍就一起修）。
final class KeyboardUITests: XCTestCase {
    /// 存档搜索点叉：键盘先开始落，搜索页才开始走；和「只收键盘」轮着比，各五次。
    func testSearchClosesWithTheKeyboard() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "history", "-LTKeyboardLog", "YES", "-LTKeyboardCompare", "YES",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let search = app.buttons["archive.search"].firstMatch, close = app.buttons["archive.search.close"].firstMatch
        var falls: [String: [Int]] = [:]
        for turn in 1...10 {
            XCTAssertTrue(search.waitForExistence(timeout: 30), "第 \(turn) 次：回到存档")
            Thread.sleep(forTimeInterval: 1)
            search.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "第 \(turn) 次：键盘弹出来")
            Thread.sleep(forTimeInterval: 1.5)
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 15), "第 \(turn) 次：搜索关了")
            Thread.sleep(forTimeInterval: 1.5)
            guard let leave = KeyboardLeave.last(app) else { return XCTFail("第 \(turn) 次：没记到点叉") }
            leave.check("搜索 \(turn)")
            XCTAssertEqual(app.keyboards.count, 0, "搜索 \(turn)：最后收干净了")
            if let fall = leave.fall { falls[leave.kind, default: []].append(fall) }
        }
        KeyboardLeave.compare(falls, count: 5, "搜索")
    }
}

/// 最近一次关掉一页时键盘怎么走的，App 自己记在 debug.keyboard 里，毫秒都从点了那一刻算起。
struct KeyboardLeave {
    /// 「返回」是照常，「只收」是对照。
    let kind: String
    /// 点的时候键盘多高。
    let height: Int
    private let after: [(name: String, at: Int)]

    static func last(_ app: XCUIApplication) -> KeyboardLeave? {
        let text = app.descendants(matching: .any)["debug.keyboard"].firstMatch.value as? String ?? ""
        let all = text.split(separator: " ").map { $0.split(separator: "@").map(String.init) }.filter { $0.count == 3 }
        guard let index = all.lastIndex(where: { ["返回", "只收"].contains($0[0]) }), let from = Int(all[index][1]) else { return nil }
        let height = all[..<index].last { $0[0] == "弹" }.flatMap { Int($0[2]) } ?? 0
        let after = all[(index + 1)...].map { mark -> (name: String, at: Int) in (name: mark[0], at: (Int(mark[1]) ?? 0) - from) }
        return KeyboardLeave(kind: all[index][0], height: height, after: after)
    }

    func first(_ name: String) -> Int? { after.first { $0.name == name }?.at }
    var fall: Int? { first("落") }

    func check(_ name: String) {
        print("KEYS \(name) \(kind)：\(after.map { "\($0.name)\($0.at)" }.joined(separator: " "))")
        XCTAssertGreaterThan(height, 200, "\(name)：点的时候键盘真的在")
        XCTAssertNil(first("弹"), "\(name)：落了就不再弹")
        guard let fall = after.firstIndex(where: { $0.name == "落" }) else { return XCTFail("\(name)：没记到键盘落") }
        guard kind == "返回" else { return }
        guard let go = after.firstIndex(where: { $0.name == "走" }) else { return XCTFail("\(name)：没记到页面走") }
        XCTAssertLessThan(fall, go, "\(name)：键盘先开始落，页面才走")
    }

    static func compare(_ falls: [String: [Int]], count: Int, _ name: String) {
        let real = (falls["返回"] ?? []).sorted(), control = (falls["只收"] ?? []).sorted()
        print("KEYS \(name)：照常 \(real)，只收键盘 \(control)")
        guard real.count == count, control.count == count else { return XCTFail("\(name)：各要 \(count) 次，照常 \(real)，只收 \(control)") }
        XCTAssertLessThanOrEqual(real[count / 2], control[count / 2] + 100, "\(name)：和只收键盘一样快")
    }
}

import XCTest

/// 松开话筒时，蓝边要留在话筒上淡掉。Ralph 真机上看到它往左上角飞（2026-12-28）。
final class RingTests: XCTestCase {
    func testBlueEdgeFadesOnTheKey() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main-f2f", "-LTBarStays", "YES", "-LTEdgeLeave", "15", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        for id in ["f2f.mic.far", "f2f.mic.near"] {
            let mic = app.buttons[id]
            XCTAssertTrue(mic.waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 2)
            let key = mic.frame
            // 松手以后测试工具自己要等 App 静下来，最久见过 7 秒才截到第一张，所以淡出要放得比它慢。
            mic.press(forDuration: 1)
            var most = 0, stray = 0
            for shot in 0..<6 {
                let image = XCUIScreen.main.screenshot()
                let count = try blue(image, on: key, lock: id.hasSuffix("far") ? 1 : -1, screen: app.frame)
                print("RING \(id) 第 \(shot) 张：键上 \(count.on)，键外 \(count.off)")
                most = max(most, count.on)
                stray = max(stray, count.off)
                let picture = XCTAttachment(screenshot: image)
                picture.name = "\(id)-\(shot)"
                picture.lifetime = .keepAlways
                add(picture)
                Thread.sleep(forTimeInterval: 0.2)
            }
            XCTAssertGreaterThan(most, 200, "\(id)：没截到正在淡掉的蓝边，这次不算数")
            XCTAssertLessThan(stray, 60, "\(id)：蓝边跑到键外面去了")
            // 上一只的蓝边放慢到 15 秒，等它全淡完再按下一只。
            Thread.sleep(forTimeInterval: 25)
        }
    }

    /// 面对面那一行胶囊在圆键旁边淡掉的边是圆弧；商标键展开后绕着菜单键。只拍图，人来看。
    func testCapsulesFadeAroundTheKey() {
        let app = XCUIApplication()
        app.launchArguments = ["-LTScreen", "main-f2f-cards", "-LTCards", "8", "-LTKeyIdle", "60", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let more = app.buttons["f2f.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        for state in ["closed", "open"] {
            if state == "open" { more.tap() }
            for shot in 0..<4 {
                Thread.sleep(forTimeInterval: 2)
                let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                picture.name = "arc-\(state)-\(shot)"
                picture.lifetime = .keepAlways
                add(picture)
            }
        }
        XCTAssertTrue(app.buttons["f2f.key.menu"].exists, "展开后左边是菜单键")
    }

    /// 键附近有多少蓝色的点：落在键上（连光晕）的，和跑到外面的。
    /// 刚松手时锁泡还连在键旁边、正往回收，它的蓝边和键同一行：既不算键上的，也不算跑到外面；往上往下飞的照样算。`lock`：锁在键的右边是 1，左边是 -1。
    private func blue(_ shot: XCUIScreenshot, on key: CGRect, lock: CGFloat, screen: CGRect) throws -> (on: Int, off: Int) {
        let image = try XCTUnwrap(shot.image.cgImage)
        let width = image.width, height = image.height, scale = CGFloat(width) / screen.width
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let near = key.insetBy(dx: -60, dy: -60).intersection(screen), own = key.insetBy(dx: -9, dy: -9), bubble = key.insetBy(dx: 0, dy: -9).offsetBy(dx: 60 * lock, dy: 0)
        var on = 0, off = 0
        for y in Int(near.minY * scale)..<Int(near.maxY * scale) {
            for x in Int(near.minX * scale)..<Int(near.maxX * scale) {
                let at = (y * width + x) * 4
                guard Int(bytes[at + 2]) - Int(bytes[at]) > 24 else { continue }
                let spot = CGPoint(x: CGFloat(x) / scale, y: CGFloat(y) / scale)
                if own.contains(spot) { on += 1 } else if !bubble.contains(spot) { off += 1 }
            }
        }
        return (on, off)
    }
}

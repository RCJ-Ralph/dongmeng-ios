import XCTest
@testable import LiveTransCore

final class GlideFinishTests: XCTestCase {
    /// App 卡住时，第二下甩的按下、滑、抬起一起到：字还在往最新一句滑，不能拽回原来那句。
    func testFlickDuringTheGlideIsNotPulledBack() {
        var glide = GlideFinish()
        glide.begin(touching: false)
        glide.touch()
        XCTAssertEqual(glide.step(touching: false, moving: true, isThere: false), .reread, "还在滑")
        XCTAssertEqual(glide.step(touching: false, moving: true, isThere: true), .reread, "刚甩出去，还没走远")
        XCTAssertEqual(glide.step(touching: false, moving: false, isThere: false), .reread, "停在了另一句")
    }

    /// 来新句子时手正按着，滑到一半才抬：也算手来过。
    func testGlideThatBeganUnderAFinger() {
        var glide = GlideFinish()
        glide.begin(touching: true)
        XCTAssertEqual(glide.step(touching: true, moving: true, isThere: false), .wait)
        XCTAssertEqual(glide.step(touching: false, moving: true, isThere: false), .reread)
    }

    /// 没人碰过：不管差多少都照原来的对准，和以前一样。
    func testUntouchedGlideAligns() {
        var glide = GlideFinish()
        glide.begin(touching: false)
        for moving in [true, false] {
            for isThere in [true, false] {
                XCTAssertEqual(glide.step(touching: false, moving: moving, isThere: isThere), .align)
            }
        }
    }

    /// 只是按了一下、字没动：照原来的对准。
    func testStillTapAligns() {
        var glide = GlideFinish()
        glide.begin(touching: false)
        glide.touch()
        XCTAssertEqual(glide.step(touching: false, moving: false, isThere: true), .align)
        XCTAssertEqual(glide.step(touching: true, moving: false, isThere: true), .wait, "手还按着")
    }

    /// 上一次手来过，不算到下一次头上。
    func testNextGlideStartsClean() {
        var glide = GlideFinish()
        glide.begin(touching: false)
        glide.touch()
        glide.begin(touching: false)
        XCTAssertEqual(glide.step(touching: false, moving: false, isThere: false), .align)
    }
}

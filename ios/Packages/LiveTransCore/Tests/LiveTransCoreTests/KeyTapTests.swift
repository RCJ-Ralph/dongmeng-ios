import XCTest
@testable import LiveTransCore

final class KeyTapTests: XCTestCase {
    /// 按多久算点。
    func testShortPressIsATap() {
        XCTAssertTrue(KeyTap.isTap(length: 0.05, hasGrown: false))
        XCTAssertTrue(KeyTap.isTap(length: 0.45, hasGrown: false))
        XCTAssertFalse(KeyTap.isTap(length: 0.46, hasGrown: false))
    }

    /// 缩放键长出来了：真按了那么久就是按住；没有，就还是点。
    func testGrownKeyOnlyCountsWhenReallyHeld() {
        XCTAssertTrue(KeyTap.isTap(length: 0.08, hasGrown: true))
        XCTAssertFalse(KeyTap.isTap(length: 0.24, hasGrown: true))
        XCTAssertFalse(KeyTap.isTap(length: 0.4, hasGrown: true))
    }
}

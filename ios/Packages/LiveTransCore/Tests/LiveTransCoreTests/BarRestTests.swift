import XCTest
@testable import LiveTransCore

/// 底栏什么时候自己收、自己回。数值是画板的：开口 0.2 秒收，叫出来 4 秒没碰再收。
final class BarRestTests: XCTestCase {
    func testSinksSoonAfterTalking() {
        var rest = BarRest()
        rest.talkBegan(at: 10)
        XCTAssertFalse(rest.isDue(at: 10.19))
        XCTAssertTrue(rest.isDue(at: 10.2))
        XCTAssertFalse(rest.isDue(at: 10.3), "只收一次")
        XCTAssertEqual(rest.reason, .talking)
    }

    /// 手指还按着话筒也收。
    func testSinksWhileTheMicIsHeld() {
        var rest = BarRest()
        rest.talkBegan(at: 10)
        rest.touched(true, at: 10.01)
        XCTAssertTrue(rest.isDue(at: 10.2))
    }

    func testBrushingTheMicDoesNothing() {
        var rest = BarRest()
        rest.talkBegan(at: 10)
        rest.talkEnded()
        XCTAssertFalse(rest.isDue(at: 60))
        XCTAssertNil(rest.reason)
    }

    /// 说完话不自己回来，翻回最新一句也不回，要点空处或者往回拉。
    func testStaysDownAfterTalking() {
        var rest = BarRest()
        rest.talkBegan(at: 10)
        XCTAssertTrue(rest.isDue(at: 10.2))
        rest.talkEnded()
        XCTAssertEqual(rest.reason, .talking)
        rest.lowered(by: .reading)
        XCTAssertFalse(rest.returnsAtLatest)
    }

    func testComesBackAtTheLatestAfterReading() {
        var rest = BarRest()
        rest.lowered(by: .reading)
        XCTAssertTrue(rest.returnsAtLatest)
        rest.talkBegan(at: 5)
        XCTAssertFalse(rest.returnsAtLatest, "说着话不回来")
        rest.talkEnded()
        rest.raised(at: 8)
        XCTAssertFalse(rest.returnsAtLatest, "已经在了")
    }

    func testSinksAgainWhenLeftAlone() {
        var rest = BarRest()
        rest.talkBegan(at: 10)
        XCTAssertTrue(rest.isDue(at: 10.2))
        rest.raised(at: 12)
        XCTAssertFalse(rest.isDue(at: 15.9))
        XCTAssertTrue(rest.isDue(at: 16))
    }

    /// 手指按在字上不收，抬起来从头数 4 秒。
    func testWaitsForTheFinger() {
        var rest = BarRest()
        rest.talkBegan(at: 10)
        XCTAssertTrue(rest.isDue(at: 10.2))
        rest.touched(true, at: 11)
        rest.raised(at: 12)
        XCTAssertFalse(rest.isDue(at: 40), "还按着")
        rest.touched(false, at: 41)
        XCTAssertFalse(rest.isDue(at: 44.9))
        XCTAssertTrue(rest.isDue(at: 45))
    }

    /// 4 秒快到的时候手指才按上来，也不收。
    func testFingerJustInTime() {
        var rest = BarRest()
        rest.talkBegan(at: 10)
        XCTAssertTrue(rest.isDue(at: 10.2))
        rest.raised(at: 12)
        rest.touched(true, at: 15.95)
        XCTAssertFalse(rest.isDue(at: 30))
    }

    func testStaysUpWhenNobodyTalks() {
        var rest = BarRest()
        rest.lowered(by: .reading)
        rest.raised(at: 3)
        rest.touched(true, at: 4)
        rest.touched(false, at: 5)
        XCTAssertFalse(rest.isDue(at: 600))
    }

    func testVoiceOverKeepsTheBar() {
        var rest = BarRest()
        rest.talkBegan(at: 10, isSpoken: true)
        XCTAssertFalse(rest.isDue(at: 60))
        rest.lowered(by: .reading)
        rest.raised(at: 61)
        XCTAssertFalse(rest.isDue(at: 120))
    }
}

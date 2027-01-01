import XCTest
@testable import LiveTransCore

/// 单向往回看时的深浅、回到最新的键、自己回来、刻度出场、滑动时的震动。
final class SoloReadingTests: XCTestCase {
    // MARK: 深浅

    func testOnlyTheOneBeingReadIsBright() {
        XCTAssertEqual(SoloTone.opacity(0), 1)
        XCTAssertEqual(SoloTone.opacity(1), 0.66, accuracy: 1e-9)
        XCTAssertEqual(SoloTone.opacity(3), 0.61, accuracy: 1e-9)
        XCTAssertEqual(SoloTone.opacity(6.6), 0.52, accuracy: 1e-9)
        XCTAssertEqual(SoloTone.opacity(40), 0.52, accuracy: 1e-9, "最淡就这么淡")
        XCTAssertEqual(SoloTone.opacity(-1), SoloTone.opacity(1))
        XCTAssertEqual([0, 0.25, 1, 5].map(SoloTone.weight), [1, 0.75, 0, 0])
    }

    /// 跟着滑动一点一点变，哪里都不跳。
    func testToneNeverJumps() {
        for step in 0..<1000 {
            let one = Double(step) / 100, two = one + 0.01
            XCTAssertLessThan(abs(SoloTone.opacity(one) - SoloTone.opacity(two)), 0.004)
            XCTAssertLessThanOrEqual(SoloTone.opacity(two), SoloTone.opacity(one) + 1e-9)
        }
    }

    // MARK: 回到最新的键

    func testArrowComesLateAndLeavesLater() {
        var arrow = SoloArrow()
        XCTAssertFalse(arrow.move(to: 110, isAllowed: true), "正好 110 还不出来")
        XCTAssertTrue(arrow.move(to: 111, isAllowed: true))
        XCTAssertTrue(arrow.isOut)
        XCTAssertFalse(arrow.move(to: 61, isAllowed: true), "还没回到 60 以内")
        XCTAssertTrue(arrow.isOut)
        XCTAssertTrue(arrow.move(to: 60, isAllowed: true))
        XCTAssertFalse(arrow.isOut)
        XCTAssertFalse(arrow.move(to: 100, isAllowed: true), "来回一点点不会又出来")
    }

    func testNoArrowWhenThereIsNothingToGoBackTo() {
        var arrow = SoloArrow()
        XCTAssertFalse(arrow.move(to: 400, isAllowed: false))
        arrow.move(to: 400, isAllowed: true)
        XCTAssertTrue(arrow.move(to: 400, isAllowed: false), "转盘一开就收走")
        XCTAssertFalse(arrow.isOut)
    }

    // MARK: 自己回到最新

    func testGoesHomeEightSecondsAfterTheLastTouch() {
        var homing = SoloHoming()
        homing.touch(true, at: 10)
        XCTAssertNil(homing.due(isListening: true, hasUnseen: true, isBusy: false), "手指还按着")
        homing.touch(false, at: 12)
        XCTAssertEqual(homing.due(isListening: true, hasUnseen: true, isBusy: false), 20)
        homing.touch(true, at: 15)
        homing.touch(false, at: 15.1)
        XCTAssertEqual(homing.due(isListening: true, hasUnseen: true, isBusy: false), 23.1, "碰一下就重新计时")
    }

    func testStaysWhenThereIsNoReasonToMove() {
        var homing = SoloHoming()
        homing.touch(false, at: 1)
        XCTAssertNil(homing.due(isListening: false, hasUnseen: true, isBusy: false), "已经停下了")
        XCTAssertNil(homing.due(isListening: true, hasUnseen: false, isBusy: false), "没有新句子")
        XCTAssertNil(homing.due(isListening: true, hasUnseen: true, isBusy: true), "菜单开着")
    }

    // MARK: 刻度出场

    func testRailGrowsOutwards() {
        XCTAssertEqual(SoloRail.delay(0), 0)
        XCTAssertEqual(SoloRail.delay(1), 0.058, accuracy: 1e-9)
        for step in 0..<14 { XCTAssertGreaterThan(SoloRail.delay(Double(step + 1)), SoloRail.delay(Double(step))) }
        XCTAssertEqual(SoloRail.delay(40), SoloRail.delay(14), "太远的一起出来")
        XCTAssertLessThan(SoloRail.delay(14) + SoloRail.length, 1.1)
    }

    // MARK: 滑动时的震动

    /// 慢慢滑下去：只在走到一半那一刻震一下，松手不再补。
    func testSlowSlideIsFeltOnce() {
        var feel = SlideFeel(isDown: false)
        let felt = stride(from: 0.0, through: 1, by: 0.05).compactMap { feel.move(to: $0) }
        XCTAssertEqual(felt, [.barDown])
        XCTAssertNil(feel.end(isDown: true))
    }

    /// 快甩，松手时还没过半：底栏真的会收，补一下。
    func testFlickIsFeltOnRelease() {
        var feel = SlideFeel(isDown: false)
        XCTAssertNil(feel.move(to: 0.3))
        XCTAssertEqual(feel.end(isDown: true), .barDown)
        XCTAssertNil(feel.end(isDown: true))
    }

    /// 滑了一点又放下，什么都没变，不震。
    func testNothingHappenedNothingFelt() {
        var feel = SlideFeel(isDown: false)
        XCTAssertNil(feel.move(to: 0.4))
        XCTAssertNil(feel.end(isDown: false))
    }

    /// 在一半附近来回晃，只有头一下。
    func testShakingAtTheLineIsNotABuzz() {
        var feel = SlideFeel(isDown: false)
        let felt = [0.48, 0.52, 0.47, 0.53, 0.4, 0.6, 0.38, 0.55].compactMap { feel.move(to: $0) }
        XCTAssertEqual(felt, [.barDown])
    }

    func testTurningBackForRealIsFeltAgain() {
        var feel = SlideFeel(isDown: false)
        XCTAssertEqual([0.6, 0.9, 0.5, 0.34, 0.5, 0.6, 0.66].compactMap { feel.move(to: $0) }, [.barDown, .barUp, .barDown])
    }

    /// 已经过了一半，又在退过线之前松手、底栏回来：手里要知道它回来了。
    func testLettingGoOnTheOtherSideIsFelt() {
        var feel = SlideFeel(isDown: false)
        XCTAssertEqual(feel.move(to: 0.55), .barDown)
        XCTAssertNil(feel.move(to: 0.45))
        XCTAssertEqual(feel.end(isDown: false), .barUp)
    }

    func testComingBackFromTheBottom() {
        var feel = SlideFeel(isDown: true)
        XCTAssertNil(feel.move(to: 0.7))
        XCTAssertEqual(feel.move(to: 0.49), .barUp)
    }

    /// 收和升一样重，只是一个闷、一个脆。
    func testDownIsDullerThanUp() {
        XCTAssertEqual(HandFeel.barDown.middle, [.tap(0, 0.35, 0.3)])
        XCTAssertEqual(HandFeel.barUp.middle, [.tap(0, 0.35, 0.7)])
    }

    // MARK: 底栏自己收、自己回来（单向那几条）

    func testSoloLetsTheBarGoALittleLater() {
        var rest = BarRest()
        rest.talkBegan(at: 10, soon: BarRest.soloSoon)
        XCTAssertFalse(rest.isDue(at: 10.21))
        XCTAssertTrue(rest.isDue(at: 10.22))
    }

    /// 停止说话：在最新一句，底栏马上回来。
    func testStoppingAtTheLatestBringsTheBarBack() {
        var rest = BarRest()
        rest.talkBegan(at: 10, soon: BarRest.soloSoon)
        XCTAssertTrue(rest.isDue(at: 11))
        XCTAssertTrue(rest.soloEnded(isAtLatest: true))
    }

    /// 还在翻旧的：先不出来，翻回最新一句才回来。
    func testStoppingWhileReadingWaitsForTheLatest() {
        var rest = BarRest()
        rest.talkBegan(at: 10, soon: BarRest.soloSoon)
        XCTAssertTrue(rest.isDue(at: 11))
        XCTAssertFalse(rest.returnsAtLatest, "还在说")
        XCTAssertFalse(rest.soloEnded(isAtLatest: false))
        XCTAssertTrue(rest.returnsAtLatest)
    }

    /// 底栏本来就在（刚点一下又停，或者自己拉出来了）：不用叫它回来。
    func testStoppingWithTheBarUpChangesNothing() {
        var rest = BarRest()
        rest.talkBegan(at: 10, soon: BarRest.soloSoon)
        XCTAssertFalse(rest.soloEnded(isAtLatest: true))
        XCTAssertNil(rest.reason)
        XCTAssertFalse(rest.isDue(at: 60))
    }
}

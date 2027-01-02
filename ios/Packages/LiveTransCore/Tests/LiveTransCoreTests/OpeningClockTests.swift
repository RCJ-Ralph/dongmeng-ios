import XCTest
@testable import LiveTransCore

final class OpeningClockTests: XCTestCase {
    /// 登录着打开，每帧真的隔 `gap` 秒；屏幕那边每帧最多报 0.05。回开场放完、主页露出来各用了几秒。
    private func open(every gap: Double) -> (shown: Double, over: Double) {
        var show = LoginShow(.home, phrases: LoginPhrase.unused), clock = OpeningClock()
        var now = 100.0, shown = 0.0
        while !show.isOver, now < 300 {
            now += gap
            var rest = clock.step(min(0.05, gap), at: now)
            while rest > 1e-6 {
                let step = min(rest, 1.0 / 60)
                show.step(step)
                rest -= step
            }
            if shown == 0, show.frame.home != nil { shown = now - 100 }
        }
        return (shown, now - 100)
    }

    /// 一秒只画得出 3 帧：原来要 20 多秒才放完。
    func testASlowPhoneStillGetsHome() {
        for gap in [0.1, 0.2, 1.0 / 3, 0.5] {
            let spent = open(every: gap)
            XCTAssertLessThan(spent.over, 5.6, "每帧隔 \(gap) 秒：放完")
            XCTAssertLessThan(spent.shown, 3.7, "每帧隔 \(gap) 秒：主页露出来")
        }
    }

    /// 一秒只有 1 帧：每帧最多补到半秒，也要走得完。
    func testEvenOneFrameASecondEnds() {
        XCTAssertLessThan(open(every: 1).over, 12)
    }

    /// 平常的手机：每一帧走多少和原来一样，一点不差。
    func testAUsualPhoneIsUntouched() {
        for gap in [1.0 / 120, 1.0 / 60, 1.0 / 30, 0.05] {
            var clock = OpeningClock(), now = 0.0
            for _ in 0..<600 {
                now += gap
                XCTAssertEqual(clock.step(gap, at: now), gap, accuracy: 1e-9)
            }
        }
    }

    /// 卡住一次、切走很久再回来：还是只走一小步，不会一下跳到头。
    func testOneLongStallDoesNotJump() {
        for stall in [0.8, 7, 3600] {
            var clock = OpeningClock()
            _ = clock.step(1.0 / 60, at: 10)
            _ = clock.step(1.0 / 60, at: 10 + 1.0 / 60)
            XCTAssertEqual(clock.step(0.05, at: 10 + stall), 0.05, accuracy: 1e-9)
            XCTAssertEqual(clock.step(1.0 / 60, at: 10 + stall + 1.0 / 60), 1.0 / 60, accuracy: 1e-9)
        }
    }
}

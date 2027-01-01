import CoreGraphics
import XCTest
@testable import LiveTransCore

/// 滑字幕带着底栏收、放。数值是画板「滑一滑就专注」的：110 走完，同一个方向先走满 8。
final class SlideFocusTests: XCTestCase {
    /// 每次走 `step`，走到 `end`。
    private func push(_ slide: inout SlideFocus, from start: Double = 0, to end: Double, step: Double = 2, sink: Double = 0) {
        let way = end > start ? step : -step
        for index in 1...Int((abs(end - start) / step).rounded()) { _ = slide.move(to: start + Double(index) * way, sink: sink) }
    }

    func testBarFollowsTheFinger() {
        var slide = SlideFocus()
        push(&slide, to: 8)
        XCTAssertNil(slide.share, "走满 8 以前底栏不动")
        push(&slide, from: 8, to: 63)
        XCTAssertEqual(slide.share ?? 0, 0.5, accuracy: 0.02)
        push(&slide, from: 63, to: 300)
        XCTAssertEqual(slide.share, 1, "收完就停住")
    }

    func testTurningBackHalfway() {
        var slide = SlideFocus()
        push(&slide, to: 80)
        let there = slide.share ?? 0
        push(&slide, from: 80, to: 72)
        XCTAssertEqual(slide.share, there, "刚反过来的 8 不算")
        push(&slide, from: 72, to: 0)
        XCTAssertEqual(slide.share ?? 1, there - 72 / 110, accuracy: 0.001, "跟着手指回来")
    }

    func testShakingDoesNothing() {
        var slide = SlideFocus()
        for index in 0..<60 { XCTAssertNil(slide.move(to: index % 2 == 0 ? 6 : 0, sink: 0)) }
    }

    /// 底栏正在自己走的时候按上来，从此刻接着走，不跳。
    func testPicksUpWhereTheBarIs() {
        var slide = SlideFocus()
        push(&slide, to: 10, sink: 0.4)
        XCTAssertEqual(slide.share ?? 0, 0.4 + 2 / 110, accuracy: 0.001)
    }

    func testWhereItGoesOnRelease() {
        func rest(_ place: Double, speed: Double = 0, canTurn: Bool = true, onLatest: Bool = false) -> Bool {
            var slide = SlideFocus()
            push(&slide, to: place)
            return slide.staysDown(speed: speed, sink: 0, canTurn: canTurn, onLatest: onLatest)
        }
        XCTAssertFalse(rest(40), "没过半，回来")
        XCTAssertTrue(rest(90), "过了半，收好")
        XCTAssertTrue(rest(30, speed: 600), "没过半，往上甩也收")
        XCTAssertFalse(rest(90, speed: -600), "过了半，往回甩就回来")
        XCTAssertTrue(rest(90, speed: -100), "很慢的不算甩")
        XCTAssertFalse(rest(90, onLatest: true), "停在最新一句，底栏回来")
        XCTAssertTrue(rest(90, canTurn: false, onLatest: true), "没有旧的可翻，收了就收着")
        XCTAssertTrue(SlideFocus().staysDown(speed: 0, sink: 1, canTurn: true, onLatest: false), "没推动过，原来怎样还怎样")
        XCTAssertFalse(SlideFocus().staysDown(speed: 900, sink: 0, canTurn: true, onLatest: false), "没走满 8 不算甩")
    }

    // MARK: - 底栏跟上去

    /// 没人推字幕时，底栏和原来一模一样，跟着进出专注那根弹簧走。
    func testBarMovesWithFocusWhenNobodyPushes() {
        var fan = KeyFan()
        for isFocused in [true, false] {
            for _ in 0..<90 {
                _ = fan.step(1.0 / 60, to: .init(isFocused: isFocused))
                XCTAssertEqual(fan.sink, fan.focus)
            }
            XCTAssertEqual(fan.sink, isFocused ? 1 : 0)
        }
    }

    func testBarStaysCloseToTheFinger() {
        var fan = KeyFan()
        for frame in 1...60 {
            let pushed = CGFloat(frame) / 60
            _ = fan.step(1.0 / 60, to: .init(isFocused: pushed > 0.5, pushed: pushed))
            XCTAssertLessThanOrEqual(fan.sink, pushed)
            XCTAssertLessThan(pushed - fan.sink, 0.05, "一秒推完，落后不到 5.5")
        }
        // 手指停住，底栏也停住，不接着算。
        var moves = true
        for _ in 0..<90 { moves = fan.step(1.0 / 60, to: .init(isFocused: true, pushed: 1)) }
        XCTAssertEqual(fan.sink, 1)
        XCTAssertFalse(moves, "停稳就歇")
    }

    /// 松手以后走完，不冲过头，也不回头。
    func testBarFinishesByItself() {
        for (last, isFocused) in [(0.3, false), (0.7, true), (0.3, true), (0.95, false)] {
            var fan = KeyFan()
            for frame in 1...12 { _ = fan.step(1.0 / 60, to: .init(pushed: CGFloat(last) * CGFloat(frame) / 12)) }
            let end: CGFloat = isFocused ? 1 : 0
            var before = fan.sink, frames = 0
            while fan.step(1.0 / 60, to: .init(isFocused: isFocused)), frames < 200 {
                frames += 1
                XCTAssertGreaterThanOrEqual(fan.sink, -0.001, "\(last)")
                XCTAssertLessThanOrEqual(fan.sink, 1.001, "\(last)")
                if frames > 12 { XCTAssertLessThanOrEqual(abs(end - fan.sink), abs(end - before) + 0.0001, "\(last) 第 \(frames) 帧") }
                before = fan.sink
            }
            XCTAssertEqual(fan.sink, end)
            XCTAssertLessThan(frames, 90, "\(last)：一秒半以内停稳")
        }
    }

    /// 单向：底栏先走，录音键和话筒晚半拍跟上，不冲过头。
    func testSoloKeysTrailTheBar() {
        var fan = KeyFan()
        var barHalf = 0, keysHalf = 0, frames = 0
        while fan.step(1.0 / 60, to: .init(isFocused: true, trails: true)), frames < 200 {
            frames += 1
            XCTAssertLessThanOrEqual(fan.focus, fan.sink + 0.001, "第 \(frames) 帧")
            XCTAssertLessThanOrEqual(fan.sink, 1.001)
            if barHalf == 0, fan.sink > 0.5 { barHalf = frames }
            if keysHalf == 0, fan.focus > 0.5 { keysHalf = frames }
        }
        XCTAssertEqual(barHalf, 8)
        XCTAssertEqual(keysHalf, 13)
        XCTAssertEqual(fan.sink, 1)
        XCTAssertEqual(fan.focus, 1)
        XCTAssertLessThan(frames, 90)
    }

    /// 单向：手指停在半路，底栏、录音键、话筒都停在那儿。
    func testSoloKeysFollowTheFinger() {
        var fan = KeyFan()
        var moves = true
        for _ in 0..<120 { moves = fan.step(1.0 / 60, to: .init(pushed: 0.4, trails: true)) }
        XCTAssertEqual(fan.sink, 0.4)
        XCTAssertEqual(fan.focus, 0.4)
        XCTAssertFalse(moves, "停稳就歇")
        for _ in 0..<120 { moves = fan.step(1.0 / 60, to: .init(trails: true)) }
        XCTAssertEqual(fan.sink, 0)
        XCTAssertEqual(fan.focus, 0)
        XCTAssertFalse(moves)
    }

    func testReduceMotionFollowsAtOnce() {
        var fan = KeyFan()
        _ = fan.step(1.0 / 60, to: .init(pushed: 0.4), isCalm: true)
        XCTAssertEqual(fan.sink, 0.4)
        _ = fan.step(1.0 / 60, to: .init(isFocused: true), isCalm: true)
        XCTAssertEqual(fan.sink, 1)
    }
}

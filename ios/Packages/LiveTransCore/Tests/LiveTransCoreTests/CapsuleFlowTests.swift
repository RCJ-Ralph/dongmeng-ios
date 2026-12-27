import XCTest
@testable import LiveTransCore

final class CapsuleFlowTests: XCTestCase {
    private func flow(_ count: Int, width: CGFloat = 150, isFace: Bool = false) -> CapsuleFlow {
        CapsuleFlow(widths: Array(repeating: width, count: count), isFace: isFace)
    }

    func testRows() {
        XCTAssertEqual([0, 1, 2, 5, 6, 8, 9, 12].map { flow($0).rows.count }, [0, 0, 1, 1, 2, 2, 3, 3])
        XCTAssertEqual(flow(12, isFace: true).rows.count, 1)
        XCTAssertEqual(flow(12).height, 148)
        XCTAssertEqual(flow(8).rows.map(\.cards), [[0, 2, 4, 6], [1, 3, 5, 7]])
    }

    func testTwoCardsSitStillInTheMiddle() {
        var two = flow(2)
        XCTAssertFalse(two.loops)
        XCTAssertEqual(two.frame(0, 0).minX, 393 - two.frame(0, 1).maxX, accuracy: 0.01)
        XCTAssertEqual(flow(2, isFace: true, width: 120).frame(0, 0).minX, 16)
        two.drift(10, share: 1)
        XCTAssertEqual(two, flow(2))
        // 两张名字都长，放不下就能滑。
        XCTAssertTrue(flow(2, width: 210).loops)
        XCTAssertTrue(flow(2, isFace: true, width: 150).loops)
    }

    /// 弹回来的路上又碰一下再放开，还是回到原位，不歪着停住。
    func testTwoCardsComeBackAfterASecondTouch() {
        var two = flow(2)
        two.grab(0)
        two.drag(120)
        two.release(speed: 0)
        for _ in 0..<4 { _ = two.step(1.0 / 60) }
        XCTAssertGreaterThan(two.frame(0, 0).minX, flow(2).frame(0, 0).minX + 1)
        two.grab(0)
        two.release(speed: 0)
        for _ in 0..<240 where two.isCoasting { _ = two.step(1.0 / 60) }
        XCTAssertEqual(two.frame(0, 0).minX, flow(2).frame(0, 0).minX, accuracy: 0.1)
    }

    private func flow(_ count: Int, isFace: Bool, width: CGFloat) -> CapsuleFlow { flow(count, width: width, isFace: isFace) }

    /// 不管滑到哪儿，屏幕上都没有缺口。
    func testAlwaysFillsTheScreen() {
        for count in 3...12 {
            for width in [118, 151.5, 240] as [CGFloat] {
                var all = flow(count, width: width)
                for step in 0..<60 {
                    all.drift(1.37, share: CGFloat(step % 3))
                    for row in all.rows.indices {
                        XCTAssertLessThanOrEqual(all.frame(row, 0).minX, 8.01)
                        XCTAssertGreaterThanOrEqual(all.frame(row, all.rows[row].count - 1).maxX, 385)
                    }
                }
            }
        }
    }

    func testNeighboursGoTheOtherWaySlower() {
        var all = flow(12)
        all.grab(1)
        let before = all.rows.indices.map(all.offset)
        all.drag(-20)
        let after = all.rows.indices.map(all.offset)
        XCTAssertEqual(after[1] - before[1], -20, accuracy: 0.01)
        XCTAssertEqual(after[0] - before[0], 12, accuracy: 0.01)
        XCTAssertEqual(after[2] - before[2], 12, accuracy: 0.01)
        all.release(speed: 0)
        while all.step(1 / 60) {}
        all.grab(2)
        let still = all.rows.indices.map(all.offset)
        all.drag(-20)
        XCTAssertEqual(all.offset(0) - still[0], -7, accuracy: 0.01)
    }

    /// 帧率不一样，滑出去一样远。
    func testFlingIsTheSameAtAnyFrameRate() {
        func far(_ rate: CGFloat) -> CGFloat {
            var all = flow(12, width: 900)
            all.grab(2)
            let start = all.offset(2)
            all.release(speed: -900)
            while all.step(1 / rate) {}
            // 一行首尾相接，挪过一整遍会回到原处：按一遍以内算。
            let period = all.rows[2].period
            return (all.offset(2) - start).truncatingRemainder(dividingBy: period) - (all.offset(2) > start ? period : 0)
        }
        XCTAssertEqual(far(30), far(120), accuracy: 3)
        XCTAssertEqual(far(60), -900 / 3.2, accuracy: 4)
    }

    func testFastRowOnlyStops() {
        var all = flow(9)
        all.grab(0)
        all.release(speed: 900)
        XCTAssertTrue(all.step(1 / 60))
        XCTAssertFalse(all.grab(0), "飞快时按一下只是停住")
        XCTAssertTrue(all.grab(0))
    }

    func testRevealShowsTheWholeCapsule() {
        for isFace in [false, true] {
            for card in 0..<12 {
                var all = flow(12, isFace: isFace)
                all.reveal(card)
                while all.step(1 / 60) {}
                let spot = all.shown(card)
                XCTAssertNotNil(spot)
                guard let spot else { continue }
                XCTAssertGreaterThanOrEqual(all.frame(spot.row, spot.place).minX, 15.7)
                XCTAssertLessThanOrEqual(all.frame(spot.row, spot.place).maxX, isFace ? 292.3 : 377.3)
                var now = flow(12, isFace: isFace)
                now.reveal(card, isInstant: true)
                XCTAssertFalse(now.isCoasting)
                XCTAssertNotNil(now.shown(card))
            }
        }
    }

    func testTouch() {
        let two = flow(2)
        let box = two.frame(0, 0)
        XCTAssertEqual(two.spot(at: CGPoint(x: box.midX, y: 20))?.card, 0)
        XCTAssertEqual(two.spot(at: CGPoint(x: box.midX, y: 56))?.card, 0, "底下一点也算")
        XCTAssertEqual(two.spot(at: CGPoint(x: box.minX - 13, y: 20))?.card, 0)
        XCTAssertNil(two.spot(at: CGPoint(x: box.minX - 15, y: 20)))
        XCTAssertNil(flow(1).spot(at: .zero))
    }

    func testDashLeavesAndComesBack() {
        var dash = CapsuleDash(rows: 3, isOut: false), time: CGFloat = 0
        dash.go(out: true)
        XCTAssertFalse(dash.isGone)
        while dash.step(1 / 120) { time += 1 / 120 }
        XCTAssertTrue(dash.isGone)
        XCTAssertEqual(dash.outs, [1, 1, 1])
        XCTAssertEqual(time, 0.25, accuracy: 0.02)
        dash.go(out: false)
        for _ in 0..<6 { _ = dash.step(1 / 60) }
        XCTAssertLessThan(dash.outs[2], dash.outs[0], "底下一行先回来")
        // 半路又要出去，从当下接着走。
        let half = dash.outs
        dash.go(out: true)
        _ = dash.step(0.0001)
        XCTAssertEqual(dash.outs[0], half[0], accuracy: 0.01)
    }

    /// 让位时每一枚都出得去；屏幕外的不会跟着冲进来。
    func testEverythingLeavesTheScreen() {
        for count in 2...12 {
            var all = flow(count)
            all.reveal(count / 2, isInstant: true)
            for stay in [nil, all.shown(count / 2)] {
                let exit = CapsuleExit(all, stay: stay)
                for row in all.rows.indices {
                    for place in 0..<all.rows[row].count {
                        let spot = CapsuleFlow.Spot(row: row, place: place, card: all.rows[row].card(place))
                        guard exit.sides[spot] != nil, spot != stay else { continue }
                        let box = all.frame(row, place).offsetBy(dx: exit.shift(spot, out: 1), dy: 0)
                        XCTAssertTrue(box.maxX <= 0 || box.minX >= 393)
                    }
                }
            }
        }
    }

    /// 两张卡拖到一半就让开：回来时还在原位，不歪着。
    func testTwoCardsComeBackStraight() {
        var flow = CapsuleFlow(widths: [120, 120], isFace: true)
        let home = flow.frame(0, 0)
        XCTAssertFalse(flow.rest())
        flow.grab(0)
        flow.drag(90)
        flow = flow.settled()
        XCTAssertNotEqual(flow.frame(0, 0), home)
        XCTAssertTrue(flow.rest())
        XCTAssertEqual(flow.frame(0, 0), home)
    }

    func testYieldStaysLeftOfTheMessage() {
        var give = CapsuleYield()
        let edge = CapsuleYield.edge(fan: 0, notice: 1)
        XCTAssertEqual(edge, 269)
        XCTAssertEqual(CapsuleYield.edge(fan: 0, notice: 0), 322)
        var left: CGFloat = 277, frames = 0
        while give.step(1 / 60, edge: edge, left: left, isOpen: true), frames < 600 {
            XCTAssertLessThanOrEqual(edge + give.push, left - 7.9)
            left = max(80, left - 12)
            frames += 1
        }
        XCTAssertEqual(give.push, -283)
        while give.step(1 / 60, edge: edge, left: nil, isOpen: false), frames < 1200 { frames += 1 }
        XCTAssertEqual(give.push, 0)
    }
}

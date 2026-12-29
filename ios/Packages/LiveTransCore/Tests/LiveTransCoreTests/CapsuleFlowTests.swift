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

    /// 飞回来的后半段，按看到的位置点得到；前半段点不到。比停稳早 0.2 秒以上。
    func testCardsCanBeTappedJustBeforeTheyLand() throws {
        for (count, isFace) in [(5, true), (9, false), (2, true)] {
            let all = flow(count, width: 120, isFace: isFace), exit = CapsuleExit(all)
            for row in all.rows.indices {
                var dash = CapsuleDash(rows: all.rows.count, isOut: true), time = 0.0, first: Double?
                let y = all.frame(row, 0).midY
                dash.go(out: false)
                while dash.step(1 / 120) {
                    time += 1.0 / 120
                    for (spot, _) in exit.sides where spot.row == row {
                        let shift = exit.shift(spot, out: dash.outs[row])
                        let hit = exit.spot(at: CGPoint(x: all.frame(row, spot.place).midX + shift, y: y), in: all, dash)
                        if dash.outs[row] > 0.15 {
                            XCTAssertNil(hit, "还远着")
                        } else {
                            first = first ?? time
                            XCTAssertEqual(hit?.spot, spot)
                            XCTAssertEqual(hit?.shift ?? 0, shift, accuracy: 0.001)
                        }
                    }
                }
                let early = time - (try XCTUnwrap(first))
                XCTAssertGreaterThan(early, 0.2, "\(count) 张第 \(row) 行")
            }
        }
    }

    /// 往外走的时候点不到；两张中间的空当、卡外面也点不到别的。
    func testLeavingCardsCannotBeTapped() {
        let all = flow(5, width: 120, isFace: true), exit = CapsuleExit(all)
        var dash = CapsuleDash(rows: 1, isOut: false)
        dash.go(out: true)
        _ = dash.step(0.01)
        XCTAssertLessThan(dash.outs[0], 0.15)
        XCTAssertNil(exit.spot(at: CGPoint(x: 60, y: 20), in: all, dash))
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

    // MARK: - 单向的几行合成面对面的一行

    private static let mixed: [CGFloat] = [151, 137, 165, 151, 182, 137, 150, 196, 139, 151, 170, 144, 158]

    private func merge(_ count: Int, selected: Int?, toFace: Bool = true, drag: CGFloat = 0, limit: Int = 3) -> CapsuleMerge? {
        let widths = Array(Self.mixed.prefix(count))
        var flow = CapsuleFlow(widths: widths, isFace: !toFace, limit: limit)
        if let selected { flow.reveal(selected, isInstant: true) }
        if drag != 0 {
            flow.grab(0)
            flow.drag(drag)
        }
        return CapsuleMerge(from: flow, to: CapsuleFlow(widths: widths, isFace: toFace, limit: limit), selected: selected, duration: 0.9)
    }

    /// 这一套此刻露在屏幕上的每一枚，`y` 从最底下一行量。
    private func seen(_ flow: CapsuleFlow) -> [(card: Int, box: CGRect)] {
        flow.rows.indices.flatMap { row in
            (0..<flow.rows[row].count).map { (flow.rows[row].card($0), flow.frame(row, $0).offsetBy(dx: 0, dy: CapsuleFlow.height - flow.height)) }
        }.filter { $0.1.maxX > 0.5 && $0.1.minX < flow.page - 0.5 }
    }

    /// 两头都和真的那几行严丝合缝：露着的每一枚不多不少正好有一枚接着，换过去看不出来。
    func testMergeStartsAndEndsExactlyOnTheRows() throws {
        for count in 3...13 {
            for selected in [0, count / 2, count - 1] {
                for toFace in [true, false] {
                    for drag in [0, -217, 340] as [CGFloat] {
                        let merge = try XCTUnwrap(merge(count, selected: selected, toFace: toFace, drag: drag))
                        for (flow, side) in [(merge.solo, \CapsuleMerge.Item.solo), (merge.face, \CapsuleMerge.Item.face)] {
                            for (card, box) in seen(flow) {
                                let same = merge.items.filter { $0.card == card && abs($0[keyPath: side].x - box.minX) < 0.01 && abs($0[keyPath: side].y - box.minY) < 0.01 }
                                XCTAssertEqual(same.count, 1, "\(count) 张，选第 \(selected) 张")
                            }
                        }
                        XCTAssertEqual(merge.items.last?.card, selected)
                    }
                }
            }
        }
    }

    /// 走的路上谁也不压着谁；正在用的那张一直露着。
    func testMergeNeverOverlaps() throws {
        for count in 3...13 {
            for selected in 0..<count {
                var merge = try XCTUnwrap(merge(count, selected: selected, limit: count % 2 == 0 ? 3 : 2))
                while merge.step(1.0 / 60) {
                    let boxes = merge.items.map { CGRect(origin: merge.origin($0), size: CGSize(width: $0.width, height: CapsuleFlow.height)) }
                        .filter { $0.maxX > 0 && $0.minX < CapsuleFlow.pageWidth }
                    for (index, box) in boxes.enumerated() {
                        for other in boxes[..<index] {
                            let both = box.intersection(other)
                            XCTAssertLessThan(both.isNull ? 0 : both.width * both.height, 60, "\(count) 张，选第 \(selected) 张，走到 \(merge.share)")
                        }
                    }
                    let own = merge.items.filter { $0.card == selected }.map { merge.origin($0).x }
                    XCTAssertTrue(own.contains { $0 > -1 && $0 < CapsuleFlow.pageWidth - 60 })
                }
                XCTAssertEqual(merge.share, 1)
            }
        }
    }

    /// 半路又切回来：从眼前的位置收住、往回走，一帧也不跳。
    func testMergeTurnsBackWithoutAJump() throws {
        for wait in [1, 9, 20, 34, 50] {
            var merge = try XCTUnwrap(merge(8, selected: 1))
            for _ in 0..<wait { _ = merge.step(1.0 / 60) }
            var last = merge.items.map(merge.origin), frames = 0
            merge.turn(toFace: false, duration: 0.8)
            while merge.step(1.0 / 60), frames < 200 {
                let now = merge.items.map(merge.origin)
                for (a, b) in zip(last, now) { XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 24, "等了 \(wait) 帧") }
                last = now
                frames += 1
            }
            XCTAssertLessThan(frames, 200)
            XCTAssertEqual(merge.share, 0)
            XCTAssertFalse(merge.flow.isFace)
        }
    }

    func testMergeTakesAsLongAsTheGreeting() throws {
        var merge = try XCTUnwrap(merge(12, selected: 4)), frames = 1
        while merge.step(1.0 / 60) { frames += 1 }
        XCTAssertEqual(Double(frames) / 60, 0.9, accuracy: 0.034)
    }

    /// 两张不循环的也能变；没选中的以正中那张为准；卡不一样、两边不是一套的不硬变。
    func testMergeOnlyWhenBothSidesMatch() throws {
        let two = try XCTUnwrap(CapsuleMerge(from: flow(2, width: 120), to: flow(2, width: 120, isFace: true), selected: 1, duration: 0.9))
        XCTAssertEqual(two.items.count, 2)
        XCTAssertNotNil(merge(8, selected: nil))
        XCTAssertNil(CapsuleMerge(from: flow(2, width: 150), to: flow(2, width: 150, isFace: true), selected: 1, duration: 0.9))
        XCTAssertNil(CapsuleMerge(from: flow(8), to: flow(7, isFace: true), selected: 1, duration: 0.9))
        XCTAssertNil(CapsuleMerge(from: flow(8), to: flow(8), selected: 1, duration: 0.9))
        XCTAssertNil(CapsuleMerge(from: flow(0), to: flow(0, isFace: true), selected: nil, duration: 0.9))
    }
}

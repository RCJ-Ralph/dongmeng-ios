import XCTest
@testable import LiveTransCore

/// 单向右上角：提醒在右，耳机在左，像水滴一样分开合上（2026-12-31 Ralph 定）。
final class SoloNoticeMotionTests: XCTestCase {
    private typealias Goal = SoloNoticeMotion.Goal

    private let ear = CapsuleNotice.headphones(HeadphoneFace(use: .onlyMe, layout: .solo))
    private let right: CGFloat = 377

    private func goal(_ notice: CapsuleNotice? = nil, isOpen: Bool = false, length: CGFloat = 200, hasEar: Bool = false,
                      isEarOpen: Bool = false, fits: Bool = true) -> Goal {
        Goal(notice: notice, isOpen: isOpen, length: length, ear: hasEar ? ear : nil, isEarOpen: isEarOpen, earLength: 146, fits: fits)
    }

    private func pose(_ motion: SoloNoticeMotion) -> SoloNoticePose { SoloNoticePose(motion, right: right, y: 82) }

    /// 一帧一帧走到停，每一帧都看一眼。
    private func drive(_ motion: inout SoloNoticeMotion, to goal: Goal, _ name: String, isCalm: Bool = false,
                       _ look: (SoloNoticeMotion) -> Void = { _ in }) {
        for _ in 0..<240 {
            let moves = motion.step(1.0 / 60, to: goal, isCalm: isCalm)
            look(motion)
            if !moves { return }
        }
        XCTFail("\(name)：4 秒还没停")
    }

    private func check(_ range: ClosedRange<CGFloat>?, _ from: CGFloat, _ to: CGFloat, _ name: String, line: UInt = #line) {
        guard let range else { return XCTFail("\(name)：没有", line: line) }
        XCTAssertEqual(range.lowerBound, from, accuracy: 0.1, name, line: line)
        XCTAssertEqual(range.upperBound, to, accuracy: 0.1, name, line: line)
    }

    /// 只有提醒：原地由小变大，成形了才拉长；收的时候先缩成圆，再原地变小。右端一直不动。
    func testNoticeGrowsInPlace() {
        var motion = SoloNoticeMotion()
        drive(&motion, to: goal(.saved, isOpen: true), "出来") {
            if $0.out < 0.7 { XCTAssertEqual($0.open, 0, accuracy: 0.001, "还没成形就拉长了") }
            XCTAssertEqual(pose($0).notice?.upperBound ?? 0, right, accuracy: 0.001)
            XCTAssertEqual(pose($0).anchor.x, 355)
        }
        check(pose(motion).notice, 177, 377, "拉开以后")
        XCTAssertEqual(pose(motion).scale, 1, accuracy: 0.001)
        var last = motion
        drive(&motion, to: goal(), "收回") {
            if last.open > 0.15 { XCTAssertGreaterThan($0.out, 0.98, "还没缩成圆就变小了") }
            last = $0
        }
        XCTAssertTrue(motion.isEmpty)
        XCTAssertEqual(motion.out, 0)
        XCTAssertTrue(pose(motion).blobs.isEmpty)
    }

    /// 只有耳机：自己待在最边上。
    func testEarAloneSitsAtTheEdge() {
        var motion = SoloNoticeMotion()
        drive(&motion, to: goal(hasEar: true, isEarOpen: true), "连上")
        check(pose(motion).ear, 231, 377, "说那一句")
        drive(&motion, to: goal(hasEar: true), "收成圆")
        check(pose(motion).ear, 333, 377, "小圆")
        XCTAssertNil(pose(motion).notice)
        XCTAssertFalse(motion.isPair)
    }

    /// 连上耳机：从提醒身上分出来，先连着再断开，停在左边 56；拔掉再合回去，提醒一直没动。
    func testEarSplitsFromTheNoticeAndMelts() {
        var motion = SoloNoticeMotion(settled: goal(.saved)), joined = 0, last: CGFloat = 355
        drive(&motion, to: goal(.saved, hasEar: true), "分开") {
            if $0.isPair, pose($0).blobs.count == 1 { joined += 1 }
            check(pose($0).notice, 333, 377, "提醒不动")
            XCTAssertEqual(pose($0).noticeIcon, 1, accuracy: 0.001, "先在的那个图标一直亮着")
            let x = (pose($0).ear?.upperBound ?? right) - 22
            XCTAssertLessThan(abs(x - last), 9, "一帧跳太远")
            last = x
        }
        XCTAssertGreaterThan(joined, 5, "没看到连着的样子")
        XCTAssertEqual(pose(motion).blobs.count, 2)
        check(pose(motion).ear, 277, 321, "分开以后")
        XCTAssertEqual(pose(motion).earIcon, 1, accuracy: 0.001)
        joined = 0
        drive(&motion, to: goal(.saved), "合回") {
            if $0.isPair, pose($0).blobs.count == 1 { joined += 1 }
            check(pose($0).notice, 333, 377, "提醒不动")
        }
        XCTAssertGreaterThan(joined, 5)
        XCTAssertNil(motion.ear)
        XCTAssertFalse(motion.isPair)
        XCTAssertEqual(pose(motion).blobs.count, 1)
    }

    /// 来了提醒：从耳机右边长出来，把它推开。
    func testNoticePushesTheEarAway() {
        var motion = SoloNoticeMotion(settled: goal(hasEar: true)), nearest: CGFloat = 99
        drive(&motion, to: goal(.saved, isOpen: true, hasEar: true), "来了") {
            XCTAssertEqual(pose($0).earIcon, 1, accuracy: 0.001)
            if $0.open > 0.02 { nearest = min(nearest, $0.apart) }
        }
        XCTAssertGreaterThanOrEqual(nearest, SoloNoticeMotion.nearest - 0.001)
        XCTAssertLessThan(nearest, 44, "没有贴上去推")
        check(pose(motion).notice, 177, 377, "提醒")
        check(pose(motion).ear, 121, 165, "耳机")
        var farthest: CGFloat = 0
        drive(&motion, to: goal(.saved, hasEar: true), "收成圆") { farthest = max(farthest, $0.apart) }
        XCTAssertGreaterThan(farthest, 60, "没有跟在后面回来")
        XCTAssertLessThanOrEqual(farthest, SoloNoticeMotion.farthest + 0.001)
        check(pose(motion).notice, 333, 377, "提醒圆")
        check(pose(motion).ear, 277, 321, "耳机圆")
        drive(&motion, to: goal(hasEar: true), "提醒没了")
        check(pose(motion).ear, 333, 377, "耳机回到最边上")
        XCTAssertNil(motion.notice)
    }

    /// 放不下时耳机先合进去，缩成圆以后才分出来。
    func testEarMeltsInWhenThereIsNoRoom() {
        XCTAssertTrue(SoloNoticeMotion.fits(249, in: 305))
        XCTAssertFalse(SoloNoticeMotion.fits(250, in: 305))
        var motion = SoloNoticeMotion(settled: goal(.saved, hasEar: true))
        drive(&motion, to: goal(.saved, isOpen: true, length: 280, hasEar: true, fits: false), "拉开") {
            if $0.isPair, $0.apart > 16.5 { XCTAssertLessThan($0.open, 0.02, "还没合进去就拉长了") }
        }
        XCTAssertNil(motion.ear)
        check(pose(motion).notice, 97, 377, "提醒")
        drive(&motion, to: goal(.saved, length: 280, hasEar: true, fits: false), "收成圆") {
            if $0.isPair { XCTAssertLessThan($0.open, 0.2, "从半长的胶囊上甩出去了") }
        }
        check(pose(motion).ear, 277, 321, "耳机又分出来")
    }

    /// 只有耳机、来的提醒又放不下：还是那个圆，换了图标再拉开。
    func testTheSameCircleChangesWhenThereIsNoRoom() {
        var motion = SoloNoticeMotion(settled: goal(hasEar: true))
        drive(&motion, to: goal(.saved, isOpen: true, length: 280, hasEar: true, fits: false), "换") {
            XCTAssertEqual($0.out, 1, accuracy: 0.001, "圆不该缩回去")
            XCTAssertFalse($0.isPair)
        }
        XCTAssertEqual(motion.notice, .saved)
        XCTAssertNil(motion.ear)
    }

    /// 两个一起没了：先合成一个，再原地变小。
    func testBothLeaveTogether() {
        var motion = SoloNoticeMotion(settled: goal(.saved, hasEar: true))
        drive(&motion, to: goal(), "都没了") { if $0.isPair { XCTAssertEqual($0.out, 1, accuracy: 0.001) } }
        XCTAssertTrue(motion.isEmpty)
    }

    /// 换一种提醒时不收回去，只换字、变长短。
    func testChangesWordsInPlace() {
        for hasEar in [false, true] {
            var motion = SoloNoticeMotion(settled: goal(.saved, isOpen: true, hasEar: hasEar))
            guard let next = CapsuleNotice.usage(percent: 82) else { return XCTFail("没有这一种") }
            drive(&motion, to: goal(next, isOpen: true, length: 150, hasEar: hasEar), "换字") {
                XCTAssertEqual($0.out, 1, accuracy: 0.001)
                XCTAssertGreaterThan($0.open, 0.9)
            }
            XCTAssertEqual(motion.notice, next)
            XCTAssertEqual(motion.length, 150, accuracy: 0.5)
            XCTAssertEqual(motion.ink, 1)
        }
    }

    /// 半路改主意：从当下的样子接着走，两头都不跳。
    func testTurnsBackHalfway() {
        let goals = [goal(.saved, isOpen: true, hasEar: true), goal(hasEar: true), goal(.saved, isOpen: true), goal(.saved, hasEar: true), goal()]
        for frames in [3, 7, 12, 20] {
            var motion = SoloNoticeMotion(settled: goal(.saved, hasEar: true)), before: ClosedRange<CGFloat>?
            for next in goals + goals {
                for _ in 0..<frames {
                    _ = motion.step(1.0 / 60, to: next)
                    let now = pose(motion).notice
                    if let before, let now { XCTAssertLessThan(abs(now.lowerBound - before.lowerBound), 22, "\(frames) 帧换一次时跳了") }
                    before = now
                    for blob in pose(motion).blobs {
                        XCTAssertTrue(blob.outline.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.x < 378 })
                    }
                }
            }
            drive(&motion, to: goal(), "\(frames) 帧换一次以后收回")
            XCTAssertTrue(motion.isEmpty)
        }
    }

    /// 停稳以后画的，和点按用的是同一段。
    func testTouchesMatchWhatIsDrawn() {
        let goals: [Goal] = [
            goal(.saved), goal(.saved, isOpen: true), goal(hasEar: true), goal(hasEar: true, isEarOpen: true),
            goal(.saved, hasEar: true), goal(.saved, isOpen: true, hasEar: true), goal(.saved, hasEar: true, isEarOpen: true),
            goal(.saved, isOpen: true, length: 280, hasEar: true, fits: false),
        ]
        for each in goals {
            let drawn = pose(SoloNoticeMotion(settled: each)), touched = each.places(right: right)
            XCTAssertEqual(drawn.notice, touched.notice)
            XCTAssertEqual(drawn.ear, touched.ear)
        }
    }

    /// 减弱动态效果：直接换位置，只淡入淡出。
    func testCalmOnlyFades() {
        var motion = SoloNoticeMotion(settled: goal(.saved), isCalm: true)
        drive(&motion, to: goal(.saved, isOpen: true, hasEar: true), "来", isCalm: true) {
            check(pose($0).notice, 177, 377, "提醒")
            check(pose($0).ear, 121, 165, "耳机")
        }
        XCTAssertEqual(pose(motion).opacities, [1, 1])
        drive(&motion, to: goal(), "走", isCalm: true) { XCTAssertEqual(pose($0).scale, 1) }
        XCTAssertTrue(motion.isEmpty)
    }

    /// 菜单打开时收得更快。
    func testHurriesAway() {
        var usual = SoloNoticeMotion(settled: goal(.saved, isOpen: true)), quick = usual
        var fast = goal()
        fast.haste = 0.7
        for _ in 0..<8 {
            _ = usual.step(1.0 / 60, to: goal())
            _ = quick.step(1.0 / 60, to: fast)
        }
        XCTAssertLessThan(quick.open, usual.open)
    }
}

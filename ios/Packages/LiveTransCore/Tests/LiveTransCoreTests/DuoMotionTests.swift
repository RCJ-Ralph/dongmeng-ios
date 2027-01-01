import XCTest
@testable import LiveTransCore

final class DuoMotionTests: XCTestCase {
    private func run(_ motion: inout DuoMotion, to goal: DuoMotion.Goal, seconds: Double = 3, isCalm: Bool = false) -> Double {
        var time = 0.0
        while time < seconds {
            time += 1.0 / 60
            if !motion.step(1.0 / 60, to: goal, isCalm: isCalm) { return time }
        }
        return time
    }

    /// 讨论时底栏和原来一模一样：右边只有我的话筒，左边那条不动，录音键在。
    func testDiscussionLooksExactlyAsBefore() {
        let pose = DuoBarPose(DuoMotion())
        XCTAssertEqual(pose.near, 343.51, accuracy: 0.001)
        XCTAssertEqual(pose.far, pose.near, accuracy: 0.001)
        XCTAssertEqual(pose.radius, 32.5)
        XCTAssertEqual(pose.slotOpacity, 0)
        XCTAssertEqual(pose.farOpacity, 0)
        XCTAssertEqual(pose.ringOpacity, 0)
        XCTAssertEqual(pose.slotOffset, 0)
        XCTAssertEqual(pose.recordOpacity, 1)
        XCTAssertEqual(pose.recordOffset, 0)
        XCTAssertEqual(pose.leftNotch, 1)
        XCTAssertEqual(pose.rightNotch, 1)
    }

    /// 短频快：两枚话筒并排，和左边那条底槽不碰到，都在屏幕里；左手时整个对调。
    func testBarInBothHands() {
        for isLeft in [false, true] {
            let pose = DuoBarPose(DuoMotion(settled: .init(isSpread: true, isRound: true, isLeft: isLeft)))
            XCTAssertEqual(abs(pose.near - pose.far), 105.9, accuracy: 0.01)
            XCTAssertEqual(pose.far < pose.near, !isLeft)
            XCTAssertEqual(pose.slotOpacity, 1)
            XCTAssertEqual(pose.farOpacity, 1, accuracy: 0.001)
            XCTAssertEqual(pose.recordOpacity, 0)
            XCTAssertEqual(pose.leftNotch, isLeft ? 1 : 0)
            XCTAssertEqual(pose.rightNotch, isLeft ? 0 : 1)
            XCTAssertEqual(pose.ring, pose.near, accuracy: 0.01)
            let half: CGFloat = 66.485 / 2
            let mics = (min(pose.near, pose.far) - half)...(max(pose.near, pose.far) + half)
            let modes = (196.26 + pose.slotOffset - 169.906 / 2)...(196.26 + pose.slotOffset + 169.906 / 2)
            XCTAssertFalse(mics.overlaps(modes))
            for edge in [mics.lowerBound, modes.lowerBound] { XCTAssertGreaterThan(edge, 12) }
            for edge in [mics.upperBound, modes.upperBound] { XCTAssertLessThan(edge, 381) }
        }
    }

    /// 转盘展开时两枚并回一枚，左边那条回到正中。
    func testBarFoldsWhenTheDialOpens() {
        let pose = DuoBarPose(DuoMotion(settled: .init(isSpread: true, side: 0)), dial: 1)
        XCTAssertEqual(pose.far, pose.near, accuracy: 0.001)
        XCTAssertEqual(pose.slotOpacity, 0)
        XCTAssertEqual(pose.slotOffset, 0)
    }

    func testRingAndIconsFollowWhoTalks() {
        let pose = DuoBarPose(DuoMotion(settled: .init(isSpread: true, side: 1, heat: 1)))
        XCTAssertEqual(pose.ring, pose.far, accuracy: 0.01)
        XCTAssertEqual(pose.farLit, 1)
        XCTAssertEqual(pose.nearLit, 0)
        XCTAssertEqual(pose.heat, 1)
    }

    /// 都会停稳，不会一直占着处理器；半路反悔从当下的位置接着走，不跳。
    func testEverythingComesToRest() {
        var motion = DuoMotion()
        XCTAssertLessThan(run(&motion, to: .init(isSpread: true, isRound: true, isFlipped: true, isLeft: true, side: 1, heat: 1)), 1.6)
        XCTAssertEqual(motion, DuoMotion(settled: .init(isSpread: true, isRound: true, isFlipped: true, isLeft: true, side: 1, heat: 1)))
        _ = run(&motion, to: .init(), seconds: 0.2)
        let half = motion.spread
        XCTAssertTrue((0.01..<0.99).contains(half))
        _ = motion.step(1.0 / 120, to: .init(isSpread: true))
        XCTAssertEqual(motion.spread, half, accuracy: 0.08)
        XCTAssertLessThan(run(&motion, to: .init()), 1.6)
        XCTAssertEqual(motion, DuoMotion())
    }

    /// 圈跟着手指时只差一点点；刚过界线那一下是吸过去的，0.4 秒内到。
    func testRingFollowsTheFinger() {
        var motion = DuoMotion(settled: .init(isSpread: true))
        for step in 1...20 { _ = motion.step(1.0 / 60, to: .init(isSpread: true, side: Double(step) * 0.02, isTracking: true, heat: 1)) }
        XCTAssertEqual(motion.side, 0.4, accuracy: 0.06)
        for _ in 0..<24 { _ = motion.step(1.0 / 60, to: .init(isSpread: true, side: 1, heat: 1)) }
        XCTAssertEqual(motion.side, 1, accuracy: 0.05)
    }

    /// 变蓝马上就到：0.15 秒内。
    func testRingTurnsBlueAtOnce() {
        var motion = DuoMotion(settled: .init(isSpread: true))
        for _ in 0..<9 { _ = motion.step(1.0 / 60, to: .init(isSpread: true, heat: 1)) }
        XCTAssertGreaterThan(motion.heat, 0.95)
    }

    /// 顿一下：往那边探一点就回来，不会跑过去。
    func testNudgesComeBack() {
        for (speed, isToward) in [(DuoMotion.peek, true), (DuoMotion.refuse, false)] {
            var motion = DuoMotion(settled: .init(isSpread: true)), farthest = 0.0
            motion.nudge(speed)
            for _ in 0..<120 {
                _ = motion.step(1.0 / 60, to: .init(isSpread: true))
                if abs(motion.side) > abs(farthest) { farthest = motion.side }
            }
            XCTAssertEqual(farthest > 0, isToward)
            XCTAssertGreaterThan(abs(farthest), 0.05)
            XCTAssertLessThan(abs(farthest), 0.45)
            XCTAssertEqual(motion, DuoMotion(settled: .init(isSpread: true)))
        }
    }

    func testCalmGoesStraightThere() {
        var motion = DuoMotion()
        let goal = DuoMotion.Goal(isSpread: true, isRound: true, side: 1, heat: 1)
        XCTAssertTrue(motion.step(1.0 / 60, to: goal, isCalm: true))
        XCTAssertEqual(motion, DuoMotion(settled: goal))
        XCTAssertFalse(motion.step(1.0 / 60, to: goal, isCalm: true))
    }

    // MARK: 左上角那一枚

    func testKeyShrinksFromCapsuleToCircle() {
        XCTAssertEqual(FlipMic(round: 0).width, 96)
        XCTAssertEqual(FlipMic(round: 1).width, 44)
        XCTAssertFalse(FlipMic(round: 0).isFlat)
        XCTAssertTrue(FlipMic(round: 1).isFlat)
    }

    /// 讨论那一头和现在的对方话筒（图标倒过来，21 见方、24 视框）画得一样。
    func testMicEndMatchesTheIconInUse() {
        let art = FlipMic(round: 0), z: CGFloat = 0.875
        func on(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 12 + (x - 12) * z, y: 12 + (y - 12) * z) }
        XCTAssertEqual(art.lineWidth, 1.846 * 0.875, accuracy: 0.001)
        // 话筒身：正着是 9…15 × 2…15，倒过来是 9…22。
        XCTAssertEqual(art.body.minX, on(9, 9).x, accuracy: 0.01)
        XCTAssertEqual(art.body.minY, on(9, 9).y, accuracy: 0.01)
        XCTAssertEqual(art.body.maxY, on(9, 22).y, accuracy: 0.01)
        XCTAssertEqual(art.corner, 3 * z, accuracy: 0.01)
        // 短杆：19…22 倒过来是 2…5。
        XCTAssertEqual(art.stem.map(\.y).min() ?? 0, on(12, 2).y, accuracy: 0.01)
        XCTAssertEqual(art.stem.map(\.y).max() ?? 0, on(12, 5).y, accuracy: 0.01)
        // 外弧：两头垂到 14，最高处 5。
        XCTAssertEqual(art.arc.first?.y ?? 0, on(5, 14).y, accuracy: 0.01)
        XCTAssertEqual(art.arc.last?.y ?? 0, on(19, 14).y, accuracy: 0.01)
        XCTAssertEqual(art.arc.map(\.y).min() ?? 0, on(12, 5).y, accuracy: 0.03)
    }

    /// 变的一路上线条是连着走的，没有哪一帧跳。
    func testStrokesMoveWithoutJumps() {
        var last = FlipMic(round: -0.08)
        for step in -7...106 {
            let next = FlipMic(round: Double(step) / 100)
            XCTAssertLessThan(abs(next.width - last.width), 0.7)
            XCTAssertLessThan(hypot(next.stem[0].x - last.stem[0].x, next.stem[0].y - last.stem[0].y), 0.8)
            let a = next.arc[next.arc.count - 1], b = last.arc[last.arc.count - 1]
            XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 0.8)
            for point in next.arc + next.stem { XCTAssertTrue((0...24).contains(point.x) && (0...24).contains(point.y)) }
            last = next
        }
    }

    // MARK: 小键

    /// 平时也有第三枚（换用法），离商标键两格；老的两枚位置不变。
    func testSwitchPetalSitsAtTheFarLeft() {
        let row: (CGFloat) -> NoticeRow = { focus in
            NoticeRow(bend: PanelBend(0), ring: 0, size: CGSize(width: 393, height: 852), unit: 1, inset: 16, focus: focus)
        }
        let plain = KeyFanPose(KeyFan(settled: .init(isOpen: true)), isOpen: true, row: row)
        let more = KeyFanPose(KeyFan(settled: .init(isOpen: true, hasSwitch: true)), isOpen: true, row: row)
        XCTAssertEqual(plain.keys.count, 2)
        XCTAssertEqual(more.keys.count, 3)
        for (a, b) in zip(plain.keys, more.keys) { XCTAssertEqual(a.center, b.center) }
        XCTAssertEqual(more.center.x - more.keys[2].center.x, 112, accuracy: 0.5)
        XCTAssertEqual(more.keys[2].time, 0)
        XCTAssertTrue(more.keys.allSatisfy(\.isReady))
        // 按住长出缩放键那一种还是只有一枚。
        XCTAssertEqual(KeyFanPose(KeyFan(settled: .init(isOpen: true, isHolding: true, hasSwitch: true)), isOpen: true, row: row).keys.count, 1)
    }

    /// 讨论里正上方没有键：另外两枚位置不变，往上滑什么都选不中，也不留一块白。
    func testNoTopPetalInTalk() {
        let row: (CGFloat) -> NoticeRow = { focus in
            NoticeRow(bend: PanelBend(0), ring: 0, size: CGSize(width: 393, height: 852), unit: 1, inset: 16, focus: focus)
        }
        let all = KeyFanPose(KeyFan(settled: .init(isOpen: true, hasSwitch: true)), isOpen: true, row: row)
        let goal = KeyFan.Goal(isOpen: true, hasSwitch: true, hasTop: false)
        let two = KeyFanPose(KeyFan(settled: goal), isOpen: true, row: row)
        XCTAssertEqual(two.keys.map(\.petal), [.menu, .record])
        XCTAssertEqual(two.keys.map(\.center), all.keys.dropFirst().map(\.center))
        XCTAssertEqual(two.white, 0)
        XCTAssertNil(KeyFanPose.target(dx: 0, dy: -56, count: 3, isHolding: false, hasTop: false))
        XCTAssertEqual(KeyFanPose.target(dx: 56, dy: 0, count: 3, isHolding: false, hasTop: false), .menu)
        // 从收着走到展开、再收回去：正上方一直没有东西，另外两枚照样到位、照样收干净。
        var fan = KeyFan()
        for _ in 0..<120 {
            _ = fan.step(1.0 / 60, to: goal)
            XCTAssertEqual(fan.out(.zoom), 0)
        }
        XCTAssertEqual(fan.out(.menu), 1)
        XCTAssertEqual(fan.out(.record), 1)
        XCTAssertFalse(fan.step(1.0 / 60, to: goal), "停稳了就歇")
        let shut = KeyFan.Goal(hasSwitch: true, hasTop: false)
        for _ in 0..<120 {
            _ = fan.step(1.0 / 60, to: shut)
            XCTAssertEqual(fan.out(.zoom), 0)
        }
        XCTAssertFalse(fan.isOut)
        XCTAssertFalse(fan.step(1.0 / 60, to: shut))
    }

    /// 短频快时正上方是录音键，不变白；录音时外面那圈要等键出来才亮。
    func testTopPetalIsGreyInDuo() {
        let row: (CGFloat) -> NoticeRow = { focus in
            NoticeRow(bend: PanelBend(0), ring: 0, size: CGSize(width: 393, height: 852), unit: 1, inset: 16, focus: focus)
        }
        let open = KeyFan(settled: .init(isOpen: true, held: .zoom, hasSwitch: true))
        let talk = KeyFanPose(open, isOpen: true, row: row), duo = KeyFanPose(open, isOpen: true, isDuo: true, row: row)
        XCTAssertGreaterThan(talk.white, 0.9)
        XCTAssertEqual(duo.white, 0)
        XCTAssertEqual(talk.keys[0].tint, 0)
        XCTAssertGreaterThan(duo.keys[0].tint, 0.2)
        XCTAssertEqual(duo.keys[0].ring, 1, accuracy: 0.01)
        XCTAssertEqual(talk.keys[0].center, duo.keys[0].center)
    }

    /// 语言卡让到最左边那枚键的外面，不压在一起。
    func testCardsClearTheThirdKey() {
        let one = CapsuleCover.key(fan: 1, notice: 0), two = CapsuleCover.key(fan: 2, notice: 0)
        XCTAssertEqual(one - two, NoticeRow.height + NoticeRow.gap)
        XCTAssertEqual(CapsuleCover.key(fan: 2, notice: 1), two)
    }
}

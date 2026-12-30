import CoreGraphics
import XCTest
@testable import LiveTransCore

/// 标准答案是画板「专注界面」自己跑出来的数：同一段动作，每 1/60 秒走一步。
final class NoticeMotionTests: XCTestCase {
    private static let first = CapsuleNotice.failure("翻译连接超时")
    private static let second = CapsuleNotice.recordingCut

    /// 出来、换一种、收成圆、再拉开、收回菜单键。
    private enum Stage: String, CaseIterable {
        case come, swap, fold, open, leave

        var goal: NoticeMotion.Goal {
            switch self {
            case .come: .init(notice: NoticeMotionTests.first, isOpen: true, length: 200)
            case .swap, .open: .init(notice: NoticeMotionTests.second, isOpen: true, length: 180)
            case .fold: .init(notice: NoticeMotionTests.second, isOpen: false, length: 180)
            case .leave: .init()
            }
        }

        var frames: Int {
            switch self {
            case .come: 80
            case .swap: 90
            case .fold: 50
            case .open, .leave: 70
            }
        }
    }

    private struct Row {
        let stage: Stage
        let frame: Int
        /// out、cut、open、length、swell、parting。
        let values: [CGFloat]
        /// 左、上、右、下、面积。
        let menu: [CGFloat]?
        let drop: [CGFloat]?

        /// 一行：阶段 第几帧 | 六个数 | 菜单键那一团 | 断开的胶囊，没有就空着。
        init(_ line: Substring) {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.split(separator: " ") }
            func numbers(_ index: Int) -> [CGFloat] { parts[index].map { CGFloat(Double($0)!) } }
            stage = Stage(rawValue: String(parts[0][0]))!
            frame = Int(parts[0][1])!
            values = numbers(1)
            menu = parts[2].isEmpty ? nil : numbers(2)
            drop = parts[3].isEmpty ? nil : numbers(3)
        }
    }

    private func row(_ progress: CGFloat) -> NoticeRow {
        NoticeRow(bend: PanelBend(progress), ring: 1, size: CGSize(width: 393, height: 852), unit: 1, inset: 16)
    }

    private func measure(_ points: [CGPoint]) -> [CGFloat] {
        let xs = points.map(\.x), ys = points.map(\.y)
        var area: CGFloat = 0
        for (index, p) in points.enumerated() {
            let q = points[(index + 1) % points.count]
            area += p.x * q.y - q.x * p.y
        }
        return [xs.min() ?? 0, ys.min() ?? 0, xs.max() ?? 0, ys.max() ?? 0, abs(area / 2)]
    }

    private func check(_ table: String, on row: NoticeRow) {
        let expected = table.split(separator: "\n").map(Row.init)
        var motion = NoticeMotion()
        for stage in Stage.allCases {
            for frame in 1...stage.frames {
                _ = motion.step(1.0 / 60, to: stage.goal)
                guard let wanted = expected.first(where: { $0.stage == stage && $0.frame == frame }) else { continue }
                let name = "\(stage) 第 \(frame) 帧"
                let values = [motion.out, motion.cut, motion.open, motion.length, motion.swell, motion.parting]
                // 收回去以后没有东西在画，这几个数不用看。
                if motion.notice != nil {
                    for (index, pair) in zip(values, wanted.values).enumerated() {
                        XCTAssertEqual(pair.0, pair.1, accuracy: 0.003, "\(name)第 \(index) 个")
                    }
                }
                let pose = NoticePose(motion, row: row)
                for (part, blob, box) in [("菜单键", pose.menu, wanted.menu), ("胶囊", pose.drop, wanted.drop)] {
                    XCTAssertEqual(blob == nil, box == nil, "\(name)\(part)")
                    guard let blob, let box else { continue }
                    let real = measure(blob.outline)
                    for index in 0..<4 { XCTAssertEqual(real[index], box[index], accuracy: 0.25, "\(name)\(part)第 \(index) 边") }
                    XCTAssertEqual(real[4], box[4], accuracy: 25, "\(name)\(part)面积")
                }
            }
        }
        XCTAssertNil(motion.notice, "收回去就没有了")
        XCTAssertFalse(motion.isJoined)
    }

    func testSplitsLikeTheBoard() { check(Self.flat, on: row(0)) }

    /// 转盘展开时顺着弧分裂，菜单键那一头还是正圆。
    func testSplitsAlongTheBend() { check(Self.bent, on: row(1)) }

    /// 专注：商标键自己拉长变成胶囊，收成圆时再分成两个。
    func testGrowsOutOfTheKeyInFocus() {
        let row = NoticeRow(bend: PanelBend(0), ring: 1, size: CGSize(width: 393, height: 852), unit: 1, inset: 16, focus: 1)
        var motion = NoticeMotion()
        for stage in Stage.allCases {
            for frame in 1...stage.frames {
                var goal = stage.goal
                goal.isFocused = true
                _ = motion.step(1.0 / 60, to: goal)
                let prefix = "\(stage) \(frame)|"
                guard let line = Self.focused.split(separator: "\n").first(where: { $0.hasPrefix(prefix) }) else { continue }
                let parts = line.split(separator: "|", omittingEmptySubsequences: false)
                let wanted = parts[1].split(separator: " ").map { CGFloat(Double($0)!) }
                let values = [motion.out, motion.cut, motion.open, motion.length, motion.swell, motion.merge]
                if motion.notice != nil {
                    for (index, pair) in zip(values, wanted).enumerated() {
                        XCTAssertEqual(pair.0, pair.1, accuracy: 0.003, "\(prefix) 第 \(index) 个")
                    }
                }
                let pose = NoticePose(motion, row: row)
                XCTAssertNil(pose.menu)
                let boxes = parts[2].split(separator: ";")
                XCTAssertEqual(pose.merged.count, boxes.count, prefix)
                for (outline, box) in zip(pose.merged, boxes) {
                    let numbers = box.split(separator: " ").map { CGFloat(Double($0)!) }, real = measure(outline)
                    for index in 0..<4 { XCTAssertEqual(real[index], numbers[index], accuracy: 0.4, "\(prefix) 第 \(index) 边") }
                    XCTAssertEqual(real[4], numbers[4], accuracy: 25, "\(prefix) 面积")
                }
            }
        }
        XCTAssertNil(motion.notice)
    }

    /// 停稳以后点按的范围：专注时胶囊从商标键的左边开始，圆在它右边隔 12。
    func testPlacesInFocus() {
        let row = NoticeRow(bend: PanelBend(0), ring: 1, size: CGSize(width: 393, height: 852), unit: 1, inset: 16, focus: 1)
        XCTAssertEqual(row.spot(row.key).point.x, 38, accuracy: 0.001)
        XCTAssertEqual(row.spot(row.key).point.y, 798.88, accuracy: 0.001)
        let whole = row.capsule(length: 200, isCircle: false), circle = row.capsule(length: 200, isCircle: true)
        XCTAssertEqual(row.spot(whole.lowerBound).point.x, 16, accuracy: 0.001)
        XCTAssertEqual(row.spot(whole.upperBound).point.x, 216, accuracy: 0.001)
        XCTAssertEqual(row.spot(circle.lowerBound).point.x, 72, accuracy: 0.001)
        XCTAssertEqual(row.spot(circle.upperBound).point.x, 116, accuracy: 0.001)
        for (isOpen, place) in [(true, whole), (false, circle)] {
            let motion = NoticeMotion(settled: .init(notice: Self.first, isOpen: isOpen, length: 200, isFocused: true))
            let pose = NoticePose(motion, row: row)
            XCTAssertEqual(pose.start, place.lowerBound, accuracy: 0.001)
            XCTAssertEqual(pose.end, place.upperBound, accuracy: 0.001)
        }
    }

    /// 字在边缘化开多宽，60 帧和 120 帧差不多；停稳就没有了。
    func testSoftEdgeFollowsTheSpeed() {
        let goal = NoticeMotion.Goal(notice: Self.first, isOpen: true, length: 200)
        func peak(_ frames: Double) -> CGFloat {
            var motion = NoticeMotion(), top: CGFloat = 0
            for _ in 0..<Int(frames * 2) {
                _ = motion.step(1 / frames, to: goal)
                top = max(top, motion.softness)
            }
            XCTAssertEqual(motion.softness, 0)
            return top
        }
        XCTAssertGreaterThan(peak(60), 10)
        XCTAssertEqual(peak(60), peak(120), accuracy: 3)
    }

    /// 换一种：旧的先融回菜单键，图标收干净以后才换成新的。
    func testSwapsInsideTheMenuKey() {
        var motion = NoticeMotion(settled: Stage.come.goal)
        var last = motion
        for _ in 0..<150 {
            _ = motion.step(1.0 / 60, to: Stage.swap.goal)
            if last.notice != motion.notice {
                XCTAssertLessThanOrEqual(motion.out, 0.3)
                XCTAssertEqual(NoticePose(last, row: row(0)).icon, 0)
            }
            last = motion
        }
        XCTAssertEqual(motion.notice, Self.second)
        XCTAssertEqual(motion, NoticeMotion(settled: Stage.swap.goal))
    }

    /// 每一帧的轮廓都接着上一帧，不会一下跳走；最后和单独画的那一条合上。
    func testNeverJumps() {
        let row = self.row(0)
        var motion = NoticeMotion(), left = row.key - 22
        for stage in Stage.allCases {
            for frame in 1...stage.frames {
                _ = motion.step(1.0 / 60, to: stage.goal)
                let pose = NoticePose(motion, row: row)
                guard motion.notice != nil else { continue }
                XCTAssertEqual(pose.start, left, accuracy: 24, "\(stage) 第 \(frame) 帧")
                left = pose.start
                if let drop = pose.drop, pose.healed > 0.97 {
                    XCTAssertEqual(measure(drop.outline)[0], row.spot(pose.start).point.x, accuracy: 0.6, "\(stage) 第 \(frame) 帧")
                }
            }
        }
        XCTAssertNil(motion.notice)
    }

    /// 只是数字变了就原地换，不缩回去。
    func testNumbersChangeInPlace() {
        var motion = NoticeMotion(settled: .init(notice: .usage(percent: 81), isOpen: true, length: 150))
        _ = motion.step(1.0 / 60, to: .init(notice: .usage(percent: 82), isOpen: true, length: 150))
        XCTAssertEqual(motion.notice, .usage(percent: 82))
        XCTAssertEqual(motion.open, 1)
    }

    /// 减弱动态效果时只淡入淡出，不碰旁边的键。
    func testCalmStaysApart() {
        var motion = NoticeMotion(settled: .init(), style: .calm)
        for stage in Stage.allCases {
            for _ in 1...90 {
                _ = motion.step(1.0 / 60, to: stage.goal, style: .calm)
                let pose = NoticePose(motion, row: row(0))
                XCTAssertNil(pose.menu)
                XCTAssertEqual(pose.end, row(0).end, accuracy: 0.001)
                XCTAssertEqual(motion.swell, 0)
                XCTAssertFalse(motion.isJoined)
            }
            XCTAssertFalse(motion.step(1.0 / 60, to: stage.goal, style: .calm), "\(stage) 停稳了")
            XCTAssertEqual(motion.notice, stage.goal.notice, "\(stage)")
        }
    }

    // MARK: - 连着耳机：和提醒同一团（2026-12-30 Ralph 看过小样定的）

    private static let ear = CapsuleNotice.headphones(.init(use: .onlyMe))
    private static let wide = NoticeMotion.Goal(notice: first, isOpen: true, length: 249)
    private static let earCircle = NoticeMotion.Goal(notice: ear, length: 160)
    private static let pair = NoticeMotion.Goal(notice: ear, length: 160, side: first)

    /// 画出来的最左边在哪；和商标键连着时不看它。
    private func leftmost(_ motion: NoticeMotion, on row: NoticeRow) -> CGFloat {
        let whole = row.spot(NoticePose(motion, row: row).start).point.x
        return NoticePair(motion, row: row).map { min(whole, $0.blobs.flatMap(\.outline).map(\.x).min() ?? whole) } ?? whole
    }

    /// 走到停稳。每一帧最左边都接着上一帧。
    private func drive(_ motion: inout NoticeMotion, to goal: NoticeMotion.Goal, frames: Int = 240, _ name: String,
                     each: (NoticeMotion) -> Void = { _ in }) {
        let row = self.row(0)
        var left = leftmost(motion, on: row)
        for frame in 1...frames {
            let moves = motion.step(1.0 / 60, to: goal)
            let now = leftmost(motion, on: row)
            XCTAssertEqual(now, left, accuracy: 36, "\(name) 第 \(frame) 帧跳了")
            left = now
            each(motion)
            if !moves { return }
        }
        if frames == 240 { XCTFail("\(name) 4 秒还没停") }
    }

    /// 换成提醒时不收回商标键：同一团直接换字、变长短。
    func testHeadphonesAndNoticesSwapInPlace() {
        var motion = NoticeMotion(settled: .init(notice: Self.ear, isOpen: true, length: 160))
        var faintest: CGFloat = 1
        drive(&motion, to: Self.wide, "耳机换成提醒") {
            XCTAssertGreaterThan($0.out, 0.99)
            faintest = min(faintest, $0.ink)
        }
        XCTAssertEqual(faintest, 0, "旧字淡完才换新字")
        XCTAssertEqual(motion, NoticeMotion(settled: Self.wide))
    }

    /// 一整条从中间拉细、断开，剩提醒圆和耳机圆，圆心距 56；点提醒圆倒着来。
    func testNoticePinchesIntoTwoCirclesAndBack() {
        let row = self.row(0)
        var motion = NoticeMotion(settled: Self.wide), counts: [Int] = []
        drive(&motion, to: Self.pair, "收起") {
            XCTAssertFalse($0.isJoined, "不经过商标键")
            if let count = NoticePair($0, row: row)?.blobs.count, counts.last != count { counts.append(count) }
        }
        XCTAssertEqual(counts, [1, 2], "先是一团，再断成两团")
        XCTAssertEqual(motion, NoticeMotion(settled: Self.pair))
        XCTAssertEqual(NoticePair(motion, row: row)!.center, row.end - 22 - 56, accuracy: 0.001)

        counts = []
        var wasWhole = false
        drive(&motion, to: Self.wide, "点开") {
            XCTAssertFalse($0.isJoined)
            XCTAssertEqual($0.facing, Self.first)
            guard let pair = NoticePair($0, row: row) else { return }
            if counts.last != pair.blobs.count { counts.append(pair.blobs.count) }
            if pair.blobs.count == 1 { wasWhole = true }
            if $0.open * ($0.length - 44) > 80 { XCTAssertTrue(wasWhole, "先连上，再拉长") }
        }
        XCTAssertEqual(counts, [2, 1])
        XCTAssertEqual(motion, NoticeMotion(settled: Self.wide))
    }

    /// 收到一半：点别处、拔耳机、来了新提醒，从当时的样子接着走。
    func testPinchChangesItsMind() {
        let ends: [(String, NoticeMotion.Goal)] = [
            ("又点开", Self.wide), ("拔了耳机", .init(notice: Self.first, length: 249)), ("都没了", .init()),
            ("来了新提醒", .init(notice: Self.second, isOpen: true, length: 180)), ("耳机展开", .init(notice: Self.ear, isOpen: true, length: 160)),
        ]
        for (name, end) in ends {
            for frames in stride(from: 1, through: 36, by: 3) {
                var motion = NoticeMotion(settled: Self.wide)
                drive(&motion, to: Self.pair, frames: frames, "收起")
                drive(&motion, to: end, "\(name)（第 \(frames) 帧）")
                XCTAssertEqual(motion.notice, end.notice, "\(name)（第 \(frames) 帧）")
                XCTAssertFalse(motion.isPinched)
            }
        }
    }

    /// 提醒圆从耳机小圆里分裂出来，耳机要展开时先融回去。
    func testSideCircleComesAndGoes() {
        var motion = NoticeMotion(settled: Self.earCircle)
        drive(&motion, to: Self.pair, "提醒圆出来")
        XCTAssertEqual(motion.sideRoom, 1)
        let open = NoticeMotion.Goal(notice: Self.ear, isOpen: true, length: 160)
        drive(&motion, to: open, "耳机展开") { if $0.open > 0.3 { XCTAssertLessThan($0.sideOut, 0.55) } }
        XCTAssertNil(motion.side)
        XCTAssertEqual(motion.sideRoom, 0)
    }

    /// 白键推到哪就在哪，松手弹到选中的那边。
    func testKnobFollowsAndSettles() {
        let goal = NoticeMotion.Goal(notice: Self.ear, isOpen: true, length: 160)
        var motion = NoticeMotion(settled: goal)
        XCTAssertEqual(motion.knob, 1)
        motion.grab(0.3, speed: -2)
        XCTAssertTrue(motion.step(1.0 / 60, to: goal))
        XCTAssertEqual(motion.knob, 0.3, "按着时弹簧不管")
        motion.release(speed: -2)
        var chosen = goal
        chosen.notice = .headphones(.init(use: .oneEach))
        drive(&motion, to: chosen, "松手")
        XCTAssertEqual(motion.knob, 0)
        // 轻推一下，自己回来。
        motion.release(speed: 3.6)
        var far: CGFloat = 0
        drive(&motion, to: chosen, "轻推") { far = max(far, $0.knob) }
        XCTAssertGreaterThan(far, 0.05)
        XCTAssertLessThan(far, 0.4)
        XCTAssertEqual(motion.knob, 0)
    }

    // MARK: - 单向：从缩放键左边分裂出来（画板 SoloFocus）

    private let top = NoticeRow(straightAt: 82, width: 393, inset: 16)

    /// 圆先出来再拉长；收回时先缩成圆，再融回缩放键。
    func testGrowsBesideTheZoomKey() {
        let goal = NoticeMotion.Goal(notice: .saved, isOpen: true, length: 200)
        var motion = NoticeMotion(settled: .init(), style: .beside)
        var last: CGFloat = 377, sawJoined = false
        for _ in 0..<150 {
            _ = motion.step(1.0 / 60, to: goal, style: .beside)
            let pose = NoticePose(motion, row: top)
            if motion.out < 0.55 { XCTAssertEqual(motion.open, 0, accuracy: 0.02, "还没成形就拉长了") }
            if motion.isJoined {
                sawJoined = true
                XCTAssertFalse(pose.merged.isEmpty)
                let right = pose.merged.joined().map(\.x).max() ?? 0
                XCTAssertEqual(right, 377, accuracy: 6, "缩放键一直在原位")
            }
            let x = top.spot(pose.end).point.x
            XCTAssertLessThan(abs(x - last), 9, "一帧跳太远")
            last = x
        }
        XCTAssertTrue(sawJoined)
        XCTAssertFalse(motion.isJoined)
        XCTAssertEqual(motion.zoomKey.scale, 1)
        let pose = NoticePose(motion, row: top)
        XCTAssertEqual(top.spot(pose.end).point.x, 321, accuracy: 0.1)
        XCTAssertEqual(top.spot(pose.start).point.x, 121, accuracy: 0.5)
        for _ in 0..<150 {
            let before = motion
            _ = motion.step(1.0 / 60, to: .init(), style: .beside)
            if before.open > 0.1 { XCTAssertGreaterThan(motion.out, 0.98, "还没缩成圆就往回走") }
        }
        XCTAssertNil(motion.notice)
        XCTAssertEqual(motion.out, 0)
    }

    /// 连着时缩放键跟着收细、朝胶囊那边化开，两头都回到原样。
    func testZoomKeyThinsWhileJoined() {
        var motion = NoticeMotion(settled: .init(), style: .beside)
        var thinnest: CGFloat = 1, softest: CGFloat = 0
        for _ in 0..<150 {
            _ = motion.step(1.0 / 60, to: .init(notice: .saved, isOpen: false), style: .beside)
            thinnest = min(thinnest, motion.zoomKey.scale)
            softest = max(softest, motion.zoomKey.softness)
        }
        XCTAssertGreaterThan(thinnest, 0.45)
        XCTAssertLessThan(thinnest, 0.95)
        XCTAssertEqual(softest, 1, accuracy: 0.05)
        XCTAssertEqual(motion.zoomKey.scale, 1)
        XCTAssertEqual(motion.zoomKey.softness, 0)
    }

    /// 换一种提示时不融回去，只换字、变长短。
    func testChangesWordsInPlace() {
        var motion = NoticeMotion(settled: .init(notice: .saved, isOpen: true, length: 200), style: .beside)
        for _ in 0..<60 {
            _ = motion.step(1.0 / 60, to: .init(notice: .usage(percent: 82), isOpen: true, length: 150), style: .beside)
            XCTAssertEqual(motion.out, 1, accuracy: 0.001)
        }
        XCTAssertEqual(motion.notice, .usage(percent: 82))
        XCTAssertEqual(motion.length, 150, accuracy: 0.5)
        XCTAssertEqual(motion.ink, 1)
    }

    private static let flat = """
    come 6|0.315 0.000 0.000 200.000 0.000 0.000|317.22 645.00 377.00 689.00 2125.65|
    come 12|0.686 0.000 0.075 200.000 0.000 0.000|286.98 645.02 377.00 688.98 2980.77|
    come 16|0.840 0.043 0.272 200.000 0.000 0.043|245.50 645.01 377.00 688.99 4633.99|
    come 20|0.929 0.401 0.518 200.000 0.000 0.401|200.74 645.01 377.00 688.99 6562.64|
    come 24|0.974 0.935 0.724 200.000 0.000 0.935|165.61 645.02 377.00 688.98 8010.78|
    come 30|0.999 1.520 0.904 200.000 0.008 1.520|330.13 644.85 377.18 689.15 1538.42|135.98 645.00 323.92 689.00 7728.43
    come 40|1.003 1.895 0.993 200.000 -0.001 1.895|332.36 645.04 376.97 688.96 1515.18|121.98 645.00 321.48 689.00 8331.76
    come 60|1.000 1.996 1.001 200.000 0.000 1.996||
    swap 4|1.000 2.000 0.584 200.000 -0.000 2.000||
    swap 8|0.987 1.370 0.239 200.000 -0.000 1.370|329.44 645.01 377.00 688.99 1522.75|240.37 645.02 325.25 688.98 3162.46
    swap 10|0.902 0.780 0.147 200.000 -0.000 0.780|260.45 645.01 377.00 688.99 3927.32|
    swap 14|0.558 0.206 0.053 200.000 0.000 0.000|297.73 645.03 377.00 688.97 2672.39|
    swap 18|0.264 0.051 0.019 180.000 0.000 0.000|316.90 645.01 377.00 688.99 2165.18|
    swap 22|0.279 0.009 0.006 180.000 0.000 0.000|317.92 645.03 377.00 688.97 2115.15|
    swap 28|0.590 -0.002 0.038 180.000 -0.000 0.000|299.20 645.00 377.00 689.00 2596.74|
    swap 40|0.948 0.629 0.635 180.000 0.000 0.629|193.89 645.01 377.00 688.99 6830.73|
    swap 60|1.002 1.919 0.997 180.000 -0.001 1.919|332.51 645.05 376.97 688.95 1515.04|141.33 645.00 321.37 689.00 7481.88
    fold 6|1.000 2.001 0.382 180.000 -0.000 2.000||
    fold 14|1.000 2.000 0.053 180.000 0.000 2.000||
    fold 24|1.000 2.000 0.004 180.000 0.000 2.000||
    fold 50|1.000 2.000 0.000 180.000 0.000 2.000||
    open 6|1.000 2.000 0.343 180.000 0.000 2.000||
    open 14|1.000 2.000 0.798 180.000 -0.000 2.000||
    open 30|1.000 2.000 0.998 180.000 0.000 2.000||
    leave 3|1.000 2.000 0.706 180.000 -0.000 2.000||
    leave 6|1.000 1.916 0.382 180.000 -0.000 1.916|332.50 645.02 377.00 688.98 1517.61|225.11 645.00 321.50 689.00 3801.19
    leave 9|0.956 1.050 0.188 180.000 -0.000 1.050|328.36 645.02 377.00 688.98 1526.02|254.10 645.21 327.87 688.79 2611.28
    leave 12|0.742 0.408 0.089 180.000 -0.000 0.000|282.80 645.00 377.00 689.00 3130.62|
    leave 16|0.393 0.103 0.032 180.000 0.000 0.000|309.50 645.00 377.00 689.00 2377.67|
    leave 22|0.110 0.012 0.007 180.000 0.008 0.000|326.06 644.85 377.18 689.15 1835.17|
    leave 40|0.002 0.000 0.000 180.000 -0.002 0.000|333.00 645.08 376.95 688.92 1512.78|
    """

    private static let bent = """
    come 6|0.315 0.000 0.000 200.000 0.000 0.000|319.79 534.77 376.99 585.75 2125.69|
    come 12|0.686 0.000 0.075 200.000 0.000 0.000|292.53 523.29 377.00 585.75 2980.92|
    come 16|0.840 0.043 0.272 200.000 0.000 0.043|253.03 508.88 377.00 585.74 4633.77|
    come 20|0.929 0.401 0.518 200.000 0.000 0.401|208.96 499.60 377.00 585.74 6562.40|
    come 24|0.974 0.935 0.724 200.000 0.000 0.935|173.80 497.28 377.00 585.73 8010.38|
    come 30|0.999 1.520 0.904 200.000 0.008 1.520|333.26 541.65 377.17 585.91 1536.73|144.16 497.20 327.69 561.03 7728.06
    come 40|1.003 1.895 0.993 200.000 -0.001 1.895|333.28 541.71 376.97 585.71 1515.43|130.21 497.21 326.90 560.95 8331.53
    come 60|1.000 1.996 1.001 200.000 0.000 1.996||
    swap 4|1.000 2.000 0.584 200.000 -0.000 2.000||
    swap 8|0.987 1.370 0.239 200.000 -0.000 1.370|332.65 541.69 377.00 585.74 1522.74|248.03 506.17 328.89 561.25 3162.34
    swap 10|0.902 0.780 0.147 200.000 -0.000 0.780|267.41 512.23 377.00 585.74 3927.08|
    swap 14|0.558 0.206 0.053 200.000 0.000 0.000|302.47 527.63 377.00 585.73 2672.40|
    swap 18|0.264 0.051 0.019 180.000 0.000 0.000|319.45 534.30 377.00 585.74 2165.09|
    swap 22|0.279 0.009 0.006 180.000 0.000 0.000|320.37 534.87 377.00 585.73 2115.20|
    swap 28|0.590 -0.002 0.038 180.000 -0.000 0.000|303.82 528.27 376.99 585.75 2596.90|
    swap 40|0.948 0.629 0.635 180.000 0.000 0.629|202.12 498.72 377.00 585.74 6831.01|
    swap 60|1.002 1.919 0.997 180.000 -0.001 1.919|333.27 541.71 376.97 585.70 1515.17|149.51 497.20 326.94 560.96 7481.47
    fold 6|1.000 2.001 0.382 180.000 -0.000 2.000||
    fold 14|1.000 2.000 0.053 180.000 0.000 2.000||
    fold 24|1.000 2.000 0.004 180.000 0.000 2.000||
    fold 50|1.000 2.000 0.000 180.000 0.000 2.000||
    open 6|1.000 2.000 0.343 180.000 0.000 2.000||
    open 14|1.000 2.000 0.798 180.000 -0.000 2.000||
    open 30|1.000 2.000 0.998 180.000 0.000 2.000||
    leave 3|1.000 2.000 0.706 180.000 -0.000 2.000||
    leave 6|1.000 1.916 0.382 180.000 -0.000 1.916|333.27 541.70 377.00 585.73 1517.66|233.08 502.85 327.05 561.01 3801.10
    leave 9|0.956 1.050 0.188 180.000 -0.000 1.050|331.69 541.71 377.00 585.74 1525.95|261.30 509.90 331.25 561.67 2611.02
    leave 12|0.742 0.408 0.089 180.000 -0.000 0.000|288.60 521.39 376.99 585.75 3130.74|
    leave 16|0.393 0.103 0.032 180.000 0.000 0.000|313.00 531.78 377.00 585.75 2377.84|
    leave 22|0.110 0.012 0.007 180.000 0.008 0.000|327.37 538.13 377.18 585.92 1833.70|
    leave 40|0.002 0.000 0.000 180.000 -0.002 0.000|333.26 541.73 376.95 585.69 1513.18|
    """

    /// 画板「专注界面」：最后一栏是商标键和胶囊的整团，分成两个时有两段。
    private static let focused = """
    come 6|0.315 0.000 0.062 200.000 0.000 1.000|16.02 776.88 69.57 820.88 1938.62
    come 12|0.686 0.000 0.469 200.000 0.000 1.000|16.02 776.88 133.09 820.88 4733.47
    come 16|0.840 0.043 0.703 200.000 0.000 1.000|16.02 776.88 169.60 820.88 6339.70
    come 20|0.929 0.401 0.852 200.000 0.000 1.000|16.02 776.88 192.90 820.88 7365.21
    come 24|0.974 0.935 0.935 200.000 0.000 1.000|16.02 776.88 205.80 820.88 7933.07
    come 30|0.999 1.520 0.986 200.000 0.000 1.000|16.02 776.88 213.86 820.88 8287.17
    come 40|1.003 1.895 1.002 200.000 0.000 1.000|16.02 776.88 216.22 820.88 8391.20
    come 60|1.000 1.996 1.000 200.000 0.000 1.000|16.02 776.88 216.00 820.88 8381.64
    swap 4|1.000 2.000 0.584 200.000 0.000 1.000|16.02 776.88 151.14 820.88 5527.98
    swap 8|0.987 1.370 0.240 200.000 0.000 1.000|16.02 776.88 97.34 820.88 3160.51
    swap 10|0.902 0.780 0.147 200.000 0.000 1.000|16.02 776.88 82.90 820.88 2525.25
    swap 14|0.558 0.206 0.053 200.000 0.000 1.000|16.02 776.88 68.30 820.88 1882.86
    swap 18|0.264 0.051 0.019 180.000 0.000 1.000|16.02 776.88 62.55 820.88 1629.78
    swap 22|0.279 0.009 0.178 180.000 0.000 1.000|16.02 776.88 84.13 820.88 2579.31
    swap 28|0.590 -0.002 0.579 180.000 0.000 1.000|16.02 776.88 138.76 820.88 4983.03
    swap 40|0.948 0.629 0.955 180.000 0.000 1.000|16.02 776.88 189.82 820.88 7229.58
    swap 60|1.002 1.919 1.001 180.000 0.000 1.000|16.02 776.88 196.15 820.88 7508.48
    fold 6|1.000 2.001 0.382 180.000 0.000 0.997|16.04 776.90 112.04 820.86 3802.97
    fold 14|1.000 2.000 0.053 180.000 0.000 0.445|17.40 772.21 96.05 825.56 3357.43
    fold 24|1.000 2.000 0.004 180.000 0.000 0.035|16.02 776.90 59.98 820.86 1516.55;70.04 776.88 114.53 820.88 1539.84
    fold 50|1.000 2.000 0.000 180.000 0.000 0.000|
    open 6|1.000 2.000 0.343 180.000 0.000 0.458|17.50 772.29 134.24 825.47 4799.05
    open 14|1.000 2.000 0.798 180.000 0.000 0.864|17.97 776.70 173.96 821.06 5948.50
    open 30|1.000 2.000 0.998 180.000 0.000 0.994|16.07 776.90 196.00 820.86 7484.17
    leave 3|1.000 2.000 0.706 180.000 0.000 1.000|16.02 776.88 155.98 820.88 5740.79
    leave 6|1.000 1.916 0.382 180.000 0.000 1.000|16.02 776.88 111.87 820.88 3799.84
    leave 9|0.956 1.050 0.188 180.000 0.000 1.000|16.02 776.88 85.55 820.88 2641.81
    leave 12|0.742 0.408 0.089 180.000 0.000 1.000|16.02 776.88 72.07 820.88 2048.68
    leave 16|0.393 0.103 0.032 180.000 0.000 1.000|16.02 776.88 64.31 820.88 1706.95
    leave 22|0.110 0.012 0.007 180.000 0.000 1.000|16.02 776.89 60.88 820.87 1556.40
    leave 40|0.002 0.000 0.000 180.000 0.000 1.000|16.02 776.90 59.99 820.86 1516.89
    """

    /// 减弱动态效果时没有消息，翻译卡右边不让位；消息淡出的途中还让着，淡完才收回（2026-12-28）。
    func testCalmGivesRoomOnlyWhileANoticeIsThere() {
        let shown = Stage.come.goal
        var motion = NoticeMotion(settled: .init(), style: .calm)
        XCTAssertEqual(motion.out, 1)
        XCTAssertEqual(motion.room, 0)
        _ = motion.step(1.0 / 60, to: shown, style: .calm)
        XCTAssertEqual(motion.room, 1)
        for _ in 0..<60 { _ = motion.step(1.0 / 60, to: shown, style: .calm) }
        var frames = 0
        while motion.step(1.0 / 60, to: .init(), style: .calm), frames < 200 {
            frames += 1
            XCTAssertEqual(motion.room, 1, "第 \(frames) 帧，还有 \(motion.opacity)")
        }
        XCTAssertGreaterThan(frames, 5)
        XCTAssertEqual(motion.opacity, 0)
        XCTAssertEqual(motion.room, 0)
    }

    /// 平时和挤出来多少一样。
    func testRoomFollowsTheCapsuleOtherwise() {
        var motion = NoticeMotion()
        for stage in [Stage.come, .leave] {
            for _ in 0..<stage.frames {
                _ = motion.step(1.0 / 60, to: stage.goal)
                XCTAssertEqual(motion.room, max(0, motion.out))
            }
        }
    }
}

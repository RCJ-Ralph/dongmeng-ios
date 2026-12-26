import CoreGraphics
import XCTest
@testable import LiveTransCore

/// 标准答案是画板「状态胶囊 · 从菜单键分裂出来」自己跑出来的数：同一段动作，每 1/60 秒走一步。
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

    /// 单向播报原地出现；减弱动态效果时只淡入淡出，都不碰菜单键。
    func testOtherStylesStayApart() {
        for style in [NoticeMotion.Style.inPlace, .calm] {
            var motion = NoticeMotion(settled: .init(), style: style)
            for stage in Stage.allCases {
                for _ in 1...90 {
                    _ = motion.step(1.0 / 60, to: stage.goal, style: style)
                    let pose = NoticePose(motion, row: row(0))
                    XCTAssertNil(pose.menu)
                    XCTAssertEqual(pose.end, row(0).end, accuracy: 0.001)
                    XCTAssertEqual(motion.swell, 0)
                }
                XCTAssertFalse(motion.step(1.0 / 60, to: stage.goal, style: style), "\(style) \(stage) 停稳了")
                XCTAssertEqual(motion.notice, stage.goal.notice, "\(style) \(stage)")
            }
        }
    }

    /// 单向翻译：圆先成形再拉长；收回时先缩成圆，再变小、消失。
    func testInPlaceGrowsAsACircleFirst() {
        let goal = NoticeMotion.Goal(notice: .saved, isOpen: true, length: 200)
        var motion = NoticeMotion(settled: .init(), style: .inPlace)
        var sawCircle = false
        for _ in 0..<120 {
            _ = motion.step(1.0 / 60, to: goal, style: .inPlace)
            if motion.zoom < 0.95 {
                XCTAssertEqual(motion.open, 0, accuracy: 0.001, "还没成形就拉长了")
                sawCircle = true
            }
        }
        XCTAssertTrue(sawCircle)
        XCTAssertEqual(motion.open, 1, accuracy: 0.01)
        XCTAssertEqual(motion.zoom, 1, accuracy: 0.01)
        for _ in 0..<120 {
            _ = motion.step(1.0 / 60, to: .init(), style: .inPlace)
            if motion.open > 0.1 { XCTAssertEqual(motion.opacity, 1, accuracy: 0.001, "还没缩成圆就开始消失") }
        }
        XCTAssertNil(motion.notice)
        XCTAssertEqual(motion.opacity, 0, accuracy: 0.01)
    }

    private static let flat = """
    come 4 | 0.1749 0 0 200 0 0 | 324.37 645.01 377 688.99 1880.69 | 
    come 8 | 0.4541 0 0.003 200 0 0 | 312.46 645.03 377 688.97 2230.36 | 
    come 12 | 0.6859 0 0.0747 200 0 0 | 289.72 645.02 377 688.98 2923.82 | 
    come 16 | 0.8398 0.0433 0.2718 200 0 0 | 248.86 645 377 689 4581.56 | 
    come 20 | 0.9286 0.401 0.5178 200 0 0.401 | 204.45 645.03 377 688.97 6512.76 | 
    come 24 | 0.9739 0.935 0.7239 200 0 0.935 | 169.5 645.01 377 688.99 7993.49 | 
    come 30 | 0.999 1.5203 0.9043 200 0.008 1.5203 | 331.09 644.84 377.18 689.16 1536.56 | 139.98 645 326.96 689 7726.41
    come 36 | 1.0034 1.8041 0.9754 200 0.0011 1.8041 | 332.2 644.99 377.02 689.01 1520.36 | 128.66 645 325.63 689 8213.22
    come 44 | 1.002 1.9444 0.9993 200 -0.001 1.9444 | 332.78 645.05 376.98 688.95 1515.31 | 125.01 645 325.12 689 8376.87
    come 56 | 1.0003 1.9921 1.0009 200 0.0002 1.9921 |  | 
    come 70 | 1 2 1 200 0 2 |  | 
    swap 4 | 1 2.0002 0.7185 200 0 1.9998 |  | 
    swap 8 | 1 1.9238 0.3944 200 0 1.9238 | 332.7 645.02 377 688.98 1517.65 | 219.48 645 325.31 689 4224.7
    swap 12 | 0.9656 1.0903 0.1961 200 0 1.0903 | 330.11 645.02 377 688.98 1521.11 | 252.33 645.14 329.54 688.86 2840.08
    swap 16 | 0.7799 0.4328 0.0931 200 0 0 | 280.85 645.01 377 688.99 3267.73 | 
    swap 20 | 0.5255 0.1553 0.0431 200 0 0 | 303.11 645.03 377 688.97 2522.63 | 
    swap 24 | 0.3142 0.0538 0.0197 200 0 0 | 315.45 645.02 377 688.98 2199.89 | 
    swap 30 | 0.3655 0.0106 0.0065 180 0 0 | 315.62 645.02 377 688.98 2164.13 | 
    swap 36 | 0.6699 0.0019 0.0864 180 0 0 | 290.59 645.01 377 688.99 2895.14 | 
    swap 44 | 0.9125 0.3217 0.5084 180 0 0.3217 | 217.15 645.01 377 688.99 5957.03 | 
    swap 56 | 0.9988 1.6007 0.9317 180 0.0072 1.6007 | 331.41 644.86 377.16 689.14 1534.33 | 154.36 645 326.65 689 7093.79
    swap 70 | 1.0015 1.9546 1.0003 180 -0.0008 1.9546 | 332.82 645.04 376.98 688.96 1515.88 | 144.88 645 325.1 689 7503.25
    fold 4 | 1 2.0005 0.7185 180 0 1.9997 |  | 
    fold 8 | 1 2.0004 0.3944 180 0 1.9997 |  | 
    fold 12 | 1 2.0003 0.1961 180 0 1.9998 |  | 
    fold 16 | 1 2.0002 0.0931 180 0 1.9999 |  | 
    fold 20 | 1 2.0001 0.0431 180 0 1.9999 |  | 
    fold 24 | 1 2.0001 0.0197 180 0 2 |  | 
    fold 30 | 1 2 0.006 180 0 2 |  | 
    fold 44 | 1 2 0 180 0 2 |  | 
    open 4 | 1 2 0.1931 180 0 2 |  | 
    open 8 | 1 2 0.4861 180 0 2 |  | 
    open 12 | 1 2 0.716 180 0 2 |  | 
    open 16 | 1 2 0.8603 180 0 2 |  | 
    open 20 | 1 2 0.9393 180 0 2 |  | 
    open 24 | 1 2 0.9777 180 0 2 |  | 
    open 30 | 1 2 0.998 180 0 2 |  | 
    open 44 | 1 2 1 180 0 2 |  | 
    open 56 | 1 2 1 180 0 2 |  | 
    open 70 | 1 2 1 180 0 2 |  | 
    leave 4 | 1 2 0.7188 180 0 2 |  | 
    leave 8 | 1 1.9241 0.3946 180 0 1.9241 | 332.7 645.02 377 688.98 1517.68 | 227.33 645 325.3 689 3879.16
    leave 12 | 0.9657 1.0911 0.1962 180 0 1.0911 | 330.11 645.02 377 688.98 1521.11 | 256.23 645.13 329.53 688.87 2670.12
    leave 16 | 0.7802 0.4332 0.0931 180 0 0 | 282.68 645.01 377 688.99 3197.64 | 
    leave 20 | 0.5257 0.1555 0.0431 180 0 0 | 303.96 645.03 377 688.97 2492.12 | 
    leave 24 | 0.3144 0.0538 0.0197 180 0 0 | 315.83 645.02 377 688.98 2184.35 | 
    leave 30 | 0.129 0.0107 0.006 180 0 0 | 325.68 645.01 377 688.99 1831.49 | 
    leave 36 | 0.0494 0.0021 0.0018 180 0.0153 0 | 330.2 644.68 377.34 689.32 1673.73 | 
    leave 44 | 0.0131 0.0002 0.0004 180 -0.0019 0 | 333 645.07 376.96 688.93 1513.38 | 
    leave 56 | 0 0 0 180 0 0 |  | 
    leave 70 | 0 0 0 180 0 0 |  | 
    """

    private static let bent = """
    come 4 | 0.1749 0 0 200 0 0 | 325.94 537.46 377 585.74 1880.67 | 
    come 8 | 0.4541 0 0.003 200 0 0 | 315.71 533.51 377 585.74 2230.48 | 
    come 12 | 0.6859 0 0.0747 200 0 0 | 295.07 524.32 377 585.73 2923.97 | 
    come 16 | 0.8398 0.0433 0.2718 200 0 0 | 256.28 509.75 376.99 585.75 4581.23 | 
    come 20 | 0.9286 0.401 0.5178 200 0 0.401 | 212.66 500.04 377 585.74 6512.63 | 
    come 24 | 0.9739 0.935 0.7239 200 0 0.935 | 177.72 497.3 377 585.75 7993.41 | 
    come 30 | 0.999 1.5203 0.9043 200 0.008 1.5203 | 333.25 541.64 377.18 585.92 1534.87 | 148.16 497.21 330.83 562.47 7725.95
    come 36 | 1.0034 1.8041 0.9754 200 0.0011 1.8041 | 333.28 541.69 377.02 585.76 1520.01 | 136.85 497.21 330.61 562.38 8212.72
    come 44 | 1.002 1.9444 0.9993 200 -0.001 1.9444 | 333.26 541.71 376.98 585.71 1515.52 | 133.22 497.2 330.69 562.42 8376.47
    come 56 | 1.0003 1.9921 1.0009 200 0.0002 1.9921 |  | 
    come 70 | 1 2 1 200 0 2 |  | 
    """
}

import CoreGraphics
import XCTest
@testable import LiveTransCore

/// 标准答案是画板「专注界面」自己跑出来的数：同一段动作，每 1/60 秒走一步。
final class KeyFanTests: XCTestCase {
    private enum Stage: String, CaseIterable {
        case open, shut, wide, open3, shut3, hold, push, drop, back

        var goal: KeyFan.Goal {
            switch self {
            case .open: .init(isOpen: true)
            case .shut: .init()
            case .wide: .init(isFocused: true)
            case .open3: .init(isOpen: true, isFocused: true)
            case .shut3: .init(isFocused: true)
            case .hold: .init(isOpen: true, isHolding: true, isFocused: true)
            case .push: .init(isOpen: true, isHolding: true, isPushed: true, held: .zoom, isFocused: true)
            // 画板上松手的那一下，手指还算停在缩放键上。
            case .drop: .init(held: .zoom, isFocused: true)
            case .back: .init(held: .zoom)
            }
        }

        var frames: Int {
            switch self {
            case .open, .shut, .drop: 50
            case .wide, .back: 70
            case .open3, .shut3: 60
            case .hold: 40
            case .push: 30
            }
        }
    }

    private func row(_ focus: CGFloat) -> NoticeRow {
        NoticeRow(bend: PanelBend(0), ring: 1, size: CGSize(width: 393, height: 852), unit: 1, inset: 16, focus: focus)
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

    func testMovesLikeTheBoard() {
        let lines = Self.table.split(separator: "\n")
        var fan = KeyFan(), checked = 0
        for stage in Stage.allCases {
            for frame in 1...stage.frames {
                _ = fan.step(1.0 / 60, to: stage.goal)
                let name = "\(stage) \(frame)"
                guard let line = lines.first(where: { $0.hasPrefix(name + "|") }) else { continue }
                checked += 1
                let parts = line.split(separator: "|", omittingEmptySubsequences: false)
                let wanted = parts[1].split(separator: " ").map { CGFloat(Double($0)!) }
                let values = [fan.out(.zoom), fan.out(.menu), fan.out(.record), fan.fold, fan.link, fan.swell,
                              fan.focus, fan.trail, fan.press(.zoom)]
                for (index, pair) in zip(values, wanted).enumerated() {
                    XCTAssertEqual(pair.0, pair.1, accuracy: 0.004, "\(name) 第 \(index) 个")
                }
                XCTAssertEqual(fan.isOut, parts[2] == "1", name)
                let pose = KeyFanPose(fan, isOpen: stage.goal.isOpen, row: row)
                let boxes = parts[3].split(separator: ";")
                guard !boxes.isEmpty else { continue }
                XCTAssertTrue(pose.isDrawn, name)
                let outlines = GooField(pose.drops).outlines()
                XCTAssertEqual(outlines.count, boxes.count, name)
                for (outline, box) in zip(outlines, boxes) {
                    let numbers = box.split(separator: " ").map { CGFloat(Double($0)!) }, real = measure(outline)
                    for index in 0..<4 { XCTAssertEqual(real[index], numbers[index], accuracy: 0.6, "\(name) 第 \(index) 边") }
                    XCTAssertEqual(real[4], numbers[4], accuracy: 40, "\(name) 面积")
                }
            }
        }
        XCTAssertEqual(checked, lines.count)
    }

    /// 停稳以后各在哪：平时缩放键在上、菜单键在左；专注时往右排，多一个录音键。
    func testRestingPlaces() {
        func centers(_ goal: KeyFan.Goal) -> [CGPoint] {
            let pose = KeyFanPose(KeyFan(settled: goal), isOpen: true, row: row)
            XCTAssertEqual(GooField(pose.drops).outlines().count, pose.keys.count + 1, "都断开了")
            XCTAssertTrue(pose.keys.allSatisfy { $0.isReady && $0.opacity == 1 && $0.scale == 1 && $0.blur == 0 })
            return pose.keys.map(\.center)
        }
        let flat = centers(.init(isOpen: true)), wide = centers(.init(isOpen: true, isFocused: true))
        for (point, wanted) in zip(flat + wide, [(355, 611), (299, 667), (38, 742.88), (94, 798.88), (150, 798.88)]) {
            XCTAssertEqual(point.x, CGFloat(wanted.0), accuracy: 0.01)
            XCTAssertEqual(point.y, CGFloat(wanted.1), accuracy: 0.01)
        }
        XCTAssertEqual(flat.count, 2)
        XCTAssertEqual(wide.count, 3)
    }

    /// 胶囊还连着的时候，先等它融回去。
    func testWaitsForTheCapsule() {
        var fan = KeyFan()
        for _ in 0..<30 { XCTAssertTrue(fan.step(1.0 / 60, to: .init(isOpen: true, waits: true))) }
        XCTAssertLessThan(fan.out(.zoom), 0.001)
        XCTAssertFalse(fan.isClear(for: .init(isOpen: true)))
        for _ in 0..<90 { _ = fan.step(1.0 / 60, to: .init(isOpen: true)) }
        XCTAssertEqual(fan.out(.zoom), 1)
    }

    /// 按住以后往旁边滑，菜单键也跟着出来。
    func testSlidingAsideOpensTheRest() {
        var fan = KeyFan()
        for _ in 0..<40 { _ = fan.step(1.0 / 60, to: .init(isOpen: true, isHolding: true)) }
        XCTAssertEqual(fan.count, 1)
        XCTAssertEqual(fan.out(.menu), 0)
        for _ in 0..<90 { _ = fan.step(1.0 / 60, to: .init(isOpen: true)) }
        XCTAssertEqual(fan.count, 2)
        XCTAssertEqual(fan.out(.menu), 1)
        XCTAssertEqual(fan.fold, 1)
    }

    /// 面板往下划：过一半、或者甩得快就进专注；没划够弹回来。两头拉不动。
    func testDraggingThePanel() {
        var fan = KeyFan()
        fan.drag(to: 0.4)
        XCTAssertEqual(fan.focus, 0.4)
        XCTAssertFalse(fan.isClear(for: .init()))
        XCTAssertTrue(fan.step(1.0 / 60, to: .init()))
        XCTAssertEqual(fan.focus, 0.4, "手指没松就停在手指底下")
        var slow = fan, fast = fan
        XCTAssertFalse(slow.drop(velocity: 0))
        XCTAssertTrue(fast.drop(velocity: 1))
        for _ in 0..<120 { _ = slow.step(1.0 / 60, to: .init()) }
        XCTAssertEqual(slow.focus, 0)
        XCTAssertTrue(slow.isClear(for: .init()))
        fan.drag(to: 1.5)
        XCTAssertEqual(fan.focus, 1.09, accuracy: 0.0001)
        fan.drag(to: -0.5)
        XCTAssertEqual(fan.focus, -0.09, accuracy: 0.0001)
    }

    /// 减弱动态效果：不分裂、不滑动，只淡入淡出。
    func testReducedMotionOnlyFades() {
        var fan = KeyFan()
        _ = fan.step(1.0 / 60, to: .init(isOpen: true), isCalm: true)
        XCTAssertEqual(fan.out(.zoom), 1)
        XCTAssertLessThan(fan.fade, 0.2)
        for _ in 0..<20 { _ = fan.step(1.0 / 60, to: .init(isOpen: true), isCalm: true) }
        XCTAssertEqual(fan.fade, 1)
        for _ in 0..<20 { _ = fan.step(1.0 / 60, to: .init(isFocused: true), isCalm: true) }
        XCTAssertFalse(fan.isOut)
        XCTAssertEqual(fan.focus, 1)
        XCTAssertFalse(fan.step(1.0 / 60, to: .init(isFocused: true), isCalm: true))
    }

    /// 按住滑动时认哪个键。
    func testSlideTargets() {
        func at(_ dx: CGFloat, _ dy: CGFloat, count: Int = 3, holds: Bool = false) -> KeyFan.Petal? {
            KeyFanPose.target(dx: dx, dy: dy, count: count, isHolding: holds)
        }
        XCTAssertNil(at(0, 0))
        XCTAssertEqual(at(0, -56), .zoom)
        XCTAssertEqual(at(0, -56, holds: true), .zoom)
        XCTAssertEqual(at(56, 0), .menu)
        XCTAssertEqual(at(112, 0), .record)
        XCTAssertNil(at(112, 0, count: 2), "平时没有录音键")
        XCTAssertNil(at(56, 0, holds: true))
        XCTAssertNil(at(56, 60))
    }

    private static let table = """
    open 1|0.0000 0.0000 0.0000 0.0248 0.0000 0.0000 0.0000 0.0000 0.0000|1|
    open 4|0.1303 0.0000 0.0000 0.2406 0.0000 0.0000 0.0000 0.0000 0.0000|1|333.00 640.62 377.00 688.98 1684.02
    open 8|0.4574 0.2062 0.0000 0.5881 0.0000 0.0000 0.0000 0.0000 0.0000|1|324.09 623.99 379.03 688.99 2761.97
    open 12|0.7454 0.5380 0.0000 0.8323 0.0000 0.0000 0.0000 0.0000 0.0000|1|306.05 605.47 376.48 691.90 4516.78
    open 16|0.9248 0.8008 0.0000 0.9581 0.0000 -0.0069 0.0000 0.0000 0.0000|1|333.72 593.95 376.28 637.32 1434.64;289.97 643.96 376.84 688.95 3211.83
    open 22|1.0263 0.9948 0.0000 1.0140 0.0000 -0.0255 0.0000 0.0000 0.0000|1|333.02 587.54 376.98 631.51 1516.56;277.36 645.07 321.22 688.93 1509.48;333.58 645.58 376.42 688.42 1439.90
    open 30|1.0251 1.0325 0.0000 1.0098 0.0000 0.0017 0.0000 0.0000 0.0000|1|333.02 587.62 376.98 631.56 1516.59;275.20 645.02 319.16 688.98 1516.53;332.98 645.00 377.02 689.00 1521.55
    open 50|1.0000 1.0000 0.0000 1.0000 0.0000 0.0000 0.0000 0.0000 0.0000|1|
    shut 2|1.0000 0.9664 0.0000 0.9199 0.0000 0.0000 0.0000 0.0000 0.0000|1|333.02 589.00 376.98 633.00 1516.31;279.21 645.34 322.55 688.66 1471.93;333.01 645.00 376.99 689.00 1516.36
    shut 6|0.8108 0.6276 0.0000 0.5789 0.0000 0.0000 0.0000 0.0000 0.0000|1|300.87 601.33 375.95 692.17 4854.55
    shut 10|0.4640 0.3333 0.0000 0.2735 0.0000 0.0000 0.0000 0.0000 0.0000|1|317.53 623.69 378.87 690.29 3135.78
    shut 14|0.2349 0.1633 0.0000 0.0922 0.0000 0.0000 0.0000 0.0000 0.0000|1|326.76 636.30 376.79 688.29 2020.78
    shut 20|0.0769 0.0523 0.0000 -0.0062 0.0000 0.0422 0.0000 0.0000 0.0000|1|331.08 642.27 377.27 689.08 1691.00
    shut 30|0.0109 0.0073 0.0000 -0.0098 0.0000 -0.0043 0.0000 0.0000 0.0000|0|
    shut 50|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.0000|0|
    wide 2|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.0624 0.0167 0.0000|0|315.77 648.13 366.86 690.83 1720.39
    wide 6|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.3227 0.2033 0.0000|0|230.70 666.27 306.39 719.49 2905.55
    wide 10|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.5683 0.4582 0.0000|0|153.28 697.92 225.54 751.86 2745.94
    wide 16|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.8029 0.7405 0.0000|0|80.93 739.05 136.57 785.76 1946.02
    wide 24|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.9370 0.9147 0.0000|0|37.54 764.59 84.32 808.74 1610.34
    wide 36|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.9895 0.9856 0.0000|0|
    wide 50|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.9988 0.9983 0.0000|0|
    open3 4|0.1303 0.0000 0.0000 0.2406 0.0000 0.0000 1.0000 1.0000 0.0000|1|16.00 772.50 60.00 820.86 1684.02
    open3 10|0.6136 0.3735 0.0661 0.7265 0.0000 0.0000 1.0000 1.0000 0.0000|1|14.44 746.28 77.68 822.36 3667.85
    open3 16|0.9248 0.8008 0.5380 0.9581 0.0000 -0.0069 1.0000 1.0000 0.0000|1|16.72 725.83 59.28 769.21 1430.17;16.16 776.04 114.54 820.71 3510.37
    open3 24|1.0335 1.0191 0.9534 1.0162 0.0000 -0.0303 1.0000 1.0000 0.0000|1|16.02 719.03 59.98 762.98 1516.49;73.10 776.89 166.30 820.87 3170.31;16.69 777.56 59.31 820.20 1426.55
    open3 34|1.0139 1.0222 1.0325 1.0047 0.0000 0.0036 1.0000 1.0000 0.0000|1|16.02 720.13 59.98 764.08 1516.55;15.92 776.83 60.08 820.93 1527.49;73.25 776.90 117.24 820.86 1516.38;131.65 776.89 175.64 820.87 1516.39
    shut3 4|1.0000 0.9664 0.8108 0.7594 0.0000 0.0000 1.0000 1.0000 0.0000|1|16.02 720.90 59.98 764.86 1516.55;71.13 773.58 148.65 824.18 3226.50;16.01 776.90 59.99 820.86 1516.40
    shut3 8|0.8973 0.6276 0.4640 0.4119 0.0000 0.0000 1.0000 1.0000 0.0000|1|16.98 727.61 106.32 822.85 5324.69
    shut3 14|0.3944 0.2349 0.1633 0.0922 0.0000 0.0000 1.0000 1.0000 0.0000|1|14.76 759.71 75.41 820.93 2809.96
    shut3 22|0.0931 0.0523 0.0355 -0.0140 0.0000 0.0546 1.0000 1.0000 0.0000|1|15.60 773.55 63.40 820.96 1768.60
    hold 4|0.1125 0.0000 0.0000 0.0000 0.4318 0.0000 1.0000 1.0000 0.0000|1|16.40 773.13 59.60 819.13 1560.15
    hold 8|0.3969 0.0000 0.0000 0.0000 0.7756 0.0000 1.0000 1.0000 0.0000|1|14.73 759.56 61.28 817.72 2149.98
    hold 14|0.7428 0.0000 0.0000 0.0000 0.9526 0.0000 1.0000 1.0000 0.0000|1|15.61 737.54 60.39 820.86 3132.30
    hold 24|0.9179 0.0000 0.0000 0.0000 0.9968 -0.0142 1.0000 1.0000 0.0000|1|16.33 726.27 59.67 820.56 3201.15
    hold 40|0.8920 0.0000 0.0000 0.0000 1.0000 0.0011 1.0000 1.0000 0.0000|1|15.98 727.98 60.02 820.88 3222.31
    push 3|0.9021 0.0000 0.0000 0.0000 0.5916 0.0001 1.0000 1.0000 0.5240|1|14.73 725.09 61.27 820.88 3471.32
    push 8|0.9456 0.0000 0.0000 0.0000 0.1349 -0.0004 1.0000 1.0000 1.0027|1|12.22 720.15 63.78 820.87 3687.64
    push 16|0.9934 0.0000 0.0000 0.0000 0.0100 0.0000 1.0000 1.0000 1.0017|1|11.67 716.92 64.33 769.58 2174.21;16.02 776.88 59.98 820.88 1516.47
    drop 4|0.8122 0.0000 0.0000 0.0000 0.0000 -0.0000 1.0000 1.0000 1.0000|1|13.63 729.06 62.37 820.86 3717.58
    drop 10|0.3338 0.0000 0.0000 0.0000 0.0000 -0.0000 1.0000 1.0000 1.0000|1|13.43 760.12 62.57 818.24 2256.83
    drop 20|0.0524 0.0000 0.0000 0.0000 0.0000 0.0213 1.0000 1.0000 1.0000|1|12.95 770.89 63.05 821.60 1992.23
    back 4|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.8151 0.9112 1.0000|0|49.89 742.88 121.83 801.49 3065.37
    back 10|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.4317 0.5418 1.0000|0|166.92 685.32 244.09 744.63 3352.39
    back 20|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.1125 0.1506 1.0000|0|288.60 650.58 343.46 700.09 2130.47
    back 40|0.0000 0.0000 0.0000 0.0000 0.0000 0.0000 0.0057 0.0078 1.0000|0|
    """
}

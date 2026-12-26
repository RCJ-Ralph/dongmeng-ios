import CoreGraphics
import XCTest
@testable import LiveTransCore

/// 标准答案是画板「锁定说话 · 锁从话筒里分裂出来」自己跑出来的数：同一段动作，每 1/60 秒走一步。
final class LockMotionTests: XCTestCase {
    private typealias Frames = [(frame: Int, values: [CGFloat])]
    private static let near = LockPose.Mic(radius: 32.5, width: 65, home: 92.48, neck: 11)
    private static let far = LockPose.Mic(radius: 22, width: 96, home: 78, neck: 9)

    /// 一个阶段一个阶段往下走，每个阶段走多少帧。
    private enum Stage: CaseIterable {
        case press, slide, lock, melt, light, pressAgain, loose

        var goal: LockMotion.Goal {
            switch self {
            case .press, .pressAgain: .init(isOut: true, isLit: true)
            case .slide: .init(isOut: true, push: 0.8, isLit: true)
            case .lock: .init(isOut: true, isShut: true, push: 1, isLit: true)
            case .melt, .loose: .init()
            case .light: .init(isLit: true)
            }
        }

        var frames: Int {
            switch self {
            case .slide: 40
            case .lock, .melt: 90
            default: 60
            }
        }
    }

    private func check(_ stage: Stage, _ expected: Frames, within limits: [CGFloat],
                       _ read: (LockMotion) -> [CGFloat], line: UInt = #line) {
        var motion = LockMotion(settled: .init(isLit: true))
        for step in Stage.allCases {
            for frame in 1...step.frames {
                _ = motion.step(1.0 / 60, to: step.goal)
                guard step == stage, let row = expected.first(where: { $0.frame == frame }) else { continue }
                for (index, pair) in zip(read(motion), row.values).enumerated() {
                    XCTAssertEqual(pair.0, pair.1, accuracy: limits[index], "\(stage) 第 \(frame) 帧第 \(index) 个", line: line)
                }
            }
            if step == stage { return }
        }
    }

    private func checkMotion(_ stage: Stage, _ expected: Frames, line: UInt = #line) {
        check(stage, expected, within: Array(repeating: 0.002, count: 7), {
            [$0.out, $0.shut, $0.push, $0.bow, $0.cut, $0.swell, $0.lit]
        }, line: line)
    }

    private func checkPose(_ mic: LockPose.Mic, _ stage: Stage, _ expected: Frames, line: UInt = #line) {
        check(stage, expected, within: [0.1, 0.004, 0.2, 0.2, 0.006, 0.006, 0.006], {
            let pose = LockPose($0, mic: mic)
            return [pose.travel, pose.iconScale, pose.whiteFrom, pose.whiteTo, pose.white,
                    pose.isSettled ? 0 : pose.edge, pose.iconOpacity]
        }, line: line)
    }

    /// 出来、锁上、锁扣、断开……七根弹簧和画板逐帧一样。
    func testBudding() {
        checkMotion(.press, [
            (4, [0.25622, 0, 0, 0, 0, 0, 1]),
            (8, [0.61399, 0, 0, 0, 0, 0, 1]),
            (12, [0.8541, 0, 0, 0, 0, 0, 1]),
            (16, [0.97025, 0, 0, 0, 0, 0, 1]),
            (20, [1.01021, 0, 0, 0, 0, 0, 1]),
            (24, [1.01582, 0, 0, 0, 0, 0, 1]),
            (28, [1.01089, 0, 0, 0, 0, 0, 1])
        ])
    }

    func testSliding() {
        checkMotion(.slide, [
            (4, [1, 0, 0.69324, 0.48268, 0.14871, 0, 1]),
            (8, [1, 0, 0.79018, 0.61513, 0.30024, 0, 1]),
            (12, [1, 0, 0.7991, 0.63618, 0.37142, 0, 1])
        ])
    }

    func testLocking() {
        checkMotion(.lock, [
            (4, [1, 0.40588, 0.97331, 0.87589, 0.99482, 0, 1]),
            (8, [1, 0.84023, 0.99755, 1.02296, 1.60096, 0.01253, 1]),
            (12, [1, 1.01578, 1, 1.02028, 1.88567, 0.00968, 1]),
            (16, [1, 1.0379, 1, 1.00086, 1.98047, 0.0018, 1]),
            (20, [1, 1.01886, 1, 0.99755, 2.00216, -0.00187, 1]),
            (24, [1, 1.00396, 1, 0.99943, 2.00359, 0, 1]),
            (28, [1, 0.99886, 1, 1, 2.00185, 0, 1])
        ])
    }

    func testMeltingBack() {
        checkMotion(.melt, [
            (4, [1, 1, 1, 0.24581, 0.71184, 0, 0.2172]),
            (8, [0.82391, 1, 1, 0.03886, 0.16251, 0, 0.03063]),
            (12, [0.48866, 1, 1, 0.00598, 0.035, 0, 0.00423]),
            (16, [0.25704, 1, 1, 0.00092, 0.00746, 0, 0]),
            (20, [0.12786, 1, 1, 0, 0.00159, 0, 0]),
            (24, [0.06174, 1, 1, 0, 0, 0.02652, 0]),
            (28, [0.02932, 1, 1, 0, 0, 0.01521, 0])
        ])
    }

    func testLettingGo() {
        checkMotion(.loose, [
            (4, [0.73623, 0, 0, 0, 0, 0, 0.2172]),
            (8, [0.41935, 0, 0, 0, 0, 0, 0.03063]),
            (12, [0.2167, 0, 0, 0, 0, 0, 0.00423]),
            (16, [0.10681, 0, 0, 0, 0, 0.01233, 0]),
            (20, [0.05132, 0, 0, 0, 0, 0.02561, 0]),
            (24, [0.0243, 0, 0, 0, 0, 0.01099, 0]),
            (28, [0.0114, 0, 0, 0, 0, -0.00137, 0])
        ])
    }

    /// 锁走到哪、图标多大多亮、白色漫到哪、蓝边多亮。
    func testPoseNear() {
        checkPose(Self.near, .press, [
            (4, [23.69, 0.6, 11.85, 5.82, 0, 1, 0]),
            (12, [78.99, 1, 39.49, 61.11, 0, 1, 1]),
            (20, [93.42, 1, 46.71, 75.55, 0, 1, 1])
        ])
        checkPose(Self.near, .lock, [
            (4, [95.95, 1.0723, 47.97, 78.07, 0.533, 1, 1]),
            (8, [93.44, 1.0403, 28.69, 57.63, 0.875, 1, 1]),
            (12, [92.39, 0.9952, 19.62, 48.54, 1, 1, 1]),
            (16, [92.25, 0.9882, 16.71, 45.7, 1, 0, 1]),
            (20, [92.37, 0.9942, 16.43, 45.42, 1, 0, 1])
        ])
        checkPose(Self.near, .melt, [
            (4, [92.48, 1, 25.86, 74.61, 1, 0, 1]),
            (8, [76.19, 0.8739, 9.57, 58.32, 1, 0, 0.685]),
            (12, [45.19, 0.6, -21.43, 27.32, 0.444, 0, 0]),
            (16, [23.77, 0.6, -42.85, 5.9, 0.06, 0, 0]),
            (20, [11.82, 0.6, -54.8, -6.05, 0.002, 0, 0])
        ])
        checkPose(Self.near, .loose, [
            (4, [68.09, 0.7862, 1.46, 50.21, 0, 1, 0.466]),
            (12, [20.04, 0.6, -46.58, 2.17, 0, 0.31, 0]),
            (20, [4.75, 0.6, -61.88, -13.13, 0, 0.073, 0])
        ])
    }

    func testPoseFar() {
        checkPose(Self.far, .press, [
            (4, [19.98, 0.6, 0, -12.1, 0, 1, 0]),
            (12, [66.62, 1, 20.31, 28.52, 0, 1, 1]),
            (20, [78.8, 1, 26.4, 40.7, 0, 1, 1])
        ])
        checkPose(Self.far, .lock, [
            (4, [81.47, 1.0723, 27.73, 43.37, 0.533, 1, 1]),
            (8, [78.96, 1.0403, 8.45, 31.61, 0.875, 1, 1]),
            (12, [77.91, 0.9952, -0.62, 26.65, 1, 1, 1]),
            (16, [77.77, 0.9882, -2.41, 25.73, 1, 1, 1]),
            (20, [77.89, 0.9942, -3.21, 25.36, 1, 1, 1])
        ])
        checkPose(Self.far, .melt, [
            (4, [78, 1, 6.9, 39.9, 1, 0, 1]),
            (8, [64.26, 0.8739, -6.84, 26.16, 0.97, 0, 0.685]),
            (12, [38.12, 0.6, -32.98, 0.02, 0.087, 0, 0]),
            (16, [20.05, 0.6, -45.1, -12.1, 0, 0, 0]),
            (20, [9.97, 0.6, -45.1, -12.1, 0, 0, 0])
        ])
        checkPose(Self.far, .loose, [
            (4, [57.43, 0.7862, -13.67, 19.33, 0, 1, 0.466]),
            (12, [16.9, 0.6, -45.1, -12.1, 0, 0.31, 0]),
            (20, [4, 0.6, -45.1, -12.1, 0, 0.073, 0])
        ])
    }

    /// 停稳以后不再动，省得一直重画；完全收回后复位，下次出来是开着的锁。
    func testComesToRest() {
        var motion = LockMotion()
        XCTAssertFalse(motion.step(1.0 / 60, to: .init()))
        let locked = LockMotion.Goal(isOut: true, isShut: true, push: 1, isLit: true)
        for _ in 0..<120 { _ = motion.step(1.0 / 60, to: locked) }
        XCTAssertFalse(motion.step(1.0 / 60, to: locked))
        XCTAssertEqual(motion, LockMotion(settled: locked).stepped(to: locked))
        for _ in 0..<120 { _ = motion.step(1.0 / 60, to: .init()) }
        XCTAssertFalse(motion.step(1.0 / 60, to: .init()))
        XCTAssertFalse(motion.isShown)
        XCTAssertEqual(motion.bow, 0)
        XCTAssertEqual(motion.shut, 0)
    }

    /// 开锁和关锁是两个样子：按住时锁扣开在锁身外面，滑的时候转回来但没扣上，锁上才扣下去。
    func testOpenAndClosedLookDifferent() {
        func pose(_ goal: LockMotion.Goal) -> LockPose { LockPose(LockMotion(settled: goal), mic: Self.near) }
        let open = pose(.init(isOut: true)), slid = pose(.init(isOut: true, push: 1)), shut = pose(.init(isOut: true, isShut: true))
        XCTAssertEqual(open.bowTurn, -1, accuracy: 0.001)
        XCTAssertEqual(open.bowLift, 2.6, accuracy: 0.001)
        XCTAssertEqual(slid.bowTurn, 1, accuracy: 0.001)
        XCTAssertEqual(slid.bowLift, 2.6, accuracy: 0.001)
        XCTAssertEqual(shut.bowTurn, 1, accuracy: 0.001)
        XCTAssertEqual(shut.bowLift, 0, accuracy: 0.001)
        XCTAssertFalse(open.isSplit)
        XCTAssertFalse(slid.isSplit)
        XCTAssertTrue(shut.isSettled)
    }

    /// 减弱动态效果：锁一直在原位，不和话筒连着，只淡入淡出，也不鼓。
    func testCalmOnlyFades() {
        var motion = LockMotion()
        for _ in 0..<60 {
            _ = motion.step(1.0 / 60, to: .init(isOut: true, isShut: true, push: 1, isLit: true), isCalm: true)
            let pose = LockPose(motion, mic: Self.far)
            XCTAssertEqual(pose.travel, 78)
            XCTAssertEqual(pose.iconScale, 1)
            XCTAssertTrue(pose.isSettled)
            XCTAssertEqual(motion.swell, 0)
        }
        XCTAssertEqual(LockPose(motion, mic: Self.far).lockOpacity, 1)
    }
}

private extension LockMotion {
    func stepped(to goal: Goal) -> LockMotion {
        var copy = self
        _ = copy.step(1.0 / 60, to: goal)
        return copy
    }
}

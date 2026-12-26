import CoreGraphics
import XCTest
@testable import LiveTransCore

/// 标准答案是画板同一段代码画出来的轮廓。
final class LockGooTests: XCTestCase {
    private func corners(_ contour: [LockGoo.Arc]) -> [CGPoint] { contour.map(\.to) }

    private func expect(_ goo: LockGoo, inset: CGFloat, _ expected: [[(CGFloat, CGFloat)]], line: UInt = #line) {
        let outline = goo.outline(inset: inset)
        XCTAssertEqual(outline.count, expected.count, line: line)
        for (contour, points) in zip(outline, expected) {
            XCTAssertEqual(contour.count, points.count, line: line)
            for (point, (x, y)) in zip(corners(contour), points) {
                XCTAssertEqual(point.x, x, accuracy: 0.002, line: line)
                XCTAssertEqual(point.y, y, accuracy: 0.002, line: line)
            }
        }
    }

    func testJoined() {
        let goo = LockGoo(micRadius: 32.5, lockRadius: 32.5, distance: 92.48, length: 0, cut: 0, neck: 11)
        expect(goo, inset: 0, [
            [(24.187, -21.708), (68.293, -21.708), (124.98, 0), (68.293, 21.708), (24.187, 21.708), (0, 32.5), (-32.5, 0), (0, -32.5)]
        ])
        expect(goo, inset: 1.25, [
            [(23.257, -20.873), (69.223, -20.873), (123.73, 0), (69.223, 20.873), (23.257, 20.873), (0, 31.25), (-31.25, 0), (0, -31.25)]
        ])
    }

    func testSlid() {
        let goo = LockGoo(micRadius: 32.5, lockRadius: 32.5, distance: 92.48, length: 0, cut: 0.4, neck: 11)
        expect(goo, inset: 0, [
            [(27.417, -17.452), (65.063, -17.452), (124.98, 0), (65.063, 17.452), (27.417, 17.452), (0, 32.5), (-32.5, 0), (0, -32.5)]
        ])
        expect(goo, inset: 1.25, [
            [(26.362, -16.781), (66.118, -16.781), (123.73, 0), (66.118, 16.781), (26.362, 16.781), (0, 31.25), (-31.25, 0), (0, -31.25)]
        ])
    }

    func testSnapped() {
        let goo = LockGoo(micRadius: 32.5, lockRadius: 33.8, distance: 95, length: 0, cut: 1.4, neck: 11)
        expect(goo, inset: 0, [
            [(31.627, -7.481), (41.084, 0), (31.627, 7.481), (0, 32.5), (-32.5, 0), (0, -32.5)],
            [(62.056, -7.56), (128.8, 0), (62.056, 7.56), (52.564, 0)]
        ])
        expect(goo, inset: 1.25, [
            [(30.411, -7.193), (35.999, 0), (30.411, 7.193), (0, 31.25), (-31.25, 0), (0, -31.25)],
            [(63.275, -7.281), (127.55, 0), (63.275, 7.281), (57.655, 0)]
        ])
    }

    func testFarJoined() {
        let goo = LockGoo(micRadius: 22, lockRadius: 22, distance: 52, length: 52, cut: 0, neck: 9)
        expect(goo, inset: 0, [
            [(16.628, -14.405), (35.372, -14.405), (74, 0), (35.372, 14.405), (16.628, 14.405), (0, 22), (-74, 0), (-52, -22)]
        ])
        expect(goo, inset: 1.25, [
            [(15.683, -13.587), (36.317, -13.587), (72.75, 0), (36.317, 13.587), (15.683, 13.587), (0, 20.75), (-72.75, 0), (-52, -20.75)]
        ])
    }

    func testDroplet() {
        let goo = LockGoo(micRadius: 22, lockRadius: 18, distance: 30, length: 52, cut: 0, neck: 9)
        expect(goo, inset: 0, [
            [(13.415, -17.436), (22.55, -16.386), (48, 0), (22.55, 16.386), (13.415, 17.436), (0, 22), (-74, 0), (-52, -22)]
        ])
        expect(goo, inset: 1.25, [
            [(12.653, -16.446), (23.067, -15.248), (46.75, 0), (23.067, 15.248), (12.653, 16.446), (0, 20.75), (-72.75, 0), (-52, -20.75)]
        ])
    }

    /// 两段圆弧的圆心、转的方向：外圈顺时针，脖子那两段逆时针。
    func testArcs() throws {
        let contour = LockGoo(micRadius: 32.5, lockRadius: 32.5, distance: 92.48, length: 0, cut: 0, neck: 11).outline()
        let first = try XCTUnwrap(contour.first?.first)
        XCTAssertEqual(first.center.x, 0, accuracy: 0.001)
        XCTAssertEqual(first.center.y, 0, accuracy: 0.001)
        XCTAssertGreaterThan(first.turn, 0)
        let neck = contour[0][1]
        XCTAssertEqual(neck.radius, 29.632, accuracy: 0.002)
        XCTAssertEqual(neck.center.x, 46.24, accuracy: 0.002)
        XCTAssertLessThan(neck.turn, 0)
        XCTAssertEqual(contour[0].map(\.turn).reduce(0, +), 2 * .pi, accuracy: 0.001)
    }

    /// 整套动作走一遍，中途随便改主意：每一帧的轮廓都闭合、接得上，没有坏数。
    func testOutlineAlwaysCloses() {
        let mics = [LockPose.Mic(radius: 32.5, width: 65, home: 92.48, neck: 11), LockPose.Mic(radius: 22, width: 96, home: 78, neck: 9)]
        for hold in stride(from: 2, through: 40, by: 3) {
            var motion = LockMotion()
            let plan: [(LockMotion.Goal, Int)] = [
                (.init(isOut: true, push: 0.5, isLit: true), hold), (.init(isOut: true, isShut: true, push: 1, isLit: true), hold),
                (.init(), hold / 2), (.init(isOut: true, isLit: true), hold), (.init(), 60)
            ]
            for (goal, frames) in plan {
                for _ in 0..<frames {
                    _ = motion.step(1.0 / 60, to: goal)
                    for mic in mics {
                        for (index, contour) in LockPose(motion, mic: mic).goo.outline(inset: 1.25).enumerated() {
                            // 对方的话筒中间有一段直的，回到起点靠这条直线。
                            checkClosed(contour, straight: index == 0 ? mic.width - 2 * mic.radius : 0)
                        }
                    }
                }
            }
        }
    }

    private func checkClosed(_ contour: [LockGoo.Arc], straight: CGFloat) {
        for arc in contour {
            XCTAssertTrue([arc.center.x, arc.center.y, arc.radius, arc.start, arc.turn].allSatisfy(\.isFinite))
            XCTAssertLessThanOrEqual(abs(arc.turn), .pi + 0.001)
            XCTAssertEqual(arc.center.x + arc.radius * cos(arc.start + arc.turn), arc.to.x, accuracy: 0.01)
            XCTAssertEqual(arc.center.y + arc.radius * sin(arc.start + arc.turn), arc.to.y, accuracy: 0.01)
        }
        guard let first = contour.first, let last = contour.last else { return XCTFail("空的轮廓") }
        XCTAssertEqual(first.from.x - straight, last.to.x, accuracy: 0.01)
        XCTAssertEqual(first.from.y, last.to.y, accuracy: 0.01)
    }
}

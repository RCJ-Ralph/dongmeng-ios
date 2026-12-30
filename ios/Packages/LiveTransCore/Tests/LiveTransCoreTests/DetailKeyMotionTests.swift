import XCTest
@testable import LiveTransCore

/// 详情键从菜单键里分裂出来、融回去（2026-12-30 Ralph 看过小样定的）。
final class DetailKeyMotionTests: XCTestCase {
    private func drive(_ motion: inout DetailKeyMotion, isOut: Bool, frames: Int = 240, each: (DetailKeyMotion) -> Void = { _ in }) -> Int {
        for frame in 1...frames {
            let moves = motion.step(1.0 / 60, isOut: isOut)
            each(motion)
            if !moves { return frame }
        }
        return frames + 1
    }

    /// 先是一团，再断成两团；停稳后圆心距 56，两边都是正圆。
    func testSplitsOnceAndSettles() {
        var motion = DetailKeyMotion(), counts: [Int] = []
        let frames = drive(&motion, isOut: true) {
            let count = $0.outlines().count
            if counts.last != count { counts.append(count) }
        }
        XCTAssertLessThan(frames, 90)
        XCTAssertEqual(counts, [1, 2])
        XCTAssertEqual(motion, DetailKeyMotion(isOut: true))
        XCTAssertEqual(motion.distance, 56)
        XCTAssertFalse(motion.isMoving)
        for (index, middle) in [CGFloat(0), 56].enumerated() {
            for point in motion.outlines()[index] { XCTAssertEqual(hypot(point.x - middle, point.y), 22, accuracy: 0.1) }
        }
    }

    /// 融回去：缩回八成就让胶囊出来，这时图标已经看不见、也点不到。
    func testMeltsBack() {
        var motion = DetailKeyMotion(isOut: true), clearAt: Int?, frame = 0
        XCTAssertFalse(motion.isClear)
        let frames = drive(&motion, isOut: false) {
            frame += 1
            if clearAt == nil, $0.isClear {
                clearAt = frame
                XCTAssertEqual($0.icon, 0)
                XCTAssertFalse($0.isReady)
            }
        }
        XCTAssertLessThan(clearAt ?? .max, 14, "不让胶囊等太久")
        XCTAssertLessThan(frames, 60)
        XCTAssertEqual(motion, DetailKeyMotion())
        XCTAssertFalse(motion.isMoving)
    }

    /// 半路改主意：从当时的样子接着走，不跳。
    func testChangesItsMindWithoutJumping() {
        for turn in stride(from: 1, through: 30, by: 3) {
            for isOut in [true, false] {
                var motion = DetailKeyMotion(isOut: !isOut), last = motion.distance
                func check(_ next: DetailKeyMotion) {
                    XCTAssertEqual(next.distance, last, accuracy: 9)
                    last = next.distance
                }
                _ = drive(&motion, isOut: isOut, frames: turn, each: check)
                _ = drive(&motion, isOut: !isOut, each: check)
                XCTAssertEqual(motion, DetailKeyMotion(isOut: !isOut))
            }
        }
    }

    /// 短的胶囊碰不到它，不用让；长的收到只比小圆多 90 时它就回来。
    func testRoom() {
        XCTAssertTrue(DetailKeyMotion.hasRoom(length: 189, open: 1, room: 197))
        XCTAssertFalse(DetailKeyMotion.hasRoom(length: 233, open: 1, room: 197))
        XCTAssertFalse(DetailKeyMotion.hasRoom(length: 233, open: 0.5, room: 197))
        XCTAssertTrue(DetailKeyMotion.hasRoom(length: 233, open: 0.45, room: 197))
        XCTAssertTrue(DetailKeyMotion.hasRoom(length: 233, open: 0, room: 197))
    }
}

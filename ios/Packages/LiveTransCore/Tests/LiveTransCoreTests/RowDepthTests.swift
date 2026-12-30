import XCTest
@testable import LiveTransCore

final class RowDepthTests: XCTestCase {
    private let fractions = (0...200).map { Double($0) / 200 } + [1e-12, 0.6 / 700, 1 - 1e-12]

    /// 和 2026-12-30 以前每行每帧都算的写法逐个比，要一模一样，不是差不多。
    func testLooksExactlyTheSameAsBefore() {
        for base in [0, 1, 7, 29, 59] {
            for index in 0..<90 {
                for fraction in fractions {
                    let depth = RowDepth(index: index, base: base, fraction: fraction)
                    let distance = abs(Double(index - base) - fraction)
                    let spot = "第 \(index) 句，滑到 \(base) + \(fraction)"
                    // 颜色、圆圈的大小和实心都只由它算。
                    XCTAssertEqual(depth.weight, max(0, 1 - distance), spot)
                    XCTAssertEqual(depth.splitOpacity, distance <= 1 ? 1 : max(0.72, 1.07 - distance * 0.07), spot)
                    XCTAssertEqual(depth.soloOpacity, distance <= 1 ? 1 : max(0.8, 1.05 - distance * 0.05), spot)
                }
            }
        }
    }

    /// 排着 90 句，滑动时只有附近 10 句去读滑到哪。
    func testOnlyNearbyRowsFollowEveryFrame() {
        var read: [Int] = []
        for index in 0..<90 {
            _ = RowDepth(index: index, base: 40, fraction: { () -> Double in read.append(index); return 0.5 }())
        }
        XCTAssertEqual(read, Array(36...45))
    }
}

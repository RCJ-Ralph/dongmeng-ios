import XCTest
@testable import LiveTransCore

final class VoicePulseTests: XCTestCase {
    /// 1.1 秒亮到头，再 1.1 秒退回去。中间几点是系统 easeInOut 的值。
    func testKeyPoints() {
        for (time, value) in [(0, 0), (0.11, 0.019722), (0.275, 0.129162), (0.55, 0.5), (0.825, 0.870838), (1.1, 1),
                              (1.375, 0.870838), (1.65, 0.5), (2.2, 0)] {
            XCTAssertEqual(VoicePulse.opacity(at: time), value, accuracy: 1e-5, "\(time) 秒")
        }
    }

    func testRepeats() {
        for time in stride(from: 0.05, to: 2.2, by: 0.05) {
            XCTAssertEqual(VoicePulse.opacity(at: time + 22), VoicePulse.opacity(at: time), accuracy: 1e-6)
        }
    }

    /// 每秒 30 次，相邻两次最多差一点点，看不出跳。
    func testStepsAreSmall() {
        for index in 0..<132 {
            let time = Double(index) * VoicePulse.step
            XCTAssertLessThan(abs(VoicePulse.opacity(at: time + VoicePulse.step) - VoicePulse.opacity(at: time)), 0.06)
        }
    }

    func testStartsUnseenForBadInput() {
        for time in [-1, .nan, .infinity] as [Double] { XCTAssertEqual(VoicePulse.opacity(at: time), 0) }
    }
}

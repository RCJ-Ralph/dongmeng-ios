import XCTest
@testable import LiveTransCore

final class LetterGearTests: XCTestCase {
    // A、D 两种、F、Y 三种、Z
    private let letters = [0, 3, 3, 5, 24, 24, 24, 25]

    private func gear(current: Int, enabled: [Bool]? = nil) -> LetterGear {
        LetterGear(letters: letters, enabled: enabled ?? letters.map { _ in true }, current: current)
    }

    func testEachLetterStopsAtItsFirstLanguage() {
        let gear = self.gear(current: 0)
        for (letter, index) in [(0, 0), (3, 1), (5, 3), (24, 4), (25, 7)] {
            XCTAssertEqual(gear.index(at: Double(letter)), Double(index), accuracy: 0.001)
        }
    }

    /// 起手的字母对着正选着的那种，按上去不跳。
    func testStartsFromTheCurrentLanguage() {
        XCTAssertEqual(gear(current: 6).index(at: 24), 6, accuracy: 0.001)
        XCTAssertEqual(gear(current: 6).index(at: 24.5), 6.5, accuracy: 0.001)
        XCTAssertEqual(gear(current: 2).index(at: 4), 2.5, accuracy: 0.001)
    }

    /// 连续地走，不倒转，不跳格。
    func testMovesContinuouslyInOneDirection() {
        let gear = self.gear(current: 5)
        var last = gear.index(at: 0)
        for step in 1...2_500 {
            let now = gear.index(at: Double(step) / 100)
            XCTAssertGreaterThanOrEqual(now, last)
            XCTAssertLessThan(now - last, 0.05)
            last = now
        }
    }

    func testPassesLanguagesThatAreNotEnabled() {
        let gear = self.gear(current: 0, enabled: [true, false, false, true, false, true, false, false])
        XCTAssertEqual(gear.index(at: 2.5), 1.5, accuracy: 0.001)
        XCTAssertEqual(gear.index(at: 24), 5, accuracy: 0.001)
        XCTAssertEqual(gear.index(at: 25), 5, accuracy: 0.001)
    }

    func testStopsAtBothEnds() {
        XCTAssertEqual(gear(current: 3).index(at: -0.4), 0)
        XCTAssertEqual(gear(current: 3).index(at: 25.4), 7)
        XCTAssertEqual(LetterGear(letters: [], enabled: [], current: 0).index(at: 3), 0)
    }
}

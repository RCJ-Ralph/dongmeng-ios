import XCTest
@testable import LiveTransCore

final class HandFeelTests: XCTestCase {
    /// 每一种都有得退：手机放不了时用系统震动。力度都在 0…1 里。
    func testNumbersAreInRange() {
        for feel in HandFeel.allCases {
            for piece in feel.pieces {
                switch piece {
                case let .tap(at, strength, sharp):
                    XCTAssertGreaterThanOrEqual(at, 0)
                    for value in [strength, sharp] { XCTAssertTrue((0.01...1).contains(value), "\(feel)") }
                case let .hum(at, length, from, to, sharp):
                    XCTAssertGreaterThanOrEqual(at, 0)
                    XCTAssertGreaterThan(length, 0)
                    for value in [from, to, sharp] { XCTAssertTrue((0...1).contains(value), "\(feel)") }
                }
            }
            switch feel.plain {
            case .soft(let value), .medium(let value), .heavy(let value), .rigid(let value):
                XCTAssertTrue((0.5...1).contains(value), "\(feel) 退回系统震动时不能太轻")
            case .success, .warning: break
            }
        }
    }

    /// 连续震和短促的分开放：强度曲线会压到同一份里所有的震动上。
    func testHumsAndTapsArePlayedApart() {
        for feel in HandFeel.allCases {
            XCTAssertEqual(feel.parts.flatMap { $0 }.count, feel.pieces.count)
            for part in feel.parts {
                let hums = part.filter { if case .hum = $0 { true } else { false } }.count
                XCTAssertTrue(hums == 0 || part.count == 1, "\(feel)")
            }
        }
        XCTAssertEqual(HandFeel.line.parts.count, 2)
        XCTAssertEqual(HandFeel.key.parts.count, 1)
    }

    /// 经过正中、连点回正中，要比吸住轻。
    func testPassingTheMiddleIsLighterThanTheGrab() {
        func hardest(_ feel: HandFeel) -> Double {
            feel.pieces.map { if case let .tap(_, strength, _) = $0 { strength } else { 0 } }.max() ?? 0
        }
        XCTAssertLessThan(hardest(.middle), hardest(.line))
        XCTAssertLessThan(hardest(.home), hardest(.line))
        XCTAssertGreaterThan(hardest(.letter), hardest(.dial), "换字母那一格重一点")
        XCTAssertLessThan(hardest(.up), hardest(.talk), "松开比按下轻")
    }

    func testPullsGetTighter() {
        for pull in HandPull.allCases {
            var last = -1.0
            for share in stride(from: 0.0, through: 1, by: 0.1) {
                let strength = pull.strength(share)
                XCTAssertGreaterThan(strength, last)
                last = strength
            }
            XCTAssertEqual(pull.strength(5), pull.strength(1))
            XCTAssertEqual(pull.strength(-1), pull.strength(0))
            XCTAssertEqual(pull.strength(.nan), pull.strength(0))
        }
        XCTAssertEqual(HandPull.lock.strength(0), 0, "刚按住话筒，还没往锁那边滑，不震")
    }

    /// 从 `start` 起，每隔 `gap` 秒过一格，过 `count` 格。返回震了的那几下：什么时候、多重。
    private func turn(_ pace: inout HandPace, from start: Double = 100, gap: Double, count: Int) -> [(at: Double, share: Double)] {
        (0..<count).compactMap { index in
            let time = start + Double(index) * gap
            return pace.pass(at: time).map { (time, $0) }
        }
    }

    func testSlowTurnTicksEveryStep() {
        var pace = HandPace()
        let ticks = turn(&pace, gap: 0.3, count: 12)
        XCTAssertEqual(ticks.count, 12)
        XCTAssertTrue(ticks.allSatisfy { $0.share == 1 })
    }

    /// 转得再快，任何一秒里都不超过 25 下。
    func testFastTurnStaysUnder25ASecond() {
        for gap in [0.001, 0.004, 1.0 / 120, 1.0 / 60, 0.02, 0.03, 0.039, 0.0401] {
            var pace = HandPace()
            let ticks = turn(&pace, gap: gap, count: Int(3 / gap))
            for tick in ticks {
                XCTAssertLessThanOrEqual(ticks.filter { $0.at >= tick.at && $0.at < tick.at + 1 }.count, 25, "每 \(gap) 秒过一格")
            }
            XCTAssertGreaterThan(ticks.count, 30, "快的时候也一直有：每 \(gap) 秒过一格")
        }
    }

    /// 越快越轻，最轻三成半。
    func testFasterIsLighter() {
        var last = 1.1
        for gap in [0.2, 0.1, 0.05, 0.02, 0.01, 0.004] {
            var pace = HandPace()
            let share = turn(&pace, gap: gap, count: 100).last?.share ?? 0
            XCTAssertLessThan(share, last, "每 \(gap) 秒过一格")
            XCTAssertGreaterThanOrEqual(share, 0.35)
            last = share
        }
        XCTAssertEqual(last, 0.35)
    }

    /// 跳过的不补：停手以后没有新的过格，就什么都不会来；再动，第一格是原来的重量。
    func testNothingIsOwedAfterStopping() {
        var pace = HandPace()
        let fast = turn(&pace, gap: 0.005, count: 200)
        XCTAssertLessThan(fast.count, 200)
        XCTAssertEqual(pace.pass(at: 103), 1)
    }

    /// 时间倒着走（改了系统时间）也不会一直哑着。
    func testSurvivesTimeGoingBack() {
        var pace = HandPace()
        XCTAssertNotNil(pace.pass(at: 100))
        XCTAssertNotNil(pace.pass(at: 50))
    }
}

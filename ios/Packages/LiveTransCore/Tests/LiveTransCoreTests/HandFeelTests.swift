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

    /// 重档：力度是中档的 1.3 倍、最多到 1；时间和锐度一点不变。
    func testEverythingIsAtTheHeavyLevel() {
        XCTAssertEqual(HandLevel.now, 1.3)
        for feel in HandFeel.allCases {
            XCTAssertEqual(feel.pieces.count, feel.middle.count)
            for (now, middle) in zip(feel.pieces, feel.middle) {
                switch (now, middle) {
                case let (.tap(at, strength, sharp), .tap(at0, strength0, sharp0)):
                    XCTAssertEqual([at, sharp], [at0, sharp0], "\(feel)")
                    XCTAssertEqual(strength, min(1, strength0 * 1.3), accuracy: 1e-9, "\(feel)")
                case let (.hum(at, length, from, to, sharp), .hum(at0, length0, from0, to0, sharp0)):
                    XCTAssertEqual([at, length, sharp], [at0, length0, sharp0], "\(feel)")
                    XCTAssertEqual(from, min(1, from0 * 1.3), accuracy: 1e-9, "\(feel)")
                    XCTAssertEqual(to, min(1, to0 * 1.3), accuracy: 1e-9, "\(feel)")
                default: XCTFail("\(feel) 换了一种震法")
                }
            }
        }
        // 写死几个数，免得两边一起算错。
        XCTAssertEqual(taps(.key), [0.585])
        XCTAssertEqual(taps(.talk), [1], "0.8 × 1.3 过了 1，封顶")
        XCTAssertEqual(taps(.up), [0.52])
        XCTAssertEqual(taps(.lock), [0.65, 1])
        XCTAssertEqual(taps(.dial), [0.455])
        XCTAssertEqual(taps(.letter), [0.845])
        XCTAssertEqual(taps(.push), [1])
    }

    /// 封顶以后轻重关系还在，也没有哪一下因为封顶变得比原来轻。
    func testOrderSurvivesTheCap() {
        func hardest(_ feel: HandFeel) -> Double { taps(feel).max() ?? 0 }
        XCTAssertLessThan(hardest(.up), hardest(.talk), "松开比按下轻")
        XCTAssertLessThan(hardest(.middle), hardest(.line), "经过正中比吸住轻")
        XCTAssertLessThan(hardest(.home), hardest(.line))
        XCTAssertLessThan(hardest(.dial), hardest(.letter), "普通一格比换字母轻")
        XCTAssertLessThan(hardest(.key), hardest(.talk), "点一下键比按住话筒轻")
        XCTAssertLessThan(taps(.lock)[0], taps(.lock)[1], "扣上的第一下比第二下轻")
        // 转得最快时乘 0.35，仍比慢慢转的一格轻。
        XCTAssertLessThan(hardest(.letter) * 0.35, hardest(.dial))
    }

    /// 登录这一路（2026-12-30 Jason 定的数）：每种只有一下短促的，落下最重。退回系统震动时也只有一下，次序一样。
    func testSignInFeels() {
        XCTAssertEqual(HandFeel.signedIn.middle, [.tap(0, 0.35, 0.85)])
        XCTAssertEqual(HandFeel.land.middle, [.tap(0, 0.65, 0.35), .hum(12, 140, 0.28, 0, 0.1)])
        XCTAssertEqual(HandFeel.refused.middle, [.tap(0, 0.55, 0.08)])
        XCTAssertEqual([HandFeel.softLanding, HandFeel.softRefusal], [0.75, 0.6])
        XCTAssertEqual([taps(.signedIn), taps(.key), taps(.refused), taps(.land)], [[0.455], [0.585], [0.715], [0.845]], "从轻到重")
        let plain = [HandFeel.signedIn, .refused, .land].compactMap { feel -> Double? in
            switch feel.plain {
            case .soft(let value), .medium(let value), .heavy(let value), .rigid(let value): value
            case .success, .warning: nil
            }
        }
        XCTAssertEqual(plain.count, 3, "系统的「成功」「警告」是两下，不能用")
        XCTAssertEqual(plain, plain.sorted())
    }

    /// 只看短促的那几下多重，四舍五入到千分位。
    private func taps(_ feel: HandFeel) -> [Double] {
        feel.pieces.compactMap { if case let .tap(_, strength, _) = $0 { (strength * 1000).rounded() / 1000 } else { nil } }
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
        // 跟着手指走的也是重档。
        XCTAssertEqual(HandPull.lock.strength(1), 0.455, accuracy: 1e-9)
        XCTAssertEqual(HandPull.push.strength(0), 0.104, accuracy: 1e-9)
        XCTAssertEqual(HandPull.push.strength(1), 0.585, accuracy: 1e-9)
        XCTAssertEqual(HandPull.taut.strength(1), 0.65, accuracy: 1e-9)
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

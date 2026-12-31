import CoreGraphics
import XCTest
@testable import LiveTransCore

/// 期望值由画板「单向 ⇄ 面对面」的动画代码算出来，App 里的每一帧都要和它一样。
final class ModeSwitchTests: XCTestCase {
    private typealias Place = ModeSwitch.Place
    private let scene = ModeSwitch.Scene()

    private static func rhythm(_ text: String, _ starts: [Int]) -> TypingRhythm {
        TypingRhythm(Array(text), wordStarts: Set(starts))
    }

    private static let chinese = rhythm("早上好，今天想说点什么？", [0, 2, 3, 4, 6, 8, 9, 11])
    private static let english = rhythm("Good morning. Ready to talk?", [0, 4, 5, 12, 13, 14, 19, 20, 22, 23, 27])

    private func makeSwitch(isFace: Bool = false) -> ModeSwitch {
        var value = ModeSwitch(isFace: isFace)
        value.say(Self.chinese, at: .solo, types: false)
        value.say(Self.chinese, at: .near, types: false)
        value.say(Self.english, at: .far, types: false)
        return value
    }

    // MARK: - 打字和删字

    func testTypingFollowsTheBoard() {
        let japanese = Self.rhythm("おはようございます", [0, 4, 5, 6, 7])
        let short = Self.rhythm("Hello", [0])
        let expected: [(TypingRhythm, Double, [Double])] = [
            (Self.chinese, 0.9, [0.03991, 0.09305, 0.21579, 0.27743, 0.43951, 0.47795, 0.57178, 0.61905, 0.72772, 0.87393, 0.92729, 1]),
            (Self.english, 0.9, [0.02684, 0.04559, 0.06385, 0.08847, 0.10943, 0.2092, 0.23015, 0.248, 0.26282, 0.2784, 0.29214, 0.31073, 0.35239, 0.45034, 0.59447, 0.61217, 0.62894, 0.64639, 0.66282, 0.67979, 0.74577, 0.76076, 0.78499, 0.85902, 0.88029, 0.90553, 0.93231, 1]),
            (japanese, 0.9, [0.04747, 0.10514, 0.25762, 0.30216, 0.46017, 0.60697, 0.77807, 0.93896, 1]),
            (short, 0.146993, [0.34666, 0.52123, 0.65436, 0.76582, 1]),
        ]
        for (rhythm, duration, moments) in expected {
            XCTAssertEqual(rhythm.duration, duration, accuracy: 1e-5)
            XCTAssertEqual(rhythm.moments.count, moments.count)
            for (a, b) in zip(rhythm.moments, moments) { XCTAssertEqual(a, b, accuracy: 2e-5) }
        }
    }

    /// 垫在开屏底下的问候语先不分词、后换上真正的节奏：露出来的字数一个不差，换完以后每一步都和一开始就分好的一样。
    func testSplittingLaterChangesNothingOnScreen() {
        let words = ["早上好，今天想说点什么？", "Good morning. Ready to talk?", "おはようございます", "สวัสดีตอนเช้า"]
        for text in words {
            let split = TypingRhythm(text), rough = TypingRhythm(unsplit: text)
            XCTAssertEqual(rough.count, split.count, text)
            XCTAssertEqual(rough.quiet, split.quiet, text)
        }
        for isFace in [false, true] {
            var late = ModeSwitch(isFace: isFace), early = ModeSwitch(isFace: isFace)
            for (place, text) in zip(Place.allCases, words) {
                late.say(TypingRhythm(unsplit: text), at: place, types: false)
                early.say(TypingRhythm(text), at: place, types: false)
            }
            XCTAssertEqual(Place.allCases.map { late.letters($0, in: scene) }, Place.allCases.map { early.letters($0, in: scene) })
            for (place, text) in zip(Place.allCases, words) { late.say(TypingRhythm(text), at: place, types: false) }
            for value in [!isFace, isFace] {
                late.turn(toFace: value, in: scene)
                early.turn(toFace: value, in: scene)
                for step in 0..<180 {
                    _ = late.step(1.0 / 60, in: scene)
                    _ = early.step(1.0 / 60, in: scene)
                    XCTAssertEqual(late, early, "切到 \(value ? "面对面" : "单向")，第 \(step) 帧")
                }
            }
        }
    }

    func testDeletingFollowsTheBoard() {
        let expected: [(TypingRhythm, [Double])] = [
            (Self.chinese, [0, 0.07406, 0.12983, 0.1876, 0.24773, 0.31075, 0.37743, 0.449, 0.52774, 0.619, 0.76, 0.98, 1]),
            (Self.english, [0, 0.0406, 0.06144, 0.08252, 0.10386, 0.12547, 0.14738, 0.16959, 0.19213, 0.21503, 0.2383, 0.26199, 0.28613, 0.31075, 0.33591, 0.36166, 0.38808, 0.41525, 0.44328, 0.47231, 0.50253, 0.53421, 0.56772, 0.60369, 0.64327, 0.68913, 0.76, 0.98, 1]),
        ]
        for (rhythm, marks) in expected {
            for (left, mark) in marks.enumerated() {
                XCTAssertEqual(rhythm.progress(left: left), mark, accuracy: 2e-5)
                // 表里的数四舍五入过，会差在这一刻前后；用没舍的。
                XCTAssertEqual(rhythm.left(at: rhythm.progress(left: left)), left)
            }
        }
    }

    func testEveryLetterComesOutInOrder() {
        for rhythm in [Self.chinese, Self.english, TypingRhythm("สวัสดีตอนเช้า"), TypingRhythm("صباح الخير")] {
            XCTAssertEqual(rhythm.written(at: 0), 0)
            XCTAssertEqual(rhythm.written(at: 1), rhythm.count)
            var last = 0
            for step in 0...200 {
                let letters = rhythm.written(at: Double(step) / 200)
                XCTAssertGreaterThanOrEqual(letters, last)
                last = letters
            }
            for letters in 1...rhythm.count { XCTAssertEqual(rhythm.written(at: rhythm.progress(written: letters)), letters) }
        }
        XCTAssertEqual(TypingRhythm("").written(at: 0.5), 0)
        XCTAssertEqual(TypingRhythm("").left(at: 0.5), 0)
    }

    // MARK: - 切换

    /// 第几帧（每秒 60 帧）、整体、白圈、白圈速度、正中打出多少、线、两边打出多少、三句各几个字、哪几处有光标。
    private struct Row {
        let frame: Int
        let values: [Double]
        let letters: [Int]
        let carets: [Bool]

        init(_ frame: Int, _ values: [Double], _ letters: [Int], _ carets: String) {
            self.frame = frame
            self.values = values
            self.letters = letters
            self.carets = carets.map { $0 == "1" }
        }
    }

    private func check(_ value: inout ModeSwitch, in scene: ModeSwitch.Scene, _ rows: [Row], line: UInt = #line) {
        var frame = 0
        for row in rows {
            while frame < row.frame {
                _ = value.step(1.0 / 60, in: scene)
                frame += 1
                // 同一时刻只能有一处：线，或者光标。
                let lit = Place.allCases.filter { value.caret($0, in: scene) > 0 }
                if value.showsLine(in: scene) { XCTAssertEqual(lit, [], "第 \(frame) 帧", line: line) }
                XCTAssertFalse(lit.contains(.solo) && lit.count > 1, "第 \(frame) 帧", line: line)
            }
            let values = [value.progress, value.ring, value.ringSpeed, value.solo, value.line, value.face]
            for (index, pair) in zip(values, row.values).enumerated() {
                XCTAssertEqual(pair.0, pair.1, accuracy: index == 2 ? 0.02 : 0.0016, "第 \(frame) 帧第 \(index) 项", line: line)
            }
            XCTAssertEqual(Place.allCases.map { value.letters($0, in: scene) }, row.letters, "第 \(frame) 帧", line: line)
            XCTAssertEqual(Place.allCases.map { value.caret($0, in: scene) > 0 }, row.carets, "第 \(frame) 帧", line: line)
        }
    }

    func testGoingToFaceToFaceFollowsTheBoard() {
        var value = makeSwitch()
        value.turn(toFace: true, in: scene)
        check(&value, in: scene, [
            Row(6, [0.21442, 0.48851, 5.7254, 0.33333, 0, 0], [6, 0, 0], "100"),
            Row(12, [0.50798, 0.88489, 2.3119, 0, 0.09804, 0], [0, 0, 0], "000"),
            Row(18, [0.72001, 1.00028, 0.4101, 0, 0.39216, 0], [0, 0, 0], "000"),
            Row(24, [0.84863, 1.01064, -0.0458, 0, 0.68627, 0], [0, 0, 0], "000"),
            Row(30, [0.92063, 1.00427, -0.056, 0, 0.98039, 0], [0, 0, 0], "000"),
            Row(36, [0.9592, 1.00075, -0.0184, 0, 1, 0.192], [0, 2, 5], "011"),
            Row(42, [0.97929, 0.99991, -0.0023, 0, 1, 0.392], [0, 4, 13], "011"),
            Row(48, [0.98959, 0.9999, 0.0007, 0, 1, 0.592], [0, 7, 14], "011"),
            Row(54, [0.9948, 0.99997, 0.0005, 0, 1, 0.792], [0, 9, 23], "011"),
            Row(60, [0.99741, 1, 0.0001, 0, 1, 0.992], [0, 11, 27], "011"),
            Row(66, [0.99872, 1, 0, 0, 1, 1], [0, 12, 28], "011"),
            Row(72, [0.99936, 1, 0, 0, 1, 1], [0, 12, 28], "011"),
            Row(78, [1, 1, 0, 0, 1, 1], [0, 12, 28], "011"),
        ])
        XCTAssertFalse(value.isTurning)
        value.turn(toFace: false, in: scene)
        check(&value, in: scene, [
            Row(6, [0.78558, 0.51149, -5.7254, 0, 1, 0.375], [0, 6, 16], "011"),
            Row(12, [0.49202, 0.11511, -2.3119, 0, 0.87647, 0], [0, 0, 0], "000"),
            Row(18, [0.27999, -0.00028, -0.4101, 0, 0.58235, 0], [0, 0, 0], "000"),
            Row(24, [0.15137, -0.01064, 0.0458, 0, 0.28824, 0], [0, 0, 0], "000"),
            Row(30, [0.07937, -0.00427, 0.056, 0.00933, 0, 0], [0, 0, 0], "100"),
            Row(36, [0.0408, -0.00075, 0.0184, 0.20933, 0, 0], [2, 0, 0], "100"),
            Row(42, [0.02071, 0.00009, 0.0023, 0.40933, 0, 0], [4, 0, 0], "100"),
            Row(48, [0.01041, 0.0001, -0.0007, 0.60933, 0, 0], [7, 0, 0], "100"),
            Row(54, [0.0052, 0.00003, -0.0005, 0.80933, 0, 0], [9, 0, 0], "100"),
            Row(60, [0.00259, 0, -0.0001, 1, 0, 0], [12, 0, 0], "100"),
            Row(66, [0, 0, 0, 1, 0, 0], [12, 0, 0], "100"),
        ])
        XCTAssertFalse(value.isTurning)
    }

    /// 删到一半又点回来：从还剩的那几个字接着打。
    func testTurningBackWhileDeleting() {
        var value = makeSwitch()
        value.turn(toFace: true, in: scene)
        for _ in 0..<5 { _ = value.step(1.0 / 60, in: scene) }
        value.turn(toFace: false, in: scene)
        check(&value, in: scene, [
            Row(6, [0.24912, 0.35456, -2.8882, 0.77178, 0, 0], [9, 0, 0], "100"),
            Row(12, [0.18311, 0.10745, -1.719, 0.97178, 0, 0], [11, 0, 0], "100"),
            Row(18, [0.11185, 0.01097, -0.4301, 1, 0, 0], [12, 0, 0], "100"),
            Row(24, [0.06285, -0.00539, -0.0165, 1, 0, 0], [12, 0, 0], "100"),
        ])
    }

    /// 两边打到一半又点回来：从已经打出来的几个字开始删。
    func testTurningBackWhileTyping() {
        var value = makeSwitch()
        value.turn(toFace: true, in: scene)
        for _ in 0..<46 { _ = value.step(1.0 / 60, in: scene) }
        XCTAssertEqual(value.letters(.near, in: scene), 6)
        XCTAssertEqual(value.letters(.far, in: scene), 14)
        value.turn(toFace: false, in: scene)
        check(&value, in: scene, [
            Row(6, [0.77902, 0.51144, -5.7247, 0, 0.87647, 0], [0, 0, 0], "000"),
            Row(12, [0.48875, 0.1151, -2.3116, 0, 0.58235, 0], [0, 0, 0], "000"),
            Row(18, [0.27837, -0.00028, -0.4101, 0, 0.28824, 0], [0, 0, 0], "000"),
            Row(24, [0.15057, -0.01064, 0.0458, 0.00933, 0, 0], [0, 0, 0], "100"),
            Row(30, [0.07897, -0.00427, 0.056, 0.20933, 0, 0], [2, 0, 0], "100"),
            Row(36, [0.04061, -0.00075, 0.0184, 0.40933, 0, 0], [4, 0, 0], "100"),
            Row(42, [0.02061, 0.00009, 0.0023, 0.60933, 0, 0], [7, 0, 0], "100"),
            Row(48, [0.01037, 0.0001, -0.0007, 0.80933, 0, 0], [9, 0, 0], "100"),
            Row(54, [0.00518, 0.00003, -0.0005, 1, 0, 0], [12, 0, 0], "100"),
            Row(60, [0.00258, 0, -0.0001, 1, 0, 0], [12, 0, 0], "100"),
            Row(66, [0, 0, 0, 1, 0, 0], [12, 0, 0], "100"),
        ])
    }

    /// 单向那边是字幕：没有字可删，字幕淡掉以后线从正中跑出来。
    func testLeavingSubtitles() {
        let scene = ModeSwitch.Scene(greetsSolo: false)
        var value = makeSwitch()
        value.turn(toFace: true, in: scene)
        check(&value, in: scene, [
            Row(6, [0.21442, 0.48851, 5.7254, 0, 0, 0], [0, 0, 0], "000"),
            Row(12, [0.50798, 0.88489, 2.3119, 0, 0.2451, 0], [0, 0, 0], "000"),
            Row(18, [0.72001, 1.00028, 0.4101, 0, 0.53922, 0], [0, 0, 0], "000"),
            Row(24, [0.84863, 1.01064, -0.0458, 0, 0.83333, 0], [0, 0, 0], "000"),
            Row(30, [0.92063, 1.00427, -0.056, 0, 1, 0.092], [0, 1, 4], "011"),
            Row(36, [0.9592, 1.00075, -0.0184, 0, 1, 0.292], [0, 4, 10], "011"),
            Row(42, [0.97929, 0.99991, -0.0023, 0, 1, 0.492], [0, 6, 14], "011"),
            Row(48, [0.98959, 0.9999, 0.0007, 0, 1, 0.692], [0, 8, 20], "011"),
            Row(54, [0.9948, 0.99997, 0.0005, 0, 1, 0.892], [0, 10, 25], "011"),
            Row(60, [0.99741, 1, 0.0001, 0, 1, 1], [0, 12, 28], "011"),
            Row(66, [0.99872, 1, 0, 0, 1, 1], [0, 12, 28], "011"),
            Row(72, [0.99936, 1, 0, 0, 1, 1], [0, 12, 28], "011"),
            Row(78, [1, 1, 0, 0, 1, 1], [0, 12, 28], "011"),
        ])
    }

    /// 面对面那边是对话：字幕淡掉以后线收回正中，变成问候语的光标。
    func testLeavingConversation() {
        let scene = ModeSwitch.Scene(greetsFace: false)
        var value = makeSwitch(isFace: true)
        value.turn(toFace: false, in: scene)
        check(&value, in: scene, [
            Row(6, [0.78558, 0.51149, -5.7254, 0, 1, 0], [0, 0, 0], "000"),
            Row(12, [0.49202, 0.11511, -2.3119, 0, 0.7549, 0], [0, 0, 0], "000"),
            Row(18, [0.27999, -0.00028, -0.4101, 0, 0.46078, 0], [0, 0, 0], "000"),
            Row(24, [0.15137, -0.01064, 0.0458, 0, 0.16667, 0], [0, 0, 0], "000"),
            Row(30, [0.07937, -0.00427, 0.056, 0.092, 0, 0], [1, 0, 0], "100"),
            Row(36, [0.0408, -0.00075, 0.0184, 0.292, 0, 0], [4, 0, 0], "100"),
            Row(42, [0.02071, 0.00009, 0.0023, 0.492, 0, 0], [6, 0, 0], "100"),
            Row(48, [0.01041, 0.0001, -0.0007, 0.692, 0, 0], [8, 0, 0], "100"),
            Row(54, [0.0052, 0.00003, -0.0005, 0.892, 0, 0], [10, 0, 0], "100"),
            Row(60, [0.00259, 0, -0.0001, 1, 0, 0], [12, 0, 0], "100"),
            Row(66, [0, 0, 0, 1, 0, 0], [12, 0, 0], "100"),
        ])
    }

    /// 连着乱点，眼前的字数不会跳。
    func testLettersNeverJumpWhenTurningAtAnyMoment() {
        for wait in stride(from: 1, through: 110, by: 3) {
            var value = makeSwitch()
            value.turn(toFace: true, in: scene)
            for _ in 0..<wait { _ = value.step(1.0 / 60, in: scene) }
            for isFace in [false, true, false] {
                let before = Place.allCases.map { value.letters($0, in: scene) }
                value.turn(toFace: isFace, in: scene)
                _ = value.step(1.0 / 60, in: scene)
                for (a, b) in zip(before, Place.allCases.map { value.letters($0, in: scene) }) {
                    XCTAssertLessThanOrEqual(abs(a - b), 5, "等了 \(wait) 帧")
                }
                for _ in 0..<7 { _ = value.step(1.0 / 60, in: scene) }
            }
            var frames = 0
            while value.isTurning, frames < 400 {
                _ = value.step(1.0 / 60, in: scene)
                frames += 1
            }
            XCTAssertLessThan(frames, 400)
            XCTAssertEqual(value.letters(.solo, in: scene), Self.chinese.count)
            XCTAssertEqual(value.letters(.near, in: scene), 0)
        }
    }

    /// 字都到位以后，商标键还要再走一会儿：这段时间另一边那句不能又冒出来。
    func testOldGreetingStaysAwayUntilTheKeyRests() {
        for toFace in [true, false] {
            var value = makeSwitch(isFace: !toFace)
            value.turn(toFace: toFace, in: scene)
            let old: [Place] = toFace ? [.solo] : [.near, .far]
            var seen = old.map { value.letters($0, in: scene) }, frames = 0
            while value.isTurning, frames < 600 {
                _ = value.step(1.0 / 60, in: scene)
                let now = old.map { value.letters($0, in: scene) }
                for (before, after) in zip(seen, now) { XCTAssertLessThanOrEqual(after, before, "第 \(frames) 帧") }
                seen = now
                frames += 1
            }
            XCTAssertLessThan(frames, 600)
            XCTAssertEqual(seen, old.map { _ in 0 })
        }
    }

    /// 换了语言：旧的一句先淡掉，新的再从头打，光标一直在。
    func testNewSentenceWaitsForTheOldOneToFade() {
        var value = makeSwitch()
        value.say(Self.english, at: .solo, types: true)
        var frames = 0
        while value.letters(.solo, in: scene) == 0, frames < 100 {
            XCTAssertEqual(value.caret(.solo, in: scene), 1)
            _ = value.step(1.0 / 60, in: scene)
            frames += 1
        }
        XCTAssertGreaterThanOrEqual(Double(frames) / 60, ModeSwitch.changeTime - 0.01)
        XCTAssertLessThan(Double(frames) / 60, ModeSwitch.changeTime + 0.1)
        while value.step(1.0 / 60, in: scene), frames < 600 { frames += 1 }
        XCTAssertEqual(value.letters(.solo, in: scene), Self.english.count)
    }

    /// 打完以后只有光标还在变：别的都读不带闪烁的那一份，一帧也不用重画（2026-12-28）。
    func testOnlyTheCaretChangesWhileBlinking() {
        var value = makeSwitch()
        value.type(.solo)
        while value.caret(.solo, in: scene) == 1, value.blink(.solo) == 0 { _ = value.step(1.0 / 60, in: scene) }
        let still = value.withoutBlink
        XCTAssertEqual(still.caret(.solo, in: scene), 0)
        XCTAssertEqual(still.letters(.solo, in: scene), Self.chinese.count)
        var lights = 0, light = value.blink(.solo), frames = 0
        while value.step(1.0 / 60, in: scene), frames < 200 {
            frames += 1
            XCTAssertEqual(value.withoutBlink, still, "第 \(frames) 帧")
            XCTAssertEqual(value.blink(.solo), value.caret(.solo, in: scene))
            if value.blink(.solo) != light { lights += 1 }
            light = value.blink(.solo)
        }
        XCTAssertGreaterThan(frames, 80)
        // 亮着、灭着的时候光标也不用画。
        XCTAssertLessThan(lights, 32)
    }

    func testCaretBlinksOnceThenRests() {
        var value = makeSwitch()
        value.type(.solo)
        XCTAssertEqual(value.letters(.solo, in: scene), 0)
        XCTAssertEqual(value.caret(.solo, in: scene), 1)
        var frames = 0, wentDark = false, cameBack = false
        while value.step(1.0 / 60, in: scene), frames < 400 {
            frames += 1
            let light = value.caret(.solo, in: scene)
            if light == 0 { wentDark = true } else if wentDark { cameBack = true }
        }
        XCTAssertTrue(wentDark && cameBack)
        XCTAssertEqual(value.caret(.solo, in: scene), 0)
        XCTAssertEqual(Double(frames) / 60, Self.chinese.duration + 1.5, accuracy: 0.06)
        XCTAssertFalse(value.isTurning)
    }

    /// 商标键：出来约 0.6 秒，收回去约 0.4 秒。
    func testBrandKeyComesAndGoes() {
        func check(_ value: inout ModeSwitch, _ rows: [(frame: Int, key: Double, opacity: Double, scale: Double)]) {
            var frame = 0
            for row in rows {
                while frame < row.frame {
                    _ = value.step(1.0 / 60, in: scene)
                    frame += 1
                }
                XCTAssertEqual(value.key, row.key, accuracy: 0.0002, "第 \(frame) 帧")
                XCTAssertEqual(value.keyOpacity(isCalm: false), row.opacity, accuracy: 0.0005, "第 \(frame) 帧")
                XCTAssertEqual(value.keyScale(isCalm: false), row.scale, accuracy: 0.0005, "第 \(frame) 帧")
            }
        }
        var value = makeSwitch()
        XCTAssertEqual(value.keyOpacity(isCalm: false), 0)
        value.turn(toFace: true, in: scene)
        check(&value, [(6, 0.16247, 0.03577, 0.60694), (12, 0.41508, 0.60854, 0.73727), (18, 0.62461, 0.9938, 0.89043), (36, 0.92075, 1, 1.0)])
        value.settle()
        value.turn(toFace: false, in: scene)
        check(&value, [(6, 0.66957, 1, 0.91956), (12, 0.32651, 0.36913, 0.67804), (18, 0.14259, 0.01706, 0.60328), (24, 0.05915, 0, 0.6)])
        value.settle()
        XCTAssertEqual(value.keyBloom(isCalm: false), 0)
        XCTAssertEqual(value.zoomOpacity, 1)
    }

    func testReduceMotionOnlyFades() {
        let calm = ModeSwitch.Scene(isCalm: true)
        var value = makeSwitch()
        value.turn(toFace: true, in: calm)
        var frames = 0
        while value.step(1.0 / 60, in: calm) {
            frames += 1
            XCTAssertFalse(value.showsLine(in: calm))
            for place in Place.allCases {
                XCTAssertEqual(value.caret(place, in: calm), 0)
                XCTAssertGreaterThan(value.letters(place, in: calm), 0)
            }
            XCTAssertEqual(value.ring, 1)
        }
        XCTAssertEqual(Double(frames) / 60, 0.24, accuracy: 0.04)
        XCTAssertEqual(value.divider(in: calm), 1)
    }

    // MARK: - 线

    private struct Shape {
        let progress: Double
        var greetsSolo = true
        var hasCarets = true
        var soloY: CGFloat = 414
        /// 每截线的头、正中、尾。
        let strands: [[CGPoint]]
        var grays: [Double] = []
        var glows: [Double] = []
        var opacity = 1.0
        var reach: CGFloat?
        var trailGrays: [Double] = []
    }

    func testLineFollowsTheBoard() {
        let track = SwitchLine.Track(center: CGPoint(x: 196.5, y: 386.5), reach: 164)
        let near = SwitchLine.Caret(center: CGPoint(x: 33.5, y: 438), height: 31)
        let far = SwitchLine.Caret(center: CGPoint(x: 359.5, y: 335), height: 33)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        let shapes: [Shape] = [
            Shape(progress: 0.1, strands: [[at(197.03, 393.34), at(195.97, 408.22), at(195.97, 423.22)]]),
            Shape(progress: 0.25, strands: [[at(210.07, 385.49), at(194.96, 385.82), at(182.93, 394.25)]]),
            Shape(progress: 0.36, strands: [[at(222.62, 386.5), at(196.5, 386.5), at(170.38, 386.5)]]),
            Shape(progress: 0.4, strands: [[at(161.62, 386.5), at(189.48, 386.5), at(217.35, 386.5)], [at(231.42, 386.5), at(203.52, 386.5), at(175.62, 386.5)]], grays: [249, 249, 248, 247, 247], glows: [1, 0.977, 0.904, 0.824, 0.787], reach: 0.43, trailGrays: [238, 238, 238, 238, 238, 238, 238, 238]),
            Shape(progress: 0.55, strands: [[at(112.83, 386.5), at(138.62, 386.5), at(164.4, 386.5)], [at(280.46, 386.5), at(254.28, 386.5), at(228.1, 386.5)]], grays: [249, 245, 231, 216, 209], glows: [1, 0.894, 0.548, 0.175, 0], reach: 33.1, trailGrays: [209, 185, 165, 150, 138, 130, 126, 125]),
            Shape(progress: 0.7, strands: [[at(53.4, 386.5), at(77.47, 386.5), at(101.54, 386.5)], [at(340.2, 386.5), at(315.18, 386.5), at(290.16, 386.5)]], grays: [249, 237, 197, 155, 135], glows: [1, 0.894, 0.548, 0.175, 0], reach: 95.96, trailGrays: [135, 110, 89, 73, 61, 54, 49, 48]),
            Shape(progress: 0.85, strands: [[at(33.5, 426.25), at(33.5, 407.36), at(40.18, 390.51)], [at(359.5, 345.89), at(359.5, 365.88), at(351.75, 383.3)]], grays: [249, 230, 166, 98, 66], glows: [1, 0.894, 0.548, 0.175, 0], reach: 154.56, trailGrays: [66, 61, 57, 53, 51, 49, 48, 48]),
            Shape(progress: 0.97, strands: [[at(33.5, 450.18), at(33.5, 435.46), at(33.5, 420.75)], [at(359.5, 321.84), at(359.5, 337.55), at(359.5, 353.26)]], grays: [249, 246, 238, 229, 225], glows: [1, 0.987, 0.946, 0.901, 0.88], reach: 164, trailGrays: [48, 48, 48, 48, 48, 48, 48, 48]),
            Shape(progress: 0.2, soloY: 274, strands: [[at(204.27, 358.77), at(191.88, 351.11), at(188.73, 336.74)]]),
            Shape(progress: 0.45, greetsSolo: false, strands: [[at(168.84, 386.5), at(185.25, 386.5), at(201.67, 386.5)], [at(224.22, 386.5), at(207.74, 386.5), at(191.26, 386.5)]], grays: [249, 248, 244, 239, 237], glows: [1, 0.906, 0.598, 0.266, 0.11], reach: 1.78, trailGrays: [236, 233, 230, 228, 226, 225, 224, 224]),
            Shape(progress: 0.7, greetsSolo: false, strands: [[at(70.41, 386.5), at(94.53, 386.5), at(118.65, 386.5)], [at(323.13, 386.5), at(298.15, 386.5), at(273.17, 386.5)]], grays: [249, 237, 197, 155, 135], glows: [1, 0.894, 0.548, 0.175, 0], reach: 78.85, trailGrays: [135, 110, 89, 73, 61, 54, 49, 48]),
            Shape(progress: 0.45, hasCarets: false, strands: [[at(153.94, 386.5), at(181.3, 386.5), at(208.66, 386.5)], [at(239.06, 386.5), at(211.7, 386.5), at(184.34, 386.5)]], grays: [249, 248, 244, 239, 237], glows: [1, 0.906, 0.598, 0.266, 0.11], reach: 1.78, trailGrays: [236, 233, 230, 228, 226, 225, 224, 224]),
            Shape(progress: 0.8, hasCarets: false, strands: [[at(62.56, 386.5), at(84.33, 386.5), at(106.11, 386.5)], [at(330.44, 386.5), at(308.67, 386.5), at(286.89, 386.5)]], grays: [249, 232, 175, 114, 85], glows: [1, 0.894, 0.548, 0.175, 0], opacity: 0.791, reach: 133.88, trailGrays: [85, 74, 66, 59, 54, 50, 49, 48]),
        ]
        for shape in shapes {
            let line = SwitchLine(progress: shape.progress,
                                  solo: .init(center: CGPoint(x: 196.5, y: shape.soloY), height: 32),
                                  greetsSolo: shape.greetsSolo,
                                  near: shape.hasCarets ? near : nil, far: shape.hasCarets ? far : nil, track: track)
            let name = "线走到 \(shape.progress)"
            XCTAssertEqual(line.strands.count, shape.strands.count, name)
            for (strand, spots) in zip(line.strands, shape.strands) {
                let points = strand.points
                for (point, spot) in zip([points[0], points[points.count / 2], points[points.count - 1]], spots) {
                    XCTAssertEqual(point.x, spot.x, accuracy: 0.011, name)
                    XCTAssertEqual(point.y, spot.y, accuracy: 0.011, name)
                }
                XCTAssertEqual(strand.opacity, shape.opacity, accuracy: 0.001, name)
                XCTAssertEqual(strand.stops.map(\.location), strand.stops.map(\.location).sorted(), name)
            }
            let stops = line.strands.first?.stops ?? []
            XCTAssertEqual(stops.isEmpty, shape.grays.isEmpty, name)
            if !stops.isEmpty {
                for (index, gray) in shape.grays.enumerated() {
                    XCTAssertEqual(stops[index * 4].gray, gray, accuracy: 0.01, name)
                    XCTAssertEqual(stops[index * 4].glow, shape.glows[index], accuracy: 0.001, name)
                }
            }
            XCTAssertEqual(line.trail == nil, shape.reach == nil, name)
            if let trail = line.trail, let reach = shape.reach {
                XCTAssertEqual(trail.reach, reach, accuracy: 0.011, name)
                XCTAssertEqual(trail.stops.count, 16, name)
                for (stop, gray) in zip(trail.stops, shape.trailGrays) { XCTAssertEqual(stop.gray, gray, accuracy: 0.01, name) }
                XCTAssertEqual(trail.stops.map(\.location), trail.stops.map(\.location).sorted(), name)
            }
        }
    }

    /// 分成两截的那一刻，前后两帧连得上：没有断口，也不会突然变长。
    func testLineSplitsWithoutAJump() {
        let track = SwitchLine.Track(center: CGPoint(x: 196.5, y: 386.5), reach: 164)
        let solo = SwitchLine.Caret(center: CGPoint(x: 196.5, y: 414), height: 32)
        let near = SwitchLine.Caret(center: CGPoint(x: 33.5, y: 438), height: 31)
        let far = SwitchLine.Caret(center: CGPoint(x: 359.5, y: 335), height: 33)
        func span(_ progress: Double) -> (CGFloat, CGFloat) {
            let line = SwitchLine(progress: progress, solo: solo, greetsSolo: true, near: near, far: far, track: track)
            let xs = line.strands.flatMap(\.points).map(\.x)
            return (xs.min() ?? 0, xs.max() ?? 0)
        }
        let before = span(0.3699), after = span(0.3701)
        XCTAssertEqual(before.0, after.0, accuracy: 0.6)
        XCTAssertEqual(before.1, after.1, accuracy: 0.6)
    }

    // MARK: - 菜单键和白圈

    func testMenuTurnsIntoMicrophone() {
        let marks = [0, 9, 18, 36]
        let expected: [(CGFloat, [[CGPoint]])] = [
            (0, [[CGPoint(x: -7.27, y: -5), CGPoint(x: -3.635, y: -5), CGPoint(x: 0, y: -5), CGPoint(x: 7.27, y: -5)],
                 [CGPoint(x: -7.27, y: 0), CGPoint(x: -4.848, y: 0), CGPoint(x: -2.425, y: 0), CGPoint(x: 2.42, y: 0)],
                 [CGPoint(x: -7.27, y: 5), CGPoint(x: -4.442, y: 5), CGPoint(x: -1.615, y: 5), CGPoint(x: 4.04, y: 5)]]),
            (0.5, [[CGPoint(x: -6.697, y: -1.625), CGPoint(x: -4.269, y: -4.335), CGPoint(x: 0, y: -5.563), CGPoint(x: 6.697, y: -1.625)],
                 [CGPoint(x: -4.947, y: 1.531), CGPoint(x: -3.71, y: -0.263), CGPoint(x: -1.212, y: -1.313), CGPoint(x: 2.522, y: 1.531)],
                 [CGPoint(x: -4.947, y: 4.031), CGPoint(x: -3.507, y: 5.826), CGPoint(x: -0.808, y: 6.875), CGPoint(x: 3.332, y: 4.031)]]),
            (1, [[CGPoint(x: -6.125, y: 1.75), CGPoint(x: -4.904, y: -3.67), CGPoint(x: 0, y: -6.125), CGPoint(x: 6.125, y: 1.75)],
                 [CGPoint(x: -2.625, y: 3.063), CGPoint(x: -2.572, y: -0.527), CGPoint(x: 0, y: -2.625), CGPoint(x: 2.625, y: 3.063)],
                 [CGPoint(x: -2.625, y: 3.063), CGPoint(x: -2.572, y: 6.652), CGPoint(x: 0, y: 8.75), CGPoint(x: 2.625, y: 3.063)]]),
        ]
        for (progress, lines) in expected {
            let icon = MenuMic(progress)
            XCTAssertEqual(icon.lines.count, 3)
            for (points, spots) in zip(icon.lines, lines) {
                for (mark, spot) in zip(marks, spots) {
                    XCTAssertEqual(points[mark].x, spot.x, accuracy: 0.004)
                    XCTAssertEqual(points[mark].y, spot.y, accuracy: 0.004)
                }
            }
        }
        XCTAssertNil(MenuMic(0).stem)
        XCTAssertNil(MenuMic(0.5).stem)
        XCTAssertEqual(MenuMic(1).stem?.to.y ?? 0, -8.75, accuracy: 0.001)
        XCTAssertEqual(MenuMic(1).lineWidth, 1.615, accuracy: 0.001)
    }

    func testRingSlidesAlongTheSlot() {
        let solo = CGPoint(x: 143.06, y: 798.63), face = CGPoint(x: 251.02, y: 798.63)
        func ring(_ progress: Double, speed: Double = 0, isFace: Bool = true, sag: CGFloat = 0) -> ModeRing {
            ModeRing(progress: progress, speed: speed, isFace: isFace, solo: solo, face: face, sag: sag, arrowX: 197.74)
        }
        XCTAssertEqual(ring(1).center, face)
        XCTAssertEqual(ring(0, isFace: false).center, solo)
        let middle = ring(0.5, speed: 6)
        XCTAssertEqual(middle.center.x, 197.04, accuracy: 0.01)
        XCTAssertEqual(middle.center.y, 798.63, accuracy: 0.02)
        XCTAssertEqual(middle.stretch.width, 1.072, accuracy: 0.0001)
        XCTAssertEqual(middle.stretch.height, 0.964, accuracy: 0.0001)
        XCTAssertEqual(middle.arrow, 0)
        // 转盘开着时槽是弯的，白圈走弧顶。
        let bent = ring(0.5, speed: 6, sag: 30.55)
        XCTAssertEqual(bent.center.y, 798.63 - 30.55, accuracy: 0.01)
        XCTAssertEqual(ring(0.02, speed: 6, sag: 30.55).degrees, -56.59, accuracy: 0.2)
        XCTAssertEqual(ring(0.0002, speed: 0.1).arrow, 1, accuracy: 0.001)
    }
}

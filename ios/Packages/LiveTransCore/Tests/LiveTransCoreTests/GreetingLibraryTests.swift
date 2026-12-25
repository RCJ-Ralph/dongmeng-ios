import XCTest
@testable import LiveTransCore

final class GreetingLibraryTests: XCTestCase {
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    func testTimeOfDay() {
        for (hour, time) in [(4, GreetingTime.night), (5, .morning), (11, .morning), (12, .noon), (13, .noon), (14, .afternoon),
                             (17, .afternoon), (18, .evening), (21, .evening), (22, .night), (0, .night)] {
            XCTAssertEqual(GreetingTime(hour: hour), time, "\(hour) 点")
        }
    }

    func testEveryLanguageHasSomethingToSayAtAnyTime() {
        XCTAssertEqual(GreetingLibrary.languages.count, 27)
        for language in GreetingLibrary.languages {
            for time in GreetingTime.allCases {
                let phrases = GreetingLibrary.phrases(for: language, at: time)
                XCTAssertFalse(phrases.isEmpty, language)
                XCTAssertEqual(Set(phrases).count, phrases.count, "\(language) 有重复")
                XCTAssertFalse(phrases.contains { $0.isEmpty || $0 != $0.trimmingCharacters(in: .whitespaces) }, language)
            }
        }
    }

    func testPicksOnlyWhatFitsTheTime() {
        var generator = Seeded(state: 7)
        for time in GreetingTime.allCases {
            let allowed = Set(GreetingLibrary.phrases(for: "zh", at: time))
            var seen: Set<String> = []
            for _ in 0..<200 { seen.insert(GreetingLibrary.pick(for: "zh", at: time, using: &generator)) }
            XCTAssertEqual(seen, allowed, "都有机会出现，也不出现别的时段的话")
        }
    }

    func testDoesNotRepeatTheLastOne() {
        var generator = Seeded(state: 3)
        for language in GreetingLibrary.languages {
            for time in GreetingTime.allCases where GreetingLibrary.phrases(for: language, at: time).count > 1 {
                var last = GreetingLibrary.pick(for: language, at: time, using: &generator)
                for _ in 0..<20 {
                    let next = GreetingLibrary.pick(for: language, at: time, avoiding: last, using: &generator)
                    XCTAssertNotEqual(next, last, "\(language) \(time)")
                    last = next
                }
            }
        }
    }

    func testUnknownLanguageFallsBackToEnglish() {
        XCTAssertEqual(GreetingLibrary.phrases(for: "xx", at: .morning).first, "Good morning")
    }
}

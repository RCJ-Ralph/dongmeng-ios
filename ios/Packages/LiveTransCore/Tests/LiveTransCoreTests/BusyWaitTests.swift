import XCTest
@testable import LiveTransCore

final class BusyWaitTests: XCTestCase {
    func testKeepsTryingUntilTheLimit() {
        var wait = BusyWait()
        let start = Date(timeIntervalSince1970: 1_000)
        var now = start, tries = 0
        while let delay = wait.next(at: now, delay: 4) {
            tries += 1
            now += delay
        }
        XCTAssertEqual(tries, 5)
        XCTAssertEqual(now.timeIntervalSince(start), 20, accuracy: 0.001)
    }

    func testWaitsThreeToFiveSeconds() throws {
        for _ in 0..<50 {
            var wait = BusyWait()
            let delay = try XCTUnwrap(wait.next(at: Date()))
            XCTAssertTrue((3...5).contains(delay))
        }
    }

    func testGivesUpAfterALongSilence() {
        var wait = BusyWait()
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertNotNil(wait.next(at: start, delay: 3))
        XCTAssertNil(wait.next(at: start + 18, delay: 3))
    }
}

import XCTest
@testable import LiveTransCore

final class MonthTapeTests: XCTestCase {
    private let now = 2026 * 12 + 11
    private lazy var tape = MonthTape(first: now - 1200, count: 2401)

    /// 前后各一百年，每个月几行都和系统日历一样。
    func testRowsMatchTheCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = TimeZone(identifier: "UTC")!
        for key in (now - 1200)...(now + 1200) {
            let month = calendar.date(from: DateComponents(year: key / 12, month: key % 12 + 1, day: 1))!
            let days = calendar.range(of: .day, in: .month, for: month)!.count
            let column = (calendar.component(.weekday, from: month) - 2 + 7) % 7
            XCTAssertEqual(MonthTape.rows(key), (column + days + 6) / 7, "\(key / 12)-\(key % 12 + 1)")
        }
    }

    /// 每个月的开头和按高度找月份对得上，一格不差。
    func testEveryMonthIsFoundAtItsTop() {
        let row: CGFloat = 58.43, gap: CGFloat = 39.29
        for key in stride(from: tape.first, through: tape.first + tape.count - 2, by: 7) {
            let top = tape.top(key, row: row, gap: gap)
            XCTAssertEqual(tape.month(at: top + 0.5, row: row, gap: gap), key)
            XCTAssertEqual(tape.top(key + 1, row: row, gap: gap) - top, CGFloat(MonthTape.rows(key)) * row + gap, accuracy: 0.01)
        }
        XCTAssertEqual(tape.top(tape.first, row: row, gap: gap), 0)
        XCTAssertEqual(tape.month(at: -50, row: row, gap: gap), tape.first)
        XCTAssertEqual(tape.month(at: .greatestFiniteMagnitude, row: row, gap: gap), tape.first + tape.count - 1)
    }

    func testRestsAtTheNearestMonth() {
        let row: CGFloat = 58, gap: CGFloat = 39
        let here = tape.top(now, row: row, gap: gap), next = tape.top(now + 1, row: row, gap: gap)
        XCTAssertEqual(tape.rest(near: here + 60, row: row, gap: gap), here)
        XCTAssertEqual(tape.rest(near: next - 60, row: row, gap: gap), next)
        XCTAssertEqual(tape.rest(near: here, row: row, gap: gap), here)
    }

    /// 近的一路都画，远的只画两头。
    func testNeighboursComeInLayers() {
        XCTAssertEqual(tape.shown(here: now, going: now, reach: 0), [now])
        XCTAssertEqual(tape.shown(here: now, going: now, reach: 1), [now - 1, now, now + 1])
        XCTAssertEqual(tape.shown(here: now, going: now, reach: 3), tape.shown(here: now, going: now))
        // 刚打开就点去别的月：两头和中间都有，路上不空。
        XCTAssertEqual(tape.shown(here: now, going: now + 2, reach: 0), [now, now + 1, now + 2])
        XCTAssertEqual(tape.shown(here: now, going: now + 40, reach: 0), [now, now + 40])
    }

    func testShownMonths() {
        XCTAssertEqual(tape.shown(here: now, going: now), Array((now - 2)...(now + 3)))
        XCTAssertEqual(tape.shown(here: now, going: now - 6), Array((now - 8)...(now + 3)))
        XCTAssertEqual(tape.shown(here: now, going: now - 40), Array((now - 42)...(now - 37)) + Array((now - 2)...(now + 3)))
        XCTAssertEqual(tape.shown(here: tape.first, going: tape.first).first, tape.first)
        XCTAssertEqual(tape.shown(here: now + 1200, going: now + 1200).last, now + 1200)
    }
}

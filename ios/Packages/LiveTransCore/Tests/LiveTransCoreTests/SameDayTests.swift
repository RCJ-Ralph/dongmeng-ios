import XCTest
@testable import LiveTransCore

/// 换了时区，正在看的那天还是那天（2027-01-02）。
final class SameDayTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func start(_ year: Int, _ month: Int, _ day: Int, _ zone: String) -> Date {
        let calendar = calendar(zone)
        return calendar.startOfDay(for: calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!)
    }

    private func moved(_ date: Date, from old: String, to new: String) -> Date {
        calendar(new).sameDay(as: date, in: TimeZone(identifier: old)!)
    }

    func testFlyingWestKeepsTheDay() {
        let day = start(2026, 12, 31, "Asia/Shanghai")
        XCTAssertEqual(calendar("America/New_York").component(.day, from: day), 30, "直接用旧的零点会变成前一天")
        XCTAssertEqual(moved(day, from: "Asia/Shanghai", to: "America/New_York"), start(2026, 12, 31, "America/New_York"))
        XCTAssertEqual(moved(start(2027, 1, 1, "Pacific/Kiritimati"), from: "Pacific/Kiritimati", to: "Pacific/Pago_Pago"),
                       start(2027, 1, 1, "Pacific/Pago_Pago"), "差 25 小时")
    }

    func testFlyingEastStartsAtMidnight() {
        let day = start(2026, 12, 31, "America/New_York")
        XCTAssertNotEqual(calendar("Asia/Shanghai").startOfDay(for: day), day)
        XCTAssertEqual(moved(day, from: "America/New_York", to: "Asia/Shanghai"), start(2026, 12, 31, "Asia/Shanghai"))
    }

    /// 巴西 2018-11-04 没有零点，那天从 1 点开始。
    func testADayWithoutMidnight() {
        let here = start(2018, 11, 4, "America/Sao_Paulo")
        XCTAssertEqual(calendar("America/Sao_Paulo").component(.hour, from: here), 1)
        XCTAssertEqual(moved(start(2018, 11, 4, "Asia/Tokyo"), from: "Asia/Tokyo", to: "America/Sao_Paulo"), here)
        XCTAssertEqual(moved(here, from: "America/Sao_Paulo", to: "Asia/Tokyo"), start(2018, 11, 4, "Asia/Tokyo"))
    }

    func testTheSameZoneChangesNothing() {
        let day = start(2026, 12, 31, "Australia/Brisbane")
        XCTAssertEqual(moved(day, from: "Australia/Brisbane", to: "Australia/Brisbane"), day)
    }
}

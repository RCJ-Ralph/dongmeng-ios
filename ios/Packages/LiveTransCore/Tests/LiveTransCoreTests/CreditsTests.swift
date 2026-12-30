import XCTest
@testable import LiveTransCore

final class CreditsTests: XCTestCase {
    private let rate = PlanTable.builtIn.rate

    func testSecondsBecomeCredits() {
        XCTAssertEqual(rate.rounded(0), 0)
        XCTAssertEqual(rate.rounded(29), 0)
        XCTAssertEqual(rate.rounded(30), 1)
        XCTAssertEqual(rate.rounded(89), 1)
        XCTAssertEqual(rate.rounded(90), 2)
        XCTAssertEqual(rate.whole(59), 0)
        XCTAssertEqual(rate.whole(60), 1)
        XCTAssertEqual(rate.whole(7_619), 126)
        XCTAssertEqual(rate.exact(90), 1.5)
        XCTAssertEqual(rate.rounded(-60), 0)
        XCTAssertEqual(rate.whole(-60), 0)
    }

    func testCreditsText() {
        XCTAssertEqual(Credits.text(2_138), "2,138 Credits")
        XCTAssertEqual(Credits.text(62), "62 Credits")
        XCTAssertEqual(Credits.text(1), "1 Credit")
        XCTAssertEqual(Credits.text(0), "0 Credits")
    }

    func testPeriodUsageRoundsDownUntilItIsReallyUsedUp() {
        func usage(_ used: Int, _ total: Int = 18_000) -> PlanUsage? { AccountQuota(secondsTotal: total, secondsUsed: used).usage(at: rate) }
        XCTAssertEqual(usage(7_619), .limited(used: 126, total: 300, percent: 42))
        XCTAssertEqual(usage(7_619)?.text, "126 / 300 Credits")
        XCTAssertEqual(usage(17_999), .limited(used: 299, total: 300, percent: 99))
        XCTAssertEqual(usage(18_000), .limited(used: 300, total: 300, percent: 100))
        XCTAssertEqual(usage(18_045)?.text, "300 / 300 Credits")
        XCTAssertEqual(usage(17_999)?.isUsedUp, false)
        XCTAssertEqual(usage(18_000)?.isUsedUp, true)
        XCTAssertEqual(usage(0), .limited(used: 0, total: 300, percent: 0))
        // 上限不是整数个 Credit 时，也要真的用完才写满。
        XCTAssertEqual(usage(89, 90), .limited(used: 0, total: 1, percent: 98))
        XCTAssertEqual(usage(90, 90), .limited(used: 1, total: 1, percent: 100))
    }

    /// 和胶囊同一个阈值：80 起黄，90 起红。
    func testUsageTurnsYellowAndRedWithTheCapsule() {
        func tone(_ percent: Int) -> CapsuleNotice.Tone? { AccountQuota(secondsTotal: 6_000, secondsUsed: percent * 60).usage(at: rate)?.tone }
        XCTAssertNil(tone(79))
        XCTAssertEqual(tone(80), .warning)
        XCTAssertEqual(tone(89), .warning)
        XCTAssertEqual(tone(90), .danger)
        XCTAssertEqual(tone(100), .danger)
        XCTAssertNil(PlanUsage.unlimited(used: 9_000).tone)
    }

    func testNoLimitShowsOnlyWhatWasUsed() {
        XCTAssertEqual(AccountQuota(plan: "pro", secondsUsed: 24_759).usage(at: rate), .unlimited(used: 412))
        XCTAssertEqual(AccountQuota(secondsTotal: 0, secondsUsed: 60).usage(at: rate), .unlimited(used: 1))
        XCTAssertEqual(AccountQuota(secondsUsed: 24_759).usage(at: rate)?.text, "本期已用 412 Credits")
        XCTAssertNil(AccountQuota(secondsUsed: 24_759).usedPercent)
    }

    func testNoUsageWithoutNumbers() {
        XCTAssertNil(AccountQuota(plan: "pro").usage(at: rate))
        XCTAssertNil(AccountQuota(secondsTotal: 18_000).usage(at: rate))
    }

    /// 旧字段装的也是秒：先读 seconds_*，没有才读它，一样要换算。
    func testOldFieldsAreSecondsToo() throws {
        XCTAssertEqual(AccountQuota(creditsTotal: 18_000, creditsUsed: 7_560).usage(at: rate), .limited(used: 126, total: 300, percent: 42))
        let both = AccountQuota(secondsTotal: 18_000, secondsUsed: 7_560, creditsTotal: 1, creditsUsed: 1)
        XCTAssertEqual(both.usage(at: rate), .limited(used: 126, total: 300, percent: 42))
        XCTAssertEqual(both.usedPercent, 42)
        // 没有上限的账户新字段只给用量，不能拿旧字段的上限来凑。
        XCTAssertEqual(AccountQuota(secondsUsed: 60, creditsTotal: 18_000, creditsUsed: 60).usage(at: rate), .unlimited(used: 1))
    }

    /// 换算改成 30 秒：同样的秒数，写出来的都翻倍，百分比不变。
    func testEverythingFollowsTheRate() throws {
        let half = try XCTUnwrap(PlanTable.builtIn.applying(PlanList(secondsPerCredit: 30, plans: []))).rate
        XCTAssertEqual(half.exact(90), 3)
        XCTAssertEqual(half.rounded(7_619), 254)
        XCTAssertEqual(half.whole(7_619), 253)
        let quota = AccountQuota(secondsTotal: 18_000, secondsUsed: 7_619)
        XCTAssertEqual(quota.usage(at: half), .limited(used: 253, total: 600, percent: 42))
        XCTAssertEqual(quota.usage(at: half)?.text, "253 / 600 Credits")
        XCTAssertEqual(AccountQuota(secondsUsed: 24_759).usage(at: half)?.text, "本期已用 825 Credits")
        // 刻度跟着柱子一起变。
        XCTAssertEqual(Credits.weekTop(rate.rounded(4_800)), 90)
        XCTAssertEqual(Credits.weekTop(half.rounded(4_800)), 180)
        XCTAssertEqual(Credits.hourTop(rate.exact(1_140)), 20)
        XCTAssertEqual(Credits.hourTop(half.exact(1_140)), 40)
        XCTAssertEqual(Credits.languageHourTop(rate.rounded(3_600)), 60)
        XCTAssertEqual(Credits.languageHourTop(half.rounded(3_600)), 120)
    }

    func testChartTops() {
        XCTAssertEqual([0, 30, 31, 90, 91, 121].map(Credits.weekTop), [30, 30, 60, 90, 120, 180])
        XCTAssertEqual([0, 10, 10.5, 80].map(Credits.hourTop), [10, 10, 20, 80])
        XCTAssertEqual([0, 30, 31, 60, 61].map(Credits.languageHourTop), [30, 30, 60, 60, 90])
    }
}

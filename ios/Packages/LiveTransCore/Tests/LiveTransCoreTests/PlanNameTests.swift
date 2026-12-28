import XCTest
@testable import LiveTransCore

final class PlanNameTests: XCTestCase {
    private typealias Plan = CloudSubscription.Plan

    func testQuotaPlanComesFirst() {
        XCTAssertEqual(Plan.shown(quota: AccountQuota(plan: "max"), atLogin: .pro, isTrial: false), .max)
    }

    /// 用量取不到、过期了没有用量：还写登录时查到的「Pro」，不写成「订阅」。
    func testLoginPlanWhenThereIsNoQuota() {
        XCTAssertEqual(Plan.shown(quota: nil, atLogin: .pro, isTrial: false), .pro)
        XCTAssertNil(Plan.shown(quota: nil, atLogin: .free, isTrial: false))
    }

    func testTrialIsNotAPlan() {
        XCTAssertNil(Plan.shown(quota: nil, atLogin: .pro, isTrial: true))
        XCTAssertNil(Plan.shown(quota: AccountQuota(plan: "trial"), atLogin: .pro, isTrial: false))
    }

    /// 用量取到了但方案不认识（公司内部账户）：不拿登录时的顶替。
    func testUnknownQuotaPlanDoesNotFallBack() {
        XCTAssertNil(Plan.shown(quota: AccountQuota(plan: "internal", secondsUsed: 60), atLogin: .pro, isTrial: false))
        XCTAssertNil(Plan.shown(quota: AccountQuota(plan: "free"), atLogin: .pro, isTrial: false))
    }
}

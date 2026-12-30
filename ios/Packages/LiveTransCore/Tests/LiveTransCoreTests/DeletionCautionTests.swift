import XCTest
@testable import LiveTransCore

final class DeletionCautionTests: XCTestCase {
    func testRenewingSubscriptionIsMentioned() {
        XCTAssertEqual(DeletionCaution(renews: [true], plan: .pro), .renews)
        XCTAssertEqual(DeletionCaution(renews: [false, true], plan: .free), .renews)
        XCTAssertEqual(DeletionCaution(renews: [nil], plan: nil), .renews, "说不准会不会续，当成会续")
    }

    /// 已经关了续订，只是还没到期：不会再扣，不吓人。
    func testCancelledSubscriptionIsNot() {
        XCTAssertEqual(DeletionCaution(renews: [false], plan: .pro), .none)
    }

    /// 手机上看不到（换了 Apple 账户），后端说有：照样提。
    func testServerPlanCountsWithoutLocalOne() {
        XCTAssertEqual(DeletionCaution(renews: [], plan: .max), .renews)
        XCTAssertEqual(DeletionCaution(renews: [], plan: .free), .none)
    }

    func testUnknownIsNotTakenAsFree() {
        XCTAssertEqual(DeletionCaution(renews: [], plan: nil), .maybe)
    }
}

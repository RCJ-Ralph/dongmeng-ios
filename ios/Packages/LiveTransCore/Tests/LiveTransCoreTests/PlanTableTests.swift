import XCTest
@testable import LiveTransCore

private final class PlansTransport: HTTPTransport, @unchecked Sendable {
    let reply: Result<(Int, String), URLError>
    var requests: [URLRequest] = []

    init(_ reply: Result<(Int, String), URLError>) { self.reply = reply }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let (status, body) = try reply.get()
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

final class PlanTableTests: XCTestCase {
    /// 和自带的每个数都不一样，看得出用的是哪一份。
    private let earlier = PlanTable.builtIn.applying(PlanList(secondsPerCredit: 45, plans: [
        .init(plan: "free", monthlyCredits: 11), .init(plan: "pro", monthlyCredits: 222), .init(plan: "max", monthlyCredits: 3_333),
    ]))!

    /// 和 App 一样：回 nil 就照旧。
    private func ask(_ table: PlanTable, _ status: Int, _ body: String) async -> PlanTable {
        await table.refreshed(from: client(.success((status, body))).0) ?? table
    }

    private func client(_ reply: Result<(Int, String), URLError>) -> (CloudAPIClient, PlansTransport) {
        let transport = PlansTransport(reply)
        let tokens = InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r"))
        return (CloudAPIClient(baseURL: URL(string: "https://example.com")!, tokens: tokens, transport: transport), transport)
    }

    private func texts(_ table: PlanTable) -> [String] {
        [CloudSubscription.Plan.free, .pro, .max].map { table.allowance($0).text }
    }

    func testBuiltIn() {
        XCTAssertEqual(texts(.builtIn), ["30 Credits", "300 Credits", "600 Credits"])
        XCTAssertEqual(PlanTable.builtIn.rate.exact(60), 1)
    }

    func testReadsTheServerWithoutSigningIn() async {
        let (api, transport) = client(.success((200, #"{"seconds_per_credit":60,"plans":[{"plan":"free","monthly_credits":30},{"plan":"pro","monthly_credits":300},{"plan":"max","monthly_credits":600}]}"#)))
        let table = await earlier.refreshed(from: api)
        XCTAssertEqual(table, .builtIn)
        XCTAssertEqual(transport.requests.map { $0.url?.path }, ["/api/v1/plans"])
        XCTAssertNil(transport.requests.first?.value(forHTTPHeaderField: "Authorization"))
    }

    func testNewNumbersReplaceTheOldOnes() async {
        let table = await ask(.builtIn, 200, #"{"seconds_per_credit":30,"plans":[{"plan":"free","monthly_credits":1},{"plan":"pro","monthly_credits":450},{"plan":"max","monthly_credits":1200}]}"#)
        XCTAssertEqual(texts(table), ["1 Credit", "450 Credits", "1,200 Credits"])
        XCTAssertEqual(table.rate.exact(60), 2)
    }

    func testNoLimit() async {
        let table = await ask(.builtIn, 200, #"{"seconds_per_credit":60,"plans":[{"plan":"pro","monthly_credits":300},{"plan":"max"}]}"#)
        XCTAssertEqual(texts(table), ["30 Credits", "300 Credits", "不限量"])
    }

    func testUnknownPlansAreIgnored() async {
        let table = await ask(.builtIn, 200, #"{"seconds_per_credit":60,"plans":[{"plan":"team","monthly_credits":0},{"plan":"pro","monthly_credits":310}]}"#)
        XCTAssertEqual(texts(table), ["30 Credits", "310 Credits", "600 Credits"])
    }

    func testOldServerAndNoNetworkKeepWhatWeHave() async {
        for table in [earlier, .builtIn] {
            let missing = await ask(table, 404, #"{"error":"not_found"}"#)
            XCTAssertEqual(missing, table)
            let broken = await ask(table, 500, "")
            XCTAssertEqual(broken, table)
            let offline = await table.refreshed(from: client(.failure(URLError(.notConnectedToInternet))).0)
            XCTAssertNil(offline)
        }
    }

    func testBadNumbersKeepWhatWeHave() async {
        for body in [
            #"{"seconds_per_credit":0,"plans":[{"plan":"pro","monthly_credits":300}]}"#,
            #"{"seconds_per_credit":-60,"plans":[{"plan":"pro","monthly_credits":300}]}"#,
            #"{"seconds_per_credit":60,"plans":[{"plan":"free","monthly_credits":30},{"plan":"pro","monthly_credits":0}]}"#,
            #"{"seconds_per_credit":60,"plans":[{"plan":"max","monthly_credits":-1}]}"#,
            #"{"seconds_per_credit":60,"plans":[{"plan":"max","monthly_credits":"600"}]}"#,
            #"{"plans":[{"plan":"pro","monthly_credits":300}]}"#,
            #"{"seconds_per_credit":60}"#, "[]", "<html>", "",
        ] {
            let table = await earlier.refreshed(from: client(.success((200, body))).0)
            XCTAssertNil(table, body)
        }
    }

    func testRemembersTheLastAnswer() async {
        XCTAssertEqual(PlanTable.saved(earlier.saved), earlier)
        let table = await ask(earlier, 200, #"{"seconds_per_credit":60,"plans":[{"plan":"max"}]}"#)
        XCTAssertEqual(PlanTable.saved(table.saved), table)
        XCTAssertEqual(PlanTable.saved(nil), .builtIn)
        XCTAssertEqual(PlanTable.saved(Data("{}".utf8)), .builtIn)
        XCTAssertEqual(PlanTable.saved(Data("坏了".utf8)), .builtIn)
    }
}

import Foundation

/// GET /plans 的回答。不用登录；旧服务器没有这个接口，会回 404。
public struct PlanList: Decodable, Equatable, Sendable {
    public struct Item: Decodable, Equatable, Sendable {
        public var plan: String
        /// 没有上限的方案不带。
        public var monthlyCredits: Int?

        public init(plan: String, monthlyCredits: Int? = nil) {
            self.plan = plan
            self.monthlyCredits = monthlyCredits
        }
    }

    public var secondsPerCredit: Int
    public var plans: [Item]

    public init(secondsPerCredit: Int, plans: [Item]) {
        self.secondsPerCredit = secondsPerCredit
        self.plans = plans
    }
}

/// 1 Credit 是多少秒、每种方案一个月多少 Credits。用量页、统计页、选择方案页用同一份。
public struct PlanTable: Codable, Equatable, Sendable {
    public enum Allowance: Codable, Equatable, Sendable {
        case credits(Int)
        case unlimited

        /// 「300 Credits」「不限量」。
        public var text: String {
            switch self {
            case .credits(let credits): Credits.text(credits)
            case .unlimited: "不限量"
            }
        }
    }

    private var secondsPerCredit: Int
    private var free: Allowance
    private var pro: Allowance
    private var max: Allowance

    /// App 自带的一份：从来没取到过时用。这几个数只写在这里。
    public static let builtIn = PlanTable(secondsPerCredit: 60, free: .credits(30), pro: .credits(300), max: .credits(600))

    public var rate: CreditRate { CreditRate(seconds: secondsPerCredit) }

    public func allowance(_ plan: CloudSubscription.Plan) -> Allowance {
        switch plan {
        case .free: free
        case .pro: pro
        case .max: max
        }
    }

    private var isValid: Bool {
        secondsPerCredit > 0 && [free, pro, max].allSatisfy {
            if case .credits(let credits) = $0 { return credits > 0 }
            return true
        }
    }

    /// 换成服务器给的。不认识的方案不管，没提到的方案照旧；有一个数不对就整份不要，回 nil。
    public func applying(_ list: PlanList) -> PlanTable? {
        var next = self
        next.secondsPerCredit = list.secondsPerCredit
        for item in list.plans {
            let allowance = item.monthlyCredits.map(Allowance.credits) ?? .unlimited
            switch CloudSubscription.Plan(rawValue: item.plan) {
            case .free: next.free = allowance
            case .pro: next.pro = allowance
            case .max: next.max = allowance
            case nil: break
            }
        }
        return next.isValid ? next : nil
    }

    /// 问一次服务器。404、断网、内容不对都不算出错，回 nil，照旧用现在这份。
    public func refreshed(from api: CloudAPIClient) async -> PlanTable? {
        guard let list = try? await api.plans() else { return nil }
        return applying(list)
    }

    /// 上次存下来的；没有或者坏了就用自带的。
    public static func saved(_ data: Data?) -> PlanTable {
        guard let data, let table = try? JSONDecoder().decode(PlanTable.self, from: data), table.isValid else { return .builtIn }
        return table
    }

    public var saved: Data? { try? JSONEncoder().encode(self) }
}

extension CloudAPIClient {
    /// 换算和各方案每月多少 Credits（公开接口，不带令牌）。
    public func plans() async throws -> PlanList {
        try await send("plans", method: "GET", body: Optional<String>.none, authorized: false)
    }
}

public extension CloudSubscription.Plan {
    /// 用量页写哪个方案：先看这期用量里写的；用量取不到、或者过期了没有，看登录时查到的订阅。试用不算。
    static func shown(quota: AccountQuota?, atLogin plan: CloudSubscription.Plan, isTrial: Bool) -> CloudSubscription.Plan? {
        if let quota { return quota.plan.flatMap(CloudSubscription.Plan.init(rawValue:)).flatMap { $0 == .free ? nil : $0 } }
        return isTrial || plan == .free ? nil : plan
    }
}

import Foundation

// 账户中心用到的接口。字段名对照 livetrans-backend（cloud-api 备份）的
// internal/http/business.go：devices / accountOverview / accountUsage / accountIdentityProfile / deleteAccount。

/// 登录过这个账户的设备。后端按登录时的设备请求头、翻译会话里的 install_id 记；
/// 旧版 App 不报型号，所以 platform / model / appVersion 可能没有。
public struct CloudDevice: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var installId: String
    public var platform: String?
    public var model: String?
    public var appVersion: String?
    /// 模拟器 / 虚拟机的种类，真机没有。
    public var virtual: String?
    public var lastSeenAt: Date
    public var createdAt: Date

    public init(id: String, installId: String, platform: String? = nil, model: String? = nil, appVersion: String? = nil,
                virtual: String? = nil, lastSeenAt: Date, createdAt: Date) {
        self.id = id
        self.installId = installId
        self.platform = platform
        self.model = model
        self.appVersion = appVersion
        self.virtual = virtual
        self.lastSeenAt = lastSeenAt
        self.createdAt = createdAt
    }
}

/// GET /account/overview：用户名、当前权益、累计用量。后端不在这里给邮箱和手机号。
public struct AccountOverview: Decodable, Equatable, Sendable {
    public struct Entitlement: Decodable, Equatable, Sendable {
        /// `trial`（注册送的 3 天）或 `package`（兑换码 / 套餐）。没有权益时为 nil。
        public var kind: String?
        public var startsAt: Date?
        /// 当前这一期的开始：自动续费的订阅是最近一次续费，其他权益等于 startsAt。旧后端没有这个字段，为 nil。
        public var periodStartsAt: Date?
        public var expiresAt: Date?
        public var active: Bool
        public var remainingSeconds: Int

        public init(kind: String? = nil, startsAt: Date? = nil, periodStartsAt: Date? = nil, expiresAt: Date? = nil, active: Bool = false, remainingSeconds: Int = 0) {
            self.kind = kind
            self.startsAt = startsAt
            self.periodStartsAt = periodStartsAt
            self.expiresAt = expiresAt
            self.active = active
            self.remainingSeconds = remainingSeconds
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let kind = try c.decodeIfPresent(String.self, forKey: .kind)
            self.kind = kind?.isEmpty == false ? kind : nil
            // Go 的零时间（0001-01-01）表示没有，当 nil 处理。
            startsAt = Self.real(try? c.decodeIfPresent(Date.self, forKey: .startsAt))
            periodStartsAt = Self.real(try? c.decodeIfPresent(Date.self, forKey: .periodStartsAt))
            expiresAt = Self.real(try? c.decodeIfPresent(Date.self, forKey: .expiresAt))
            active = try c.decodeIfPresent(Bool.self, forKey: .active) ?? false
            remainingSeconds = try c.decodeIfPresent(Int.self, forKey: .remainingSeconds) ?? 0
        }

        private enum CodingKeys: String, CodingKey { case kind, startsAt, periodStartsAt, expiresAt, active, remainingSeconds }

        private static func real(_ date: Date?) -> Date? {
            guard let date, date.timeIntervalSince1970 > 0 else { return nil }
            return date
        }
    }

    public struct Usage: Decodable, Equatable, Sendable {
        public var audioSeconds: Int
        public var sessionCount: Int
        public var lastUsedAt: Date?

        public init(audioSeconds: Int = 0, sessionCount: Int = 0, lastUsedAt: Date? = nil) {
            self.audioSeconds = audioSeconds
            self.sessionCount = sessionCount
            self.lastUsedAt = lastUsedAt
        }
    }

    public var username: String
    public var entitlement: Entitlement
    public var usage: Usage

    public init(username: String, entitlement: Entitlement = .init(), usage: Usage = .init()) {
        self.username = username
        self.entitlement = entitlement
        self.usage = usage
    }
}

/// GET /account/quota：这一期套餐用了多少。旧服务器没有这个接口，会回 404；字段见 docs/handoff/STATUS-BACKEND-CONTRACT.md。
/// 没有上限的那一项不给（或给 0）。
public struct AccountQuota: Decodable, Equatable, Sendable {
    public var plan: String?
    public var periodStart: Date?
    public var periodEnd: Date?
    /// 本期一共、已经用了多少秒。
    public var secondsTotal: Int?
    public var secondsUsed: Int?
    /// 旧字段。名字叫 credits，目前装的也是秒，不能直接显示。
    public var creditsTotal: Int?
    public var creditsUsed: Int?
    public var weeklySecondsTotal: Int?
    public var weeklySecondsUsed: Int?

    public init(plan: String? = nil, periodStart: Date? = nil, periodEnd: Date? = nil, secondsTotal: Int? = nil,
                secondsUsed: Int? = nil, creditsTotal: Int? = nil, creditsUsed: Int? = nil, weeklySecondsTotal: Int? = nil, weeklySecondsUsed: Int? = nil) {
        self.plan = plan
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.secondsTotal = secondsTotal
        self.secondsUsed = secondsUsed
        self.creditsTotal = creditsTotal
        self.creditsUsed = creditsUsed
        self.weeklySecondsTotal = weeklySecondsTotal
        self.weeklySecondsUsed = weeklySecondsUsed
    }

    /// 本期的秒数：先看 seconds_*，服务器还没有这两个字段再看 credits_*。没有上限时服务器不给 total。
    var period: (used: Int?, total: Int?) {
        secondsUsed != nil || secondsTotal != nil ? (secondsUsed, secondsTotal) : (creditsUsed, creditsTotal)
    }

    /// 用了百分之多少：两项里先用完的那一项。往下取整，真的用完才是 100；都没有上限是 nil。
    public var usedPercent: Int? {
        func percent(_ used: Int?, _ total: Int?) -> Int? {
            guard let used, let total, total > 0 else { return nil }
            return used >= total ? 100 : Int(Double(max(used, 0)) / Double(total) * 100)
        }
        return [percent(period.used, period.total), percent(weeklySecondsUsed, weeklySecondsTotal)].compactMap { $0 }.max()
    }
}

/// GET /account/usage 的一行：一次翻译会话的时长和语言。
public struct AccountUsageItem: Decodable, Equatable, Sendable, Identifiable {
    public var sessionId: String
    public var startedAt: Date
    public var endedAt: Date?
    public var durationSeconds: Int
    public var sourceLanguage: String?
    public var targetLanguage: String?
    public var id: String { sessionId }

    public init(sessionId: String, startedAt: Date, endedAt: Date? = nil, durationSeconds: Int,
                sourceLanguage: String? = nil, targetLanguage: String? = nil) {
        self.sessionId = sessionId
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
    }
}

/// GET /account/usage/stats：后端按用户时区汇总好的用量。日期都是 "YYYY-MM-DD" 形式的当地日期。
public struct AccountUsageStats: Decodable, Equatable, Sendable {
    public struct Totals: Decodable, Equatable, Sendable {
        public var seconds: Int
        public var sessions: Int
        public var activeDays: Int
        public var longestStreakDays: Int
        public var currentStreakDays: Int
    }
    public struct Day: Decodable, Equatable, Sendable {
        public var date: String
        public var seconds: Int
        public var sessions: Int
    }
    public struct LanguagePair: Decodable, Equatable, Sendable {
        public var sourceLanguage: String
        public var targetLanguage: String
        public var seconds: Int
        public var sessions: Int
        /// 这个语言对每天的秒数，和外层 days 一一对应；用来把周图按语言对分色。旧版后端没有这一项。
        public var days: [Int]?
        /// 这个语言对按开始钟点累计的 24 个秒数；用来把时段图按语言对分色。旧版后端没有这一项。
        public var hours: [Int]?
    }
    /// 紧挨在 from 前面的对比窗口（请求带 previous_days 才有）。
    public struct Previous: Decodable, Equatable, Sendable {
        public var from: String
        public var to: String
        public var seconds: Int
        public var sessions: Int
        public var activeDays: Int
    }

    public var timeZone: String
    public var from: String
    public var to: String
    public var totals: Totals
    public var days: [Day]
    /// 24 个数，按会话开始的当地钟点累计的秒数。
    public var hours: [Int]
    /// 按时长从多到少排；没记录语言的旧会话不在这里，算在 unknownLanguageSeconds。
    public var languages: [LanguagePair]
    public var unknownLanguageSeconds: Int
    /// 窗口里会话太多、只汇总了一部分。
    public var truncated: Bool
    public var previous: Previous?
}

/// GET /account/usage/sessions：两个当地日期之间计过费的会话，新的在前。语言对详情页的「时段」用它。
public struct AccountUsageSessions: Decodable, Equatable, Sendable {
    public struct Session: Decodable, Equatable, Sendable, Identifiable {
        public var sessionId: String
        public var startedAt: Date
        /// 没有正常结束的会话没有结束时间；界面上的起止按 startedAt + audioSeconds 算，和时长对得上。
        public var endedAt: Date?
        public var audioSeconds: Int
        public var sourceLanguage: String?
        public var targetLanguage: String?
        public var id: String { sessionId }
    }

    public var timeZone: String
    public var from: String
    public var to: String
    public var sessions: [Session]
    /// 超过 limit 的会话没有返回。
    public var truncated: Bool
}

/// GET /account/identity：本人看得到的登录身份。手机号只给打码后的。
public struct AccountIdentity: Decodable, Equatable, Sendable {
    public var username: String
    public var email: String
    public var maskedPhone: String?

    public init(username: String, email: String, maskedPhone: String? = nil) {
        self.username = username
        self.email = email
        self.maskedPhone = maskedPhone
    }
}

extension CloudAPIClient {
    public func devices() async throws -> [CloudDevice] {
        struct Result: Decodable { let devices: [CloudDevice] }
        let result: Result = try await send("users/me/devices", method: "GET", body: Optional<String>.none)
        return result.devices
    }

    /// 远程退出一台设备：它的登录令牌和进行中的翻译作废，列表里不再显示，直到它重新登录。
    public func signOutDevice(id: String) async throws {
        try await sendNoContent("users/me/devices/\(id)", method: "DELETE", body: Optional<String>.none)
    }

    /// 只保留本机这一组登录令牌，其他设备全部退出。
    public func signOutOtherDevices() async throws {
        guard let device else { throw CloudAPIError(statusCode: 401, code: "not_logged_in") }
        let asked = signIns, person = signedInUserID
        do {
            try await sendSignOutOthers(installId: device.installId)
        } catch let error as CloudAPIError where error.statusCode == 401 && currentRefreshToken() != nil {
            // access token 过期时底层会先换令牌再重发，但重发的请求体还是换之前那个 refresh token，
            // 后端认为它已作废而回 401。用换好的新令牌再发一次。
            // 路上换了人登录的不发：现在的令牌是那个人的，会把他的设备退掉。
            let isSamePerson = person != nil && person == signedInUserID
            guard asked == signIns || isSamePerson else { throw CloudAPIError.signInChanged }
            try await sendSignOutOthers(installId: device.installId)
        }
    }

    private func sendSignOutOthers(installId: String) async throws {
        struct Body: Encodable { let refreshToken: String }
        guard let refresh = currentRefreshToken() else { throw CloudAPIError(statusCode: 401, code: "not_logged_in") }
        try await sendNoContent("users/me/devices/sign-out-others", method: "POST", body: Body(refreshToken: refresh),
                                headers: ["X-LiveTrans-Install-ID": installId])
    }

    public func accountOverview() async throws -> AccountOverview {
        try await send("account/overview", method: "GET", body: Optional<String>.none)
    }

    /// 套餐用量。服务器还没有这个接口（404）时是 nil。
    public func accountQuota() async throws -> AccountQuota? {
        do {
            return try await send("account/quota", method: "GET", body: Optional<String>.none)
        } catch let error as CloudAPIError where error.statusCode == 404 {
            return nil
        }
    }

    /// 分页取翻译会话记录。后端要求两个参数都带：limit 1...50，offset ≥ 0。
    public func accountUsage(limit: Int = 20, offset: Int = 0) async throws -> [AccountUsageItem] {
        struct Result: Decodable { let usage: [AccountUsageItem]? }
        let result: Result = try await send("account/usage", method: "GET", body: Optional<String>.none,
                                            query: [URLQueryItem(name: "limit", value: String(min(max(limit, 1), 50))),
                                                    URLQueryItem(name: "offset", value: String(max(offset, 0)))])
        return result.usage ?? []
    }

    /// 用量统计：截至 end 所在当地日期（不传就是今天）的 days 天，按 timeZone 分天、分钟点。
    /// previousDays 另外要一段紧挨在前面的对比窗口，比如本周 vs 上周 7 天。
    public func accountUsageStats(days: Int, timeZone: TimeZone = .current, end: Date? = nil,
                                  previousDays: Int? = nil) async throws -> AccountUsageStats {
        var query = [URLQueryItem(name: "days", value: String(min(max(days, 1), 371))),
                     URLQueryItem(name: "tz", value: timeZone.identifier)]
        if let end {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let parts = calendar.dateComponents([.year, .month, .day], from: end)
            query.append(URLQueryItem(name: "end", value: String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)))
        }
        if let previousDays {
            query.append(URLQueryItem(name: "previous_days", value: String(min(max(previousDays, 1), 371))))
        }
        return try await send("account/usage/stats", method: "GET", body: Optional<String>.none, query: query)
    }

    /// 计过费的会话列表：from…to（两头都含，按 timeZone 的当地日期，最多 31 天），新的在前。
    /// 给了 pair 就只要这个语言对的会话。limit 1...500，后端默认 200。
    public func accountUsageSessions(from: Date, to: Date, timeZone: TimeZone = .current,
                                     pair: (source: String, target: String)? = nil, limit: Int? = nil) async throws -> AccountUsageSessions {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func day(_ date: Date) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
        var query = [URLQueryItem(name: "from", value: day(from)), URLQueryItem(name: "to", value: day(to)),
                     URLQueryItem(name: "tz", value: timeZone.identifier)]
        if let pair {
            query.append(URLQueryItem(name: "source_language", value: pair.source))
            query.append(URLQueryItem(name: "target_language", value: pair.target))
        }
        if let limit {
            query.append(URLQueryItem(name: "limit", value: String(min(max(limit, 1), 500))))
        }
        return try await send("account/usage/sessions", method: "GET", body: Optional<String>.none, query: query)
    }

    public func accountIdentity() async throws -> AccountIdentity {
        try await send("account/identity", method: "GET", body: Optional<String>.none)
    }

    /// 注销账户：DELETE /account，正文带当前用户名做确认，成功 204。
    /// 用户名不对返回 409 `conflict`；管理员账户 403 `forbidden`。成功后本机令牌一起清掉。
    /// 等的时候已经重新登录过（多半是换了人）：删是删好了，现在的登录不动，抛 `signInChanged`。
    public func deleteAccount(confirmingUsername username: String) async throws {
        struct Body: Encodable { let username: String }
        let asked = signIns
        try await sendNoContent("account", method: "DELETE", body: Body(username: username))
        guard asked == signIns else { throw CloudAPIError.signInChanged }
        clearTokens()
    }
}

import Foundation

// MARK: - 数据结构（dongmeng 仓库 cloud-api/API.md）

public struct AuthTokens: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public init(accessToken: String, refreshToken: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }

    /// 令牌里写着的账户编号（JWT 的 `sub`），不用联网就知道登录的是谁。只用来比对，不当作验证；读不出来是 nil。
    public var userID: String? {
        let parts = accessToken.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var body = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        body += String(repeating: "=", count: (4 - body.count % 4) % 4)
        struct Claims: Decodable { let sub: String }
        guard let data = Data(base64Encoded: body), let claims = try? JSONDecoder().decode(Claims.self, from: data),
              !claims.sub.isEmpty else { return nil }
        return claims.sub.lowercased()
    }
}

public struct CloudUser: Codable, Equatable, Sendable {
    public var id: String
    public var username: String
    public var email: String?
    /// `user` 或 `admin`。管理员不能在 App 里自助注销。
    public var role: String?

    public init(id: String, username: String, email: String? = nil, role: String? = nil) {
        self.id = id
        self.username = username
        self.email = email
        self.role = role
    }

    public var isAdmin: Bool { role == "admin" }
}

public struct TranslationSessionGrant: Codable, Equatable, Sendable {
    public var sessionId: String
    public var userId: String
    public var installId: String
    public var token: String
    public var expiresAt: Date? = nil
    /// 连着的时候由 Cloud 自动延长，`expiresAt` 只管能不能新开连接。旧后端没有这一项，当 false。
    public var extendsWhileConnected = false

    /// 服务端每次翻译只给 5 分钟；不会自动延长的到点就断开，不管话说没说完。
    /// 只剩几秒或已经过点：是到期，不是在别处被结束的，可以换一次新的接着翻。
    public func hasExpired(at now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) < 5
    }

    /// 至少够说 25 秒，再留出握手和等译文的时间；说得更久，由 `TalkPace` 在到期前换新的。没有过期时间的旧授权只使用一次。
    public func canStartNextTurn(at now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) > 45
    }

    /// 单向翻译接上以后，过多久开始挑没人说话的时候换一次新的。nil：不用换。
    /// 自动延长的：一条连接最长 1 小时，满 55 分钟再换。不延长的：到期前 45 秒；手机时间不准时也不会一直换，每次至少用 2 分钟。
    public func renewalDelay(at now: Date) -> TimeInterval? {
        if extendsWhileConnected { return 55 * 60 }
        return expiresAt.map { max(120, $0.timeIntervalSince(now) - 45) }
    }
}

extension TranslationSessionGrant {
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try fields.decode(String.self, forKey: .sessionId)
        userId = try fields.decode(String.self, forKey: .userId)
        installId = try fields.decode(String.self, forKey: .installId)
        token = try fields.decode(String.self, forKey: .token)
        // 老接口可能缺少有效的时间戳，首次连接仍可使用本次授权。
        expiresAt = try? fields.decode(Date.self, forKey: .expiresAt)
        extendsWhileConnected = (try? fields.decode(Bool.self, forKey: .extendsWhileConnected)) ?? false
    }
}

/// 结束一次翻译会话要报的：没翻译过就没有用量。
public struct SessionSettlement: Equatable, Sendable {
    public var sessionId: String
    public var audioSeconds: Int?
    public var characters: Int

    public init(sessionId: String, audioSeconds: Int? = nil, characters: Int = 0) {
        self.sessionId = sessionId
        self.audioSeconds = audioSeconds
        self.characters = characters
    }
}

/// 当前订阅（后端 GET /subscriptions/current、POST /purchases/apple 返回）。
public struct CloudSubscription: Codable, Equatable, Sendable {
    public enum Plan: String, Codable, Sendable { case free, pro, max }
    public var plan: Plan
    public var productId: String?
    public var expiresAt: Date?
    public var originalTransactionId: String?

    public init(plan: Plan, productId: String? = nil, expiresAt: Date? = nil, originalTransactionId: String? = nil) {
        self.plan = plan
        self.productId = productId
        self.expiresAt = expiresAt
        self.originalTransactionId = originalTransactionId
    }

    public static let free = CloudSubscription(plan: .free)
}

public struct PurchaseSubmission: Decodable, Equatable, Sendable {
    public var subscription: CloudSubscription
    public var applied: Int
    public var skipped: Int
}

public struct CloudAPIError: Error, Equatable, CustomStringConvertible {
    public var statusCode: Int
    public var code: String
    /// 推历史时服务器说是哪一条不行；旧服务器不说。
    public var operationId: String?
    /// 太频繁时服务器说还要等几秒（`Retry-After`）；没说是 nil。
    public var retryAfter: Int?
    public var description: String { "\(statusCode) \(code)" }

    public init(statusCode: Int, code: String, operationId: String? = nil, retryAfter: Int? = nil) {
        self.statusCode = statusCode
        self.code = code
        self.operationId = operationId
        self.retryAfter = retryAfter
    }

    /// 这一条本身有问题，再推多少次都会被拒绝。云端满了、服务器出错不算。
    public var rejectedOperation: String? {
        [400, 404, 409].contains(statusCode) && code != "history_limit_exceeded" ? operationId : nil
    }

    /// 登录时填的账户或密码不对。没网、超时、服务忙、账户停用都不算。
    public var isWrongPassword: Bool { code == "invalid_credentials" || code == "unauthorized" }

    /// 没网、超时、服务器忙或点得太频繁：不是这次登录本身被拒绝，报错那一下轻一点（见 `HandFeel.softRefusal`）。
    public static func isBusyOrOffline(_ error: Error) -> Bool {
        guard let error = error as? CloudAPIError else { return error is URLError }
        return error.statusCode == 429 || error.statusCode >= 500
    }

    /// 需要重新登录（refresh token 也失效了）。
    public var requiresLogin: Bool { statusCode == 401 }

    /// 请求还没发、或者在路上的时候，登录的已经不是原来那一次了。
    public static let signInChanged = CloudAPIError(statusCode: 401, code: "sign_in_changed")
}

/// 验证码发出去了：多久失效，多久以后能重新发。单位是秒。
public struct EmailCodeTicket: Decodable, Equatable, Sendable {
    public var expiresIn: Int
    public var resendAfter: Int
}

/// 令牌保存位置。App 里用钥匙串实现，测试里用内存实现。
public protocol TokenStore: AnyObject, Sendable {
    func read() -> AuthTokens?
    func write(_ tokens: AuthTokens)
    func clear()
}

public final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private var tokens: AuthTokens?
    private let lock = NSLock()
    public init(_ tokens: AuthTokens? = nil) { self.tokens = tokens }
    public func read() -> AuthTokens? { lock.withLock { tokens } }
    public func write(_ tokens: AuthTokens) { lock.withLock { self.tokens = tokens } }
    public func clear() { lock.withLock { tokens = nil } }
}

/// 发请求的最小接口，测试里替换成假的。
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    public init() {}
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

// MARK: - 客户端

/// 本机在登录和换令牌时报给后端的设备信息（X-LiveTrans-* 请求头），「登录设备」页按它显示型号、支持远程退出。
/// 放请求头而不是请求体：旧后端拒绝请求体里不认识的字段，但会忽略不认识的请求头。
public struct DeviceReport: Equatable, Sendable {
    public var installId: String
    /// ios / ipados / android / windows / macos / linux / chromeos / web
    public var platform: String
    /// 型号的市场名，例如 "iPhone 16 Pro"；认不出时是 "iPhone"。
    public var model: String
    public var appVersion: String?
    /// 跑在模拟器 / 虚拟机里时是哪一种（simulator、emulator、vmware、virtualbox、parallels、hyperv、qemu、utm），真机为 nil。
    public var virtual: String?

    public init(installId: String, platform: String, model: String, appVersion: String? = nil, virtual: String? = nil) {
        self.installId = installId
        self.platform = platform
        self.model = model
        self.appVersion = appVersion
        self.virtual = virtual
    }

    public var headers: [String: String] {
        var out = ["X-LiveTrans-Install-ID": installId, "X-LiveTrans-Platform": platform, "X-LiveTrans-Device-Model": model]
        if let appVersion { out["X-LiveTrans-App-Version"] = appVersion }
        if let virtual { out["X-LiveTrans-Virtual"] = virtual }
        return out
    }
}

/// Cloud API 客户端。access token 过期时自动用 refresh token 换一次再重试。
public actor CloudAPIClient {
    public let baseURL: URL
    private let transport: HTTPTransport
    private let tokens: TokenStore
    /// 现在登录的账户编号，从本机的令牌里读。
    public nonisolated var signedInUserID: String? { tokens.read()?.userID }

    private var refreshing: Task<Void, Error>?
    /// 第几次登录。`keep` 一回加一，同一个人重新登录也算；换令牌还是同一次。
    private(set) var signIns = 0
    /// 后端是旧版，开始翻译时不认语言这两个字段。
    private var rejectsLanguages = false
    /// 登录、换令牌、退出其他设备时带上的设备请求头；nil 时不带（旧行为）。
    let device: DeviceReport?
    /// 每个请求都带的 User-Agent，见 `AppAgent`；nil 时用系统自己的。
    private let userAgent: String?
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: value) ?? ISO8601DateFormatter().date(from: value) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad date \(value)"))
        }
        return d
    }()

    public init(baseURL: URL, tokens: TokenStore, transport: HTTPTransport = URLSessionTransport(), device: DeviceReport? = nil,
                userAgent: String? = nil) {
        self.baseURL = baseURL
        self.tokens = tokens
        self.transport = transport
        self.device = device
        self.userAgent = userAgent
    }

    /// 翻译服务的 WebSocket 地址：同一主机的 `/ws/translate`。
    public nonisolated var translationSocketURL: URL { Endpoints.translationSocketURL(for: baseURL) }

    /// Agent 在校验会话令牌之前，先检查 Cloud API 的 HTTP(S) Origin。
    public nonisolated func translationSocketRequest(token: String) -> URLRequest {
        var origin = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        origin?.user = nil
        origin?.password = nil
        origin?.path = ""
        origin?.query = nil
        origin?.fragment = nil
        if (origin?.scheme == "https" && origin?.port == 443) ||
            (origin?.scheme == "http" && origin?.port == 80) {
            origin?.port = nil
        }

        var request = URLRequest(url: translationSocketURL, timeoutInterval: 15)
        request.setValue(origin?.string, forHTTPHeaderField: "Origin")
        request.setValue(AgentProtocol.subprotocols(token: token).joined(separator: ", "),
                         forHTTPHeaderField: "Sec-WebSocket-Protocol")
        if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        return request
    }

    public var isLoggedIn: Bool { tokens.read() != nil }

    // 账户

    public func login(identifier: String, password: String) async throws {
        keep(try await freshTokens(identifier: identifier, password: password))
    }

    /// 登录，但先不算数：令牌只交给调用的人，本机存着的不动。确认了再 `keep`，不要了就 `revoke`。
    public func freshTokens(identifier: String, password: String) async throws -> AuthTokens {
        struct Body: Encodable { let identifier: String; let password: String }
        return try await send("auth/login", method: "POST", body: Body(identifier: identifier, password: password), authorized: false,
                              headers: device?.headers ?? [:], timeout: Self.signInTimeout)
    }

    /// 从这里起，这台手机才算登录着。
    public func keep(_ fresh: AuthTokens) {
        signIns += 1
        tokens.write(fresh)
    }

    /// 和云端对记录之前拿一次，这一趟都用它：只替现在这次登录收发。
    /// `owner`：本机的记录是谁的。登录着的是另一个人时是 nil，一条都不能送。两样在同一步里看，中间插不进别的登录。
    public func history(ownedBy owner: String?) -> SignedInHistory? {
        if let owner, let user = signedInUserID, owner.lowercased() != user { return nil }
        return SignedInHistory(api: self, signIn: signIns)
    }

    /// 翻译卡也一样：对一次之前拿一份，只替现在这次登录收发。
    public func preferences(ownedBy owner: String?) -> PreferencesCloud? {
        if let owner, let user = signedInUserID, user != owner.lowercased() { return nil }
        return SignedInPreferences(api: self, signIn: signIns)
    }

    /// 这组还没存的令牌是谁的。
    public func me(as fresh: AuthTokens) async throws -> CloudUser {
        let reply = try await raw("users/me", method: "GET", body: Optional<String>.none, token: fresh.accessToken,
                                  authorized: true, timeout: Self.signInTimeout)
        return try decoder.decode(CloudUser.self, from: reply.data)
    }

    /// 通过 Apple 登录：把系统给的身份令牌和原始 nonce 交给后端换我们自己的令牌。
    /// 返回 true 表示这次是新建账户（带 3 天试用）。
    @discardableResult
    public func signInWithApple(identityToken: String, rawNonce: String) async throws -> Bool {
        let result = try await freshAppleTokens(identityToken: identityToken, rawNonce: rawNonce)
        keep(result.tokens)
        return result.created
    }

    /// 同 `freshTokens(identifier:password:)`：先不算数。
    public func freshAppleTokens(identityToken: String, rawNonce: String) async throws -> (tokens: AuthTokens, created: Bool) {
        struct Body: Encodable { let identityToken: String; let nonce: String }
        struct Result: Decodable { let accessToken: String; let refreshToken: String; let created: Bool? }
        let result: Result = try await send("auth/apple", method: "POST", body: Body(identityToken: identityToken, nonce: rawNonce), authorized: false,
                                            headers: device?.headers ?? [:], timeout: Self.signInTimeout)
        return (AuthTokens(accessToken: result.accessToken, refreshToken: result.refreshToken), result.created ?? false)
    }

    /// 请服务器把 6 位验证码发到这个邮箱。有没有账户回的都一样。
    public func requestEmailCode(to email: String) async throws -> EmailCodeTicket {
        struct Body: Encodable { let email: String }
        return try await send("auth/email-codes", method: "POST", body: Body(email: email), authorized: false,
                              headers: device?.headers ?? [:], timeout: Self.signInTimeout)
    }

    /// 用验证码登录，没有账户就建一个。`password`：老账户的邮箱没验证过时才要补。同 `freshTokens(identifier:password:)`：先不算数。
    public func freshTokens(email: String, code: String, password: String? = nil) async throws -> (tokens: AuthTokens, created: Bool) {
        struct Body: Encodable { let email: String; let code: String; let password: String? }
        struct Result: Decodable { let accessToken: String; let refreshToken: String; let created: Bool? }
        let result: Result = try await send("auth/email-codes/confirm", method: "POST", body: Body(email: email, code: code, password: password),
                                            authorized: false, headers: device?.headers ?? [:], timeout: Self.signInTimeout)
        return (AuthTokens(accessToken: result.accessToken, refreshToken: result.refreshToken), result.created ?? false)
    }

    public func logout() async {
        if let old = forgetTokens() { await revoke(old) }
    }

    /// 本机先退出，不等服务器；拿到的旧令牌交给 `revoke`。
    public func forgetTokens() -> AuthTokens? {
        defer { tokens.clear() }
        return tokens.read()
    }

    /// 告诉服务器这组令牌作废。只用传进来的这一组，这时可能已经有新的人登录了，不碰本机存着的。
    /// `sessions`：退出时还没结算完的翻译，趁令牌还有效先结掉，不漏算用量、不占着名额。已经结过的服务器会拒绝，不会多算。
    /// `history`：还没推上去的删除和改动（`HistoryLibrary.farewell`）。这时不送，删掉的记录再登录又会回来。
    public func revoke(_ old: AuthTokens, settling sessions: [SessionSettlement] = [], history: [HistoryOperation] = []) async {
        var current = old
        for session in sessions {
            if let seconds = session.audioSeconds {
                try? await post("usage-records", as: &current) { _ in
                    UsageBody(sessionId: session.sessionId, audioSeconds: seconds, characters: session.characters)
                }
            }
            try? await post("translation-sessions/\(session.sessionId)/end", as: &current) { _ in Optional<String>.none }
        }
        await hand(history, as: &current)
        try? await post("auth/logout", as: &current) { RefreshBody(refreshToken: $0.refreshToken) }
    }

    /// 删除、改名、项目分开送：老服务器不认项目，不能拖着删除一起被拒绝。点了名说不行的那一条拿掉，剩下的接着送；没网就不送了。
    private func hand(_ operations: [HistoryOperation], as tokens: inout AuthTokens) async {
        let groups: [Set<HistoryOperation.Kind>] = [[.sessionDelete], [.titlePatch], [.projectUpsert, .projectDelete, .sessionProject]]
        for kinds in groups {
            var waiting = operations.filter { kinds.contains($0.kind) }
            while !waiting.isEmpty {
                // 接口一次最多收 100 条。
                let batch = Array(waiting.prefix(100))
                do {
                    try await post("history/sync/push", as: &tokens) { _ in HistoryBody(operations: batch) }
                    waiting.removeFirst(batch.count)
                } catch let error as CloudAPIError {
                    guard let id = error.rejectedOperation, let index = waiting.firstIndex(where: { $0.operationId == id }) else { break }
                    waiting.remove(at: index)
                } catch {
                    return
                }
            }
        }
    }

    /// 用退出前留下的令牌发一次。访问令牌过期了就换一次再发，换来的只用在这里，不写回本机。
    private func post<Body: Encodable>(_ path: String, as tokens: inout AuthTokens, body: (AuthTokens) -> Body?) async throws {
        do {
            _ = try await raw(path, method: "POST", body: body(tokens), token: tokens.accessToken, authorized: true)
        } catch let error as CloudAPIError where error.statusCode == 401 {
            let reply = try await raw("auth/refresh", method: "POST", body: RefreshBody(refreshToken: tokens.refreshToken), token: nil,
                                      authorized: false, headers: device?.headers ?? [:])
            tokens = try decoder.decode(AuthTokens.self, from: reply.data)
            _ = try await raw(path, method: "POST", body: body(tokens), token: tokens.accessToken, authorized: true)
        }
    }

    private struct RefreshBody: Encodable { let refreshToken: String }
    private struct HistoryBody: Encodable { let operations: [HistoryOperation] }
    private struct UsageBody: Encodable { let sessionId: String; let audioSeconds: Int; let characters: Int }

    public func me() async throws -> CloudUser {
        try await send("users/me", method: "GET", body: Optional<String>.none)
    }

    /// 只问现在登录着的这个人：回答来时已经换了人登录就不算。认记录归谁时用，认错了会动到下一个人的登录。
    public func meInThisSignIn() async throws -> CloudUser {
        try await send("users/me", method: "GET", body: Optional<String>.none, during: signIns)
    }

    // 订阅

    /// 把 StoreKit 2 交易（jwsRepresentation）交给后端校验并开通权益；购买和恢复购买都用它。
    /// `person`：是谁买的。登录着的已经是别人就不交，不然会记到那个人名下。
    public func submitPurchases(signedTransactions: [String], for person: String? = nil) async throws -> PurchaseSubmission {
        if let person, let user = signedInUserID, person != user { throw CloudAPIError.signInChanged }
        struct Body: Encodable { let signedTransactions: [String] }
        return try await send("purchases/apple", method: "POST", body: Body(signedTransactions: signedTransactions))
    }

    public func currentSubscription() async throws -> CloudSubscription {
        try await send("subscriptions/current", method: "GET", body: Optional<String>.none)
    }

    // 语言

    /// 后端开通了实时语音翻译的语言（GET /api/v1/languages，公开接口，不带令牌）。
    public func languages() async throws -> SupportedLanguageList {
        try await send("languages", method: "GET", body: Optional<String>.none, authorized: false)
    }

    // 翻译会话

    /// 语言对只用于用量统计。旧版 Cloud API 严格校验请求体，只接受 install_id。
    public func createTranslationSession(installId: String, sourceLanguage: String? = nil,
                                         targetLanguage: String? = nil) async throws -> TranslationSessionGrant {
        struct Body: Encodable { let installId: String; let sourceLanguage: String?; let targetLanguage: String? }
        if let sourceLanguage, let targetLanguage, !rejectsLanguages {
            let body = Body(installId: installId, sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
            do {
                return try await openSession(body)
            } catch let error as CloudAPIError where error.statusCode == 400 && error.code == "invalid_request" {
                // 旧版在创建会话前拒绝额外字段。只在明确拒绝时重试，避免重复创建会话。
                let grant = try await openSession(Body(installId: installId, sourceLanguage: nil, targetLanguage: nil))
                // 去掉语言就成了，确实是旧版：这次打开 App 期间不再带，省一次来回。
                rejectsLanguages = true
                return grant
            }
        }
        return try await openSession(Body(installId: installId, sourceLanguage: nil, targetLanguage: nil))
    }

    /// 授权到几点是服务器的时间。手机时间不准的，换成手机上的几点，后面都拿手机的时间比。
    private func openSession<Body: Encodable>(_ body: Body) async throws -> TranslationSessionGrant {
        let reply = try await perform("translation-sessions", method: "POST", body: body, authorized: true, query: [], headers: [:])
        var grant = try decoder.decode(TranslationSessionGrant.self, from: reply.data)
        grant.expiresAt = grant.expiresAt.map(reply.onThisPhone)
        return grant
    }

    public func endTranslationSession(_ sessionId: String) async throws {
        try await sendNoContent("translation-sessions/\(sessionId)/end", method: "POST", body: Optional<String>.none)
    }

    public func recordUsage(sessionId: String, audioSeconds: Int, characters: Int) async throws {
        try await sendNoContent("usage-records", method: "POST",
                                body: UsageBody(sessionId: sessionId, audioSeconds: audioSeconds, characters: characters))
    }

    /// 报用量（给了的话），再结束会话，释放名额。断网、超时、服务器出错时抛错，可以整个再来一次：
    /// 每个会话的用量服务器只收一次，重复的会被拒绝，不会多算。
    public func settleSession(_ sessionId: String, audioSeconds: Int? = nil, characters: Int = 0) async throws {
        if let audioSeconds {
            do {
                try await recordUsage(sessionId: sessionId, audioSeconds: audioSeconds, characters: characters)
            } catch let error as CloudAPIError where Self.isFinal(error) {}
        }
        do {
            try await endTranslationSession(sessionId)
        } catch let error as CloudAPIError where Self.isFinal(error) {}
    }

    /// 后台结算会话：没网时隔一会儿再试，免得漏算用量、占着名额。换了账户就不再试。
    public func closeSession(_ sessionId: String, audioSeconds: Int? = nil, characters: Int = 0,
                             retryAfter delays: [Double] = [3, 10, 30, 60]) async {
        let owner = signedInUserID
        for delay in [0] + delays {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard signedInUserID == owner else { return }
            if (try? await settleSession(sessionId, audioSeconds: audioSeconds, characters: characters)) != nil { return }
        }
    }

    /// 服务器明确拒绝，再试也一样。
    private static func isFinal(_ error: CloudAPIError) -> Bool { rejectsRefresh(error.statusCode) }

    // MARK: 底层

    /// 同一模块里的分文件扩展（账户、历史）也走这里，所以不是 private。
    func send<Body: Encodable, Result: Decodable>(_ path: String, method: String, body: Body?, authorized: Bool = true,
                                                  query: [URLQueryItem] = [], headers: [String: String] = [:],
                                                  timeout: TimeInterval? = nil, during signIn: Int? = nil) async throws -> Result {
        let reply = try await perform(path, method: method, body: body, authorized: authorized, query: query, headers: headers,
                                      timeout: timeout, during: signIn)
        return try decoder.decode(Result.self, from: reply.data)
    }

    func sendNoContent<Body: Encodable>(_ path: String, method: String, body: Body?, headers: [String: String] = [:]) async throws {
        _ = try await perform(path, method: method, body: body, authorized: true, query: [], headers: headers)
    }

    /// 只清本机令牌，不调后端（注销账户成功后令牌已经在服务端作废；登录后核对不了是谁时也用）。
    public func clearTokens() { tokens.clear() }

    /// 当前的 refresh token（「退出所有其他设备」要用它告诉后端保留哪一组）。
    func currentRefreshToken() -> String? { tokens.read()?.refreshToken }

    /// `signIn`：只替这一次登录发（`signIns`）。发之前已经换了就不发，回来时换了就不算。
    private func perform<Body: Encodable>(_ path: String, method: String, body: Body?, authorized: Bool,
                                          query: [URLQueryItem], headers: [String: String], timeout: TimeInterval? = nil,
                                          during signIn: Int? = nil) async throws -> Reply {
        let started = signIn ?? signIns
        guard started == signIns else { throw CloudAPIError.signInChanged }
        let mine = authorized ? tokens.read() : nil
        let reply: Reply
        do {
            reply = try await raw(path, method: method, body: body, token: mine?.accessToken,
                                  authorized: authorized, query: query, headers: headers, timeout: timeout)
        } catch let error as CloudAPIError where authorized && error.statusCode == 401 {
            try await refreshTokens(replacing: mine?.accessToken)
            // 路上等着的时候别人登录进来了：现在的令牌是那个人的，不能拿来再发这一次的内容。同一个人重新登录的，平常的请求照旧再发。
            let isSamePerson = signIn == nil && mine?.userID != nil && mine?.userID == signedInUserID
            guard started == signIns || isSamePerson else { throw CloudAPIError.signInChanged }
            reply = try await raw(path, method: method, body: body, token: tokens.read()?.accessToken,
                                  authorized: true, query: query, headers: headers, timeout: timeout)
        }
        if signIn != nil, started != signIns { throw CloudAPIError.signInChanged }
        return reply
    }

    /// 人在登录页上等着：没有这一条要等系统默认的一分钟。
    private static let signInTimeout: TimeInterval = 20

    /// 几个请求同时发现令牌过期时只换一次：同一个 refresh token 用两次，服务器会当成被盗，整组作废。
    /// 换令牌放在独立的任务里，发起它的请求被取消也会换完，不然新令牌就丢了。
    private func refreshTokens(replacing stale: String?) async throws {
        guard let current = tokens.read() else { throw CloudAPIError(statusCode: 401, code: "not_logged_in") }
        // 等的时候别的请求已经换好了。
        if let stale, current.accessToken != stale { return }
        if let refreshing { return try await refreshing.value }
        let task = Task { try await exchange(current) }
        refreshing = task
        try await task.value
    }

    private func exchange(_ current: AuthTokens) async throws {
        defer { refreshing = nil }
        struct Body: Encodable { let refreshToken: String }
        do {
            let reply = try await raw("auth/refresh", method: "POST", body: Body(refreshToken: current.refreshToken), token: nil, authorized: false,
                                      headers: device?.headers ?? [:])
            let fresh = try decoder.decode(AuthTokens.self, from: reply.data)
            // 这期间退出了登录，或者换了人，不能写回去。
            guard tokens.read()?.refreshToken == current.refreshToken else {
                throw CloudAPIError(statusCode: 401, code: "not_logged_in")
            }
            tokens.write(fresh)
        } catch let error as CloudAPIError where error.code == "account_disabled" {
            // 账户停用了，重新登录也没用：照实说，不当成登录过期。
            throw error
        } catch let error as CloudAPIError where Self.rejectsRefresh(error.statusCode) {
            if tokens.read()?.refreshToken == current.refreshToken { tokens.clear() }
            throw CloudAPIError(statusCode: 401, code: "session_expired")
        }
    }

    /// 服务器明确不认这个令牌才算登录过期。断网、超时、限流、服务器出错都留着令牌，下次再换。
    private static func rejectsRefresh(_ status: Int) -> Bool {
        (400..<500).contains(status) && ![408, 425, 429].contains(status)
    }

    private func raw<Body: Encodable>(_ path: String, method: String, body: Body?, token: String?, authorized: Bool,
                                      query: [URLQueryItem] = [], headers: [String: String] = [:],
                                      timeout: TimeInterval? = nil) async throws -> Reply {
        if authorized && token == nil { throw CloudAPIError(statusCode: 401, code: "not_logged_in") }
        var url = baseURL.appendingPathComponent("api/v1/" + path)
        if !query.isEmpty, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = query
            url = components.url ?? url
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let timeout { request.timeoutInterval = timeout }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try encoder.encode(body)
        }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let sentAt = Date()
        let (data, response) = try await transport.send(request)
        let receivedAt = Date()
        guard (200..<300).contains(response.statusCode) else {
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            throw CloudAPIError(statusCode: response.statusCode, code: body?["error"] as? String ?? "http_\(response.statusCode)",
                                operationId: body?["operation_id"] as? String,
                                retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) })
        }
        return Reply(data: data, serverDate: response.value(forHTTPHeaderField: "Date"), sentAt: sentAt, receivedAt: receivedAt)
    }
}

/// 一次回答，连同来回时两边各是几点。
private struct Reply {
    var data: Data
    /// 回答里写的服务器时间，只到秒。
    var serverDate: String?
    var sentAt: Date
    var receivedAt: Date

    /// 服务器说的几点，是这台手机上的几点。
    /// 服务器写时间的那一刻一定在发出和收到之间：对得上就说明手机是准的，一点不动；对不上按还剩多久重算，取最早的那个，宁可早换不晚换。
    func onThisPhone(_ date: Date) -> Date {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "GMT")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        guard let server = serverDate.flatMap({ format.date(from: $0) }) else { return date }
        let left = date.timeIntervalSince(server)
        let earliest = sentAt.addingTimeInterval(left - 1), latest = receivedAt.addingTimeInterval(left)
        return date >= earliest && date <= latest ? date : earliest
    }
}

public enum Endpoints {
    public static func translationSocketURL(for base: URL) -> URL {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false) ?? URLComponents()
        components.scheme = base.scheme == "https" ? "wss" : "ws"
        components.path = "/ws/translate"
        components.query = nil
        return components.url ?? base
    }
}

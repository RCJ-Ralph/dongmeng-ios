#if DEBUG || PREVIEW_BYPASS
import AuthenticationServices
import Foundation
import LiveTransCore
import UIKit

/// 界面测试用的假服务器（`-LTServer YES`，正式包里没有）：不联网、不碰钥匙串和存档文件，登录、重新登录、买套餐走的都是真的那条路。
/// `-LTPlan expired|ending`：试用已经到期、还剩 5 小时；买了以后变成订阅。
/// `-LTLeftover solo|face|both`：屏幕上留着没存的句子。单向 2 句，面对面 3 句。
/// `-LTLeftoverProject pending|empty`：先有一个项目，`pending` 是这一段定好要放进去。
/// `-LTFailure <那句话>`：停在这种失败上。
/// `-LTLogin fail|slow`：密码不对；过 4 秒才回（`-LTSlow 25` 改成 25 秒）。`timeout`、`offline`：服务器一直不回、没网（邮箱和 Apple 都是）。`other`：登录进来的是另一个人；`opaque`：也是另一个人，但令牌里读不出是谁。
/// `busy`：服务器忙（邮箱和 Apple 都是）；`fail` 用 Apple 时是验证没通过。
/// `-LTSignUp YES`：打开注册页甲（`EmailSignUpSwitch`）。发验证码：`-LTLogin` 照上面的，`-LTSend busy|limited|offline|slow` 只管发这一步；`-LTAgain 3` 过几秒能重新发送，不写是 60。
/// 对的验证码是 `481926`，别的都不对；错满 5 次、用过一次就没了。`-LTOldAccount YES`：这个邮箱以前用密码注册过，要补密码 `hello777`。
/// `-LTSend`、`-LTConfirm` 还可以写几样用逗号隔开的，一次用一样，用完了照常：`internal`、`http`、`closed`、`invalid`、`conflict` 是服务器回的错；
/// `wait` 是过 `-LTSlow` 秒才回，别的词算一次照常；
/// `lost` 是收下了、验证码也用掉了，回应丢在路上；发验证码那步是信发出去了，回应丢在路上，一分钟内再要就说太频繁。`-LTLasts 5`：头一个验证码 5 秒后失效，也可以用逗号写几个；不写是 600。
/// `-LTDrops 2`：交验证码时头两次断网。`-LTConfirm slow`：过 `-LTSlow` 秒才回。
/// `-LTApple cancel|failed|empty`：Apple 的登录框上自己点了取消、没登录成、没给身份信息。
/// `-LTLeaves 3`：存档里有这么多句没同步。`-LTLeavesAudio YES`：还有一条带录音的，文字同步过。
/// `-LTKeeps new|again|half`：令牌和存档存到临时文件夹里。`new` 从头来，`again` 是关掉以后再打开，`half` 是另一个人的令牌已经存下、记录还没清。
/// `-LTHistory stuck`：往云端推存档，头一次一直没回音（网很慢），后面的都收下；推了几次、收到几条删除写在 debug.history 上。
/// `-LTHistory late`：头一次推送一直等到另一个账户登录进来，才回「登录过期」；有几句送到了乙的名下，也写在 debug.history 上。
/// `-LTAccount away`：离开过 App 以前，账户那几个接口都当作没网；回来以后都答，用量是每天 10 分钟。`days`：一直都答。
/// `-LTLedger YES`：把记录归谁、还剩什么写在 debug.ledger 上；value 是留底和存档里各有哪几段。
final class TestServer: HTTPTransport, @unchecked Sendable {
    static let shared = TestServer()
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "LTServer") }

    static let userID = "11111111-2222-3333-4444-555555555555"
    static let otherID = "99999999-8888-7777-6666-555555555555"
    static let project = "测试项目"
    static let solo = [("第一句单向", "Solo one"), ("第二句单向", "Solo two")]
    static let face = [("第一句面对面", "Face one"), ("第二句面对面", "Face two"), ("第三句面对面", "Face three")]

    private let lock = NSLock()
    private var bought: CloudSubscription.Plan?
    /// 还能用的验证码试了几次；nil 是没发过、用掉了、试满了。
    private var tries: Int?
    /// 现在这个验证码什么时候失效。
    private var expires = Date.distantFuture
    private var drops = 0
    /// 往云端推存档推了几次，收下的里面有几条删除。
    private var pushes = 0
    private var deletions = 0
    /// 另一个账户的令牌来过了；回过几次「登录过期」；送到另一个账户名下的有几句。
    private var seesOther = false
    private var lapses = 0
    private var strays = 0
    /// 发出去了、回应丢在路上的那封是什么时候发的。
    private var lostAt: Date?
    /// `-LTSend`、`-LTConfirm` 用到第几样了。
    private var turns: [String: Int] = [:]
    /// 离开过 App 了。
    private var wasAway = false

    private init() {
        guard Self.argument("-LTAccount") == "away" else { return }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            lock.withLock { self.wasAway = true }
        }
    }

    /// 每天用 10 分钟，都是中文翻英语。
    private static func usage(_ url: URL) -> (Int, [String: Any]) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let count = query.first { $0.name == "days" }?.value.flatMap(Int.init) ?? 1
        let days = Array(repeating: 600, count: count), hours = [600 * count] + Array(repeating: 0, count: 23)
        let pair: [String: Any] = ["source_language": "zh", "target_language": "en", "seconds": 600 * count, "sessions": count, "days": days, "hours": hours]
        let totals: [String: Any] = ["seconds": 600 * count, "sessions": count, "active_days": count, "longest_streak_days": count, "current_streak_days": count]
        return (200, ["time_zone": "UTC", "from": "2027-01-01", "to": "2027-01-01", "totals": totals,
                      "days": days.map { ["date": "2027-01-01", "seconds": $0, "sessions": 1] as [String: Any] },
                      "hours": hours, "languages": [pair], "unknown_language_seconds": 0, "truncated": false])
    }

    /// 这一次轮到哪一样；用完了、写的不是这几样就是 nil。
    private func turn(_ name: String) -> String? {
        let list = (Self.argument(name) ?? "").split(separator: ",").map(String.init)
        return lock.withLock {
            let number = turns[name, default: 0]
            guard number < list.count else { return nil }
            turns[name] = number + 1
            return list[number]
        }
    }

    private static func failure(_ name: String?) -> (Int, [String: Any])? {
        switch name {
        case "internal": return (500, ["error": "internal_error"])
        // 前面的代理回的，不是我们的格式。
        case "http": return (502, [:])
        case "closed": return (503, ["error": "email_sign_in_not_enabled"])
        case "invalid": return (400, ["error": "invalid_request"])
        case "conflict": return (409, ["error": "conflict"])
        default: return nil
        }
    }

    static func argument(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    /// 代替 Apple 的登录框：给什么身份令牌，没给是 nil。
    static func appleToken() throws -> String? {
        switch argument("-LTApple") {
        case "cancel": throw ASAuthorizationError(.canceled)
        case "failed": throw ASAuthorizationError(.failed)
        case "empty": return nil
        default: return "test-apple"
        }
    }

    static var tokens: AuthTokens { forged(for: userID) }

    private static func forged(for user: String) -> AuthTokens {
        let claims = Data(#"{"sub":"\#(user)"}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return AuthTokens(accessToken: "test.\(claims).test", refreshToken: "test-refresh")
    }

    /// 这次登录给谁的令牌。
    private static var signedIn: AuthTokens {
        switch argument("-LTLogin") {
        case "other": forged(for: otherID)
        case "opaque": AuthTokens(accessToken: "opaque-other", refreshToken: "test-refresh")
        default: tokens
        }
    }

    static var showsHistory: Bool { isOn && argument("-LTHistory") != nil }
    private static var isLate: Bool { argument("-LTHistory") == "late" }
    var historyLedger: String {
        lock.withLock { "推\(pushes) 删掉\(deletions)" + (Self.isLate ? " 过期\(lapses) 乙收到\(strays)句" : "") }
    }

    /// 收下一次推送；头一次卡住，等到测试结束也没回音。
    private func takeHistory(_ sent: Data?, isOther: Bool) async throws -> (Int, [String: Any]) {
        let isFirst = lock.withLock {
            pushes += 1
            return pushes == 1
        }
        if isFirst, Self.isLate {
            while !lock.withLock({ seesOther }) { try await Task.sleep(for: .milliseconds(100)) }
            try await Task.sleep(for: .milliseconds(500))
            lock.withLock { lapses += 1 }
            return (401, ["error": "unauthorized"])
        }
        if isFirst {
            try await Task.sleep(for: .seconds(900))
            throw URLError(.timedOut)
        }
        let body = sent.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
        let operations = body["operations"] as? [[String: Any]] ?? []
        let deleted = operations.filter { $0["kind"] as? String == "session.delete" }.count
        let said = operations.filter { $0["kind"] as? String == "turn.upsert" }.count
        lock.withLock {
            deletions += deleted
            if isOther { strays += said }
        }
        return (200, ["cursors": operations.map { _ in 1 }])
    }

    private static var keeps: String? { argument("-LTKeeps") }
    /// 关掉以后再打开：不重新摆，看上次留下的。
    static var isReopened: Bool { keeps == "again" }
    static var keepsFiles: Bool { keeps != nil }
    static var showsLedger: Bool { isOn && UserDefaults.standard.bool(forKey: "LTLedger") }

    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("test-server", isDirectory: true)
    static var historyFile: URL? { keeps == nil ? nil : folder.appendingPathComponent("history.json") }
    static var recordings: URL? {
        keeps != nil || UserDefaults.standard.bool(forKey: "LTLeavesAudio") ? folder.appendingPathComponent("recordings", isDirectory: true) : nil
    }
    static var hasRecordingFiles: Bool {
        recordings.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) }?.isEmpty == false
    }

    /// 令牌放哪；从头来的先把上次测试留下的收走。
    static func openStore() -> TokenStore {
        if !isReopened { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard keeps != nil else { return InMemoryTokenStore(tokens) }
        let store = FileTokenStore(url: folder.appendingPathComponent("tokens.json"))
        if !isReopened { store.write(keeps == "half" ? forged(for: otherID) : tokens) }
        return store
    }

    /// 只放测试用的假令牌。
    private final class FileTokenStore: TokenStore {
        private let url: URL
        init(url: URL) { self.url = url }
        func read() -> AuthTokens? { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(AuthTokens.self, from: $0) } }
        func write(_ tokens: AuthTokens) { try? JSONEncoder().encode(tokens).write(to: url, options: .atomic) }
        func clear() { try? FileManager.default.removeItem(at: url) }
    }

    /// 相当于 App Store 付完款、后端认了这一笔。
    func buy(_ plan: CloudSubscription.Plan) -> CloudSubscription {
        lock.withLock { bought = plan }
        return CloudSubscription(plan: plan)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let bearer = request.value(forHTTPHeaderField: "Authorization") ?? ""
        let isOther = [Self.forged(for: Self.otherID).accessToken, "opaque-other"].contains { bearer.hasSuffix($0) }
        if isOther { lock.withLock { seesOther = true } }
        if Self.showsHistory, url.path.hasSuffix("history/sync/push") {
            return try Self.reply(url, try await takeHistory(request.httpBody, isOther: isOther))
        }
        let account = Self.argument("-LTAccount")
        if account == "away" || account == "days", url.path.contains("/account/") {
            guard account == "days" || lock.withLock({ wasAway }) else { throw URLError(.notConnectedToInternet) }
            if url.path.hasSuffix("account/usage/stats") { return try Self.reply(url, Self.usage(url)) }
            if url.path.hasSuffix("account/usage") { return try Self.reply(url, (200, ["usage": [Any]()])) }
        }
        if url.path.hasSuffix("auth/login"), Self.argument("-LTLogin") == "slow" {
            try await Task.sleep(for: .seconds(Self.argument("-LTSlow").flatMap(Double.init) ?? 4))
        }
        if url.path.contains("/auth/") {
            if Self.argument("-LTLogin") == "timeout" { throw URLError(.timedOut) }
            if Self.argument("-LTLogin") == "offline" { throw URLError(.notConnectedToInternet) }
        }
        if url.path.hasSuffix("auth/email-codes") {
            if Self.argument("-LTSend") == "slow" { try await Task.sleep(for: .seconds(3)) }
            if Self.argument("-LTSend") == "offline" { throw URLError(.notConnectedToInternet) }
        }
        if url.path.hasSuffix("auth/email-codes/confirm") {
            if Self.argument("-LTConfirm") == "slow" {
                try await Task.sleep(for: .seconds(Self.argument("-LTSlow").flatMap(Double.init) ?? 4))
            }
            let isDropped = lock.withLock {
                drops += 1
                return drops <= Self.argument("-LTDrops").flatMap(Int.init) ?? 0
            }
            if isDropped { throw URLError(.networkConnectionLost) }
        }
        let step = url.path.hasSuffix("auth/email-codes") ? turn("-LTSend") : url.path.hasSuffix("auth/email-codes/confirm") ? turn("-LTConfirm") : nil
        if let failure = Self.failure(step) { return try Self.reply(url, failure) }
        if step == "wait" { try await Task.sleep(for: .seconds(Self.argument("-LTSlow").flatMap(Double.init) ?? 4)) }
        if step == "lost" {
            if url.path.hasSuffix("auth/email-codes") {
                _ = answer("auth/email-codes", isOther: false, sent: request.httpBody)
                lock.withLock { lostAt = Date() }
            } else {
                _ = confirm(request.httpBody)
            }
            throw URLError(.networkConnectionLost)
        }
        if url.path.hasSuffix("auth/email-codes"), let lost = lock.withLock({ lostAt }) {
            let left = Int((60 - Date().timeIntervalSince(lost)).rounded(.up))
            if left > 0 { return try Self.reply(url, (429, ["error": "rate_limited"]), headers: ["Retry-After": "\(left)"]) }
        }
        return try Self.reply(url, answer(url.path.components(separatedBy: "/api/v1/").last ?? "", isOther: isOther, sent: request.httpBody))
    }

    private static func reply(_ url: URL, _ answer: (Int, [String: Any]), headers: [String: String]? = nil) throws -> (Data, HTTPURLResponse) {
        (try JSONSerialization.data(withJSONObject: answer.1),
         HTTPURLResponse(url: url, statusCode: answer.0, httpVersion: nil, headerFields: headers)!)
    }

    /// 验证码那一步，和后端的次序一样：先记一次，再比；要补密码的那次还回来，密码不对的算。
    private func confirm(_ sent: Data?) -> (Int, [String: Any]) {
        let fields = sent.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
        return lock.withLock {
            guard let used = tries, used < EmailSignUp.limit, Date() < expires else { return (400, ["error": "invalid_email_code"]) }
            guard fields["code"] as? String == "481926" else {
                tries = used + 1
                return (400, ["error": "invalid_email_code"])
            }
            if UserDefaults.standard.bool(forKey: "LTOldAccount") {
                guard let password = fields["password"] as? String else { return (409, ["error": "password_required"]) }
                guard password == "hello777" else {
                    tries = used + 1
                    return (401, ["error": "invalid_credentials"])
                }
            }
            tries = nil
            return (200, ["access_token": Self.signedIn.accessToken, "refresh_token": Self.signedIn.refreshToken, "created": true])
        }
    }

    private func answer(_ path: String, isOther: Bool, sent: Data?) -> (Int, [String: Any]) {
        let plan = lock.withLock { bought }
        func date(_ hours: Double) -> String { ISO8601DateFormatter().string(from: Date().addingTimeInterval(hours * 3600)) }
        switch path {
        case "auth/login" where Self.argument("-LTLogin") == "fail":
            return (401, ["error": "invalid_credentials"])
        case "auth/apple" where Self.argument("-LTLogin") == "fail":
            return (401, ["error": "invalid_apple_token"])
        case "auth/login" where Self.argument("-LTLogin") == "busy", "auth/apple" where Self.argument("-LTLogin") == "busy":
            return (503, ["error": "service_unavailable"])
        case "auth/email-codes" where Self.argument("-LTSend") == "busy":
            return (503, ["error": "email_delivery_failed"])
        case "auth/email-codes" where Self.argument("-LTSend") == "limited":
            return (429, ["error": "rate_limited"])
        case "auth/email-codes":
            let lasts = turn("-LTLasts").flatMap(Int.init) ?? 600
            lock.withLock {
                tries = 0
                expires = Date().addingTimeInterval(Double(lasts))
            }
            return (202, ["expires_in": lasts, "resend_after": Self.argument("-LTAgain").flatMap(Int.init) ?? 60])
        case "auth/email-codes/confirm" where Self.argument("-LTLogin") == "busy":
            return (503, ["error": "service_unavailable"])
        case "auth/email-codes/confirm":
            return confirm(sent)
        case "auth/login", "auth/apple":
            return (200, ["access_token": Self.signedIn.accessToken, "refresh_token": Self.signedIn.refreshToken])
        case "auth/refresh":
            return (200, ["access_token": Self.tokens.accessToken, "refresh_token": Self.tokens.refreshToken])
        case "users/me":
            return (200, ["id": isOther ? Self.otherID : Self.userID, "username": "tester"])
        // `-LTOwned pro` 早就买过；`lost` 查不到（服务器还没有这个接口）。
        case "subscriptions/current" where Self.argument("-LTOwned") == "lost":
            return (404, ["error": "not_found"])
        case "subscriptions/current":
            return (200, ["plan": plan?.rawValue ?? Self.argument("-LTOwned") ?? "free"])
        case "account/identity":
            return (200, ["username": "tester", "email": "tester@example.com"])
        case "account/overview":
            let ends: Double = plan != nil ? 720 : Self.argument("-LTPlan") == "ending" ? 5 : -5
            return (200, ["username": "tester", "usage": ["audio_seconds": 0, "session_count": 0],
                          "entitlement": ["kind": plan == nil ? "trial" : "subscription", "active": ends > 0,
                                          "expires_at": date(ends), "remaining_seconds": Int(max(0, ends) * 3600)] as [String: Any]])
        default:
            return (404, ["error": "not_found"])
        }
    }
}
#endif

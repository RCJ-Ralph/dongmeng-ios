#if DEBUG || PREVIEW_BYPASS
import Foundation
import LiveTransCore

/// 界面测试用的假服务器（`-LTServer YES`，正式包里没有）：不联网、不碰钥匙串和存档文件，登录、重新登录、买套餐走的都是真的那条路。
/// `-LTPlan expired|ending`：试用已经到期、还剩 5 小时；买了以后变成订阅。
/// `-LTLeftover solo|face|both`：屏幕上留着没存的句子。单向 2 句，面对面 3 句。
/// `-LTLeftoverProject pending|empty`：先有一个项目，`pending` 是这一段定好要放进去。
/// `-LTFailure <那句话>`：停在这种失败上。
/// `-LTLogin fail|slow`：密码不对；过 4 秒才回。
final class TestServer: HTTPTransport, @unchecked Sendable {
    static let shared = TestServer()
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "LTServer") }

    static let userID = "11111111-2222-3333-4444-555555555555"
    static let project = "测试项目"
    static let solo = [("第一句单向", "Solo one"), ("第二句单向", "Solo two")]
    static let face = [("第一句面对面", "Face one"), ("第二句面对面", "Face two"), ("第三句面对面", "Face three")]

    private let lock = NSLock()
    private var bought: CloudSubscription.Plan?

    static func argument(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    static var tokens: AuthTokens {
        let claims = Data(#"{"sub":"\#(userID)"}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return AuthTokens(accessToken: "test.\(claims).test", refreshToken: "test-refresh")
    }

    /// 相当于 App Store 付完款、后端认了这一笔。
    func buy(_ plan: CloudSubscription.Plan) -> CloudSubscription {
        lock.withLock { bought = plan }
        return CloudSubscription(plan: plan)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        if url.path.hasSuffix("auth/login"), Self.argument("-LTLogin") == "slow" { try await Task.sleep(for: .seconds(4)) }
        let (status, body) = answer(url.path.components(separatedBy: "/api/v1/").last ?? "")
        return (try JSONSerialization.data(withJSONObject: body),
                HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    private func answer(_ path: String) -> (Int, [String: Any]) {
        let plan = lock.withLock { bought }
        func date(_ hours: Double) -> String { ISO8601DateFormatter().string(from: Date().addingTimeInterval(hours * 3600)) }
        switch path {
        case "auth/login" where Self.argument("-LTLogin") == "fail":
            return (401, ["error": "invalid_credentials"])
        case "auth/login", "auth/refresh":
            return (200, ["access_token": Self.tokens.accessToken, "refresh_token": Self.tokens.refreshToken])
        case "users/me":
            return (200, ["id": Self.userID, "username": "tester"])
        case "subscriptions/current":
            return (200, ["plan": (plan ?? .free).rawValue])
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

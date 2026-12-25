import Foundation
import Security
import LiveTransCore

#if DEBUG || PREVIEW_BYPASS
/// 仅预览包里的本地访客。不写钥匙串，不带真实令牌。
struct PreviewGuest: Equatable {
    var id = "preview-guest"
    var displayName = "预览访客"
}
#endif

/// App 级状态：后端地址、登录状态、本机安装 ID。
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var isLoggedIn: Bool
    #if DEBUG || PREVIEW_BYPASS
    @Published private(set) var previewGuest: PreviewGuest?
    #endif

    let api: CloudAPIClient
    let installId: String
    private(set) lazy var translator = TranslationController(api: api, installId: installId, history: history)
    private(set) lazy var subscriptions = SubscriptionStore(api: api)
    /// 翻译记录。截图模式和预览访客用内存里的示例记录，不存盘、不联网。
    private(set) lazy var history: HistoryStore = usesPreviewData ? .preview() : HistoryStore(api: api)

    /// 截图模式（`-LTScreen`）或预览访客：账户中心、历史都给示例数据。
    var usesPreviewData: Bool {
        if LaunchScreen.name != nil { return true }
        #if DEBUG || PREVIEW_BYPASS
        if previewGuest != nil { return true }
        #endif
        return false
    }

    /// 「我的」用的数据。每次打开新建一份；预览时不联网。
    func makeAccountCenter() -> AccountCenterModel {
        AccountCenterModel(api: usesPreviewData ? nil : api, installId: installId)
    }

    init() {
        let base = (Bundle.main.object(forInfoDictionaryKey: "LTAPIBaseURL") as? String)
            .flatMap(URL.init(string:)) ?? URL(string: "https://47-129-170-16.sslip.io")!
        let store = KeychainTokenStore()
        installId = Self.loadInstallId()
        api = CloudAPIClient(baseURL: base, tokens: store, device: DeviceIdentity.report(installId: installId))
        isLoggedIn = store.read() != nil
        #if DEBUG || PREVIEW_BYPASS
        if ProcessInfo.processInfo.arguments.contains("-skipLogin") {
            previewGuest = PreviewGuest()
            isLoggedIn = true
        }
        #endif
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 预览用：本地访客，不请求后端，不写入令牌。
    func enterPreviewGuest() {
        previewGuest = PreviewGuest()
        isLoggedIn = true
    }
    #endif

    func login(identifier: String, password: String) async throws {
        try await api.login(identifier: identifier.trimmingCharacters(in: .whitespaces), password: password)
        try await finishLogin()
    }

    func signInWithApple(identityToken: String, nonce: AppleNonce) async throws {
        try await api.signInWithApple(identityToken: identityToken, rawNonce: nonce.raw)
        try await finishLogin()
    }

    private static let ownerKey = "lt.historyOwner"

    /// 登录过期后点「重新登录」：回到登录页，本机的记录和录音都留着。
    func relogin() {
        translator.stop()
        translator.clearFailure()
        #if DEBUG || PREVIEW_BYPASS
        previewGuest = nil
        #endif
        isLoggedIn = false
    }

    /// 留着的记录是谁的：重新登录的不是同一个人，就先清掉再进去。
    private func finishLogin() async throws {
        if let owner = UserDefaults.standard.string(forKey: Self.ownerKey) {
            let user: CloudUser
            do {
                user = try await api.me()
            } catch {
                // 核对不了是谁就不能算登录成功：令牌留着的话，下次打开 App 会带着上一个人的记录进去。
                await api.clearTokens()
                throw error
            }
            if user.id != owner {
                translator.forget()
                history.discardLocal()
                UserDefaults.standard.set(user.id, forKey: Self.ownerKey)
            }
        }
        isLoggedIn = true
    }

    /// 登录着的时候记下账户编号，只存在这台手机上。每次打开都核对，记录不是这个人的就清掉。
    func rememberOwner() async {
        guard let user = try? await api.me(), isLoggedIn else { return }
        if let owner = UserDefaults.standard.string(forKey: Self.ownerKey), owner != user.id {
            translator.forget()
            history.discardLocal()
        }
        UserDefaults.standard.set(user.id, forKey: Self.ownerKey)
    }

    func logout() async {
        translator.forget()
        #if DEBUG || PREVIEW_BYPASS
        if previewGuest != nil {
            previewGuest = nil
            isLoggedIn = false
            return
        }
        #endif
        // 照安卓端：退出登录清掉本机记录（同一台手机可能换人用）。
        history.discardLocal()
        UserDefaults.standard.removeObject(forKey: Self.ownerKey)
        await api.logout()
        isLoggedIn = false
    }

    /// 注销账户成功之后：令牌已经由 `CloudAPIClient.deleteAccount` 清掉，这里收尾本机状态。
    func didDeleteAccount() async {
        translator.forget()
        history.discardLocal()
        UserDefaults.standard.removeObject(forKey: Self.ownerKey)
        isLoggedIn = false
    }

    func message(for error: Error) -> String { Self.describe(error) }

    /// 主屏提示胶囊按这句换成断网图标。
    nonisolated static let networkUnavailable = "网络不可用"

    nonisolated static func describe(_ error: Error) -> String {
        if let error = error as? CloudAPIError {
            switch error.code {
            case "invalid_credentials", "unauthorized": return "账户或密码不对"
            case "invalid_apple_token": return "Apple 登录验证没通过，请重试"
            case "purchase_belongs_to_another_account": return "这个订阅已绑定在另一个账户上"
            case "app_account_token_mismatch": return "这笔购买属于另一个账户"
            case "invalid_transaction": return "这笔购买没有通过校验"
            case "app_store_not_enabled": return "服务器还没开启 App 内购买"
            case "email_in_use": return "这个邮箱已经注册过，请用邮箱登录"
            case "account_disabled": return "这个账户已停用"
            case "apple_sign_in_not_enabled": return "服务器还没开启 Apple 登录"
            case "rate_limited": return "尝试太频繁，请稍后再试"
            case "session_expired", "not_logged_in": return "登录已过期，请重新登录"
            case "no_entitlement", "no_active_entitlement", "entitlement_required": return "当前账户没有可用时长"
            default: return "服务暂时不可用（\(error.code)）"
            }
        }
        if (error as? URLError) != nil { return networkUnavailable }
        return "出错了，请重试"
    }

    private static func loadInstallId() -> String {
        let key = "lt.installId"
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}

/// 令牌存在钥匙串里，设备解锁后才可读。
final class KeychainTokenStore: TokenStore, @unchecked Sendable {
    private let service = "com.livetrans.ios.tokens"
    private let account = "cloud"

    func read() -> AuthTokens? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(AuthTokens.self, from: data)
    }

    func write(_ tokens: AuthTokens) {
        guard let data = try? JSONEncoder().encode(tokens) else { return }
        SecItemDelete(baseQuery as CFDictionary)
        var query = baseQuery
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    func clear() { SecItemDelete(baseQuery as CFDictionary) }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}

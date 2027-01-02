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

#if DEBUG || PREVIEW_BYPASS
/// 截图和界面测试用的翻译卡：`-LTCards 7` 给七张，`-LTStartMode face_to_face` 打开就是面对面。不写就是新用户的样子。
enum PreviewCards {
    static var preferences: TranslationPreferences {
        let mode = TranslationPreferences.StartMode(rawValue: UserDefaults.standard.string(forKey: "LTStartMode") ?? "") ?? .solo
        let count = UserDefaults.standard.integer(forKey: "LTCards")
        let targets = ["en", "ja", "ko", "fr", "ar", "es", "th", "de", "vi", "ru", "pt", "hi", "it", "id"]
        let pairs = targets.prefix(max(1, count)).map { CardPair("zh", $0) }
        return TranslationPreferences(startMode: mode, languagePairs: Array(pairs))
    }
}
#endif

/// 正要换一个账户登录，会丢东西，等人回答。
struct SwitchQuestion: Identifiable {
    let id = UUID()
    let loss: SwitchLoss
}

/// 换账户的提示上点了「取消」：没有登录，不是出错，不用说什么。
struct SwitchDeclined: Error {}

/// App 级状态：后端地址、登录状态、本机安装 ID。
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var isLoggedIn: Bool {
        didSet {
            guard !isLoggedIn else { return }
            usedPercent = nil
            planEnding = nil
            awaitsPlan = false
        }
    }
    /// 这一期套餐用了百分之多少，给状态胶囊的用量提醒用。还没查到、没有套餐时是 nil，不提醒。
    @Published private(set) var usedPercent: Int? = AppModel.testPercent
    /// 套餐或试用剩不到一天。
    @Published private(set) var planEnding: PlanEnding?
    /// 买成、恢复、续订了一次就加一：开着的设置首页跟着再取一次。
    @Published private(set) var planChanges = 0
    /// 1 Credit 多少秒、每种方案每月多少 Credits。先用上次存下来的。
    @Published private(set) var planTable = AppModel.savedPlanTable
    private var planTableTask: Task<Void, Never>?
    private static let planTableKey = "lt.plans"
    /// 刚买了套餐，还没问到它生效。
    private var awaitsPlan = false
    /// 问套餐时取的号，和已经用上的那次的号：先问的后回来，不盖掉新的。
    private var planTicket = 0
    private var shownPlan = 0
    private var shownQuota = 0
    /// 服务器没有用量接口：这次打开 App 不再问。
    private var lacksQuota = false
    #if DEBUG || PREVIEW_BYPASS
    @Published private(set) var previewGuest: PreviewGuest?
    #endif
    /// 正在问要不要换账户，见 `LaunchFlow`。只在内存里：App 被关掉就是没同意。
    @Published private(set) var switching: SwitchQuestion?
    private var reply: CheckedContinuation<Bool, Never>?

    let api: CloudAPIClient
    let installId: String
    private(set) lazy var translator = TranslationController(api: api, installId: installId, history: history)
    private(set) lazy var subscriptions: SubscriptionStore = {
        let store = SubscriptionStore(api: api)
        store.onChange = { [weak self] in self?.planChanged() }
        return store
    }()
    /// 翻译记录。截图模式和预览访客用内存里的示例记录，不存盘、不联网。
    private(set) lazy var history: HistoryStore = usesPreviewData ? .preview() : makeHistory()
    /// 「自定义」里的打开方式和翻译卡：这台手机留一份，登录着就和云端对齐。
    private(set) lazy var preferences = makePreferences()

    /// 截图模式（`-LTScreen`）或预览访客：账户中心、历史都给示例数据。
    var usesPreviewData: Bool {
        if LaunchScreen.name != nil { return true }
        #if DEBUG || PREVIEW_BYPASS
        if previewGuest != nil { return true }
        #endif
        return false
    }

    private func makeHistory() -> HistoryStore {
        #if DEBUG || PREVIEW_BYPASS
        // 假服务器：记录只放内存里，不动这台手机存着的。
        if TestServer.isOn { return HistoryStore(api: api, fileURL: TestServer.historyFile, recordingsFolder: TestServer.recordings) }
        #endif
        return HistoryStore(api: api)
    }

    private func makePreferences() -> PreferencesStore {
        #if DEBUG || PREVIEW_BYPASS
        if TestServer.isOn || LaunchScreen.name != nil || ProcessInfo.processInfo.arguments.contains("-skipLogin") {
            return PreferencesStore(fixed: PreviewCards.preferences)
        }
        #endif
        let key = usesPreviewData ? "lt.translation.preferences.guest" : "lt.translation.preferences"
        return PreferencesStore(owner: { UserDefaults.standard.string(forKey: HistoryStore.ownerKey) },
                                data: UserDefaults.standard.data(forKey: key), cloud: usesPreviewData ? nil : api) {
            UserDefaults.standard.set($0, forKey: key)
        }
    }

    /// 「我的」用的数据。每次打开新建一份；预览时不联网。
    func makeAccountCenter() -> AccountCenterModel {
        AccountCenterModel(api: usesPreviewData ? nil : api, installId: installId)
    }

    init() {
        let base = (Bundle.main.object(forInfoDictionaryKey: "LTAPIBaseURL") as? String)
            .flatMap(URL.init(string:)) ?? URL(string: "https://47-129-170-16.sslip.io")!
        installId = Self.loadInstallId()
        #if DEBUG || PREVIEW_BYPASS
        if TestServer.isOn {
            let store = TestServer.openStore()
            api = CloudAPIClient(baseURL: base, tokens: store, transport: TestServer.shared, userAgent: DeviceIdentity.userAgent)
            isLoggedIn = store.read() != nil
            if !TestServer.isReopened {
                UserDefaults.standard.set(TestServer.userID, forKey: Self.ownerKey)
                leaveForTest()
            } else {
                reopenForTest()
            }
            if TestServer.keepsFiles { settleOwner(store) }
            return
        }
        #endif
        let store = KeychainTokenStore()
        api = CloudAPIClient(baseURL: base, tokens: store, device: DeviceIdentity.report(installId: installId),
                             userAgent: DeviceIdentity.userAgent)
        isLoggedIn = store.read() != nil
        #if DEBUG || PREVIEW_BYPASS
        if ProcessInfo.processInfo.arguments.contains("-skipLogin") {
            previewGuest = PreviewGuest()
            isLoggedIn = true
            return
        }
        #endif
        if LaunchScreen.name == nil { settleOwner(store) }
    }

    /// 上次换人登录到一半 App 就关了：进主屏之前先把上一个人的记录清掉。会丢东西的不清，回到没登录，再登录时会问。
    private func settleOwner(_ store: TokenStore) {
        guard let user = store.read()?.userID, !claimUnasked(for: user) else { return }
        store.clear()
        isLoggedIn = false
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 界面测试：屏幕上先留着几句没存的，见 `TestServer`。
    private func leaveForTest() {
        let leftover = TestServer.argument("-LTLeftover"), project = TestServer.argument("-LTLeftoverProject")
        if project != nil {
            let made = history.createProject(name: TestServer.project, color: 0x30D158, sourceLanguage: nil, targetLanguage: nil)
            if project == "pending" { history.pendingProject = made?.id }
        }
        history.leaveForTest(turns: UserDefaults.standard.integer(forKey: "LTLeaves"), hasAudio: UserDefaults.standard.bool(forKey: "LTLeavesAudio"))
        translator.leaveForTest(solo: leftover == "solo" || leftover == "both" ? TestServer.solo : [],
                                face: leftover == "face" || leftover == "both" ? TestServer.face : [],
                                failure: TestServer.argument("-LTFailure"))
    }

    /// 关掉以后再打开的：停在哪种失败上。
    private func reopenForTest() {
        translator.leaveForTest(solo: [], face: [], failure: TestServer.argument("-LTFailure"))
    }

    /// 界面测试看的：记录归谁、登录着的是谁、还有几句没同步、录音文件在不在。
    var ledger: String {
        func name(_ id: String?) -> String { id == nil ? "无" : id?.lowercased() == TestServer.userID ? "甲" : "乙" }
        let left = history.leftovers(onScreen: translator.unsavedCount)
        return "归\(name(UserDefaults.standard.string(forKey: Self.ownerKey))) 登录\(name(api.signedInUserID)) 没同步\(left.turns) 录音\(left.hasRecordings ? "有" : "无") 文件\(TestServer.hasRecordingFiles ? "有" : "无")"
    }

    /// 预览用：本地访客，不请求后端，不写入令牌。
    func enterPreviewGuest() {
        previewGuest = PreviewGuest()
        resetStores()
        isLoggedIn = true
    }

    /// 访客用示例记录，登录的人用真的：进出访客时换一套，两边不混。
    private func resetStores() {
        history = usesPreviewData ? .preview() : HistoryStore(api: api)
        translator = TranslationController(api: api, installId: installId, history: history)
        preferences = makePreferences()
    }

    private func leavePreviewGuest() {
        guard previewGuest != nil else { return }
        previewGuest = nil
        resetStores()
    }
    #endif

    func login(identifier: String, password: String) async throws {
        let tokens = try await api.freshTokens(identifier: identifier.trimmingCharacters(in: .whitespaces), password: password)
        try await finishLogin(tokens)
    }

    func signInWithApple(identityToken: String, nonce: AppleNonce) async throws {
        let fresh = try await api.freshAppleTokens(identityToken: identityToken, rawNonce: nonce.raw)
        try await finishLogin(fresh.tokens)
    }

    /// 把 6 位验证码发到这个邮箱。
    func sendEmailCode(to email: String) async throws -> EmailCodeTicket { try await api.requestEmailCode(to: email) }

    /// 用邮箱验证码登录，没有账户的自动创建。`password`：以前用密码注册过、邮箱没验证过的，补一次。
    func signIn(email: String, code: String, password: String?) async throws {
        let fresh = try await api.freshTokens(email: email, code: code, password: password)
        try await finishLogin(fresh.tokens)
    }

    /// 本机的记录是谁的。
    private static let ownerKey = HistoryStore.ownerKey

    /// 登录过期后点「重新登录」：回到登录页，本机的记录和录音都留着。
    func relogin() {
        translator.stop()
        translator.clearFailure()
        #if DEBUG || PREVIEW_BYPASS
        leavePreviewGuest()
        #endif
        isLoggedIn = false
    }

    /// 留着的记录是谁的：重新登录的不是同一个人，就先清掉再进去；会丢东西的先问（2026-12-30 Ralph：「照画的做」）。
    /// 问完之前令牌不存、什么都不删：点「取消」、切到后台、App 被关掉，都和没登录过一样。
    private func finishLogin(_ tokens: AuthTokens) async throws {
        var user = tokens.userID
        if user == nil, UserDefaults.standard.string(forKey: Self.ownerKey) != nil {
            // 令牌里读不出是谁（后端换了格式），问服务器。核对不了就不能算登录成功。
            user = try await api.me(as: tokens).id
        }
        if let user, let lost = whatIsLost(for: user), !(await agrees(to: lost)) {
            // 不要了：这组令牌让服务器作废，后台做。
            Task { await api.revoke(tokens) }
            throw SwitchDeclined()
        }
        await api.keep(tokens)
        subscriptions.reset()
        if let user { claimRecords(for: user) }
        isLoggedIn = true
    }

    /// 这个人登录，会丢掉上一个人的什么；不会丢是 nil。
    private func whatIsLost(for user: String) -> SwitchLoss? {
        guard let owner = UserDefaults.standard.string(forKey: Self.ownerKey), owner.lowercased() != user.lowercased() else { return nil }
        let left = history.leftovers(onScreen: translator.unsavedCount)
        return SwitchLoss(owner: owner, user: user, turns: left.turns, hasRecordings: left.hasRecordings, hasChanges: left.hasChanges)
    }

    private func agrees(to loss: SwitchLoss) async -> Bool {
        // 已经有一个在问：没回答就不算同意。
        guard reply == nil else { return false }
        return await withCheckedContinuation {
            reply = $0
            switching = SwitchQuestion(loss: loss)
        }
    }

    /// 弹窗淡出以后才来。
    func answerSwitch(_ agreed: Bool) {
        let waiting = reply
        reply = nil
        switching = nil
        waiting?.resume(returning: agreed)
    }

    /// 没有机会问的时候：会丢东西就不换人，返回 false。
    private func claimUnasked(for user: String) -> Bool {
        guard whatIsLost(for: user) == nil else { return false }
        claimRecords(for: user)
        return true
    }

    /// 令牌里读不出是谁时才用：登录着的时候问服务器，记下账户编号。
    func rememberOwner() async {
        guard api.signedInUserID == nil, let user = try? await api.meInThisSignIn(), isLoggedIn, !claimUnasked(for: user.id) else { return }
        // 不是同一个人，又会丢东西：回登录页，再登录时会问。
        await api.clearTokens()
        relogin()
    }

    /// 本机的记录归这个人；原来是别人的就先清掉。编号只存在这台手机上。
    /// 只有 `finishLogin`（问过了）和 `claimUnasked`（没东西可丢）能叫它。
    private func claimRecords(for user: String) {
        let user = user.lowercased()
        let owner = UserDefaults.standard.string(forKey: Self.ownerKey)
        if let owner, owner.lowercased() != user {
            translator.forget()
            history.discardLocal()
            preferences.leave(owner: owner.lowercased(), shelf: .standard)
        }
        if owner != user { UserDefaults.standard.set(user, forKey: Self.ownerKey) }
        preferences.enter(owner: user, shelf: .standard)
    }

    /// 本机马上退出，不等服务器：网络卡着时也不会停在主屏。
    func logout() async {
        let open = translator.forget()
        #if DEBUG || PREVIEW_BYPASS
        if previewGuest != nil {
            leavePreviewGuest()
            isLoggedIn = false
            return
        }
        #endif
        let waiting = history.farewell()
        // 照安卓端：退出登录清掉本机记录（同一台手机可能换人用）。
        history.discardLocal()
        // 翻译卡按账户收在这台手机里：再登录同一个账户还在，换人登录看不到。
        let owner = api.signedInUserID ?? UserDefaults.standard.string(forKey: Self.ownerKey)
        preferences.leave(owner: owner?.lowercased(), shelf: .standard)
        let old = await api.forgetTokens()
        let later = translator.forget()
        history.discardLocal()
        // 等令牌清掉的空档里正好和云端对了一次，会把刚清掉的卡又拿回来。
        preferences.reset()
        UserDefaults.standard.removeObject(forKey: Self.ownerKey)
        isLoggedIn = false
        // 正在翻译的那次、没推上去的删除和改动，先用旧令牌送完，再让令牌作废；都在后台做。
        let sessions = open + later.filter { session in !open.contains { $0.sessionId == session.sessionId } }
        if let old { Task { await api.revoke(old, settling: sessions, history: waiting) } }
    }

    /// 注销账户成功之后：令牌已经由 `CloudAPIClient.deleteAccount` 清掉，这里收尾本机状态。
    func didDeleteAccount() async {
        translator.forget()
        history.discardLocal()
        preferences.reset()
        UserDefaults.standard.removeObject(forKey: Self.ownerKey)
        isLoggedIn = false
    }

    // MARK: - 用量

    private func planChanged() {
        planChanges += 1
        awaitsPlan = true
        Task { await refreshPlan() }
    }

    /// 买了套餐，也确认生效了：因为套餐停下的那种提醒收掉，别的失败照样留着。`isUsable`：这一期还有用量。
    private func dropPlanFailure(isUsable: Bool) {
        guard awaitsPlan else { return }
        guard case .failed(let message) = translator.phase, let problem = FailureNotice(message: message).planProblem else {
            awaitsPlan = false
            return
        }
        guard problem == .expired || isUsable else { return }
        awaitsPlan = false
        translator.clearFailure()
    }

    private static var savedPlanTable: PlanTable {
        // 截图、界面测试用自带的那份。
        LaunchScreen.name == nil ? .saved(UserDefaults.standard.data(forKey: planTableKey)) : .builtIn
    }

    /// 打开 App、进用量页和选择方案页时问一次，登没登录都一样。取不到就照旧；正在问就等那一次。
    func refreshPlanTable() async {
        if planTableTask == nil {
            planTableTask = Task {
                await askPlanTable()
                planTableTask = nil
            }
        }
        await planTableTask?.value
    }

    private func askPlanTable() async {
        guard !usesPreviewData else {
            #if DEBUG
            await showTestPlans()
            #endif
            return
        }
        guard let next = await planTable.refreshed(from: api) else { return }
        if next != planTable { planTable = next }
        UserDefaults.standard.set(next.saved, forKey: Self.planTableKey)
    }

    #if DEBUG
    /// 界面测试用 `-LTPlansAfter 6`：过 6 秒像服务器改了数一样，1 Credit 变成 30 秒，Pro 600，Max 没有上限。
    private func showTestPlans() async {
        let wait = UserDefaults.standard.double(forKey: "LTPlansAfter")
        guard wait > 0 else { return }
        try? await Task.sleep(for: .seconds(wait))
        planTable = PlanTable.builtIn.applying(PlanList(secondsPerCredit: 30, plans: [
            .init(plan: "pro", monthlyCredits: 600), .init(plan: "max"),
        ])) ?? planTable
    }
    #endif

    /// 重新问一次套餐到期时间和用量。取不到就留着上一次的。
    func refreshPlan() async {
        guard isLoggedIn, !usesPreviewData else { return }
        planTicket += 1
        let ticket = planTicket
        let owner = api.signedInUserID
        var isActive = false
        if let entitlement = try? await api.accountOverview().entitlement {
            var ending = PlanEnding(entitlement, at: Date())
            // App Store 订阅会自动续费，不提醒。
            if ending != nil, let plan = try? await api.currentSubscription().plan, plan != .free { ending = nil }
            guard isLoggedIn, api.signedInUserID == owner else { return }
            if ticket > shownPlan {
                shownPlan = ticket
                planEnding = ending
                isActive = entitlement.active
                // 没有用量接口的服务器，套餐有效就当还能用。
                if isActive { dropPlanFailure(isUsable: lacksQuota) }
            }
        }
        guard !lacksQuota else { return }
        do {
            let quota = try await api.accountQuota()
            guard isLoggedIn, api.signedInUserID == owner else { return }
            guard ticket > shownQuota else { return }
            shownQuota = ticket
            lacksQuota = quota == nil
            usedPercent = quota?.usedPercent
            if isActive { dropPlanFailure(isUsable: (usedPercent ?? 0) < 100) }
        } catch let error as CloudAPIError where error.statusCode == 403 && error.code == "no_entitlement" {
            // 套餐到期了：旧数字不能再留着。断网这些照旧保留。
            guard isLoggedIn, api.signedInUserID == owner, ticket > shownQuota else { return }
            shownQuota = ticket
            usedPercent = nil
        } catch {}
    }

    /// 界面测试用 `-LTUsagePercent 90`。
    private static var testPercent: Int? {
        #if DEBUG || PREVIEW_BYPASS
        let percent = UserDefaults.standard.integer(forKey: "LTUsagePercent")
        return percent > 0 ? percent : nil
        #else
        return nil
        #endif
    }

    /// 登录没成功说什么。服务器迟迟不回和真的没网分开说，别让人去查自己的网；别处的说法不变。
    func loginMessage(for error: Error) -> String {
        (error as? URLError)?.code == .timedOut ? "登录响应超时，请重试" : Self.describe(error)
    }

    /// 主屏提示胶囊按这句换成断网图标。
    nonisolated static let networkUnavailable = "网络不可用"

    nonisolated static func describe(_ error: Error) -> String {
        if let error = error as? CloudAPIError { return error.userMessage }
        if LostLink.isCause(of: error) { return networkUnavailable }
        // 和面对面那边同一句。
        if AudioSessionSetup.isTaken(error) { return "麦克风正被占用，通话或闹钟结束后再说一次" }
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

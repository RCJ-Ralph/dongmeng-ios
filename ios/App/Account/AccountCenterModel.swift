import Foundation
import LiveTransCore

/// 账户中心「我的」的数据。页面结构和文案照师兄安卓端（genanalucy/dongmeng 的 `ui/account/AccountCenterPages.kt`、
/// `AccountSecurityScreen.kt`、`AppAboutScreen.kt`、`AccountDeletionPolicy.kt`），接口是同一套 cloud-api：
/// `/users/me`、`/account/overview`、`/account/identity`、`/account/usage`、`/users/me/devices`、`DELETE /account`。
/// 外观先用系统原生列表，等设计稿出了再换。
@MainActor
final class AccountCenterModel: ObservableObject, Identifiable {
    typealias Load<Value: Equatable> = LoadState<Value>

    @Published private(set) var user: Load<CloudUser> = .idle
    @Published private(set) var overview: Load<AccountOverview> = .idle
    /// 本期用量。服务器还没有这个接口、没有套餐时是「取到了，没有」。
    @Published private(set) var quota: Load<AccountQuota?> = .idle
    @Published private(set) var identity: Load<AccountIdentity> = .idle
    @Published private(set) var devices: Load<[CloudDevice]> = .idle
    /// 最近一次没拉到设备列表，页面上还是之前那份。
    @Published private(set) var devicesOutdated = false
    @Published private(set) var usage: Load<[AccountUsageItem]> = .idle
    @Published private(set) var isDeleting = false

    let installId: String
    private let api: CloudAPIClient?

    /// 用量统计页、语言对详情的数据（按周缓存）。
    let stats: UsageStatsStore

    /// `api` 为 nil 是预览访客 / 截图：直接给示例数据，不联网。
    init(api: CloudAPIClient?, installId: String) {
        self.api = api
        self.installId = installId
        if let api {
            stats = UsageStatsStore(source: LiveUsageStatsSource(api: api), now: Date())
        } else {
            stats = UsageStatsStore(source: Self.previewSource, calendar: Calendar.heatmap, now: Self.previewNow)
        }
        if api == nil { fillPreview() }
    }

    var isPreview: Bool { api == nil }

    /// 首页：用户、权益卡。
    func refresh() async {
        guard let api else { return }
        // 一起问：前一个卡住，不耽误后一个。
        async let who: Void = refreshUser(api)
        async let plan: Void = refreshPlan(api)
        _ = await (who, plan)
    }

    private func refreshUser(_ api: CloudAPIClient) async {
        if user.value == nil { user = .loading }
        let me = await Self.fetch { try await api.me() }
        user = Self.settle(user, me)
    }

    private func refreshPlan(_ api: CloudAPIClient) async {
        if overview.value == nil { overview = .loading }
        overviewAsked += 1
        let ticket = overviewAsked
        if quota.value == nil { quota = .loading }
        async let quotaResult = Self.fetchQuota(api)
        let latest = await Self.fetch { try await api.accountOverview() }
        // 买套餐之前问的，回来得比买完以后问的还晚：不要。
        guard ticket > overviewShown else { return }
        if case .success = latest { overviewShown = ticket }
        overview = Self.settle(overview, latest)
        let quotaLatest = await quotaResult
        guard ticket > quotaShown else { return }
        if case .success = quotaLatest { quotaShown = ticket }
        quota = Self.settle(quota, quotaLatest)
    }

    func loadIdentity() async {
        guard let api else { return }
        if identity.value == nil { identity = .loading }
        let latest = await Self.fetch { try await api.accountIdentity() }
        identity = Self.settle(identity, latest)
    }

    func loadDevices() async {
        guard let api else { return }
        if devices.value == nil { devices = .loading }
        let before = devicesFetched
        devicesAsked += 1
        let ticket = devicesAsked
        let latest = await Self.fetch { try await api.devices() }
        // 退出一台之前问的、后问的已经先到了的：名单是旧的，不要。
        guard ticket > devicesShown else { return }
        devices = Self.settle(devices, latest)
        switch latest {
        case .success:
            devicesShown = ticket
            devicesFetched += 1
            devicesOutdated = false
        case .failure(let error):
            // 自己取消的、等的时候另一次已经拉到了的，都不算没更新。
            if !Self.isCancelled(error), before == devicesFetched { devicesOutdated = true }
        }
    }

    /// 问权益时取的号，和显示着的那次的号。
    private var overviewAsked = 0
    private var overviewShown = 0
    private var quotaShown = 0

    /// 拉到过几次设备列表。
    private var devicesFetched = 0
    /// 问设备列表时取的号，和显示着的那次的号。
    private var devicesAsked = 0
    private var devicesShown = 0

    /// 用量页热力图要最近 `UsageHeatmap.weeks` 周的会话。
    /// 后端只有分页的会话列表，没有按天汇总的接口：每页 50 条往前翻，翻到窗口以外或者没有了为止，
    /// 最多 `usagePageLimit` 页（2000 次会话），免得重度用户一进页面就发一长串请求。
    static let usagePageLimit = 40

    /// `isRefresh`：统计页取过的也不要了。从统计页返回时用量页又出来一次，那时不清，不然正在滑走的统计页会先变空。
    func loadUsage(isRefresh: Bool = false) async {
        #if DEBUG
        if api == nil, usage == .idle {
            usage = .loading
            let late = await Self.fetch { () async throws -> [AccountUsageItem] in
                try await PreviewWait.hold(PreviewWait.seconds("LTUsageWait"))
                return Self.previewSource.usageItems()
            }
            usage = Self.settle(usage, late)
        }
        #endif
        guard let api else { return }
        if isRefresh || stats.isOutdated(now: Date()) { stats.reset(now: Date()) }
        if usage.value == nil { usage = .loading }
        let windowStart = UsageHeatmap.windowStart(now: Date())
        let latest = await Self.fetch { () async throws -> [AccountUsageItem] in
            var items: [AccountUsageItem] = []
            for page in 0..<Self.usagePageLimit {
                let batch = try await api.accountUsage(limit: 50, offset: page * 50)
                items += batch
                if batch.count < 50 || (batch.last.map { $0.startedAt < windowStart } ?? true) { break }
            }
            return items
        }
        usage = Self.settle(usage, latest)
    }

    /// 热力图的「今天」。预览 / 截图固定在示例数据那天，CI 哪天跑画面都一样。
    var today: Date { isPreview ? Self.previewNow : Date() }

    /// 用量页开着的时候过了零点、换了时区：热力图的今天往前走一格，再点进统计也从新的今天开始。
    func dayChanged() {
        _ = stats.renewIfOutdated()
        objectWillChange.send()
    }

    /// 和画布同一天（2026-12-16 本地 23:00）、同一份示例数据，截图可以和画布逐屏对照。
    private static let previewNow = PreviewUsageStatsSource.now(calendar: .heatmap)
    private static let previewSource = PreviewUsageStatsSource(calendar: .heatmap)

    /// 能不能自助注销：管理员不行；旧版账户（没有用户名）不行。返回 nil 表示可以，否则是原因。
    var deletionBlockedReason: String? {
        if user.value?.isAdmin == true { return "管理员账户不支持自助删除。" }
        if let identity = identity.value, identity.username.isEmpty { return "该账户尚未设置用户名，暂不支持自助删除。" }
        return nil
    }

    /// 注销账户用的用户名：以 `/account/identity` 为准（`/account/overview` 对旧版账户会给「旧版用户」占位）。
    var confirmationUsername: String? {
        if let identity = identity.value { return identity.username.isEmpty ? nil : identity.username }
        return nil
    }

    /// 注销账户。成功返回 nil，失败返回给用户看的原因（文案照安卓端 `AccountDeletionPolicy`）。
    func deleteAccount(confirming username: String) async -> String? {
        guard let api else { return "预览模式不能删除账户。" }
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await api.deleteAccount(confirmingUsername: username)
            return nil
        } catch let error as CloudAPIError {
            switch error.statusCode {
            case 400: return "提交的用户名无效，请检查后重试。"
            case 403 where error.code == "account_disabled": return AppModel.describe(error)
            case 403: return "管理员账户不支持自助删除。"
            case 409: return "输入的用户名与当前账户不一致，请检查后重试。"
            default: return AppModel.describe(error)
            }
        } catch {
            return AppModel.describe(error)
        }
    }

    /// 远程退出一台设备。成功后从列表里去掉；返回出错提示。
    func signOutDevice(_ device: CloudDevice) async -> String? {
        if let api {
            do { try await api.signOutDevice(id: device.id) } catch let error as CloudAPIError where error.statusCode == 404 {
                // 可能已经被别处退出，也可能是服务器没有这个接口：重新拉一次，还在列表里就是没退成。
                await loadDevices()
                if devices.value?.contains(where: { $0.id == device.id }) == true { return AppModel.describe(error) }
            } catch { return AppModel.describe(error) }
        }
        devicesShown = devicesAsked
        if case .loaded(let list) = devices { devices = .loaded(list.filter { $0.id != device.id }) }
        return nil
    }

    /// 只留本机，其他设备全部退出。
    func signOutOtherDevices() async -> String? {
        if let api {
            do { try await api.signOutOtherDevices() } catch { return AppModel.describe(error) }
        }
        devicesShown = devicesAsked
        if case .loaded(let list) = devices { devices = .loaded(list.filter { $0.installId == installId }) }
        return nil
    }

    private static func fetch<Value: Equatable>(_ work: () async throws -> Value) async -> Result<Value, Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    private static func fetchQuota(_ api: CloudAPIClient) async -> Result<AccountQuota?, Error> {
        await fetch {
            do {
                return try await api.accountQuota()
            } catch let error as CloudAPIError where error.statusCode == 403 && error.code == "no_entitlement" {
                // 套餐到期了，没有本期。
                return nil
            }
        }
    }

    /// `shown` 要用结果回来那一刻的：等的时候另一次可能已经拉到了，没拉到的不能盖掉它。
    private static func settle<Value: Equatable>(_ shown: Load<Value>, _ result: Result<Value, Error>) -> Load<Value> {
        switch result {
        case .success(let value):
            return .loaded(value)
        case .failure(let error):
            guard isCancelled(error) else { return shown.afterFailure(error, message: AppModel.describe(error)) }
            // 离开这一页时自己取消的，不是出错；还没有内容就回到没拉过的样子。
            return shown == .loading ? .idle : shown
        }
    }

    static func isCancelled(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    #if DEBUG
    /// `-LTQuota 42`：画板那几种样子。数字是百分比（Pro，300 Credits）；none 取不到，unlimited 没有上限，expired 过期了。
    private func fillQuotaForTest(name: String) {
        guard let kind = UserDefaults.standard.string(forKey: "LTQuota") else { return }
        let ends = Calendar.heatmap.date(from: DateComponents(year: 2027, month: 1, day: 18, hour: 1)) ?? today
        let isOver = kind == "expired"
        overview = .loaded(AccountOverview(
            username: name,
            entitlement: .init(kind: "subscription", startsAt: today.addingTimeInterval(-86_400), expiresAt: isOver ? today.addingTimeInterval(-3_600) : ends,
                               active: !isOver, remainingSeconds: isOver ? 0 : 33 * 86_400),
            usage: .init(audioSeconds: 4_920, sessionCount: 6, lastUsedAt: nil)))
        switch kind {
        case "none", "expired": quota = .loaded(nil)
        case "unlimited": quota = .loaded(AccountQuota(plan: "internal", secondsUsed: 24_759))
        default: quota = .loaded(AccountQuota(plan: "pro", secondsTotal: 18_000, secondsUsed: 180 * (Int(kind) ?? 0)))
        }
    }
    #endif

    private func fillPreview() {
        let now = Self.previewNow // 截图里日期固定
        let name = DemoLibrary.isOn ? "linxiaoyu" : "preview"
        user = .loaded(CloudUser(id: "preview", username: name, email: "\(name)@example.com", role: "user"))
        overview = .loaded(AccountOverview(
            username: name,
            // 试用正好 3 天：开始于 22 小时前（画布用量页同样的数，已用 31%），设置首页显示「2 天剩余」。
            entitlement: .init(kind: "trial", startsAt: now.addingTimeInterval(-22 * 3_600), expiresAt: now.addingTimeInterval(50 * 3_600),
                               active: true, remainingSeconds: 50 * 3_600),
            usage: .init(audioSeconds: 4_920, sessionCount: 6, lastUsedAt: now.addingTimeInterval(-3_600))))
        quota = .loaded(AccountQuota(plan: "trial", secondsTotal: 1_800, secondsUsed: 558))
        #if DEBUG
        fillQuotaForTest(name: name)
        #endif
        identity = .loaded(AccountIdentity(username: name, email: "\(name)@example.com", maskedPhone: nil))
        // 和 Figma 登录设备 21:853 同一组设备（城市不显示，后端不按 IP 查位置）。
        devices = .loaded([
            CloudDevice(id: "d1", installId: installId, platform: "ios", model: "iPhone 16 Pro", appVersion: "1.0",
                        lastSeenAt: now.addingTimeInterval(-60), createdAt: now.addingTimeInterval(-5 * 86_400)),
            CloudDevice(id: "d2", installId: "3c1d7e02-windows", platform: "windows", model: "THINKBOOK16P",
                        lastSeenAt: now.addingTimeInterval(-2 * 3_600), createdAt: now.addingTimeInterval(-9 * 86_400)),
            CloudDevice(id: "d3", installId: "5b8e4f10-ipad", platform: "ipados", model: "iPad Air",
                        lastSeenAt: now.addingTimeInterval(-3 * 86_400), createdAt: now.addingTimeInterval(-12 * 86_400)),
            CloudDevice(id: "d4", installId: "7f3a9c21-android", platform: "android", model: "Android 手机",
                        lastSeenAt: now.addingTimeInterval(-14 * 86_400), createdAt: now.addingTimeInterval(-20 * 86_400)),
            // 原稿没有的两种：电脑虚拟机、Mac。
            CloudDevice(id: "d5", installId: "9a0b6c33-vm", platform: "windows", model: "Windows 11", virtual: "vmware",
                        lastSeenAt: now.addingTimeInterval(-20 * 86_400), createdAt: now.addingTimeInterval(-25 * 86_400)),
            CloudDevice(id: "d6", installId: "1e2f3a44-mac", platform: "macos", model: "MacBook Air",
                        lastSeenAt: now.addingTimeInterval(-26 * 86_400), createdAt: now.addingTimeInterval(-30 * 86_400)),
            CloudDevice(id: "d7", installId: "6d5c4b55-linux", platform: "linux", model: "Ubuntu", virtual: "utm",
                        lastSeenAt: now.addingTimeInterval(-30 * 86_400), createdAt: now.addingTimeInterval(-32 * 86_400)),
        ])
        #if DEBUG
        if PreviewWait.seconds("LTUsageWait") > 0 { return }
        #endif
        usage = .loaded(Self.previewSource.usageItems())
    }
}

/// 账户中心几处共用的格式（照安卓端 `AccountPresentationPolicy`）。
enum AccountFormat {
    /// 权益类型：trial「试用」，subscription / subscribed / paid「订阅」，其他「权益」。
    static func kind(_ entitlement: AccountOverview.Entitlement) -> String {
        switch entitlement.kind {
        case "trial": return "试用"
        case "subscription", "subscribed", "paid": return "订阅"
        default: return "权益"
        }
    }

    /// 只按天显示：「N 天剩余」，不足一天「不足 1 天」。优先用 remaining_seconds，没有再按到期时间推。
    static func remaining(_ entitlement: AccountOverview.Entitlement, now: Date = Date()) -> String {
        var seconds = entitlement.remainingSeconds
        if seconds <= 0, let expires = entitlement.expiresAt { seconds = Int(expires.timeIntervalSince(now)) }
        let days = seconds / 86_400
        return days < 1 ? "不足 1 天" : "\(days) 天剩余"
    }

    /// 「yyyy-MM-dd HH:mm」。
    /// 「刚刚」「5 分钟前」「2 小时前」「3 天前」「2 周前」，更早给日期。
    static func ago(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return "刚刚"
        case ..<3_600: return "\(Int(seconds / 60)) 分钟前"
        case ..<86_400: return "\(Int(seconds / 3_600)) 小时前"
        case ..<(7 * 86_400): return "\(Int(seconds / 86_400)) 天前"
        case ..<(35 * 86_400): return "\(Int(seconds / (7 * 86_400))) 周前"
        default:
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = Calendar.current.isDate(date, equalTo: now, toGranularity: .year) ? "M月d日" : "yyyy年M月d日"
            return formatter.string(from: date)
        }
    }

    static func shortDate(_ date: Date) -> String { shortFormatter.string(from: date) }

    /// 列表每一行都要用，只建一次；跟着系统时区走。
    private static let shortFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()
}

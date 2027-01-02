import Foundation
import StoreKit
import LiveTransCore

/// App Store 订阅：显示价格、购买、恢复购买、监听续订。
/// 每笔交易都交给后端校验后才算开通；后端确认后才调用 finish()，避免丢单。
@MainActor
final class SubscriptionStore: ObservableObject {
    enum Period: String, CaseIterable, Identifiable {
        case monthly, yearly
        var id: String { rawValue }
        var title: String { self == .monthly ? "按月" : "按年" }
    }

    /// App Store Connect 里要建的商品（同一个订阅群组，Max 等级高于 Pro）。
    enum ProductID {
        static let proMonthly = "com.livetrans.pro.monthly"
        static let proYearly = "com.livetrans.pro.yearly"
        static let maxMonthly = "com.livetrans.max.monthly"
        static let maxYearly = "com.livetrans.max.yearly"
        static let all = [proMonthly, proYearly, maxMonthly, maxYearly]

        static func id(plan: CloudSubscription.Plan, period: Period) -> String? {
            switch (plan, period) {
            case (.pro, .monthly): return proMonthly
            case (.pro, .yearly): return proYearly
            case (.max, .monthly): return maxMonthly
            case (.max, .yearly): return maxYearly
            case (.free, _): return nil
            }
        }
    }

    @Published private(set) var products: [String: Product] = [:]
    @Published private(set) var status: CloudSubscription = .free
    /// 查到过没有。没查到时 `status` 只是占着位置，不能当成免费版：付过钱的人会以为没买，再买一次。
    @Published private(set) var isKnown: Bool
    @Published private(set) var busy = false
    @Published var message: String?

    /// 买成、恢复、续订了：套餐到期时间和用量也要再问一次。
    var onChange: (() -> Void)?

    private let api: CloudAPIClient?
    /// 恢复购买时向 App Store 要的每一笔。测试里换成假的。
    private let collect: @Sendable () async throws -> [String]
    private var userID: UUID?
    private var updates: Task<Void, Never>?
    /// 换账户时加一：上一个人的请求回来晚了就作废。
    private var epoch = 0
    /// 谁点的。等的时候换了人登录，后面的就不做了，也不提示。
    private struct Asker { let epoch: Int, person: String? }
    private var asker: Asker { Asker(epoch: epoch, person: api?.signedInUserID) }

    /// 现在登录着的还是这个人。同一个人重新登录过也算。
    private func isStill(_ asker: Asker) -> Bool {
        guard let person = asker.person, let now = api?.signedInUserID else { return asker.epoch == epoch }
        return person == now
    }

    /// 做完了，键可以再点。换过人的 `reset` 已经放开了，不动后来那个人的。
    private func release(_ asker: Asker) {
        if asker.epoch == epoch { busy = false }
    }

    /// 查方案时取的号，和已经显示的那次的号：先查的后回来，不盖掉新的。
    private var statusTicket = 0
    private var shownTicket = 0
    /// 正在交给后端的交易：同一笔又来一次，等前面那次的结果，不交两遍。
    private var submitting: [UInt64: Task<PurchaseSubmission, Error>] = [:]

    init(api: CloudAPIClient?, collect: @escaping @Sendable () async throws -> [String] = { try await SubscriptionStore.signedPurchases() }) {
        self.api = api
        self.collect = collect
        // 预览没有服务器可问，给什么就是什么。
        isKnown = api == nil
    }

    /// 截图和预览用：不连 App Store 和后端。
    static func preview(status: CloudSubscription = .free) -> SubscriptionStore {
        let store = SubscriptionStore(api: nil)
        store.status = status
        return store
    }

    /// 登录后调用：取用户 ID、商品价格、当前订阅，并开始监听续订和家人共享等外部交易。
    func start() async {
        guard let api else { return }
        if updates == nil {
            updates = Task { [weak self] in
                for await update in Transaction.updates {
                    await self?.handle(update, isBackground: true)
                }
            }
        }
        let epoch = self.epoch
        if let user = try? await api.me(), epoch == self.epoch { userID = UUID(uuidString: user.id) }
        await loadProducts()
        await refreshStatus()
    }

    /// 只重新读一次当前方案；没读到就留着原来的。
    func refreshStatus() async {
        guard let api else { return }
        let epoch = self.epoch
        statusTicket += 1
        let ticket = statusTicket
        guard let current = try? await api.currentSubscription(), epoch == self.epoch, ticket > shownTicket else { return }
        shownTicket = ticket
        if status != current { status = current }
        if !isKnown { isKnown = true }
    }

    /// 刚交上去的购买带回来的方案：比之前发出去还没回来的查询都新。
    private func show(_ subscription: CloudSubscription) {
        statusTicket += 1
        shownTicket = statusTicket
        status = subscription
        isKnown = true
        onChange?()
    }

    /// 没查到方案时，免费版那张卡上的键：再查一次。
    func checkPlan() async {
        guard !busy else { return }
        busy = true
        let asker = self.asker
        defer { release(asker) }
        let epoch = self.epoch
        await refreshStatus()
        if !isKnown, epoch == self.epoch { message = "暂时查不到你的当前方案，请稍后再试" }
    }

    /// 付款前：还没查到方案的先查一次。查不到就不付；查出来已经买过的也先停，看清楚了再点。
    private func canBuy() async -> Bool {
        guard !isKnown else { return true }
        let epoch = self.epoch
        await refreshStatus()
        guard epoch == self.epoch else { return false }
        guard isKnown else {
            message = "暂时查不到你的当前方案。为免重复付费，这次没有购买，请稍后再试"
            return false
        }
        guard status.plan == .free else {
            message = "你现在已经是 \(status.plan.displayName) 方案。要换方案，请再点一次"
            return false
        }
        return true
    }

    /// 删除账户前看一眼：Apple 那边还会不会接着扣钱。
    func deletionCaution() async -> DeletionCaution {
        if !isKnown { await refreshStatus() }
        var renews: [Bool?] = []
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement, transaction.productType == .autoRenewable else { continue }
            var isRenewing: Bool?
            if let status = await transaction.subscriptionStatus, case .verified(let info) = status.renewalInfo { isRenewing = info.willAutoRenew }
            renews.append(isRenewing)
        }
        return DeletionCaution(renews: renews, plan: isKnown ? status.plan : nil)
    }

    /// 付了钱但没报上去的，再报一次。系统只在打开 App 时重发，打开方案页时也补一次。
    func submitUnfinished() async {
        guard api != nil else { return }
        for await pending in Transaction.unfinished {
            // 正在购买或恢复：那边自己会报。
            guard !busy, !Task.isCancelled else { return }
            await handle(pending, isBackground: true)
        }
    }

    /// 换人登录：上一个人的编号和方案不留。
    func reset() {
        epoch += 1
        submitting = [:]
        busy = false
        userID = nil
        status = .free
        isKnown = api == nil
        message = nil
    }

    func loadProducts() async {
        do {
            let loaded = try await Product.products(for: ProductID.all)
            products = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        } catch {
            // 没取到就留着原来的，打开方案页或者点按钮时再取。
        }
    }

    /// 启动时没网，价格一直是空的：打开方案页时补取一次。
    func loadProductsIfNeeded() async {
        guard api != nil, products.isEmpty else { return }
        await loadProducts()
    }

    /// 点了还没有价格的方案：再取一次，还是没有就说明原因。
    func retryProduct(plan: CloudSubscription.Plan, period: Period) async {
        guard !busy else { return }
        busy = true
        let asker = self.asker
        defer { release(asker) }
        guard await canBuy() else { return }
        #if DEBUG || PREVIEW_BYPASS
        // 模拟器里没有商品：界面测试点一下就当作付完款、后端认了。
        if TestServer.isOn { return show(TestServer.shared.buy(plan)) }
        #endif
        await loadProducts()
        if product(plan: plan, period: period) == nil, isStill(asker) { message = "暂时拿不到 App Store 的价格，请稍后再试" }
    }

    func product(plan: CloudSubscription.Plan, period: Period) -> Product? {
        ProductID.id(plan: plan, period: period).flatMap { products[$0] }
    }

    func purchase(_ product: Product) async {
        guard !busy else { return }
        busy = true
        let asker = self.asker
        defer { release(asker) }
        let epoch = self.epoch
        guard await canBuy() else { return }
        do {
            // 登录后没取到编号的，付款前先从本机的令牌里读，读不到再问一次；都不行就不付，免得钱付了记不到人。
            if userID == nil, let id = api?.signedInUserID { userID = UUID(uuidString: id) }
            if userID == nil, let api {
                do {
                    let user = try await api.me()
                    guard epoch == self.epoch else { return }
                    userID = UUID(uuidString: user.id)
                } catch {
                    if epoch == self.epoch { message = AppModel.describe(error) }
                    return
                }
            }
            var options: Set<Product.PurchaseOption> = []
            if let userID { options.insert(.appAccountToken(userID)) }
            switch try await product.purchase(options: options) {
            case .success(let verification):
                await handle(verification, for: asker)
            case .pending:
                guard isStill(asker) else { return }
                message = "购买等待确认（例如需要家长批准），确认后会自动开通"
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            if isStill(asker) { message = "购买没有完成，请重试" }
        }
    }

    /// 先让 App Store 同步，再拿现在有效的每一笔。
    nonisolated static func signedPurchases() async throws -> [String] {
        try await AppStore.sync()
        var signed: [String] = []
        for await entitlement in Transaction.currentEntitlements {
            if case .verified = entitlement { signed.append(entitlement.jwsRepresentation) }
        }
        return signed
    }

    /// 恢复购买：先让 App Store 同步，再把当前所有有效交易交给后端。
    func restore() async {
        guard !busy, let api else { return }
        busy = true
        let asker = self.asker
        defer { release(asker) }
        do {
            let signed = try await collect()
            guard isStill(asker) else { return }
            guard !signed.isEmpty else {
                message = "没有找到可以恢复的购买"
                return
            }
            // 后台正在补报的先等它报完。
            for running in submitting.values { _ = try? await running.value }
            let result = try await api.submitPurchases(signedTransactions: Array(signed.prefix(20)), for: asker.person)
            guard isStill(asker) else { return }
            show(result.subscription)
            message = result.subscription.plan == .free ? "没有找到可以恢复的购买" : "已恢复 \(result.subscription.plan.displayName) 订阅"
        } catch StoreKitError.userCancelled {
            // 自己关掉了 Apple 的登录框，不算出错。
        } catch {
            if isStill(asker) { message = AppModel.describe(error) }
        }
    }

    /// `isBackground`：系统自己送来的续订、上次没报上去的购买。这时没人在等结果，没成也不弹提示。
    /// `asker`：谁付的款；不给就是现在登录着的人。
    private func handle(_ verification: VerificationResult<Transaction>, isBackground: Bool = false, for asker: Asker? = nil) async {
        let asker = asker ?? self.asker
        // 付款的时候换了人：不替他报，也不 finish，这笔还留着，之后会再报。
        guard isStill(asker) else { return }
        guard case .verified(let transaction) = verification else {
            if !isBackground { message = "这笔购买没有通过 App Store 校验" }
            return
        }
        guard let api else { return }
        do {
            let result = try await submit(verification.jwsRepresentation, id: transaction.id, to: api, for: asker.person)
            if isStill(asker) { show(result.subscription) }
            if result.applied == 0, result.skipped > 0 {
                // 后端没认这一笔（没登记这个商品或环境）：不 finish，等它开好了再报。
                if !isBackground, isStill(asker) { message = "服务器还没开启 App 内购买" }
                return
            }
            await transaction.finish()
        } catch {
            // 不 finish：下次启动或打开方案页会再报一次，后端恢复后自动补开通。
            if !isBackground, isStill(asker) { message = AppModel.describe(error) }
        }
    }

    /// 放在自己的任务里：关掉方案页不会把报到一半的打断。
    private func submit(_ signed: String, id: UInt64, to api: CloudAPIClient, for person: String?) async throws -> PurchaseSubmission {
        if let running = submitting[id] { return try await running.value }
        let epoch = self.epoch
        let task = Task { () async throws -> PurchaseSubmission in
            defer { if epoch == self.epoch { self.submitting[id] = nil } }
            return try await api.submitPurchases(signedTransactions: [signed], for: person)
        }
        submitting[id] = task
        return try await task.value
    }
}

extension CloudSubscription.Plan {
    var displayName: String {
        switch self {
        case .free: return "免费版"
        case .pro: return "Pro"
        case .max: return "Max"
        }
    }
}

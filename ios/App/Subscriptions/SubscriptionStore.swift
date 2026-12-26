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
    @Published private(set) var busy = false
    @Published var message: String?

    private let api: CloudAPIClient?
    private var userID: UUID?
    private var updates: Task<Void, Never>?

    init(api: CloudAPIClient?) {
        self.api = api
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
        if let user = try? await api.me() { userID = UUID(uuidString: user.id) }
        await loadProducts()
        if let current = try? await api.currentSubscription() { status = current }
    }

    /// 换人登录：上一个人的编号和方案不留。
    func reset() {
        userID = nil
        status = .free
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
        defer { busy = false }
        await loadProducts()
        if product(plan: plan, period: period) == nil { message = "暂时拿不到 App Store 的价格，请稍后再试" }
    }

    func product(plan: CloudSubscription.Plan, period: Period) -> Product? {
        ProductID.id(plan: plan, period: period).flatMap { products[$0] }
    }

    func purchase(_ product: Product) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            // 登录后没取到编号的，付款前再取一次，这笔才记得到对的人。
            if userID == nil, let user = try? await api?.me() { userID = UUID(uuidString: user.id) }
            var options: Set<Product.PurchaseOption> = []
            if let userID { options.insert(.appAccountToken(userID)) }
            switch try await product.purchase(options: options) {
            case .success(let verification):
                await handle(verification)
            case .pending:
                message = "购买等待确认（例如需要家长批准），确认后会自动开通"
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "购买没有完成，请重试"
        }
    }

    /// 恢复购买：先让 App Store 同步，再把当前所有有效交易交给后端。
    func restore() async {
        guard !busy, let api else { return }
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            var signed: [String] = []
            for await entitlement in Transaction.currentEntitlements {
                if case .verified = entitlement { signed.append(entitlement.jwsRepresentation) }
            }
            guard !signed.isEmpty else {
                message = "没有找到可以恢复的购买"
                return
            }
            let result = try await api.submitPurchases(signedTransactions: Array(signed.prefix(20)))
            status = result.subscription
            message = result.subscription.plan == .free ? "没有找到可以恢复的购买" : "已恢复 \(result.subscription.plan.displayName) 订阅"
        } catch StoreKitError.userCancelled {
            // 自己关掉了 Apple 的登录框，不算出错。
        } catch {
            message = AppModel.describe(error)
        }
    }

    /// `isBackground`：系统自己送来的续订、上次没报上去的购买。这时没人在等结果，没成也不弹提示。
    private func handle(_ verification: VerificationResult<Transaction>, isBackground: Bool = false) async {
        guard case .verified(let transaction) = verification else {
            if !isBackground { message = "这笔购买没有通过 App Store 校验" }
            return
        }
        guard let api else { return }
        do {
            let result = try await api.submitPurchases(signedTransactions: [verification.jwsRepresentation])
            status = result.subscription
            await transaction.finish()
        } catch {
            // 不 finish：下次启动 Transaction.updates 会再给一次，后端恢复后自动补开通。
            if !isBackground { message = AppModel.describe(error) }
        }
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

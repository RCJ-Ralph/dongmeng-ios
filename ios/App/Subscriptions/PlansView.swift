import SwiftUI
import StoreKit
import LiveTransCore

/// 选择方案（设计稿 80:27613 Pro、80:27645 Max、80:27672 免费版）：
/// 顶部月付 / 年付，中间左右滑动的会员卡，底部按钮随当前方案变化。
/// 价格以 App Store 返回为准，拿不到时（模拟器、未配置商品）用设计稿标价。
struct PlansView: View {
    @ObservedObject var store: SubscriptionStore
    var onClose: () -> Void = {}
    @State private var period: SubscriptionStore.Period = .monthly
    @State private var selected: CloudSubscription.Plan?
    @State private var manageSubscriptions = false

    private let plans: [CloudSubscription.Plan] = [.free, .pro, .max]

    var body: some View {
        VStack(spacing: 0) {
            header
            carousel
            pageDots.padding(.top, 14)
            Spacer(minLength: 12)
            footer
        }
        .background(LT.Color.page.ignoresSafeArea())
        .onAppear { if selected == nil { selected = store.status.plan == .free ? .pro : store.status.plan } }
        .manageSubscriptionsSheet(isPresented: $manageSubscriptions)
        .alert(store.message ?? "", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("好", role: .cancel) {}
        }
    }

    private var current: CloudSubscription.Plan { selected ?? .pro }

    // MARK: 顶部：关闭 + 月付 / 年付

    private var header: some View {
        ZStack {
            HStack {
                GlassCircleButton(systemImage: "xmark", action: onClose)
                    .accessibilityLabel("关闭")
                    .accessibilityIdentifier("plans.close")
                Spacer()
            }
            HStack(spacing: 0) {
                periodButton(.monthly, title: "月付")
                periodButton(.yearly, title: "年付")
            }
            .padding(3)
            .background(LT.Color.well, in: Capsule())
            .contentShape(Capsule())
            .overlay(alignment: .topTrailing) {
                Text("省17%")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(LT.Color.page)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(LT.Color.accent, in: Capsule())
                    .offset(x: 6, y: -9)
                    .allowsHitTesting(false)
            }
            .zIndex(1)
        }
        .padding(.horizontal, LT.margin)
        .padding(.top, 8)
    }

    private func periodButton(_ value: SubscriptionStore.Period, title: String) -> some View {
        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { period = value } } label: {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(period == value ? LT.Color.text : LT.Color.secondary)
                .frame(width: 66, height: 32)
                .background(period == value ? LT.Color.pressed : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(value == .monthly ? "plan.monthly" : "plan.yearly")
    }

    // MARK: 中间：会员卡轮播

    private var carousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(plans, id: \.self) { plan in
                    // 设计稿卡宽 410 / 532 ≈ 屏宽 77%；两侧各留 45pt，卡片居中、相邻方案露出一角。
                    planPage(plan)
                        .containerRelativeFrame(.horizontal)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content.opacity(phase.isIdentity ? 1 : 0.35)
                        }
                        .id(plan)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $selected)
        .safeAreaPadding(.horizontal, 45)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 14)
    }

    private func planPage(_ plan: CloudSubscription.Plan) -> some View {
        VStack(spacing: 6) {
            Text(plan.displayName)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(LT.Color.title)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(price(plan))
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(LT.Color.secondary)
                    .accessibilityIdentifier(plan == current ? "plan.price" : "plan.price.\(plan.rawValue)")
                Text(period == .monthly ? "/ 月" : "/ 年").font(.system(size: 13)).foregroundStyle(LT.Color.secondary)
            }
            Text(summary(plan))
                .font(.system(size: 13))
                .foregroundStyle(LT.Color.secondary)
                .lineLimit(2).minimumScaleFactor(0.8)
                .accessibilityIdentifier(plan == current ? "plan.summary" : "plan.summary.\(plan.rawValue)")
            MembershipCard(plan: plan, isCurrent: store.status.plan == plan)
                .padding(.top, 14)
        }
    }

    private var pageDots: some View {
        HStack(spacing: 6) {
            ForEach(plans, id: \.self) { plan in
                Capsule()
                    .fill(plan == current ? LT.Color.icon : LT.Color.disabled)
                    .frame(width: plan == current ? 18 : 6, height: 6)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: current)
    }

    private func price(_ plan: CloudSubscription.Plan) -> String {
        if plan == .free { return "US$0" }
        if let product = store.product(plan: plan, period: period) { return product.displayPrice }
        switch (plan, period) {
        case (.pro, .monthly): return "US$12"
        case (.pro, .yearly): return "US$120"
        case (.max, .monthly): return "US$30"
        default: return "US$300"
        }
    }

    /// 设计稿原文。
    private func summary(_ plan: CloudSubscription.Plan) -> String {
        let billing = period == .monthly ? "按月付费" : "按年付费"
        let equivalent = monthlyEquivalent(plan).map { "折合 \($0) / 月 · " } ?? ""
        switch plan {
        case .free: return "每月 30 Credits 实时翻译，永久免费"
        case .pro: return "\(equivalent)\(billing) · 每月 300 Credits · 离线语言包"
        case .max: return "\(equivalent)\(billing) · 每月 1200 Credits · 离线语言包"
        }
    }

    /// 年付标价按 12 个月折成每月，用 App Store 商品自己的价格格式，币种和旁边的年付价一致。
    /// 商品没取到（模拟器、未配置商品）时不显示，不拿美元标价去猜。
    private func monthlyEquivalent(_ plan: CloudSubscription.Plan) -> String? {
        guard period == .yearly, plan != .free,
              let product = store.product(plan: plan, period: .yearly) else { return nil }
        return (product.price / 12).formatted(product.priceFormatStyle)
    }

    // MARK: 底部：按钮 + 恢复购买 + 条款

    private enum Action { case current, purchase(Product?), downgrade }

    private var action: Action {
        if current == store.status.plan { return .current }
        if current == .free { return .downgrade }
        return .purchase(store.product(plan: current, period: period))
    }

    private var footer: some View {
        VStack(spacing: 14) {
            Button(action: perform) {
                ZStack {
                    if store.busy { ProgressView().tint(LT.Color.text) }
                    else { Text(buttonTitle).font(.system(size: 17, weight: .medium)) }
                }
                .foregroundStyle(buttonIsPrimary ? LT.Color.page : (buttonEnabled ? LT.Color.text : LT.Color.secondary))
                .frame(maxWidth: .infinity).frame(height: 52)
                .background(buttonIsPrimary ? LT.Color.primaryButton : LT.Color.pressed, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!buttonEnabled)

            Text(footnote)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(LT.Color.secondary)
                .tint(LT.Color.secondary)
                .environment(\.openURL, OpenURLAction { url in
                    if url.scheme == "livetrans", url.host == "restore" {
                        Task { await store.restore() }
                        return .handled
                    }
                    return .systemAction
                })
        }
        .padding(.horizontal, LT.margin)
        .padding(.bottom, 8)
    }

    private var buttonTitle: String {
        switch action {
        case .current: return "当前方案"
        case .downgrade: return "降级至免费版"
        case .purchase: return "选择 \(current.displayName)"
        }
    }

    private var buttonIsPrimary: Bool {
        if case .purchase(let product) = action { return product != nil && !store.busy }
        return false
    }

    private var buttonEnabled: Bool {
        switch action {
        case .current: return false
        case .downgrade: return !store.busy
        case .purchase(let product): return product != nil && !store.busy
        }
    }

    private func perform() {
        switch action {
        case .current: break
        case .downgrade: manageSubscriptions = true
        case .purchase(let product): if let product { Task { await store.purchase(product) } }
        }
    }

    /// App 审核要求订阅页能恢复购买、能看到条款和隐私政策；设计稿这一屏没有，放在按钮下方的小字里。
    private var footnote: AttributedString {
        var text = AttributedString("恢复购买 · 服务条款 · 隐私政策")
        let links: [(String, String)] = [
            ("恢复购买", "livetrans://restore"),
            ("服务条款", "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"),
        ]
        for (word, url) in links {
            if let range = text.range(of: word) {
                text[range].link = URL(string: url)
                text[range].underlineStyle = .single
            }
        }
        if let range = text.range(of: "隐私政策") { text[range].underlineStyle = .single }
        return text
    }
}

/// 会员卡（组件「会员卡 · 竖版」）：卡面插画来自设计稿，文字用代码绘制。
struct MembershipCard: View {
    let plan: CloudSubscription.Plan
    var isCurrent = false

    private var image: String {
        switch plan {
        case .free: return "CardFree"
        case .pro: return "CardPro"
        case .max: return "CardMax"
        }
    }

    private var credits: String {
        switch plan {
        case .free: return "30 Credits"
        case .pro: return "300 Credits"
        case .max: return "1200 Credits"
        }
    }

    var body: some View {
        Image(image)
            .resizable()
            .aspectRatio(410.0 / 617.0, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(credits).font(.system(size: 22, weight: .semibold))
                    Text("per month").font(.system(size: 11))
                    if plan != .free {
                        Rectangle().fill(.white.opacity(0.35)).frame(width: 84, height: 1).padding(.vertical, 9)
                        Text("Offline").font(.system(size: 22, weight: .semibold))
                        Text("language packs").font(.system(size: 11))
                    }
                }
                .foregroundStyle(.white)
                .padding(.top, 22).padding(.trailing, 18)
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 10) {
                    BrandMark(color: .white.opacity(0.9)).frame(width: 26, height: 26)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(plan.rawValue.uppercased()).font(.system(size: 15, weight: .semibold)).tracking(4)
                        Text("Membership").font(.system(size: 11))
                    }
                    .foregroundStyle(.white)
                }
                .padding(.bottom, 18).padding(.trailing, 18)
            }
            .overlay(alignment: .topLeading) {
                if isCurrent {
                    Text("当前方案")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.black.opacity(0.45), in: Capsule())
                        .padding(14)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

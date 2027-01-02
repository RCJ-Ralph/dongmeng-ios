import SwiftUI
import StoreKit
import LiveTransCore

/// 选择方案（设计稿 80:27613 Pro、80:27645 Max、80:27672 免费版）：
/// 顶部月付 / 年付，中间左右滑动的会员卡，底部按钮随当前方案变化。
/// 价格以 App Store 返回为准，拿不到时（模拟器、未配置商品）用设计稿标价。
struct PlansView: View {
    @ObservedObject var store: SubscriptionStore
    var onClose: () -> Void = {}
    @EnvironmentObject private var app: AppModel
    @Environment(\.planTable) private var table
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var period: SubscriptionStore.Period = .monthly
    /// 自己点过月付、年付：方案晚到时不再替他换。
    @State private var hasPickedPeriod = false
    @State private var selected: CloudSubscription.Plan?
    @State private var manageSubscriptions = false
    @Namespace private var pill

    private let plans: [CloudSubscription.Plan] = [.free, .pro, .max]

    var body: some View {
        GeometryReader { proxy in
            // 放得下时撑满一屏，和不能滚时一样；小屏（SE、mini）放不下才能上下滚。
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    header
                    carousel
                    pageDots.padding(.top, 14)
                    Spacer(minLength: 12)
                    footer
                }
                .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(LT.Color.page.ignoresSafeArea())
        .onAppear {
            if selected == nil { selected = store.status.plan == .free ? .pro : store.status.plan }
            showOwnedPeriod()
        }
        .onChange(of: store.status.productId) { _, _ in showOwnedPeriod() }
        .task { await store.loadProductsIfNeeded() }
        .task { await app.refreshPlanTable() }
        // 没网时打开的：价格和当前方案补上。
        .retriesWhenBack(store.products.isEmpty || !store.isKnown) {
            await store.loadProductsIfNeeded()
            if !store.isKnown { await store.refreshStatus() }
        }
        .task {
            await store.refreshStatus()
            await store.submitUnfinished()
        }
        .manageSubscriptionsSheet(isPresented: $manageSubscriptions)
        // 在系统的订阅管理里可能改了方案。
        .onChange(of: manageSubscriptions) { _, isShown in
            if !isShown { Task { await store.refreshStatus() } }
        }
        .alert(store.message ?? "", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("好", role: .cancel) {}
        }
    }

    private var current: CloudSubscription.Plan { selected ?? .pro }

    // MARK: 顶部：关闭 + 月付 / 年付

    private var header: some View {
        ZStack {
            HStack {
                GlassCircleButton(action: onClose) { FigmaIcon.close() }
                    .accessibilityLabel("关闭")
                    .accessibilityIdentifier("plans.close")
                Spacer()
            }
            HStack(spacing: 0) {
                periodButton(.monthly, title: "月付")
                periodButton(.yearly, title: "年付")
            }
            .padding(3)
            .background(LT.Color.well, in: Capsule(style: .circular))
            .contentShape(Capsule(style: .circular))
            .overlay(alignment: .topTrailing) {
                ProjectText.mixed("省17%", size: 11, han: .bold, sora: .semibold)
                    .foregroundStyle(LT.Color.page)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(LT.Color.accent, in: Capsule(style: .circular))
                    .offset(x: 6, y: -9)
                    .allowsHitTesting(false)
            }
            .zIndex(1)
        }
        .padding(.horizontal, LT.margin)
        .padding(.top, ArchiveTopBarMetrics.topPadding)
    }

    private func periodButton(_ value: SubscriptionStore.Period, title: String) -> some View {
        Button {
            hasPickedPeriod = true
            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.9)) { period = value }
        } label: {
            Text(title)
                .font(LTFont.hanFixed(16, .medium))
                .foregroundStyle(period == value ? LT.Color.text : LT.Color.secondary)
                // 定稿（③ 08）两段各约 82pt 宽、32 高。
                .frame(width: 82, height: 32)
                .background {
                    if period == value {
                        Capsule(style: .circular).fill(LT.Color.pressed).matchedGeometryEffect(id: "period", in: pill)
                    }
                }
                // 看着 32 高，上下各多接 6，够 44。
                .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(period == value ? .isSelected : [])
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
            // 定稿里方案名：英文 Sora SemiBold，「免费版」思源黑体 Bold；页面大标题 34。
            Text(plan.displayName)
                .font(plan == .free ? LTFont.hanFixed(34, .bold) : LTFont.soraFixed(34, .semibold))
                .foregroundStyle(LT.Color.title)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(price(plan))
                    .font(LTFont.soraFixed(17, .semibold))
                    .foregroundStyle(LT.Color.secondary)
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                    .accessibilityIdentifier(plan == current ? "plan.price" : "plan.price.\(plan.rawValue)")
                Text(period == .monthly ? "/ 月" : "/ 年").font(LTFont.hanFixed(15)).foregroundStyle(LT.Color.secondary)
                    .contentTransition(.opacity)
            }
            // 数字和「·」用 Sora，和项目页一样。
            ProjectText.mixed(summary(plan), size: 14)
                .foregroundStyle(LT.Color.secondary)
                .lineLimit(2).minimumScaleFactor(0.8)
                .contentTransition(.opacity)
                .accessibilityIdentifier(plan == current ? "plan.summary" : "plan.summary.\(plan.rawValue)")
            MembershipCard(plan: plan, allowance: table.allowance(plan), isCurrent: store.isKnown && store.status.plan == plan)
                .padding(.top, 14)
        }
    }

    private var pageDots: some View {
        HStack(spacing: 6) {
            ForEach(plans, id: \.self) { plan in
                Capsule(style: .circular)
                    .fill(plan == current ? LT.Color.icon : LT.Color.disabled)
                    .frame(width: plan == current ? 18 : 6, height: 6)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.9), value: current)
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

    /// 设计稿原文，数字从 `planTable` 来。
    private func summary(_ plan: CloudSubscription.Plan) -> String {
        let billing = period == .monthly ? "按月付费" : "按年付费"
        let equivalent = monthlyEquivalent(plan).map { "折合 \($0) / 月 · " } ?? ""
        let allowance = table.allowance(plan)
        let credits = allowance == .unlimited ? allowance.text : "每月 " + allowance.text
        switch plan {
        case .free: return credits + (allowance == .unlimited ? "" : " ") + "实时翻译，永久免费"
        case .pro, .max: return "\(equivalent)\(billing) · \(credits) · 离线语言包"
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

    private enum Action { case current, purchase(Product?), downgrade, check }

    private var action: Action {
        // 方案还没查到：不说免费版是「当前方案」，也不说要降级。
        if !store.isKnown, current == .free { return .check }
        if current == store.status.plan, !isOtherPeriod { return .current }
        if current == .free { return .downgrade }
        return .purchase(store.product(plan: current, period: period))
    }

    /// 按年买的，打开时停在「年付」，底下才是「当前方案」。
    private func showOwnedPeriod() {
        guard !hasPickedPeriod, let owned = store.status.productId,
              let match = SubscriptionStore.Period.allCases.first(where: {
                  SubscriptionStore.ProductID.id(plan: store.status.plan, period: $0) == owned
              }) else { return }
        period = match
    }

    /// 买的是同一方案的另一种付费周期（月付、年付）。后端没说买的是哪个商品时不算。
    private var isOtherPeriod: Bool {
        guard let owned = store.status.productId, !owned.isEmpty,
              let shown = SubscriptionStore.ProductID.id(plan: current, period: period) else { return false }
        return owned != shown
    }

    private var footer: some View {
        VStack(spacing: 14) {
            Button(action: perform) {
                ZStack {
                    if store.busy { ProgressView().tint(LT.Color.text) }
                    else { ProjectText.mixed(buttonTitle, size: 19, han: .medium, sora: .semibold).contentTransition(.opacity) }
                }
                .foregroundStyle(buttonIsPrimary ? LT.Color.page : (buttonIsDimmed ? LT.Color.secondary : LT.Color.text))
                .frame(maxWidth: .infinity).frame(height: 52)
                // 定稿：「当前方案」是描边空心胶囊，其余是实心。
                .background(buttonIsCurrent ? Color.clear : (buttonIsPrimary ? LT.Color.primaryButton : LT.Color.pressed), in: Capsule(style: .circular))
                .overlay { if buttonIsCurrent { Capsule(style: .circular).strokeBorder(LT.Color.divider, lineWidth: 1.5) } }
                // 滑到另一张卡，按钮的字和底一起淡着换。
                .animation(LT.Motion.quick, value: buttonTitle)
                .contentShape(Capsule(style: .circular))
            }
            .buttonStyle(.plain)
            .disabled(!buttonEnabled)

            Text(footnote)
                .font(LTFont.hanFixed(12))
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
        case .check: return "重新查询当前方案"
        }
    }

    private var buttonIsCurrent: Bool {
        if case .current = action { return !store.busy }
        return false
    }

    private var buttonIsPrimary: Bool {
        if case .purchase(let product) = action { return product != nil && !store.busy }
        return false
    }

    private var buttonEnabled: Bool {
        switch action {
        case .current: return false
        case .downgrade, .purchase, .check: return !store.busy
        }
    }

    /// 价格没取到时按钮照旧是灰的，但点得动：再取一次，取不到就说明原因。
    private var buttonIsDimmed: Bool {
        if case .purchase(nil) = action { return true }
        return !buttonEnabled
    }

    private func perform() {
        switch action {
        case .current: break
        case .downgrade: manageSubscriptions = true
        case .check: Task { await store.checkPlan() }
        case .purchase(let product):
            let plan = current, period = period
            Task {
                if let product { await store.purchase(product) } else { await store.retryProduct(plan: plan, period: period) }
            }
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
    let allowance: PlanTable.Allowance
    var isCurrent = false

    private var image: String {
        switch plan {
        case .free: return "CardFree"
        case .pro: return "CardPro"
        case .max: return "CardMax"
        }
    }

    var body: some View {
        // 只是画面：不写明的话旁白会念出图片的文件名。
        Image(decorative: image)
            .resizable()
            .aspectRatio(410.0 / 617.0, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                VStack(alignment: .trailing, spacing: 0) {
                    // 卡面文字按定稿用 Sora。
                    Text(allowance.text)
                        .font(allowance == .unlimited ? LTFont.hanFixed(22, .bold) : LTFont.soraFixed(22, .semibold))
                        .accessibilityIdentifier("plan.card.\(plan.rawValue)")
                    if allowance != .unlimited { Text("per month").font(LTFont.soraFixed(12)) }
                    if plan != .free {
                        Rectangle().fill(.white.opacity(0.35)).frame(width: 84, height: 1).padding(.vertical, 9)
                        Text("Offline").font(LTFont.soraFixed(22, .semibold))
                        Text("language packs").font(LTFont.soraFixed(12))
                    }
                }
                .foregroundStyle(.white)
                .padding(.top, 22).padding(.trailing, 18)
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 10) {
                    BrandMark(color: .white.opacity(0.9)).frame(width: 26, height: 26)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(plan.rawValue.uppercased()).font(LTFont.soraFixed(16, .semibold)).tracking(4)
                        Text("Membership").font(LTFont.soraFixed(12))
                    }
                    .foregroundStyle(.white)
                }
                .padding(.bottom, 18).padding(.trailing, 18)
            }
            .overlay(alignment: .topLeading) {
                if isCurrent {
                    Text("当前方案")
                        .font(LTFont.hanFixed(12, .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.black.opacity(0.45), in: Capsule(style: .circular))
                        .padding(14)
                }
            }
            // 定稿卡宽约 302、圆角约 20（连续圆角）。
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

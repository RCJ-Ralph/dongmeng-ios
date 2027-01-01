import SwiftUI
import LiveTransCore

/// 设置首页。结构按 Figma 13:204（532 原稿），尺寸见 `SettingsMetrics`（参考 Claude iOS 设置页）。
/// 393 适配稿 466:35768 只把画布改窄、字号和控件没缩，是放大版，不要照抄。侧边菜单底部的账户行进入。
///
/// 只放后端已有接口的行（Ralph 2026-12-16：接口远少于设计稿，先呈现有接口的）：
/// 个人资料（资料、删除账户）、订阅（选择方案 / 购买）、用量（权益与使用记录）、安全（关联设备）、关于、退出登录。
/// 设计稿上的翻译模型、离线语言包、播报声音、通知、存储、隐私等等后端有了再加。
struct SettingsHomeView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var model: AccountCenterModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLogout = false
    /// 退出会丢掉的没同步的文字；有才换成「… 句翻译尚未同步」。
    @State private var unsynced: HistoryStore.Unsynced?
    /// 点了「仍然退出」：等弹窗收完再退。
    @State private var leaving = false
    @State private var showPlans = false
    /// 用量全屏打开（2026-12-16 Ralph：用量几页图表多，弹窗里太挤）。
    @State private var showUsage = false
    @AppStorage(SoloVoice.key) private var speaksSolo = true
    @AppStorage(DuoTalk.leftKey) private var isLeftHanded = false
    @AppStorage(HeadphoneUse.key) private var headphoneUse = HeadphoneUse.onlyMe

    private typealias L = SettingsMetrics

    enum Destination: Hashable { case profile, custom, headphones, security, about }

    var body: some View {
        GeometryReader { proxy in
            let u = proxy.size.width / 393
            NavigationStack {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        accountCard(u)
                            .edgeBlurred()
                            // 关闭键底 → 账户卡顶 26。
                            .padding(.top, 26 * u)
                        SettingsSection(title: "账户") {
                            NavigationLink(value: Destination.profile) {
                                SettingsRow(title: "个人资料", icon: AnyView(FigmaIcon.circleUser()))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settings.profile")
                            SettingsDivider()
                            Button { showPlans = true } label: {
                                SettingsRow(title: "订阅", value: planValue, icon: AnyView(FigmaIcon.creditCard()))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settings.subscription")
                            SettingsDivider()
                            Button { showUsage = true } label: {
                                SettingsRow(title: "用量", value: remainingValue, icon: AnyView(FigmaIcon.chartLine()))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settings.usage")
                        }
                        SettingsSection(title: "翻译") {
                            NavigationLink(value: Destination.custom) {
                                SettingsRow(title: "自定义", value: app.preferences.current.startMode == .faceToFace ? "面对面" : "单向翻译",
                                            valueIcon: AnyView(ModeIcon(isFaceToFace: app.preferences.current.startMode == .faceToFace, color: LT.Color.secondary, lineWidth: 1.6)),
                                            icon: AnyView(FigmaIcon.sliders()))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settings.custom")
                            SettingsDivider()
                            SettingsToggleRow(title: "单向翻译念出译文", icon: AnyView(FigmaIcon.speaker()), isOn: $speaksSolo)
                                .accessibilityIdentifier("settings.soloVoice")
                            SettingsDivider()
                            SettingsToggleRow(title: "短频快用左手", icon: AnyView(FigmaIcon.hand()), isOn: $isLeftHanded)
                                .accessibilityIdentifier("settings.leftHand")
                            SettingsDivider()
                            NavigationLink(value: Destination.headphones) {
                                SettingsRow(title: "面对面戴耳机", value: headphoneUse.title, icon: AnyView(HeadphoneIcon(color: LT.Color.text)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settings.headphones")
                        }
                        SettingsSection(title: "隐私与安全") {
                            NavigationLink(value: Destination.security) {
                                SettingsRow(title: "安全", icon: AnyView(FigmaIcon.shieldCheck()))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settings.security")
                        }
                        SettingsSection(title: "帮助") {
                            NavigationLink(value: Destination.about) {
                                SettingsRow(title: "关于", icon: AnyView(FigmaIcon.info()))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settings.about")
                        }
                        SettingsSection {
                            Button { askToLogout() } label: {
                                SettingsRow(title: "退出登录", icon: AnyView(FigmaIcon.logOut(color: LT.Color.danger)),
                                            titleColor: LT.Color.danger, chevron: false)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settings.logout")
                        }
                        #if PERF_PANEL
                        if PerfPanel.isOffered { PerfSection() }
                        #endif
                        Color.clear.frame(height: 32 * u)
                    }
                    .frame(width: proxy.size.width, alignment: .leading)
                }
                // 标题和关闭键停在顶上，内容从后面滑过去，和二级页一样。
                .edgeHeader(EdgeLine(y: (L.closeTop + L.close) * u, unit: u)) { header(u) }
                .environment(\.settingsUnit, u)
                .background(LT.Color.page)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Destination.self) { destination in
                    switch destination {
                    case .profile: AccountSettingsPage(model: model, onDeleted: { dismiss() })
                    case .custom: CustomPage(store: app.preferences)
                    case .headphones: HeadphonePage(phones: app.translator.headphones)
                    case .security: AccountSecurityPage(model: model)
                    case .about: AppAboutPage()
                    }
                }
            }
        }
        // 整个设置全屏打开，下级页在里面往左推（2026-12-28 Ralph：「每一个下级界面都弄成全屏显示」）。
        .task { await model.refresh() }
        .retriesWhenBack(model.user.isFailed || model.overview.isFailed) { await model.refresh() }
        .onChange(of: speaksSolo) { _, speaks in app.translator.soloVoiceChanged(speaks: speaks) }
        #if DEBUG
        .overlay(alignment: .topLeading) { VoiceProbe(translator: app.translator) }
        #endif
        // 在这里买成了套餐，「订阅」「用量」两行跟着换。
        .onChange(of: app.planChanges) { _, _ in Task { await model.refresh() } }
        .fullScreenCover(isPresented: $showUsage) {
            NavigationStack {
                AccountUsagePage(model: model)
                    .modifier(UsageCloseButton())
            }
            .preferredColorScheme(.dark)
        }
        .fullScreenCover(isPresented: $showPlans) {
            PlansView(store: app.subscriptions, onClose: { showPlans = false }).preferredColorScheme(.dark)
        }
        // 数据跟着弹窗一起给：分成「开没开」和「内容」两个状态时，打开的那一下内容还是空的，盖着一层什么都没有。
        .fullScreenCover(item: $unsynced, onDismiss: { if leaving { logout() } }) { unsynced in
            UnsyncedWarning(unsynced: unsynced) { leave in
                leaving = leave
                showLosing(nil)
            }
            .presentationBackground(.clear)
        }
        .alert("确认退出登录", isPresented: $confirmLogout) {
            Button("退出登录", role: .destructive) { logout() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后会清除这台手机上的记录和录音。已同步的文字记录，重新登录后会回来；录音只存在这台手机里，删除后无法恢复。")
        }
    }

    private func askToLogout() {
        leaving = false
        if let lost = app.history.unsynced(onScreen: app.translator.unsavedCount) { showLosing(lost) } else { confirmLogout = true }
    }

    /// 弹窗自己淡入淡出，不要系统那下从底部滑上来。
    private func showLosing(_ lost: HistoryStore.Unsynced?) {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { unsynced = lost }
    }

    private func logout() {
        dismiss()
        Task { await app.logout() }
    }

    // MARK: 顶部：关闭键 44（圆形，X 18）、居中标题「设置」Bold 17

    private func header(_ u: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Button { dismiss() } label: {
                FigmaIcon.close()
                    .frame(width: 18 * u, height: 18 * u)
                    .frame(width: L.close * u, height: L.close * u)
                    .background(Circle().fill(LT.Color.glassTint))
                    .overlay { Circle().strokeBorder(LT.glassEdge, lineWidth: 0.75) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("settings.close")
            .offset(x: L.margin * u, y: L.closeTop * u)
            Text("设置")
                .font(LTFont.hanFixed(17 * u, .bold))
                .foregroundStyle(LT.Color.title)
                .frame(width: 393 * u, height: L.close * u)
                .offset(y: L.closeTop * u)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(width: 393 * u, height: (L.closeTop + L.close) * u, alignment: .topLeading)
    }

    // MARK: 账户卡 361×72，头像 43（#090909），邮箱 17，副标题 15

    private func accountCard(_ u: CGFloat) -> some View {
        NavigationLink(value: Destination.profile) {
            HStack(spacing: 0) {
                ZStack {
                    Circle().fill(LT.Color.scrim)
                    Text(initials)
                        .font(LTFont.soraFixed(15 * u, .semibold))
                        .foregroundStyle(LT.Color.text)
                }
                .frame(width: 43 * u, height: 43 * u)
                .padding(.leading, 15 * u)
                VStack(alignment: .leading, spacing: 2 * u) {
                    ProjectText.mixed(email, size: L.title * u, latin: true)
                        .foregroundStyle(LT.Color.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    ProjectText.mixed(subtitle, size: 15 * u, latin: true)
                        .foregroundStyle(LT.Color.secondary)
                        .lineLimit(1)
                }
                .padding(.leading, 16 * u)
                Spacer(minLength: 8 * u)
                FigmaIcon.chevronRight()
                    .frame(width: L.chevron * u, height: L.chevron * u)
                    .padding(.trailing, L.chevronRight * u)
            }
            .frame(width: L.cardWidth * u, height: 72 * u)
            .background(RoundedRectangle(cornerRadius: L.radius * u, style: .continuous).fill(LT.Color.card))
            .contentShape(RoundedRectangle(cornerRadius: L.radius * u, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.leading, L.margin * u)
        .accessibilityIdentifier("settings.accountCard")
    }

    // MARK: 数据

    private var username: String {
        model.overview.value?.username ?? model.user.value?.username ?? "—"
    }

    private var email: String {
        if let email = model.user.value?.email, !email.isEmpty { return email }
        return username
    }

    private var subtitle: String {
        if let plan = planValue { return "\(username) 的个人账户 · \(plan)" }
        return "\(username) 的个人账户"
    }

    private var planValue: String? {
        guard let entitlement = model.overview.value?.entitlement,
              entitlement.active || entitlement.expiresAt != nil else { return nil }
        return AccountFormat.kind(entitlement)
    }

    private var remainingValue: String? {
        guard let entitlement = model.overview.value?.entitlement, entitlement.active else { return nil }
        return AccountFormat.remaining(entitlement)
    }

    private var initials: String {
        let words = username.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "_" || $0 == "-" })
        guard let first = words.first?.first else { return "?" }
        if !first.isASCII { return String(first) }
        if words.count > 1, let second = words[1].first { return String([first, second]).uppercased() }
        return String(words[0].prefix(2)).uppercased()
    }
}

/// 全屏用量页栈底的返回键：点了收起全屏、回到设置。
/// iOS 26 以前设置页外壳（settingsBackButton）在弹出的栈底已经放了圆形返回键、点了也是收起，
/// 这里只给 iOS 26 补一个（系统会画成圆钮），免得左上角出现两个。
struct UsageCloseButton: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("返回")
                    .accessibilityIdentifier("usage.close")
                }
            }
        } else {
            content
        }
    }
}

#if DEBUG
/// 界面测试（`-LTVoiceFeed solo|face`）：设置开着时一直当作有译音送来，把放没放、收音停没停写在读屏元素 debug.voice 上。
private struct VoiceProbe: View {
    let translator: TranslationController
    @State private var text = ""

    var body: some View {
        if let kind = UserDefaults.standard.string(forKey: "LTVoiceFeed") {
            Color.clear.frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel("译音记录")
                .accessibilityValue(text)
                .accessibilityIdentifier("debug.voice")
                .task {
                    while !Task.isCancelled {
                        let now = translator.feedVoiceForTest(isFace: kind == "face")
                        text = (now.isPlaying ? "在念" : "没念") + (now.isDeaf ? "，没在听" : "，在听")
                        try? await Task.sleep(for: .seconds(0.25))
                    }
                }
        }
    }
}
#endif

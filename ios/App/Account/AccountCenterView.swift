import SwiftUI
import StoreKit
import LiveTransCore

// 设置首页（SettingsHomeView）的二级页。2026-12-16 从系统列表改成设置首页同款卡片（SettingsKit），
// 只放后端已有接口的内容：账户总览、用量明细、账户资料、删除账户、关联设备。

// MARK: - 用量（累计热力图 + 详细统计入口）

/// 「最近使用」的会话明细 2026-12-16 拿掉了：对话记录在存档里看，这页只讲用了多少（Ralph）。
/// 「当前方案」也拿掉了（Ralph 2026-12-16）：剩余天数在设置首页，这页只放用量。
/// 2026-12-28 Ralph：单位从小时、分钟改成 Credits，下面那张卡从「套餐过了几天」改成真的用了多少。
/// 样式照画布「C · 用量页」：17 号分组标题、26pt 连续圆角卡片，底部「查看详细统计 ›」进统计页。
struct AccountUsagePage: View {
    @ObservedObject var model: AccountCenterModel
    @EnvironmentObject private var app: AppModel
    @Environment(\.creditRate) private var rate
    @State private var showPlans = false
    /// 这次打开以后取过了。账户那一份从菜单打开时一直留着，不能记在它上面，不然统计一整天不更新。
    @State private var hasLoaded = false

    /// 两样一起取：前一个慢或者断了，不耽误后一个。
    private func load(isRefresh: Bool = false) async {
        async let home: Void = model.refresh()
        let isFresh = isRefresh || !hasLoaded
        hasLoaded = true
        async let usage: Void = model.loadUsage(isRefresh: isFresh)
        _ = await (home, usage)
    }

    var body: some View {
        StatsPage(title: "用量") {
            VStack(alignment: .leading, spacing: 0) {
                StatsHeader(title: "使用记录", top: 20)
                StatsCard {
                    // 画布「用量页打开时不再往下跳」：没取到之前先画空的热力图，取不到也占同样高，「查看详细统计」不动。
                    if case .failed(let message) = model.usage {
                        UsageHeatmap(items: nil, now: model.today)
                            .hidden()
                            .accessibilityHidden(true)
                            .overlay(alignment: .topLeading) {
                                Text(message)
                                    .font(LTFont.hanFixed(15))
                                    .foregroundStyle(LT.Color.secondary)
                                    .accessibilityIdentifier("usage.failed")
                            }
                    } else {
                        UsageHeatmap(items: model.usage.value, now: model.today)
                    }
                    StatsGap(height: 14)
                    LT.Color.divider.frame(height: 0.5)
                    NavigationLink {
                        UsageStatsPage(store: model.stats)
                    } label: {
                        DetailsRow()
                    }
                    .buttonStyle(StatsPressStyle())
                    .accessibilityIdentifier("usage.details")
                }
                // 用量还在取的时候先不出这张卡，免得先写到期日、又变成进度条。
                if case .loaded(let overview) = model.overview, let expires = overview.entitlement.expiresAt, model.quota != .loading, model.quota != .idle {
                    StatsHeader(title: "本期用量")
                    StatsCard(top: 20, bottom: 18) {
                        PlanUsageRow(name: planName(overview.entitlement), expires: expires, active: overview.entitlement.active,
                                     usage: overview.entitlement.active ? model.quota.value??.usage(at: rate) : nil) { showPlans = true }
                    }
                }
            }
        }
        .task { await load() }
        .task { await app.refreshPlanTable() }
        .refreshable { await load(isRefresh: true) }
        .retriesWhenBack(model.usage.isFailed || model.overview.isFailed || model.quota.isFailed) { await load() }
        .onReceive(PhoneZone.changes) { _ in model.dayChanged() }
        .fullScreenCover(isPresented: $showPlans) {
            PlansView(store: app.subscriptions, onClose: { showPlans = false }).preferredColorScheme(.dark)
        }
        // 买完回来，本期用量跟着换。
        .onChange(of: app.planChanges) { Task { await model.refresh() } }
    }

    /// 「Pro」「Max」；试用这些照设置里的叫法。
    private func planName(_ entitlement: AccountOverview.Entitlement) -> String {
        let quota: AccountQuota? = model.quota.value ?? nil
        let plan = CloudSubscription.Plan.shown(quota: quota, atLogin: app.subscriptions.status.plan, isTrial: entitlement.kind == "trial")
        if let plan { return plan.displayName }
        if case .unlimited = quota?.usage(at: rate) { return "不限量账户" }
        return AccountFormat.kind(entitlement)
    }
}

/// 方案名 + 「已用 42%」，下面进度条，再下面左边「126 / 300 Credits」、右边哪天到期。80% 起黄、90% 起红，和提示胶囊一样；
/// 90% 起多一颗「看套餐」。没有上限的不画进度条；取不到用量的只写哪天到期；过期了写「已过期」，进度条满格。
/// 进页面时进度条从 0 长到当前值，百分比跟着滚上去（同柱子的曲线）；减少动态效果时直接显示。
private struct PlanUsageRow: View {
    var name: String
    var expires: Date
    var active: Bool
    /// 取不到是 nil。
    var usage: PlanUsage?
    var onPlans: () -> Void
    @Environment(\.settingsUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var percent: Int? {
        if case .limited(_, _, let percent) = usage { return percent }
        return nil
    }

    /// 进度条的长度；不画是 nil。
    private var fraction: Double? {
        active ? percent.map { Double($0) / 100 } : 1
    }

    private var tint: Color? {
        switch usage?.tone {
        case .danger: LT.Color.danger
        case .warning: LT.Color.warning
        default: nil
        }
    }

    private var endText: String {
        let calendar = Calendar.heatmap, day = StatsFormat.md(expires, calendar)
        return active ? day + " 到期" : day + " " + StatsFormat.hm(expires, calendar) + " 已到期"
    }

    private func status(_ percent: Int?) -> String {
        guard active else { return "已过期" }
        guard let usage else { return endText }
        guard let percent else { return "不限量" }
        return usage.isUsedUp ? "已用完" : "已用 \(percent)%"
    }

    private var spoken: String {
        var parts = [name, status(percent)]
        if active, let usage { parts.append(usage.spoken) }
        if !active || usage != nil { parts.append(endText) }
        return parts.joined(separator: "，")
    }

    var body: some View {
        let visible = shown || reduceMotion
        let isCritical = active && usage?.tone == .danger
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(name).font(LTFont.hanFixed(17 * u)).foregroundStyle(LT.Color.text)
                    Spacer(minLength: 8 * u)
                    Text(status(percent.map { visible ? $0 : 0 }))
                        .font(LTFont.hanFixed(17 * u))
                        .foregroundStyle(active ? tint ?? LT.Color.secondary : LT.Color.secondary)
                        .contentTransition(.numericText(value: Double(visible ? percent ?? 0 : 0)))
                }
                .frame(height: 22 * u)
                if let fraction {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(StatsColor.gray)
                            Capsule().fill(active ? tint ?? StatsColor.blue : StatsColor.other)
                                .frame(width: proxy.size.width * (visible ? fraction : 0))
                        }
                    }
                    .frame(height: 8 * u)
                    .padding(.top, 12 * u)
                }
                if !active {
                    endLabel.padding(.top, 10 * u)
                } else if let usage {
                    // 一行放不下时，到期日换到下一行，不截断。
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 0) {
                            usedLabel(usage)
                            Spacer(minLength: 12 * u)
                            endLabel
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            usedLabel(usage)
                            endLabel.frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .padding(.top, 10 * u)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityIdentifier("usage.plan")
            if isCritical {
                Button(action: onPlans) {
                    Text("看套餐")
                        .font(LTFont.hanFixed(15 * u, .bold))
                        .foregroundStyle(LT.Color.onLight)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44 * u)
                        .background(Capsule().fill(LT.Color.primaryButton))
                        .contentShape(Capsule())
                }
                .buttonStyle(StatsPressStyle())
                .padding(.top, 14 * u)
                .accessibilityIdentifier("usage.plans")
            }
        }
        .onAppear {
            guard !shown, !reduceMotion else { return }
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.6).delay(0.15)) { shown = true }
        }
    }

    private func usedLabel(_ usage: PlanUsage) -> some View {
        Text(usage.text)
            .font(LTFont.hanFixed(15 * u))
            .foregroundStyle(LT.Color.icon)
            .lineLimit(1)
            .fixedSize()
            .frame(height: 22 * u)
    }

    private var endLabel: some View {
        Text(endText)
            .font(LTFont.hanFixed(15 * u))
            .foregroundStyle(LT.Color.secondary)
            .lineLimit(1)
            .fixedSize()
            .frame(height: 22 * u)
    }
}

/// 「查看详细统计 ›」，行高 52。
private struct DetailsRow: View {
    @Environment(\.settingsUnit) private var u

    var body: some View {
        HStack {
            Text("查看详细统计")
                .font(LTFont.hanFixed(17 * u))
                .foregroundStyle(LT.Color.text)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 14 * u, weight: .semibold))
                .foregroundStyle(StatsColor.chevron)
                .accessibilityHidden(true)
        }
        .frame(height: 52 * u)
        .contentShape(Rectangle())
    }
}

// MARK: - 个人资料（资料只读 + 删除账户）

struct AccountSettingsPage: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var model: AccountCenterModel
    var onDeleted: () -> Void
    @State private var confirming = false
    @State private var typed = ""
    @State private var error: String?
    /// 删了账户，Apple 那边的订阅还在扣钱：先说清楚，再给一条路去取消。
    @State private var caution = DeletionCaution.none
    @State private var isManaging = false

    private var footer: String {
        let lost = "删除后会退出登录，账户数据也会删除，无法恢复。"
        switch caution {
        case .none: return lost
        case .renews: return "删除账户不会取消 Apple 订阅，Apple 会继续扣款，请先取消订阅。" + lost
        case .maybe: return "删除账户不会取消 Apple 订阅。如果你订阅过，请先取消，否则 Apple 会继续扣款。" + lost
        }
    }

    private var question: String {
        let ask = "此操作不可恢复。请输入用户名“\(model.confirmationUsername ?? "")”以确认。"
        switch caution {
        case .none: return ask
        case .renews: return "Apple 订阅不会跟着取消，会继续扣款。" + ask
        case .maybe: return "如果你有 Apple 订阅，它不会跟着取消。" + ask
        }
    }

    private func checkSubscription() async {
        guard !app.usesPreviewData else { return }
        caution = await app.subscriptions.deletionCaution()
    }

    var body: some View {
        SettingsPage(title: "个人资料") {
            SettingsSection(title: "账户资料") {
                switch model.identity {
                case .loaded(let identity):
                    SettingsRow(title: "用户名", value: identity.username.isEmpty ? "未设置" : identity.username, chevron: false)
                    SettingsDivider(leading: SettingsMetrics.iconX)
                    SettingsRow(title: "邮箱", value: identity.email.isEmpty ? "未设置" : identity.email, chevron: false)
                    SettingsDivider(leading: SettingsMetrics.iconX)
                    SettingsRow(title: "手机号", value: identity.maskedPhone ?? "未绑定", chevron: false)
                case .failed(let message):
                    SettingsNote(text: message)
                case .idle, .loading:
                    SettingsNote(text: nil)
                }
            }
            // 管理员看不到删除。
            if model.user.value?.isAdmin != true {
                SettingsSection(footer: error ?? footer) {
                    if let reason = model.deletionBlockedReason {
                        SettingsNote(text: reason)
                    } else {
                        if caution != .none {
                            Button { isManaging = true } label: { SettingsRow(title: "管理 Apple 订阅", chevron: false) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("account.subscription")
                            SettingsDivider(leading: SettingsMetrics.iconX)
                        }
                        Button {
                            typed = ""
                            confirming = true
                        } label: {
                            SettingsRow(title: model.isDeleting ? "正在删除…" : "删除账户", titleColor: LT.Color.danger, chevron: false)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.confirmationUsername == nil || model.isDeleting)
                        .accessibilityIdentifier("account.delete")
                    }
                }
            }
        }
        .task { await model.loadIdentity() }
        .retriesWhenBack(model.identity.isFailed) { await model.loadIdentity() }
        .task { await checkSubscription() }
        .manageSubscriptionsSheet(isPresented: $isManaging)
        // 在那边取消了，回来就不再提。
        .onChange(of: isManaging) { _, isShown in
            if !isShown { Task { await checkSubscription() } }
        }
        .alert("确认删除账户", isPresented: $confirming) {
            TextField("用户名", text: $typed)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(model.isDeleting ? "正在删除…" : "永久删除", role: .destructive) { Task { await submit() } }
                .disabled(typed != model.confirmationUsername)
            Button("取消", role: .cancel) {}
        } message: {
            Text(question)
        }
    }

    private func submit() async {
        // 逐字符一致才提交（安卓端同样不做大小写、空格折叠）。
        guard typed == model.confirmationUsername else { return }
        error = nil
        if let failure = await model.deleteAccount(confirming: typed) {
            error = failure
            return
        }
        onDeleted()
        await app.didDeleteAccount()
    }
}

// MARK: - 安全（Figma 21:685）。目前只放「登录」一组；应用锁接下来做，短信验证要等开通短信服务。退出登录只放设置首页底部一处。

struct AccountSecurityPage: View {
    @ObservedObject var model: AccountCenterModel

    private var count: String? {
        model.devices.value.map { "\($0.count) 台" }
    }

    var body: some View {
        SettingsPage(title: "安全") {
            SettingsSection(title: "登录", footer: "查看登录过这个账户的手机和电脑，可以移除不认识的设备") {
                NavigationLink {
                    AccountDevicesPage(model: model)
                } label: {
                    SettingsRow(title: "登录设备", value: count, icon: AnyView(FigmaIcon.monitorSmartphone()))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("security.devices")
            }
        }
        .task { await model.loadDevices() }
        .refreshable { await model.loadDevices() }
        .retriesWhenBack(model.devices.isFailed) { await model.loadDevices() }
    }
}

// MARK: - 登录设备（Figma 21:853，确认弹卡 21:958）。城市不显示：后端不按 IP 查位置。

struct AccountDevicesPage: View {
    @ObservedObject var model: AccountCenterModel
    @State private var pendingDevice: CloudDevice?
    @State private var confirmOthers = false
    @State private var failure: String?
    @State private var working = false

    var body: some View {
        SettingsPage(title: "登录设备", tuck: 9.4) {
            switch model.devices {
            case .loaded(let devices) where devices.isEmpty:
                SettingsSection { SettingsNote(text: "还没有设备记录。登录后，设备会出现在这里。") }
            case .loaded(let devices):
                let sorted = sort(devices)
                let others = sorted.contains { $0.installId != model.installId }
                SettingsSection(footer: model.devicesOutdated ? "没能更新，这是上次的列表，下拉可重试" : "移除后，该设备需要重新登录") {
                    ForEach(Array(sorted.enumerated()), id: \.element.id) { index, device in
                        if index > 0 { SettingsDivider(leading: DeviceRow.dividerX) }
                        DeviceRow(device: device, isCurrent: device.installId == model.installId, now: model.today,
                                  working: working) { pendingDevice = device }
                            // 挂在这台设备的行上，iOS 26 的气泡才指着它。
                            .confirmationDialog("退出\u{201C}\(DeviceRow.title(for: device))\u{201D}？",
                                                isPresented: Binding(get: { pendingDevice?.id == device.id }, set: { if !$0 { pendingDevice = nil } }),
                                                titleVisibility: .visible) {
                                Button("退出", role: .destructive) { run { await model.signOutDevice(device) } }
                                Button("取消", role: .cancel) {}
                            } message: {
                                Text("该设备会退出登录，需要重新登录后才能继续使用")
                            }
                    }
                }
                if others {
                    SettingsSection {
                        Button { confirmOthers = true } label: {
                            SettingsRow(title: "退出所有其他设备", icon: AnyView(FigmaIcon.logOut(color: LT.Color.danger)),
                                        titleColor: LT.Color.danger, chevron: false)
                        }
                        .buttonStyle(.plain)
                        .disabled(working)
                        .accessibilityIdentifier("devices.signOutOthers")
                        .confirmationDialog("退出所有其他设备？", isPresented: $confirmOthers, titleVisibility: .visible) {
                            Button("全部退出", role: .destructive) { run { await model.signOutOtherDevices() } }
                            Button("取消", role: .cancel) {}
                        } message: {
                            Text("除这台设备外，其他设备都会退出登录，需要重新登录后才能继续使用")
                        }
                    }
                }
            case .failed(let message):
                SettingsSection { SettingsNote(text: "\(message)\n下拉可重试。") }
            case .idle, .loading:
                SettingsSection { SettingsNote(text: nil) }
            }
        }
        .task { await model.loadDevices() }
        .refreshable { await model.loadDevices() }
        .retriesWhenBack(model.devices.isFailed || model.devicesOutdated) { await model.loadDevices() }
        .alert("没能退出", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    /// 本机排第一，其他按最近活跃。
    private func sort(_ devices: [CloudDevice]) -> [CloudDevice] {
        devices.sorted { a, b in
            let aCurrent = a.installId == model.installId, bCurrent = b.installId == model.installId
            if aCurrent != bCurrent { return aCurrent }
            return a.lastSeenAt > b.lastSeenAt
        }
    }

    private func run(_ work: @escaping () async -> String?) {
        working = true
        Task {
            let message = await work()
            working = false
            if let message { failure = message }
        }
    }
}

/// 设备行：设备图 32、名字 + 说明、行尾本机打勾 / 其他设备退出键。532 原稿行高 92、图 44，×393/532。
private struct DeviceRow: View {
    var device: CloudDevice
    var isCurrent: Bool
    var now: Date
    var working: Bool
    var signOut: () -> Void
    @Environment(\.settingsUnit) private var u

    static let image: CGFloat = 32
    static let gap: CGFloat = 16
    static let dividerX: CGFloat = SettingsMetrics.iconX + image + gap

    var body: some View {
        HStack(spacing: Self.gap * u) {
            DeviceImage(platform: device.platform, model: device.model)
                .overlay(alignment: .bottomTrailing) {
                    if let virtual = device.virtual { VirtualBadge(kind: virtual).offset(x: 4 * u, y: 4 * u) }
                }
                .frame(width: Self.image * u, height: Self.image * u)
            VStack(alignment: .leading, spacing: 2 * u) {
                Text(Self.title(for: device))
                    .font(LTFont.hanFixed(SettingsMetrics.title * u))
                    .foregroundStyle(LT.Color.text)
                    .lineLimit(1)
                // 两段之间用细竖线（和存档记录条「25 分钟 | CHN」一样），不用点（2026-12-16 Ralph：点很丑）。
                HStack(spacing: 8 * u) {
                    ForEach(Array(detail.enumerated()), id: \.offset) { index, part in
                        if index > 0 {
                            Rectangle().fill(LT.Color.disabled).frame(width: 1.5, height: 12 * u)
                        }
                        Text(part).lineLimit(1)
                    }
                }
                .font(LTFont.hanFixed(SettingsMetrics.detail * u))
                .foregroundStyle(LT.Color.secondary)
                .accessibilityElement(children: .ignore)
                // 角标对读屏隐藏，品牌在这里念出来。
                .accessibilityLabel(([Self.virtualName(device.virtual)].compactMap { $0 } + detail).joined(separator: "，"))
                .accessibilityIdentifier("device.detail")
            }
            Spacer(minLength: 0)
            if isCurrent {
                FigmaIcon.circleCheck()
                    .frame(width: 20 * u, height: 20 * u)
                    .accessibilityLabel("本机")
            } else {
                Button(action: signOut) {
                    FigmaIcon.logOut(color: LT.Color.danger)
                        .frame(width: 20 * u, height: 20 * u)
                        .frame(width: 44 * u, height: 44 * u)
                        .contentShape(Rectangle())
                }
                .buttonStyle(StatsPressStyle())
                .disabled(working)
                .padding(.trailing, -12 * u)
                .accessibilityLabel("退出\(Self.title(for: device))")
                .accessibilityIdentifier("devices.signOut")
            }
        }
        .padding(.leading, SettingsMetrics.iconX * u)
        .padding(.trailing, (SettingsMetrics.chevronRight + 2) * u)
        .frame(height: 68 * u)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account.device")
    }

    /// 后端没有用户给设备起的名字（iOS 读不到），用型号；旧版 App 没报型号时按平台给个通称。
    static func title(for device: CloudDevice) -> String {
        if let model = device.model, !model.isEmpty { return model }
        switch device.platform {
        case "ios": return "iPhone"
        case "ipados": return "iPad"
        case "android": return "Android 手机"
        case "windows": return "Windows 电脑"
        case "macos": return "Mac"
        case "linux": return "Linux 电脑"
        case "chromeos": return "Chromebook"
        case "web": return "网页版"
        default: return "未识别的设备"
        }
    }

    /// 说明行最多两段（2026-12-16 Ralph：「UTM 虚拟机 · Linux · 4 周前」三段太丑）：
    /// 本机写「本机 · 系统」，其他写「系统 · 多久前」。虚拟机 / 模拟器并进系统名（「Linux 虚拟机」），
    /// 具体是哪家的虚拟机看设备图右下角的品牌角标。
    private var detail: [String] {
        var system = Self.system(device.platform)
        if let kind = Self.virtualKind(device.virtual) {
            system = (system ?? "") + (system == nil ? kind : " \(kind)")
        }
        if system == nil, device.model == nil { system = "设备标识 \(device.installId.prefix(8))" }
        let tail = isCurrent ? nil : AccountFormat.ago(device.lastSeenAt, now: now)
        let parts = isCurrent ? ["本机", system] : [system, tail]
        return parts.compactMap { $0 }
    }

    /// 并进系统名的那一截：模拟器还是虚拟机。
    private static func virtualKind(_ virtual: String?) -> String? {
        switch virtual {
        case nil: return nil
        case "simulator", "emulator": return "模拟器"
        default: return "虚拟机"
        }
    }

    private static func system(_ platform: String?) -> String? {
        switch platform {
        case "ios": return "iOS"
        case "ipados": return "iPadOS"
        case "android": return "Android"
        case "windows": return "Windows"
        case "macos": return "macOS"
        case "linux": return "Linux"
        case "chromeos": return "ChromeOS"
        case "web": return "网页"
        default: return nil
        }
    }

    /// 模拟器 / 虚拟机的全称（带品牌），读屏时念在说明行前面。
    static func virtualName(_ virtual: String?) -> String? {
        switch virtual {
        case nil: return nil
        case "simulator": return "模拟器"
        case "emulator": return "安卓模拟器"
        case "vmware": return "VMware 虚拟机"
        case "virtualbox": return "VirtualBox 虚拟机"
        case "parallels": return "Parallels 虚拟机"
        case "hyperv": return "Hyper-V 虚拟机"
        case "qemu": return "QEMU 虚拟机"
        case "utm": return "UTM 虚拟机"
        default: return "虚拟机"
        }
    }
}

/// 设备图右下角的小角标：模拟器 / 虚拟机。认得出的虚拟机用品牌标（Assets.xcassets/Brands，来源见 DECISIONS），
/// Hyper-V 用 Windows 图、安卓模拟器用 Android 图，其余（Xcode 模拟器、Parallels 等）用 Lucide `box`。
private struct VirtualBadge: View {
    var kind: String
    @Environment(\.settingsUnit) private var u

    var body: some View {
        Group {
            if kind == "vmware" {
                // VMware 官方标是「vmware」字标，缩到 18pt 认不出来（2026-12-16 CI 截图）：
                // 改成品牌灰 #607078 圆底上的白色「vm」。
                Text("vm")
                    .font(LTFont.soraFixed(8 * u, .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18 * u, height: 18 * u)
                    .background(Circle().fill(Color(hex: 0x607078)))
            } else {
                mark
                    .padding(3 * u)
                    .frame(width: 18 * u, height: 18 * u)
                    .background(Circle().fill(LT.Color.card))
            }
        }
        .overlay(Circle().strokeBorder(LT.Color.divider, lineWidth: 1))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var mark: some View {
        switch kind {
        case "virtualbox": DeviceBrandMark(name: "BrandVirtualBox")
        case "qemu": DeviceBrandMark(name: "BrandQEMU")
        case "utm": DeviceBrandMark(name: "BrandUTM")
        case "hyperv": Image("DeviceWindows").resizable().interpolation(.high).scaledToFit()
        case "emulator": Image("DeviceAndroid").resizable().interpolation(.high).scaledToFit()
        default: FigmaIcon.box(color: LT.Color.text)
        }
    }
}

/// 品牌标：Brands 里的是品牌原色（Chrome 四色、UTM 蓝底白环，其余是各家官方单色）。
private struct DeviceBrandMark: View {
    var name: String

    var body: some View {
        Image(decorative: name).renderingMode(.original).resizable().scaledToFit()
    }
}

/// Figma 的设备图（品牌 / 设备组件导出的 96px 图）；Mac、Linux、ChromeOS 用单色品牌标，网页和认不出的设备画线框图标。
private struct DeviceImage: View {
    var platform: String?
    var model: String?

    private var asset: String? {
        switch platform {
        case "ios": return "DeviceIPhone"
        case "ipados": return "DeviceIPad"
        case "android": return "DeviceAndroid"
        case "windows": return "DeviceWindows"
        default:
            if model?.hasPrefix("iPhone") == true { return "DeviceIPhone" }
            if model?.hasPrefix("iPad") == true { return "DeviceIPad" }
            return nil
        }
    }

    var body: some View {
        if let asset {
            Image(decorative: asset).resizable().interpolation(.high).scaledToFit()
        } else if platform == "macos" {
            // 系统的 Apple 标，染成标题白。登录键那张 AppleLogoBlack.pdf 自带白底，染色后整块变白（2026-12-16 CI 截图）。
            Image(systemName: "applelogo").resizable().scaledToFit()
                .foregroundStyle(LT.Color.text)
                .accessibilityHidden(true)
                .padding(5)
        } else if platform == "linux" {
            DeviceBrandMark(name: "BrandLinux").padding(3)
        } else if platform == "chromeos" {
            // ChromeOS 没有可用的官方单独标志，用 Chrome 标代替。
            DeviceBrandMark(name: "BrandChrome").padding(3)
        } else {
            GeometryReader { proxy in
                FigmaIcon.monitorSmartphone(color: LT.Color.secondary)
                    .padding(proxy.size.width * 0.12)
            }
        }
    }
}

// MARK: - 关于

struct AppAboutPage: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short)（\(build)）"
    }

    var body: some View {
        // 隐私政策、用户协议网址上架前必须有，待确认。
        SettingsPage(title: "关于") {
            SettingsSection(footer: "更新通过 App Store 进行。") {
                SettingsRow(title: "LiveTrans", value: "版本 \(version)", chevron: false)
                    .accessibilityIdentifier("about.version")
            }
        }
    }
}

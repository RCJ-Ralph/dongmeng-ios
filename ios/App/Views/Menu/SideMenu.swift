import SwiftUI
import LiveTransCore

/// 侧边菜单 80:6848「按项目分组的最近对话」。主屏整块右移露出左边的菜单（参照 Claude iOS）。
///
/// 设计稿是 532 画板，这里的数都已经 ×393/532 换成 393 的 pt，调用方只再乘「屏幕宽 / 393」。
/// 「项目」进项目列表；有记录的项目各成一组（彩色圆点 + 项目名，点标题进项目页），不在项目里的列在「最近使用」。
/// 和设计稿不同的地方：分组标题右边的「更多」和每行右侧的「更多」热区先不做（项目页里有同样的操作）。
enum SideMenuLayout {
    /// 菜单宽 420 → 主屏右移这么多。
    static let panelWidth: CGFloat = 310.26
    /// 右移后的主屏圆角 64、描边 1（#363635），上面压 55% 黑。
    static let cardRadius: CGFloat = 47.28
    static let cardStroke: CGFloat = 0.74
    static let dimOpacity: Double = 0.55

    static let left: CGFloat = 25.86
    static let titleTop: CGFloat = 70.92
    static let titleSize: CGFloat = 25.12
    /// 导航行：图标 26→19.21，文字左缘 82→60.57，行距 60→44.32，第一行图标中心 y 180→132.97。
    static let navIcon: CGFloat = 19.21
    static let navTextX: CGFloat = 60.57
    static let rowPitch: CGFloat = 44.32
    static let firstNavCenter: CGFloat = 132.97
    static let rowText: CGFloat = 15.51
    static let tracking: CGFloat = -0.148
    /// 最后一个导航行中心到分组标题中心 72→53.19；分组标题中心到第一条 56→41.37。
    static let headerGap: CGFloat = 53.19
    static let firstItemGap: CGFloat = 41.37
    static let headerSize: CGFloat = 11.82
    /// 账户区按底部量：分隔线离底 113→83.48，账户行中心离底 75→55.4。
    static let dividerFromBottom: CGFloat = 83.48
    static let accountFromBottom: CGFloat = 55.4
    static let dividerWidth: CGFloat = 258.55
    static let avatar: CGFloat = 29.55
    static let avatarX: CGFloat = 19.95
    static let avatarText: CGFloat = 14.04
    static let nameX: CGFloat = 59.1
    static let planGap: CGFloat = 4.43
    static let chevron: CGFloat = 17.73
    static let chevronX: CGFloat = 266.68
}

struct SideMenuPanel: View {
    @ObservedObject var history: HistoryStore
    @ObservedObject var account: AccountCenterModel
    var unit: CGFloat
    var onNewTranslation: () -> Void
    var onSearch: () -> Void
    var onArchive: () -> Void
    var onProjects: () -> Void
    var onOpenProject: (String) -> Void
    var onOpenSession: (String) -> Void
    var onAccount: () -> Void

    private typealias L = SideMenuLayout

    private struct NavItem {
        let title: String
        let icon: AnyView
        let id: String
        let action: () -> Void
    }

    private struct MenuGroup: Identifiable {
        let id: String
        let title: String
        let dot: Color?
        let sessions: [HistorySessionRecord]
    }

    /// 有记录的项目各一组（每组最多 5 条），再加「最近使用」（不在项目里的，最多 30 条）。
    private var groups: [MenuGroup] {
        let library = history.library
        let visible = library.visibleSessions()
        var result: [MenuGroup] = library.projects.compactMap { project in
            let sessions = visible.filter { $0.projectId == project.id }
            return sessions.isEmpty ? nil : MenuGroup(id: project.id, title: project.name, dot: project.tint, sessions: Array(sessions.prefix(5)))
        }
        let known = Set(library.projects.map(\.id))
        let recents = visible.filter { $0.projectId.map { !known.contains($0) } ?? true }
        if !recents.isEmpty {
            result.append(MenuGroup(id: "recent", title: "最近使用", dot: nil, sessions: Array(recents.prefix(30))))
        }
        return result
    }

    var body: some View {
        GeometryReader { proxy in
            let u = unit
            let h = proxy.size.height
            ZStack(alignment: .topLeading) {
                LT.Color.page
                ScrollView(.vertical, showsIndicators: false) {
                    content(u)
                        .padding(.bottom, (L.dividerFromBottom + 12) * u)
                }
                .frame(height: h - L.dividerFromBottom * u)
                .clipped()
                LT.Color.divider
                    .frame(width: L.dividerWidth * u, height: max(1, 0.74 * u))
                    .offset(x: L.left * u, y: h - L.dividerFromBottom * u)
                accountRow(u)
                    .frame(width: L.panelWidth * u, height: 44.32 * u)
                    .offset(y: h - L.accountFromBottom * u - 22.16 * u)
            }
            .frame(width: L.panelWidth * u, height: h, alignment: .topLeading)
        }
        // 先声明成容器，不然 menu.panel 会盖掉滚动区外子元素自己的标识（menu.account 曾因此找不到）。
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("menu.panel")
    }

    @ViewBuilder private func content(_ u: CGFloat) -> some View {
        let navItems = [
            NavItem(title: "新建翻译", icon: AnyView(FigmaIcon.plus()), id: "menu.new", action: onNewTranslation),
            NavItem(title: "搜索", icon: AnyView(FigmaIcon.search()), id: "menu.search", action: onSearch),
            NavItem(title: "翻译存档", icon: AnyView(FigmaIcon.archive()), id: "menu.archive", action: onArchive),
            NavItem(title: "项目", icon: AnyView(FigmaIcon.folder()), id: "menu.projects", action: onProjects),
        ]
        VStack(alignment: .leading, spacing: 0) {
            Text("实时翻译")
                .font(LTFont.hanFixed(L.titleSize * u, .bold))
                .foregroundStyle(LT.Color.title)
                .frame(height: L.titleSize * 1.2 * u, alignment: .leading)
                .padding(.top, L.titleTop * u)
                .padding(.leading, L.left * u)
                .accessibilityAddTraits(.isHeader)
            // 标题框底 70.92+30.14=101.06 到第一行中心 132.97：行框高 44.32，所以行框顶 110.81。
            Color.clear.frame(height: (L.firstNavCenter - L.rowPitch / 2 - L.titleTop - L.titleSize * 1.2) * u)
            ForEach(navItems, id: \.id) { item in
                Button(action: item.action) {
                    HStack(spacing: 0) {
                        item.icon.frame(width: L.navIcon * u, height: L.navIcon * u)
                            .padding(.leading, L.left * u)
                        Text(item.title)
                            .font(LTFont.hanFixed(L.rowText * u, .medium))
                            .tracking(L.tracking * u)
                            .foregroundStyle(LT.Color.text)
                            .padding(.leading, (L.navTextX - L.left - L.navIcon) * u)
                        Spacer(minLength: 0)
                    }
                    .frame(height: L.rowPitch * u)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(item.id)
            }
            ForEach(groups) { group in
                // 最后一行中心 → 分组标题中心 53.19；行框半高 22.16，标题框高 11.82×1.5=17.73。
                Color.clear.frame(height: (L.headerGap - L.rowPitch / 2 - L.headerSize * 0.75) * u)
                groupHeader(group, u)
                Color.clear.frame(height: (L.firstItemGap - L.headerSize * 0.75 - L.rowPitch / 2) * u)
                ForEach(group.sessions) { session in
                    let title = HistoryFormat.listTitle(session)
                    let when = ArchiveData.recentTime(session.createdAt, now: history.now)
                    Button { onOpenSession(session.id) } label: { recentRow(session.kind, title: title, when: when, u) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(title)
                        .accessibilityValue([HistoryFormat.mode(session.kind), when].compactMap { $0 }.joined(separator: "，"))
                        .accessibilityIdentifier("menu.recent")
                }
            }
        }
        .frame(width: L.panelWidth * u, alignment: .leading)
    }

    /// 一条记录（画板 MenuKindPair）：模式图标占导航图标那一列，字和「新建翻译」对齐，时间靠右。
    /// 不知道模式的旧记录不放图标，字还是对齐这一列。
    private func recentRow(_ kind: HistorySessionRecord.Kind, title: String, when: String, _ u: CGFloat) -> some View {
        HStack(spacing: 0) {
            Group {
                if kind == .synced { Color.clear } else { ModeIcon(isFaceToFace: kind == .faceToFace) }
            }
            .frame(width: L.navIcon * u, height: L.navIcon * u)
            .padding(.trailing, (L.navTextX - L.left - L.navIcon) * u)
            Text(title)
                .font(LTFont.hanFixed(L.rowText * u))
                .tracking(-0.074 * u)
                .foregroundStyle(LT.Color.text)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 12 * u)
            ProjectText.mixed(when, size: L.headerSize * u)
                .foregroundStyle(LT.Color.chevron)
                .lineLimit(1)
                .layoutPriority(1)
        }
        .frame(width: L.dividerWidth * u, height: L.rowPitch * u, alignment: .leading)
        .padding(.leading, L.left * u)
        .contentShape(Rectangle())
    }

    /// 分组标题：项目的是彩色圆点 + 项目名（点开项目页），「最近使用」只有字。
    @ViewBuilder private func groupHeader(_ group: MenuGroup, _ u: CGFloat) -> some View {
        let label = HStack(spacing: 6.65 * u) {
            if let dot = group.dot {
                Circle().fill(dot).frame(width: 6.65 * u, height: 6.65 * u)
            }
            Text(group.title)
                .font(LTFont.hanFixed(L.headerSize * u))
                .foregroundStyle(LT.Color.chevron)
                .lineLimit(1)
        }
        .frame(height: L.headerSize * 1.5 * u, alignment: .leading)
        .padding(.leading, L.left * u)
        if group.dot != nil {
            Button { onOpenProject(group.id) } label: {
                label.frame(width: L.dividerWidth * u + L.left * u, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("项目：\(group.title)")
            .accessibilityHint("打开项目页")
            .accessibilityIdentifier("menu.projectHeader")
        } else {
            label.accessibilityAddTraits(.isHeader)
        }
    }

    private func accountRow(_ u: CGFloat) -> some View {
        Button(action: onAccount) {
            HStack(spacing: 0) {
                ZStack {
                    Circle().fill(LT.Color.card)
                    Circle().strokeBorder(LT.Color.hairline, lineWidth: max(0.5, 0.74 * u))
                    Text(initials)
                        .font(LTFont.soraFixed(L.avatarText * u, .semibold))
                        .foregroundStyle(LT.Color.text)
                }
                .frame(width: L.avatar * u, height: L.avatar * u)
                .padding(.leading, L.avatarX * u)
                Text(name)
                    .font(LTFont.hanFixed(L.rowText * u, .medium))
                    .tracking(L.tracking * u)
                    .foregroundStyle(LT.Color.text)
                    .lineLimit(1)
                    .padding(.leading, (L.nameX - L.avatarX - L.avatar) * u)
                if let plan {
                    Text("· \(plan)")
                        .font(LTFont.hanFixed(L.headerSize * u))
                        .foregroundStyle(LT.Color.chevron)
                        .lineLimit(1)
                        .padding(.leading, L.planGap * u)
                }
                Spacer(minLength: 8 * u)
                FigmaIcon.chevronRight(color: LT.Color.icon)
                    .frame(width: L.chevron * u, height: L.chevron * u)
                    .padding(.trailing, (L.panelWidth - L.chevronX - L.chevron) * u)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("menu.account")
        .accessibilityLabel("设置，\(name)")
    }

    private var name: String {
        account.overview.value?.username ?? account.user.value?.username ?? "我的"
    }

    /// 权益类型：试用 / 订阅 / 权益。没加载到不显示。
    private var plan: String? {
        guard let entitlement = account.overview.value?.entitlement,
              entitlement.active || entitlement.expiresAt != nil else { return nil }
        return AccountFormat.kind(entitlement)
    }

    /// 头像里的字：拉丁名取前两个字母大写（Jason → JA 不好看，取首字母 + 第二个词首字母，没有第二个词取前两个），中文取第一个字。
    private var initials: String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "_" || $0 == "-" })
        guard let first = words.first?.first else { return "?" }
        if !first.isASCII { return String(first) }
        if words.count > 1, let second = words[1].first { return String([first, second]).uppercased() }
        return String(words[0].prefix(2)).uppercased()
    }
}

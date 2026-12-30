import SwiftUI
import LiveTransCore

// 项目（Figma「项目」section 44:14714）：
// - 项目列表 21:14478、项目页 21:14655、更多操作 21:14741、删除确认 21:14871：侧边菜单「项目」打开的弹层里；
// - 新建项目 21:14534（名称、颜色、默认语言）；
// - 移到项目 21:8862：记录详情「…」里。
// 全部按 532 原稿 × 屏宽 / 532（archiveUnit），和同一个导航栈里的记录详情一套尺寸。
// 和设计稿不同的地方：
// - 顶部圆键按 2026-12-16 Ralph 定的 44pt、边距 16pt（原稿 52 ≈ 38pt），中心仍在面板顶下 51；
// - 卡片圆角统一成用量页的（393 屏 26pt，原稿 34 ≈ 25pt）；
// - 没有「术语表」（翻译服务还不支持按项目固定译法，放了点不动），项目设置卡只有「默认语言」一行。

extension HistoryProject {
    var tint: Color { ProjectColor(stored: color)?.color ?? Color(hex: UInt32(truncatingIfNeeded: color)) }

    /// 「中文 ↔ 英语」；没设时「未设置」。
    var languageSummary: String {
        guard let sourceLanguage, let targetLanguage else { return "未设置" }
        return "\(HistoryFormat.language(sourceLanguage)) ↔ \(HistoryFormat.language(targetLanguage))"
    }
}

extension ProjectColor {
    /// 系统自带的颜色，深色下的那一版。
    var color: Color {
        let system: UIColor = switch self {
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .mint: .systemMint
        case .teal: .systemTeal
        case .cyan: .systemCyan
        case .blue: .systemBlue
        case .indigo: .systemIndigo
        case .purple: .systemPurple
        case .pink: .systemPink
        case .brown: .systemBrown
        }
        return Color(uiColor: system)
    }
}

enum ProjectFormat {
    /// 「今天 09:05 · 45 分钟」「昨天 …」「9月28日 · 32 分钟」（项目页记录行 21:13778）。
    static func recordDetail(_ entry: ArchiveEntry, now: Date) -> String {
        let calendar = ArchiveData.calendar
        let minutes = "\(entry.minutes) 分钟"
        if calendar.isDate(entry.start, inSameDayAs: now) { return "今天 \(ArchiveData.time(entry.start)) · \(minutes)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(entry.start, inSameDayAs: yesterday) {
            return "昨天 \(ArchiveData.time(entry.start)) · \(minutes)"
        }
        return "\(ArchiveData.monthDay(entry.start)) · \(minutes)"
    }
}

/// 彩色文件夹图标（Lucide folder，24 画板）。原稿每个尺寸的实例都是线宽 2：
/// `designSize` 填原稿里的尺寸（项目列表 22、项目页标题 24），线宽按它换算，不会跟着放大缩小变粗变细。
struct ProjectFolderIcon: View {
    var color: Color
    var size: CGFloat
    var designSize: CGFloat = 24

    var body: some View {
        FigmaIcon.Stroke(draws: [
            "M20 20C20.5304 20 21.0391 19.7893 21.4142 19.4142C21.7893 19.0391 22 18.5304 22 18V8C22 7.46957 21.7893 6.96086 21.4142 6.58579C21.0391 6.21071 20.5304 6 20 6H12.1C11.7655 6.00328 11.4355 5.92261 11.1403 5.76538C10.8451 5.60815 10.594 5.37938 10.41 5.1L9.6 3.9C9.41789 3.62347 9.17007 3.39648 8.87877 3.2394C8.58747 3.08231 8.26132 3.00005 7.93 3H4C3.46957 3 2.96086 3.21071 2.58579 3.58579C2.21071 3.96086 2 4.46957 2 5V18C2 18.5304 2.21071 19.0391 2.58579 19.4142C2.96086 19.7893 3.46957 20 4 20H20Z",
        ], viewBox: CGSize(width: 24, height: 24), stroke: 2 * 24 / designSize, color: color)
        .frame(width: size, height: size)
    }
}

/// 移到项目弹卡（21:9063）的图标：从 Figma 导出（2026-12-16），30 的画板、线宽 2。
/// 文件夹不用 ProjectFolderIcon（24 画板线宽 2，画到 30 会粗到 2.5）。
enum ProjectSheetIcon {
    private static let box30 = CGSize(width: 30, height: 30)
    private static let box24 = CGSize(width: 24, height: 24)

    static func folder(color: Color) -> some View {
        FigmaIcon.Stroke(draws: [
            "M25 25C25.663 25 26.2989 24.7366 26.7678 24.2678C27.2366 23.7989 27.5 23.163 27.5 22.5V10C27.5 9.33696 27.2366 8.70107 26.7678 8.23223C26.2989 7.76339 25.663 7.5 25 7.5H15.125C14.7069 7.5041 14.2944 7.40326 13.9254 7.20672C13.5563 7.01019 13.2425 6.72422 13.0125 6.375L12 4.875C11.7724 4.52934 11.4625 4.2456 11.0981 4.04925C10.7338 3.85289 10.3264 3.75007 9.9125 3.75H5C4.33696 3.75 3.70107 4.01339 3.23223 4.48223C2.76339 4.95107 2.5 5.58696 2.5 6.25V22.5C2.5 23.163 2.76339 23.7989 3.23223 24.2678C3.70107 24.7366 4.33696 25 5 25H25Z",
        ], viewBox: box30, stroke: 2, color: color)
    }

    static func plus(color: Color) -> some View {
        FigmaIcon.Stroke(draws: ["M6.25 15H23.75", "M15 6.25V23.75"], viewBox: box30, stroke: 2, color: color)
    }

    /// `Icon / Plus`（9:237）原尺寸 24：「在此项目新建翻译」按钮里的 +。
    static func plus24(color: Color) -> some View {
        FigmaIcon.Stroke(draws: ["M5 12H19", "M12 5V19"], viewBox: box24, stroke: 2, color: color)
    }

    /// `Icon/Ellipsis`（18:1434），24 画板；圆形键里画 26、线宽仍是 2。
    static func ellipsis(color: Color = LT.Color.icon) -> some View {
        FigmaIcon.Stroke(draws: [
            "M13 12C13 12.5523 12.5523 13 12 13C11.4477 13 11 12.5523 11 12C11 11.4477 11.4477 11 12 11C12.5523 11 13 11.4477 13 12Z",
            "M20 12C20 12.5523 19.5523 13 19 13C18.4477 13 18 12.5523 18 12C18 11.4477 18.4477 11 19 11C19.5523 11 20 11.4477 20 12Z",
            "M6 12C6 12.5523 5.55228 13 5 13C4.44772 13 4 12.5523 4 12C4 11.4477 4.44772 11 5 11C5.55228 11 6 11.4477 6 12Z",
        ], viewBox: box24, stroke: 2 * 24 / 26, color: color)
    }

    /// 「移出项目」：文件夹左边一个往外的箭头（Lucide folder-output）。
    static func moveOut(color: Color = LT.Color.icon) -> some View {
        FigmaIcon.Stroke(draws: [
            "M2.5 9.375V6.25C2.5 5.58696 2.76339 4.95107 3.23223 4.48223C3.70107 4.01339 4.33696 3.75 5 3.75H9.875C10.2931 3.7459 10.7056 3.84674 11.0746 4.04328C11.4437 4.23981 11.7575 4.52578 11.9875 4.875L13 6.375C13.2276 6.72066 13.5375 7.0044 13.9019 7.20075C14.2662 7.39711 14.6736 7.49993 15.0875 7.5H25C25.663 7.5 26.2989 7.76339 26.7678 8.23223C27.2366 8.70107 27.5 9.33696 27.5 10V22.5C27.5 23.163 27.2366 23.7989 26.7678 24.2678C26.2989 24.7366 25.663 25 25 25H5C4.43227 25.018 3.87535 24.8421 3.42094 24.5012C2.96653 24.1604 2.64172 23.6751 2.5 23.125",
            "M2.5 16.25H15",
            "M6.25 12.5L2.5 16.25L6.25 20",
        ], viewBox: box30, stroke: 2, color: color)
    }

    /// `Icon / Check`（6:54），Lucide Check，24 画板放到 26。
    static func check(color: Color = LT.Color.text) -> some View {
        FigmaIcon.Stroke(draws: ["M20 6L9 17L4 12"], viewBox: CGSize(width: 24, height: 24), stroke: 2, color: color)
    }
}

// MARK: - 文字

/// 原稿里数字、冒号和「·」用 Sora，汉字用 Noto Sans SC（例如「3 条记录 · 中文 ↔ 英语」）。
/// 按字符拆成几段拼起来；读屏读的还是整句。
enum ProjectText {
    static func mixed(_ string: String, size: CGFloat, han: LTFont.HanWeight = .regular,
                      sora: LTFont.SoraWeight = .regular, latin: Bool = false, scales: Bool = false) -> Text {
        let chars = Array(string)
        func isSora(_ c: Character) -> Bool {
            c == "·" || c.isASCII && (latin ? !c.isWhitespace : c.isNumber || c == ":")
        }
        // 空格跟着挨着的「·」走（原稿「 · 」整段是 Sora），其余空格跟汉字。
        func soraAt(_ i: Int) -> Bool {
            let c = chars[i]
            if c == " " {
                let before = i > 0 ? chars[i - 1] : " ", after = i + 1 < chars.count ? chars[i + 1] : " "
                return before == "·" || after == "·" || latin && isSora(before) && isSora(after)
            }
            return isSora(c)
        }
        var result = Text(verbatim: "")
        var run = ""
        var runSora: Bool?
        func flush() {
            guard let runSora, !run.isEmpty else { return }
            let font = scales ? (runSora ? LTFont.sora(size, sora) : LTFont.han(size, han))
                : (runSora ? LTFont.soraFixed(size, sora) : LTFont.hanFixed(size, han))
            let piece = Text(verbatim: run).font(font)
            result = Text("\(result)\(piece)")
        }
        for i in chars.indices {
            let sora = soraAt(i)
            if sora != runSora { flush(); run = ""; runSora = sora }
            run.append(chars[i])
        }
        flush()
        return result
    }
}

extension View {
    /// 按原稿行高摆文字：Noto Sans SC 本身的行高是 1.448 倍字号，原稿写 1.2 / 1.3 / 1.5，
    /// 上下各收（或放）一半差值，字的位置就和原稿一样。
    func projectLineHeight(_ size: CGFloat, _ multiple: CGFloat) -> some View {
        padding(.vertical, size * (multiple - 1.448) / 2)
    }
}

// MARK: - 外壳（侧边菜单「项目」）

enum ProjectRoute: Hashable {
    case project(String)
    case record(String)
}

/// 侧边菜单「项目」或分组标题打开，全屏（2026-12-28 Ralph 定）：自带导航栈，项目列表 → 项目页 → 记录详情。
struct ProjectsScreen: View {
    @ObservedObject var store: HistoryStore
    /// 正在翻译或录音：录音不能回放，会打断收音。
    var micBusy = false
    /// 从侧边菜单直接点开的这个项目：它就是第一页，返回就回到菜单，不经过项目列表（2026-12-29 Ralph 提）。
    var initialProject: String? = nil
    /// 「在此项目新建翻译」。
    var onNewTranslation: (HistoryProject) -> Void
    var onClose: () -> Void

    @State private var path: [ProjectRoute] = []
    @State private var door = EdgeDoor()

    var body: some View {
        GeometryReader { geo in
            let u = max(geo.size.width, 320) / 532
            NavigationStack(path: $path) {
                firstPage
                    .navigationDestination(for: ProjectRoute.self) { route in
                        switch route {
                        case .project(let id):
                            ProjectPage(store: store, projectId: id, onNewTranslation: onNewTranslation) {
                                show(.record($0))
                            }
                        case .record(let id):
                            ArchiveRecordView(store: store, sessionId: id) { if path.last == route { path.removeLast() } }
                        }
                    }
            }
            .environment(\.archiveUnit, u)
            .environment(\.archiveMicBusy, micBusy)
        }
        .modifier(EdgeBack(isOn: initialProject != nil, door: door, isLight: true, isFirst: { path.isEmpty }, onBack: onClose))
        .preferredColorScheme(.dark)
        // 滑进来的时候不添别的活。
        .task(id: isIn) { if isIn { await store.sync() } }
    }

    private var isIn: Bool { initialProject == nil || door.isSettled }

    @ViewBuilder private var firstPage: some View {
        if let initialProject {
            ProjectPage(store: store, projectId: initialProject, door: door, onBack: { door.leave { EdgeDoor.still(onClose) } },
                        onNewTranslation: { project in door.leave { onNewTranslation(project) } }) { show(.record($0)) }
        } else {
            ProjectListPage(store: store, onClose: onClose) { show(.project($0)) }
        }
    }

    /// 连点两下只进一页。
    private func show(_ route: ProjectRoute) {
        if path.last != route { path.append(route) }
    }
}

/// 项目几页的顶部栏（10:168）：左右各一个圆键，中间标题。键 44pt、边距 16pt，中心和存档同一行。
private struct ProjectTopBar<Leading: View, Title: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var title: Title
    @ViewBuilder var trailing: Trailing
    @Environment(\.archiveUnit) private var u

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                leading
                Spacer(minLength: 0)
                trailing
            }
            title
                // 两边各让出一个键和 12 的空，长名字省略，不压到键上。
                .frame(maxWidth: max(0, 532 * u - 2 * (ArchiveTopBarMetrics.inset + ArchiveTopBarMetrics.key + 12)))
                .accessibilityAddTraits(.isHeader)
        }
        .frame(height: ArchiveTopBarMetrics.key)
        .padding(.horizontal, ArchiveTopBarMetrics.inset)
        .padding(.top, ArchiveTopBarMetrics.topPadding)
    }
}

/// 原稿面板里键的下缘；下面内容按原稿坐标减去它，离键多远不变。
private func projectBarBottom(_ u: CGFloat) -> CGFloat { 51 * u + ArchiveTopBarMetrics.key / 2 }

private extension EdgeLine {
    /// 项目两页：键的下缘。这两页的 `u` 是屏宽 / 532。
    static func projects(_ u: CGFloat) -> EdgeLine { EdgeLine(y: ArchiveTopBarMetrics.topPadding + ArchiveTopBarMetrics.key, unit: u * 532 / 393) }
}

/// 列表行（3:50 / 21:11263）按下：不缩放，底色变 #2A2A29，0.15s。
private struct ProjectRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? LT.Color.pressed : Color.clear)
            .animation(LT.Motion.quick, value: configuration.isPressed)
    }
}

/// 卡片（项目卡片、项目设置卡片、记录卡片）：#20201F，左右离边 22；圆角和用量页一样（CardRadius，原稿 34）。
private struct ProjectCard<Content: View>: View {
    /// 不长的卡片整张一起虚，圆角也跟着；几百条的只能一行行来。
    var isShort = true
    @ViewBuilder var content: Content
    @Environment(\.archiveUnit) private var u

    var body: some View {
        // 一个项目可能有几百条记录，看到哪儿画到哪儿。
        LazyVStack(spacing: 0) { content }
            .frame(maxWidth: .infinity)
            .background(LT.Color.card)
            .clipShape(RoundedRectangle(cornerRadius: CardRadius.archive(u), style: .continuous))
            .padding(.horizontal, 22 * u)
            .edgeBlurred(isShort)
    }
}

/// 卡片里的分隔线（#30302F，1）：项目列表从文字左缘 90 起，项目页从 26 起，右边都留 22。
private struct ProjectDivider: View {
    var leading: CGFloat
    @Environment(\.archiveUnit) private var u

    var body: some View {
        LT.Color.hairline
            .frame(height: max(1 * u, 0.5))
            .padding(.leading, leading * u)
            .padding(.trailing, 22 * u)
    }
}

/// 分组标题（正文/分组标题）：Bold 17、行高 1.2、字距 0.2、#97958D，左缘 48。
private struct ProjectSectionTitle: View {
    var text: String
    @Environment(\.archiveUnit) private var u

    var body: some View {
        ProjectText.mixed(text, size: 17 * u, han: .bold, sora: .semibold)
            .tracking(0.2 * u)
            .foregroundStyle(LT.Color.secondary)
            .lineLimit(1)
            .projectLineHeight(17 * u, 1.2)
            .padding(.leading, 48 * u)
            .accessibilityAddTraits(.isHeader)
    }
}

/// 卡片下面的说明文字，左缘 48，右边同样留 48。
private struct ProjectFootnote: View {
    var text: String
    var size: CGFloat
    var lineHeight: CGFloat
    @Environment(\.archiveUnit) private var u

    var body: some View {
        Text(text)
            .font(LTFont.hanFixed(size * u))
            .lineSpacing(max(0, size * u * (lineHeight - 1.448)))
            .foregroundStyle(LT.Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .projectLineHeight(size * u, lineHeight)
            .padding(.horizontal, 48 * u)
    }
}

/// 卡片里的空状态说明（没有原稿）：17、#97958D，左右 26，至少一行高。
private struct ProjectEmptyNote: View {
    var text: String
    @Environment(\.archiveUnit) private var u

    var body: some View {
        Text(text)
            .font(LTFont.hanFixed(17 * u))
            .foregroundStyle(LT.Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 26 * u)
            .padding(.vertical, 22 * u)
            .frame(minHeight: 92 * u)
    }
}

/// 两行行（项目行 21:11263、记录行 21:11272）的文字：21 / 15，行高 1.2 / 1.3，中间空 2。
private struct ProjectTwoLines: View {
    var title: String
    var detail: String
    @Environment(\.archiveUnit) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 2 * u) {
            ProjectText.mixed(title, size: 21 * u)
                .tracking(-0.1 * u)
                .foregroundStyle(LT.Color.text)
                .lineLimit(1)
                .projectLineHeight(21 * u, 1.2)
            ProjectText.mixed(detail, size: 15 * u)
                .foregroundStyle(LT.Color.secondary)
                .lineLimit(1)
                .projectLineHeight(15 * u, 1.3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 项目列表（21:14478）

struct ProjectListPage: View {
    @ObservedObject var store: HistoryStore
    var onClose: () -> Void
    var open: (String) -> Void

    @State private var creating = false
    @Environment(\.archiveUnit) private var u

    var body: some View {
        let projects = store.library.projects
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ProjectCard(isShort: projects.count <= 12) {
                    if projects.isEmpty {
                        ProjectEmptyNote(text: store.cloudNote ?? "还没有项目。点右上角的 + 新建一个，把同一件事的翻译放在一起。")
                    } else {
                        ForEach(Array(projects.enumerated()), id: \.element.id) { index, project in
                            if index > 0 { ProjectDivider(leading: 90) }
                            Button { TapGuard.tap { open(project.id) } } label: {
                                ProjectListRow(project: project, count: store.library.sessions(inProject: project.id).count)
                            }
                            .buttonStyle(ProjectRowPressStyle())
                            .accessibilityIdentifier("projects.row")
                            .edgeBlurred(projects.count > 12)
                        }
                    }
                }
                // 卡片顶 110（面板坐标）。
                .padding(.top, 110 * u - projectBarBottom(u))
                if !projects.isEmpty {
                    // 说明顶 301 = 两行卡片底 294 + 7。
                    ProjectFootnote(text: "项目也会出现在侧边菜单里，对话按项目分组", size: 15, lineHeight: 1.3)
                        .edgeBlurred()
                        .padding(.top, 7 * u)
                }
            }
            .padding(.bottom, 40 * u)
        }
        .scrollIndicators(.hidden)
        .edgeHeader(.projects(u)) {
            ProjectTopBar {
                // 21:14478 左上是圆形返回键（‹），点了回菜单。
                ArchiveCircleKey(label: "关闭", id: "projects.close", action: onClose) { FigmaIcon.chevronLeft() }
            } title: {
                Text("项目")
                    .font(LTFont.hanFixed(22 * u, .bold))
                    .foregroundStyle(LT.Color.title)
                    .lineLimit(1)
            } trailing: {
                ArchiveCircleKey(label: "新建项目", id: "projects.new", action: { creating = true }) { FigmaIcon.plus() }
                    .disabled(projects.count >= HistoryProject.maxCount)
                    .opacity(projects.count >= HistoryProject.maxCount ? 0.4 : 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(LT.Color.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $creating) {
            ProjectEditorSheet(store: store, project: nil) { open($0.id) }
        }
    }
}

/// 项目行（21:11263）：高 92，左 26 右 22，间隔 20；44 的圆底（#2A2A29）里 22 的彩色文件夹；
/// 名称 21、「3 条记录 · 中文 ↔ 英语」15；行尾箭头 20。
private struct ProjectListRow: View {
    var project: HistoryProject
    var count: Int
    @Environment(\.archiveUnit) private var u

    var body: some View {
        HStack(spacing: 20 * u) {
            ProjectFolderIcon(color: project.tint, size: 22 * u, designSize: 22)
                .frame(width: 44 * u, height: 44 * u)
                .background(Circle().fill(LT.Color.pressed))
            ProjectTwoLines(title: project.name, detail: "\(count) 条记录 · \(project.languageSummary)")
            FigmaIcon.chevronRight().frame(width: 20 * u, height: 20 * u)
        }
        .padding(.leading, 26 * u)
        .padding(.trailing, 22 * u)
        .frame(height: 92 * u)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 项目页（21:14655）

struct ProjectPage: View {
    @ObservedObject var store: HistoryStore
    let projectId: String
    /// 从菜单直接点开的：停稳了里面的才出来，见 `LateContent`。
    var door: EdgeDoor?
    /// 从菜单直接点开的，返回就关掉整页；不给就退一页。
    var onBack: (() -> Void)?
    var onNewTranslation: (HistoryProject) -> Void
    var openRecord: (String) -> Void

    @State private var editing = false
    /// 从「重命名」进来的：直接光标落在名称上。
    @State private var renaming = false
    @State private var confirmDelete = false
    /// 在这一页点了删除：退场的途中还画着它和它的记录，不闪出「已删除」。在别处删掉的不算。
    @State private var leaving: (project: HistoryProject, records: [ArchiveEntry])?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.archiveUnit) private var u

    var body: some View {
        Group {
            if let (project, records) = found ?? leaving {
                page(project, records)
            } else {
                VStack(spacing: 0) {
                    ProjectTopBar {
                        backKey
                    } title: {
                        Text("项目").font(LTFont.hanFixed(22 * u, .bold)).foregroundStyle(LT.Color.title)
                    } trailing: {
                        Color.clear.frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
                    }
                    ProjectEmptyNote(text: "这个项目已删除").padding(.top, 33 * u)
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(LT.Color.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var found: (project: HistoryProject, records: [ArchiveEntry])? {
        guard let project = store.library.project(projectId) else { return nil }
        guard isIn else { return (project, []) }
        return (project, store.projectPrep.page(projectId) ?? ArchiveData.records(inProject: projectId, of: store.library))
    }

    /// 停稳了，也备好了。
    private var isIn: Bool { door.map { $0.isSettled && store.projectPrep.working != projectId } ?? true }

    private func goBack() {
        if let onBack { onBack() } else { dismiss() }
    }

    private var backKey: some View {
        ArchiveCircleKey(label: "返回", id: "project.back", action: goBack) { FigmaIcon.chevronLeft() }
    }

    private func page(_ project: HistoryProject, _ records: [ArchiveEntry]) -> some View {
        let barBottom = projectBarBottom(u)
        return ScrollView {
            LateContent(isIn: isIn, fades: door != nil) {
                VStack(alignment: .leading, spacing: 0) {
                    // 分组标题顶 117，卡片顶 148。
                    ProjectSectionTitle(text: "项目设置")
                        .edgeBlurred()
                        .padding(.top, 117 * u - barBottom)
                    ProjectCard {
                        Button { editing = true } label: { ProjectValueRow(title: "默认语言", value: project.languageSummary) }
                            .buttonStyle(ProjectRowPressStyle())
                            .accessibilityIdentifier("project.languages")
                    }
                    .padding(.top, (148 - 117 - 17 * 1.2) * u)
                    // 说明（正文/说明文字 16 / 1.5）紧贴卡片下 3（原稿术语表说明 305 = 卡片底 302 + 3）。
                    ProjectFootnote(text: "在这个项目里新建翻译时，自动用这对语言", size: 16, lineHeight: 1.5)
                        .edgeBlurred()
                        .padding(.top, 3 * u)
                    // 「记录 · 3 条」离说明底 31（原稿 384 - 353），记录卡片离标题顶 32（416 - 384）。
                    ProjectSectionTitle(text: "记录 · \(records.count) 条")
                        .edgeBlurred()
                        .padding(.top, 31 * u)
                    ProjectCard(isShort: records.count <= 12) {
                        if records.isEmpty {
                            ProjectEmptyNote(text: "还没有记录。在记录详情的「…」里选「移到项目」，或者点下面的按钮在这个项目里新建翻译。")
                        } else {
                            ForEach(Array(records.enumerated()), id: \.element.id) { index, entry in
                                if index > 0 { ProjectDivider(leading: 26) }
                                Button { TapGuard.tap { openRecord(entry.id) } } label: { ProjectRecordRow(entry: entry, now: store.now) }
                                    .buttonStyle(ProjectRowPressStyle())
                                    .accessibilityIdentifier("project.record")
                                    .edgeBlurred(records.count > 12)
                            }
                        }
                    }
                    .padding(.top, (32 - 17 * 1.2) * u)
                    // 按钮顶 714 = 记录卡片底 692 + 22。
                    NewInProjectButton { onNewTranslation(project) }
                        .edgeBlurred()
                        .padding(.top, 22 * u)
                }
                .padding(.bottom, 40 * u)
            }
        }
        .scrollIndicators(.hidden)
        .edgeHeader(.projects(u)) {
            ProjectTopBar {
                backKey
            } title: {
                // 标题（21:11283）：24 的彩色文件夹 + 名称（Bold 22，「·」Sora Bold），间隔 14。
                HStack(spacing: 14 * u) {
                    ProjectFolderIcon(color: project.tint, size: 24 * u, designSize: 24)
                    ProjectText.mixed(project.name, size: 22 * u, han: .bold, sora: .bold)
                        .foregroundStyle(LT.Color.text)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            } trailing: {
                // 确认弹窗挂在「…」上，iOS 26 的气泡才指着它。
                moreMenu
                    .confirmationDialog("删除这个项目？", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("删除项目", role: .destructive) {
                            leaving = (project, records)
                            store.deleteProject(projectId)
                            Feel.deleted()
                            goBack()
                        }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("里面的 \(records.count) 条记录不会删除，会回到侧边菜单的「最近使用」。项目的颜色和默认语言会一起删除。")
                    }
            }
        }
        .sheet(isPresented: $editing) {
            ProjectEditorSheet(store: store, project: project) { _ in }
        }
        .sheet(isPresented: $renaming) {
            ProjectEditorSheet(store: store, project: project, startsWithName: true) { _ in }
        }
    }

    /// 更多操作（21:14828）：重命名、颜色、默认语言都在编辑弹卡里改；删除项目。
    private var moreMenu: some View {
        Menu {
            Button("重命名", systemImage: "pencil") { renaming = true }
            Button("颜色", systemImage: "folder") { editing = true }
            Button("默认语言", systemImage: "character.bubble") { editing = true }
            Divider()
            Button("删除项目", systemImage: "trash", role: .destructive) {
                Feel.readyToDelete()
                confirmDelete = true
            }
        } label: {
            ProjectSheetIcon.ellipsis()
                .frame(width: 26 * u, height: 26 * u)
                .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
                .archiveKeyBackground(Circle())
                .contentShape(Circle())
        }
        .accessibilityLabel("更多")
        .accessibilityIdentifier("project.more")
    }
}

/// 一行带右侧值（列表行 3:50，不带左侧图标）：高 76，左 26 右 22；标题 21、值 19（#99999F）、
/// 值和箭头间隔 12，箭头 20。
private struct ProjectValueRow: View {
    var title: String
    var value: String
    @Environment(\.archiveUnit) private var u

    var body: some View {
        HStack(spacing: 20 * u) {
            Text(title)
                .font(LTFont.hanFixed(21 * u))
                .tracking(-0.1 * u)
                .foregroundStyle(LT.Color.text)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12 * u) {
                ProjectText.mixed(value, size: 19 * u)
                    .foregroundStyle(LT.Color.value)
                    .lineLimit(1)
                FigmaIcon.chevronRight().frame(width: 20 * u, height: 20 * u)
            }
        }
        .padding(.leading, 26 * u)
        .padding(.trailing, 22 * u)
        .frame(height: 76 * u)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 记录行（21:11272）：高 92，左 26 右 22；标题 21 +「今天 09:05 · 45 分钟」15，行尾箭头 20。
private struct ProjectRecordRow: View {
    var entry: ArchiveEntry
    var now: Date
    @Environment(\.archiveUnit) private var u

    var body: some View {
        HStack(spacing: 20 * u) {
            ProjectTwoLines(title: entry.title, detail: ProjectFormat.recordDetail(entry, now: now))
            FigmaIcon.chevronRight().frame(width: 20 * u, height: 20 * u)
        }
        .padding(.leading, 26 * u)
        .padding(.trailing, 22 * u)
        .frame(height: 92 * u)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 「在此项目新建翻译」（21:13800）：白色胶囊，高 62、左右离边 22；+ 24 和文字（Medium 19）间隔 12。
private struct NewInProjectButton: View {
    var action: () -> Void
    @Environment(\.archiveUnit) private var u

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12 * u) {
                ProjectSheetIcon.plus24(color: LT.Color.onLight).frame(width: 24 * u, height: 24 * u)
                Text("在此项目新建翻译")
                    .font(LTFont.hanFixed(19 * u, .medium))
                    .tracking(-0.1 * u)
                    .foregroundStyle(LT.Color.onLight)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 62 * u)
            .background(Capsule(style: .circular).fill(LT.Color.primaryButton))
            .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(LTPressStyle())
        .padding(.horizontal, 22 * u)
        .accessibilityIdentifier("project.newTranslation")
    }
}

// MARK: - 新建 / 编辑项目弹卡（21:14591）

struct ProjectEditorSheet: View {
    @ObservedObject var store: HistoryStore
    /// nil 是新建。
    var project: HistoryProject?
    /// 保存后（新建时是新项目）。
    var onSaved: (HistoryProject) -> Void

    @ObservedObject private var supported = SupportedLanguagesStore.app
    @State private var name: String
    @State private var color: Int
    @State private var source: String
    @State private var target: String
    @State private var error: String?
    /// 存过了：弹卡收走的那一下再点，不会多建一个。
    @State private var isSaved = false
    /// 弹卡宽度（量到之前按 393）；21:14591 高 822，按 532 原稿换算。
    @State private var width: CGFloat = 393
    @FocusState private var nameFocused: Bool
    /// 打字时拉到整屏：原稿高度的弹卡在键盘上面只剩约 270pt，名称框和按钮放不下。
    /// 新建一打开就聚焦名称框，所以直接从整屏开始。
    @State private var expanded: Bool
    @Environment(\.dismiss) private var dismiss

    /// 打开就聚焦名称框：新建，或者点「重命名」进来。
    private let startsWithName: Bool

    init(store: HistoryStore, project: HistoryProject?, startsWithName: Bool = false,
         onSaved: @escaping (HistoryProject) -> Void) {
        self.store = store
        self.project = project
        self.startsWithName = project == nil || startsWithName
        self.onSaved = onSaved
        _name = State(initialValue: project?.name ?? "")
        // 新建时默认取下一个没用过的颜色。
        let unused = ProjectColor.suggested(used: store.library.projects.map(\.color))
        _color = State(initialValue: project?.color ?? unused.rawValue)
        _source = State(initialValue: project?.sourceLanguage ?? DialLanguage.chinese.id)
        _target = State(initialValue: project?.targetLanguage ?? DialLanguage.english.id)
        _expanded = State(initialValue: project == nil || startsWithName)
    }

    private var compactDetent: PresentationDetent { .height(822 * width / 532) }

    private var detent: Binding<PresentationDetent> {
        Binding(get: { expanded ? .large : compactDetent },
                set: { expanded = $0 == .large })
    }

    var body: some View {
        GeometryReader { geo in
            let u = geo.size.width / 532
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(project == nil ? "新建项目" : "编辑项目")
                        .font(LTFont.hanFixed(22 * u, .bold))
                        .tracking(-0.2 * u)
                        .foregroundStyle(LT.Color.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26 * u)
                        .padding(.top, 40 * u)
                        .accessibilityAddTraits(.isHeader)
                    label("名称", u).padding(.top, 26 * u)
                    nameField(u).padding(.top, 12 * u)
                    if let error {
                        Text(error)
                            .font(LTFont.hanFixed(15 * u))
                            .foregroundStyle(LT.Color.danger)
                            .padding(.leading, 59 * u)
                            .padding(.top, 8 * u)
                    }
                    label("颜色", u).padding(.top, 24 * u)
                    colors(u).padding(.leading, 58 * u).padding(.top, 11 * u)
                    label("默认语言", u).padding(.top, 24 * u)
                    languages(u).padding(.horizontal, 33 * u).padding(.top, 12 * u)
                    Text("在这个项目里新建翻译时，自动用这对语言")
                        .font(LTFont.hanFixed(15 * u))
                        .foregroundStyle(LT.Color.secondary)
                        .frame(height: 19 * u)
                        .padding(.leading, 59 * u)
                        .padding(.top, 11 * u)
                }
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            // 「创建」「取消」钉在底部，键盘弹出时跟着停在键盘上面，不用往上滑才点得到。
            // 不弹键盘时和原稿一样：离弹卡底 36（原来是滚动内容的最后一段，位置不变）。
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 11 * u) {
                    sheetButton(project == nil ? "创建" : "保存", primary: true, u, id: "project.editor.save", action: save)
                    sheetButton("取消", primary: false, u, id: "project.editor.cancel") { dismiss() }
                }
                .padding(.top, 30 * u)
                .padding(.bottom, 36 * u)
                .background(LT.Color.card)
            }
            .onAppear { width = geo.size.width }
            .onChange(of: geo.size.width) { _, value in width = value }
        }
        // 只让开键盘，不让开底部 Home 条（原稿按钮离弹卡底 36，已经算上它）。
        .ignoresSafeArea(.container, edges: .bottom)
        .background(LT.Color.card.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onChange(of: nameFocused) { _, focused in
            if focused { expanded = true } else if error == nil { expanded = false }
        }
        // 不打字时不是整屏：原稿弹卡从 338 开始，上面露出压暗的项目列表；出错提示多一行时可以拉到整屏。
        .presentationDetents([compactDetent, .large], selection: detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(LT.Color.card)
        .presentationCornerRadius(40 * 393 / 532)
        .onAppear { if startsWithName { nameFocused = true } }
    }

    private func label(_ text: String, _ u: CGFloat) -> some View {
        Text(text)
            .font(LTFont.hanFixed(17 * u, .bold))
            .tracking(0.2 * u)
            .foregroundStyle(LT.Color.secondary)
            // 原稿这一行高 20，思源自己的行高是 24.6。
            .frame(height: 20 * u)
            .padding(.leading, 59 * u)
            .accessibilityAddTraits(.isHeader)
    }

    /// 输入框（6:97）：页面底色、全圆角、1.5 描边，聚焦时橙色。
    private func nameField(_ u: CGFloat) -> some View {
        TextField("", text: $name, prompt: Text("比如：日本客户").foregroundStyle(LT.Color.placeholder))
            .font(LTFont.hanFixed(21 * u))
            .foregroundStyle(LT.Color.text)
            .tint(LT.Color.accent)
            .focused($nameFocused)
            .submitLabel(.done)
            .onSubmit { nameFocused = false }
            .onChange(of: name) { _, _ in error = nil }
            .padding(.horizontal, 26 * u)
            .frame(height: 62 * u)
            .background(Capsule(style: .circular).fill(LT.Color.page))
            .overlay(Capsule(style: .circular).strokeBorder(nameFocused ? LT.Color.accent : LT.Color.divider, lineWidth: 1.5))
            .padding(.horizontal, 33 * u)
            .accessibilityLabel("项目名称")
            .accessibilityIdentifier("project.editor.name")
    }

    /// 颜色选择（91:26831）：两行各 6 个，54 的圆，间隔 18，选中的外面一圈白环。
    private func colors(_ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6 * u) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 18 * u) {
                    ForEach(ProjectColor.allCases[(row * 6)..<(row * 6 + 6)], id: \.self) { value in
                        let selected = value == ProjectColor(stored: color)
                        Button { color = value.rawValue } label: {
                            ZStack {
                                Circle().fill(value.color).frame(width: 44 * u, height: 44 * u)
                                if selected {
                                    Circle().strokeBorder(LT.Color.text, lineWidth: 2.5 * u).frame(width: 54 * u, height: 54 * u)
                                }
                            }
                            .frame(width: 54 * u, height: 54 * u)
                            // 圈只有 40，往四周的空隙里多接 3，够 44。
                            .contentShape(Rectangle().inset(by: -3 * u))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(value.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("project.editor.color")
                    }
                }
            }
        }
        .animation(LT.Motion.shift, value: color)
    }

    /// 语言卡片（21:14628）：我说 / 对方说，点开选语言。
    private func languages(_ u: CGFloat) -> some View {
        VStack(spacing: 0) {
            languageRow("我说", selection: choice($source, other: $target), u, id: "project.editor.source")
            LT.Color.hairline.frame(height: 1).padding(.leading, 88 * u).padding(.trailing, 22 * u)
            languageRow("对方说", selection: choice($target, other: $source), u, id: "project.editor.target")
        }
        .background(RoundedRectangle(cornerRadius: CardRadius.archive(u), style: .continuous).fill(LT.Color.pressed))
    }

    /// 选了对面那一种就两边对调，和转盘一样，不会留下两边相同的语言。
    private func choice(_ mine: Binding<String>, other: Binding<String>) -> Binding<String> {
        Binding(get: { mine.wrappedValue }, set: { value in
            if value == other.wrappedValue { other.wrappedValue = mine.wrappedValue }
            mine.wrappedValue = value
            error = nil
        })
    }

    /// 只列开通了的语言；以前选过、现在没开通的那一种还留着，不会凭空变掉。
    private func offered(_ selected: String) -> [DialLanguage] {
        DialLanguage.all.filter { $0.isEnabled(in: supported.enabledCodes) || $0.id == selected }
    }

    private func languageRow(_ title: String, selection: Binding<String>, _ u: CGFloat, id: String) -> some View {
        Menu {
            Picker(title, selection: selection) {
                ForEach(offered(selection.wrappedValue)) { language in
                    Text(language.displayName).tag(language.id)
                }
            }
        } label: {
            HStack(spacing: 20 * u) {
                StatsFlag(code: selection.wrappedValue, size: 44 * u)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(LTFont.hanFixed(15 * u))
                        .foregroundStyle(LT.Color.secondary)
                    Text(HistoryFormat.language(selection.wrappedValue))
                        .font(LTFont.hanFixed(21 * u))
                        .tracking(-0.1 * u)
                        .foregroundStyle(LT.Color.text)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 17 * u, weight: .medium))
                    .foregroundStyle(LT.Color.chevron)
            }
            .padding(.leading, 26 * u)
            .padding(.trailing, 23 * u)
            .frame(height: 92 * u)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(title)，\(HistoryFormat.language(selection.wrappedValue))")
        .accessibilityIdentifier(id)
    }

    private func sheetButton(_ title: String, primary: Bool, _ u: CGFloat, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(LTFont.hanFixed(19 * u, .medium))
                .tracking(-0.1 * u)
                .foregroundStyle(primary ? LT.Color.onLight : LT.Color.text)
                .frame(maxWidth: .infinity)
                .frame(height: 60 * u)
                .background(Capsule(style: .circular).fill(primary ? LT.Color.primaryButton : LT.Color.pressed))
                .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(LTPressStyle())
        .padding(.horizontal, 33 * u)
        .accessibilityIdentifier(id)
    }

    private func save() {
        guard !isSaved else { return }
        if let message = HistoryProject.nameError(name) {
            error = message
            return
        }
        if source == target {
            error = "「我说」和「对方说」不能是同一种语言"
            return
        }
        if var project {
            project.name = name.trimmingCharacters(in: .whitespaces)
            project.color = color
            project.sourceLanguage = source
            project.targetLanguage = target
            store.updateProject(project)
            onSaved(project)
        } else if let created = store.createProject(name: name, color: color, sourceLanguage: source, targetLanguage: target) {
            onSaved(created)
        } else {
            error = "项目最多 \(HistoryProject.maxCount) 个"
            return
        }
        isSaved = true
        dismiss()
    }
}

// MARK: - 移到项目（21:9063）

struct MoveToProjectSheet: View {
    @ObservedObject var store: HistoryStore
    let sessionId: String

    @State private var creating = false
    /// 弹卡宽度（量到之前按 393）；高度跟着它按 532 原稿换算。
    @State private var width: CGFloat = 393
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { geo in
            let u = geo.size.width / 532
            let current = store.library.session(sessionId)?.projectId
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("移到项目")
                        .font(LTFont.hanFixed(17 * u, .bold))
                        .tracking(0.2 * u)
                        .foregroundStyle(LT.Color.secondary)
                        .padding(.leading, 59 * u)
                        .padding(.top, 32 * u)
                        .padding(.bottom, 15 * u)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(store.library.projects) { project in
                        option(u, selected: project.id == current, id: "move.project") {
                            ProjectSheetIcon.folder(color: project.tint).frame(width: 30 * u, height: 30 * u)
                        } title: {
                            // 和项目列表一样：数字、冒号和「·」用 Sora（「海防港 · 进口」）。
                            ProjectText.mixed(project.name, size: 21 * u).foregroundStyle(LT.Color.text)
                        } action: {
                            store.move(sessionId, to: project.id)
                            Feel.saved()
                            dismiss()
                        }
                    }
                    if !store.library.projects.isEmpty {
                        LT.Color.hairline.frame(height: 1).padding(.horizontal, 59 * u).padding(.vertical, 8 * u)
                    }
                    option(u, selected: false, id: "move.new") {
                        ProjectSheetIcon.plus(color: LT.Color.accent).frame(width: 30 * u, height: 30 * u)
                    } title: {
                        Text("新建项目").foregroundStyle(LT.Color.accent)
                    } action: {
                        creating = true
                    }
                    if current != nil {
                        option(u, selected: false, id: "move.out") {
                            ProjectSheetIcon.moveOut().frame(width: 30 * u, height: 30 * u)
                        } title: {
                            Text("移出项目").foregroundStyle(LT.Color.text)
                        } action: {
                            store.move(sessionId, to: nil)
                            Feel.saved()
                            dismiss()
                        }
                    }
                }
                .padding(.bottom, 36 * u)
            }
            .scrollIndicators(.hidden)
            .onAppear { width = geo.size.width }
            .onChange(of: geo.size.width) { _, value in width = value }
        }
        .background(LT.Color.card.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.height(sheetHeight), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(LT.Color.card)
        .presentationCornerRadius(40 * 393 / 532)
        .sheet(isPresented: $creating) {
            ProjectEditorSheet(store: store, project: nil) { project in
                store.move(sessionId, to: project.id)
                Feel.saved()
                dismiss()
            }
        }
    }

    /// 内容高度（21:9063 两个项目时 392）：标题 67 + 每行 68 + 分隔 17 + 底部留白 36。
    private var sheetHeight: CGFloat {
        let u = width / 532
        let rows = store.library.projects.count + 1 + (store.library.session(sessionId)?.projectId == nil ? 0 : 1)
        let divider: CGFloat = store.library.projects.isEmpty ? 0 : 17
        return min((67 + CGFloat(rows) * 68 + divider + 36) * u, 640)
    }

    /// 选项（21:5791）：图标 30、文字 21，选中的有浅底和对勾（Lucide Check 26，白色）。
    private func option<Icon: View, Title: View>(_ u: CGFloat, selected: Bool, id: String,
                                                 @ViewBuilder icon: () -> Icon, @ViewBuilder title: () -> Title,
                                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 20 * u) {
                icon()
                title()
                    .font(LTFont.hanFixed(21 * u))
                    .tracking(-0.1 * u)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if selected {
                    ProjectSheetIcon.check().frame(width: 26 * u, height: 26 * u)
                }
            }
            .padding(.horizontal, 26 * u)
            .frame(height: 68 * u)
            .background(RoundedRectangle(cornerRadius: 26 * u, style: .continuous).fill(selected ? LT.Color.pressed : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 33 * u)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

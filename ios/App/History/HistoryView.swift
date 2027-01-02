import SwiftUI
import LiveTransCore

/// 历史列表（画板第 26 条，2026-12-28 Ralph 催着换上）：存档顶部栏的列表键进来。
/// 按天分组，新的在上；日期吸在顶上，每条和月历下面的记录条一样。
/// 左滑改标题、删除；长按先看到最后两句，再选编辑标题、移到项目、分享、删除；「更多」管全部；搜索进搜索页；月份回月历。
/// 滚动、左滑、长按都用系统的列表：记录多了也不卡，日期吸顶不自己算。
struct HistoryView: View {
    @ObservedObject var store: HistoryStore
    var onBack: () -> Void
    var open: (ArchiveRoute) -> Void
    /// 点月份胶囊：回月历，换到这个月（传月初）。
    var onMonth: (Date) -> Void

    @State private var renaming: HistorySessionRecord?
    @State private var titleDraft = ""
    @State private var titleError: String?
    @State private var moving: HistorySessionRecord?
    @State private var confirmClear = false
    /// 吸在顶上的是哪一天：月份胶囊写它的月份。
    @State private var topDay: Date?
    /// 左右划过一行再松手，不算点这一行。
    @State private var swipe = SwipeGuard()
    /// 列表的上缘在屏幕上多高。
    @State private var listTop: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.archiveUnit) private var u

    private struct Day: Identifiable {
        let id: Date
        var entries: [ArchiveEntry]
    }

    /// 新的在前，按天分好；等着删的那条 `archive` 里就没有。
    private var days: [Day] {
        let calendar = ArchiveData.calendar
        var days: [Day] = []
        for entry in store.archive.entries {
            let day = calendar.startOfDay(for: entry.start)
            if days.last?.id == day { days[days.count - 1].entries.append(entry) } else { days.append(Day(id: day, entries: [entry])) }
        }
        return days
    }

    var body: some View {
        let days = self.days
        VStack(spacing: 0) {
            topBar(days)
            if days.isEmpty { emptyState } else { list(days) }
        }
        .overlay(alignment: .bottom) { ArchiveBottomFade() }
        .overlay(alignment: .bottom) { undoBar }
        .animation(reduceMotion ? nil : .default, value: store.pendingDeletion?.id)
        .background(LT.Color.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .alert("编辑标题", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("会话标题", text: $titleDraft)
            Button("保存标题") { saveTitle() }
            Button("取消", role: .cancel) { renaming = nil }
        } message: {
            if let titleError { Text(titleError) }
        }
        .alert("清空全部历史？", isPresented: $confirmClear) {
            Button("清空", role: .destructive) {
                store.commitDeletion()
                store.deleteAll()
                Feel.deleted()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这台手机上的记录和录音都会删除，已同步到云端的也会在联网后删除，无法恢复。"
                 + (store.liveRecording == nil ? "" : "正在录音的这一条会留下。"))
        }
        .sheet(item: $moving) { MoveToProjectSheet(store: store, sessionId: $0.id) }
        .task { await store.sync() }
    }

    // MARK: 顶部栏

    private func topBar(_ days: [Day]) -> some View {
        let shown = topDay.flatMap { day in days.contains { $0.id == day } ? day : nil } ?? days.first?.id ?? store.now
        let month = ArchiveData.calendar.component(.month, from: shown)
        return ArchiveTopBar(backAccessibility: "返回", backId: "history.back", onBack: onBack) {
            ArchiveCircleKey(label: "搜索", id: "archive.search", action: { open(.search("")) }) { FigmaIcon.search() }
            Menu {
                HistoryShare(title: "分享全部历史") { store.sharedText }
                Divider()
                Button("清空历史", systemImage: "trash", role: .destructive) { confirmClear = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20 * u, weight: .semibold))
                    .foregroundStyle(LT.Color.icon)
                    .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
                    .archiveKeyBackground(Circle())
                    .contentShape(Circle())
            }
            .disabled(days.isEmpty)
            .opacity(days.isEmpty ? 0.4 : 1)
            .accessibilityLabel("更多")
            .accessibilityIdentifier("history.more")
            ArchivePeriodCapsule(text: "\(month)月", accessibility: "\(month)月", hint: "看这个月的月历", id: "history.month") {
                onMonth(ArchiveData.monthStart(shown))
            }
        }
    }

    // MARK: 列表

    private func list(_ days: [Day]) -> some View {
        List {
            Group {
                if case .full = store.syncState { fullCard }
                Color.clear.frame(height: 11 * u).accessibilityHidden(true)
            }
            .modifier(BareRow())
            ForEach(days) { day in
                Section {
                    ForEach(day.entries) { entry in row(entry) }
                    if day.id != days.last?.id {
                        Color.clear.frame(height: 19 * u).accessibilityHidden(true).modifier(BareRow())
                    }
                } header: {
                    header(day.id, in: days)
                }
                .listSectionSeparator(.hidden)
            }
            Text(footerText)
                .font(LTFont.han(17.5 * u))
                .foregroundStyle(LT.Color.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 30 * u)
                .padding(.horizontal, 43 * u)
                .accessibilityIdentifier("history.footer")
                .modifier(BareRow())
        }
        .listStyle(.plain)
        .listSectionSpacing(0)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .contentMargins(.bottom, 120 * u, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, 1)
        .environment(\.defaultMinListHeaderHeight, 1)
        .modifier(NoSystemEdge())
        // 只看手指有没有左右划过，不翻页；左滑出来的键照旧。
        .pageSwipe(offset: swipe.watching(.constant(0))) { _ in }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { listTop = $0 }
    }

    private func header(_ day: Date, in days: [Day]) -> some View {
        let line = listTop + 24
        return HistoryDayHeader(day: day, now: store.now)
            .listRowInsets(EdgeInsets())
            .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minY < line } action: { isTop in
                if isTop {
                    topDay = day
                } else if topDay == day, let index = days.firstIndex(where: { $0.id == day }) {
                    // 往回滚，这一天从顶上下来了：顶上是它前面那一天。
                    topDay = days[max(index - 1, 0)].id
                }
            }
    }

    private func row(_ entry: ArchiveEntry) -> some View {
        let isLive = store.isRecording(entry.id)
        return Button { if swipe.allowsTap { TapGuard.tap(within: TapGuard.hold) { open(.record(entry.id)) } } } label: { ArchiveRecordRow(entry: entry, isLive: isLive) }
            .buttonStyle(LTPressStyle())
            .accessibilityLabel(entry.listTitle)
            .accessibilityValue(entry.spoken("\(ArchiveData.monthDay(entry.start)) \(ArchiveData.time(entry.start))，"
                                             + (isLive ? "进行中" : "\(entry.minutes) 分钟")))
            .accessibilityIdentifier("history.row")
            .modifier(BareRow())
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !isLive {
                    Button("删除会话", systemImage: "trash", role: .destructive) { scheduleDeletion(entry.id) }.tint(LT.Color.danger)
                }
                Button("编辑标题", systemImage: "pencil") { startRenaming(entry.id) }.tint(LT.Color.glassOnPage)
            }
            .contextMenu {
                Button("编辑标题", systemImage: "pencil") { startRenaming(entry.id) }
                Button("移到项目", systemImage: "folder") { moving = store.library.session(entry.id) }
                HistoryShare(title: "分享会话") { store.library.session(entry.id).map(HistoryExport.text) ?? "" }
                Divider()
                Button(isLive ? "正在录音，停下后再删" : "删除会话", systemImage: "trash", role: .destructive) { scheduleDeletion(entry.id) }
                    .disabled(isLive)
            } preview: {
                HistoryPreview(title: entry.listTitle, turns: Array((store.library.session(entry.id)?.turns ?? []).suffix(2)))
            }
    }

    /// 云端存满时说明在最上面（画板 26c），不藏在最底。
    private var fullCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.icloud")
                .font(.system(size: 19))
                .foregroundStyle(LT.Color.warning)
                .accessibilityHidden(true)
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text("云端历史已满").font(LTFont.han(16)).foregroundStyle(LT.Color.text)
                Text("新的还没同步，删除一些旧记录后会自动补上。").font(LTFont.han(13)).foregroundStyle(LT.Color.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 13)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(LT.Color.card))
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("history.full")
    }

    private var footerText: String {
        switch store.syncState {
        case .synced: return "记录保存在本机，并已同步到云端。"
        case .syncing: return "正在同步云端历史…"
        case .failed(let message): return "记录保存在本机。\(message)"
        case .full, .idle, .unavailable: return "记录保存在本机。"
        }
    }

    private var emptyState: some View {
        let note = store.cloudNote
        return VStack(spacing: 4) {
            FigmaIcon.list(color: LT.Color.secondary).frame(width: 24, height: 24).padding(.bottom, 8)
            Text(note == nil ? "还没有翻译记录" : "本机还没有记录").font(LTFont.han(16)).foregroundStyle(LT.Color.text)
            Text(note ?? "完成一次翻译后，会出现在这里。").font(LTFont.han(13)).foregroundStyle(LT.Color.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .padding(.bottom, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("history.empty")
    }

    // MARK: 删除、撤销、改名

    @ViewBuilder private var undoBar: some View {
        if let session = store.pendingDeletion {
            UndoCapsule(title: HistoryFormat.listTitle(session), seconds: undoSeconds) { store.undoDeletion() }
                .id(session.id)
                .padding(.bottom, 8)
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// 能反悔多久。开着旁白时要先听完、再找到「撤销」，多留一些。
    private var undoSeconds: Int {
        #if DEBUG
        // 界面测试用：`-LTUndoSeconds 90`，测试机慢，5 秒里走不到搜索页。
        let asked = PreviewWait.seconds("LTUndoSeconds")
        if asked > 0 { return Int(asked) }
        #endif
        return UIAccessibility.isVoiceOverRunning ? 20 : 5
    }

    private func startRenaming(_ id: String) {
        guard let session = store.library.session(id) else { return }
        titleDraft = session.title ?? ""
        titleError = nil
        renaming = session
    }

    private func saveTitle() {
        guard let session = renaming else { return }
        if let error = HistoryLibrary.titleError(titleDraft) {
            // 系统弹窗点按钮就会关，校验不过时带着原因再弹一次。
            titleError = error
            DispatchQueue.main.async { renaming = session }
            return
        }
        store.rename(session.id, to: titleDraft)
        Feel.saved()
        renaming = nil
    }

    /// 先从列表里拿掉，5 秒后真删；期间点「撤销」就放回来，点开别的记录看也不影响。
    private func scheduleDeletion(_ id: String) {
        guard let session = store.library.session(id) else { return }
        store.scheduleDeletion(session, after: undoSeconds)
        Feel.deleted()
        AccessibilityNotification.Announcement("已移除“\(HistoryFormat.listTitle(session))”，\(undoSeconds) 秒后删除"
                                               + (session.audioSeconds == nil ? "" : "，录音也会删掉") + "，可以撤销").post()
    }
}

/// 列表里自己画的一行：不要系统的边距、分隔线和底色。
private struct BareRow: ViewModifier {
    func body(content: Content) -> some View {
        content.listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }
}

/// 一天的标题：「今天 12月27日 星期日」，今天是橙色；下面一条线。吸在顶上时盖住滑过去的记录。
private struct HistoryDayHeader: View {
    let day: Date
    let now: Date
    @Environment(\.archiveUnit) private var u

    var body: some View {
        let calendar = ArchiveData.calendar, isToday = calendar.isDate(day, inSameDayAs: now)
        let isYesterday = calendar.date(byAdding: .day, value: -1, to: now).map { calendar.isDate(day, inSameDayAs: $0) } ?? false
        let year = calendar.component(.year, from: day)
        let date = (year == calendar.component(.year, from: now) ? "" : "\(year)年") + ArchiveData.monthDay(day)
        HStack(alignment: .firstTextBaseline, spacing: 12 * u) {
            ProjectText.mixed(isToday ? "今天" : isYesterday ? "昨天" : date, size: 23 * u, han: .medium)
                .foregroundStyle(isToday ? LT.Color.accent : LT.Color.text)
            ProjectText.mixed(isToday || isYesterday ? "\(date) \(ArchiveData.weekday(day))" : ArchiveData.weekday(day), size: 17.6 * u)
                .foregroundStyle(LT.Color.secondary)
        }
        .lineLimit(1)
        .padding(.top, 13.5 * u)
        .padding(.horizontal, 22 * u)
        .frame(maxWidth: .infinity, minHeight: 61 * u, maxHeight: 61 * u, alignment: .topLeading)
        .overlay(alignment: .bottom) { LT.Color.hairline.frame(height: 1).padding(.horizontal, 16.25 * u) }
        .background(LT.Color.page)
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("history.day")
    }
}

/// 长按浮起来的那张：名字和最后两句（画板 26b）。
private struct HistoryPreview: View {
    let title: String
    let turns: [HistoryTurnRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(LTFont.hanFixed(17, .medium)).foregroundStyle(LT.Color.text)
            if turns.isEmpty { Text("只有录音").font(LTFont.hanFixed(13)).foregroundStyle(LT.Color.secondary) }
            ForEach(turns.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 3) {
                    Text(turns[index].sourceText).font(LTFont.hanFixed(13)).foregroundStyle(LT.Color.secondary)
                    Text(turns[index].translatedText).font(LTFont.hanFixed(16, .medium)).foregroundStyle(LT.Color.text)
                }
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 18)
        .padding(.vertical, 17)
        .frame(width: 329, alignment: .leading)
        .background(LT.Color.card)
    }
}

/// 「已删除「…」 撤销」：图标外面一圈是还剩几秒。
private struct UndoCapsule: View {
    let title: String
    let seconds: Int
    let undo: () -> Void
    @State private var left: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "trash")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(LT.Color.icon)
                .frame(width: 26, height: 26)
                .overlay {
                    if !reduceMotion {
                        Circle().trim(from: 0, to: left)
                            .stroke(LT.Color.icon, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(0.75)
                    }
                }
                .accessibilityHidden(true)
            Text("已删除「\(title)」").font(LTFont.hanFixed(15)).foregroundStyle(LT.Color.text).lineLimit(1).truncationMode(.middle)
            Button(action: undo) {
                Text("撤销")
                    .font(LTFont.hanFixed(14, .bold))
                    .foregroundStyle(LT.Color.onLight)
                    .padding(.horizontal, 15)
                    .frame(height: 36)
                    .background(Capsule(style: .circular).fill(LT.Color.primaryButton))
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(LTPressStyle())
            .accessibilityIdentifier("history.undo")
        }
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .frame(height: 44)
        .background(Capsule(style: .circular).fill(LT.Color.glassOnPage).shadow(color: .black.opacity(0.4), radius: 8, y: 4))
        .padding(.horizontal, 16)
        .onAppear { withAnimation(.linear(duration: Double(seconds))) { left = 0 } }
    }
}

/// 分享菜单里的一项。要分享的文字等菜单打开才拼，列表每次刷新不用先拼好。
struct HistoryShare: View {
    let title: String
    let text: () -> String

    var body: some View {
        ShareLink(item: text()) { Label(title, systemImage: "square.and.arrow.up") }
    }
}

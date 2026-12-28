import SwiftUI
import LiveTransCore

/// 历史记录列表，放在存档的导航栈里（存档顶部栏的列表键、搜索键进来）。结构和文案照师兄安卓端 `ui/history/HistoryPage.kt`：
/// 一列卡片（没有按日期分组），可搜索、改标题、删除（5 秒内可撤销）、清空、分享。外观用系统原生列表。
struct HistoryView: View {
    @ObservedObject var store: HistoryStore

    @State private var query = ""
    @State private var renaming: HistorySessionRecord?
    @State private var titleDraft = ""
    @State private var titleError: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmClear = false

    private var sessions: [HistorySessionRecord] {
        // 和存档搜索页同一套匹配：标题、原文、译文，再加语言名和代号。
        let all = store.library.visibleSessions()
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let hits = needle.isEmpty ? nil : Set(ArchiveSearchView.matches(store.archive.entries,
                                                                        library: store.library, query: needle).map(\.id))
        return all.filter { $0.id != store.pendingDeletion?.id && hits?.contains($0.id) != false }
    }

    var body: some View {
        let sessions = self.sessions
        return List {
            Section {
                ForEach(sessions) { session in
                    NavigationLink(value: ArchiveRoute.record(session.id)) {
                        HistoryRow(session: session)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if !store.isRecording(session.id) {
                            Button("删除会话", role: .destructive) { scheduleDeletion(session) }
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button("编辑标题") { startRenaming(session) }.tint(LT.Color.accent)
                    }
                    .contextMenu {
                        Button("编辑标题", systemImage: "pencil") { startRenaming(session) }
                        HistoryShare(title: "分享会话") { HistoryExport.text(session) }
                        Button(store.isRecording(session.id) ? "正在录音，停下后再删" : "删除会话", systemImage: "trash", role: .destructive) {
                            scheduleDeletion(session)
                        }
                        .disabled(store.isRecording(session.id))
                    }
                    .accessibilityIdentifier("history.row")
                }
            } footer: {
                Text(footerText)
            }
        }
        .overlay { if sessions.isEmpty { emptyState } }
        .animation(.default, value: store.pendingDeletion?.id)
        .searchable(text: $query, prompt: "搜索标题、原文、译文或语言")
        .navigationTitle("历史")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if !query.isEmpty {
                        HistoryShare(title: "分享搜索结果") { HistoryExport.text(sessions) }
                    }
                    HistoryShare(title: "分享全部历史") { store.sharedText }
                    Button("清空历史", role: .destructive) { confirmClear = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(store.library.visibleSessions().isEmpty)
                .accessibilityLabel("更多")
            }
        }
        .safeAreaInset(edge: .bottom) { undoBar }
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
        .task { await store.sync() }
    }

    private var footerText: String {
        switch store.syncState {
        case .synced: return "记录保存在本机，并已同步到云端。"
        case .syncing: return "正在同步云端历史…"
        case .full: return "记录保存在本机。云端历史已满，新的还没同步，删除一些旧记录后会自动补上。"
        case .failed(let message): return "记录保存在本机。\(message)"
        case .idle, .unavailable: return "记录保存在本机。"
        }
    }

    @ViewBuilder private var emptyState: some View {
        if !query.isEmpty {
            ContentUnavailableView("没有找到结果", systemImage: "magnifyingglass",
                                   description: Text("没有找到与“\(query)”相关的记录"))
        } else if let note = store.cloudNote {
            ContentUnavailableView("本机还没有记录", systemImage: "icloud", description: Text(note))
        } else {
            ContentUnavailableView("暂无本机记录", systemImage: "clock.arrow.circlepath",
                                   description: Text("完成一次翻译后，记录会保存在这里。"))
        }
    }

    @ViewBuilder private var undoBar: some View {
        if let pendingDeletion = store.pendingDeletion {
            HStack {
                Text(undoText(pendingDeletion))
                    .font(.subheadline)
                    .lineLimit(2)
                Spacer()
                Button("撤销") { store.undoDeletion() }
                .bold()
                .accessibilityIdentifier("history.undo")
            }
            .padding()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal)
            .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// 能反悔多久。开着旁白时要先听完、再找到「撤销」，多留一些。
    private var undoSeconds: Int { UIAccessibility.isVoiceOverRunning ? 20 : 5 }

    private func undoText(_ session: HistorySessionRecord) -> String {
        "已移除“\(session.displayTitle)”，\(undoSeconds) 秒后删除\(session.audioSeconds == nil ? "" : "，录音也会删掉")"
    }

    private func startRenaming(_ session: HistorySessionRecord) {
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
    private func scheduleDeletion(_ session: HistorySessionRecord) {
        store.scheduleDeletion(session, after: undoSeconds)
        Feel.deleted()
        AccessibilityNotification.Announcement(undoText(session) + "，可以撤销").post()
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

private struct HistoryRow: View {
    let session: HistorySessionRecord
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(session.displayTitle)
                .font(.headline)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            Text(AccountFormat.shortDate(session.createdAt))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(HistoryFormat.pairs(session))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Text("\(session.turns.count) 条记录")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}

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
    @State private var pendingDeletion: HistorySessionRecord?
    @State private var deletionTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmClear = false

    private var sessions: [HistorySessionRecord] {
        // 和存档搜索页同一套匹配：标题、原文、译文，再加语言名和代号。
        let all = store.library.visibleSessions()
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let hits = needle.isEmpty ? nil : Set(ArchiveSearchView.matches(ArchiveData.entries(store.library),
                                                                        library: store.library, query: needle).map(\.id))
        return all.filter { $0.id != pendingDeletion?.id && hits?.contains($0.id) != false }
    }

    var body: some View {
        List {
            Section {
                ForEach(sessions) { session in
                    NavigationLink(value: session.id) {
                        HistoryRow(session: session)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("删除会话", role: .destructive) { scheduleDeletion(session) }
                    }
                    .swipeActions(edge: .leading) {
                        Button("编辑标题") { startRenaming(session) }.tint(LT.Color.accent)
                    }
                    .contextMenu {
                        Button("编辑标题", systemImage: "pencil") { startRenaming(session) }
                        ShareLink(item: HistoryExport.text(session)) { Label("分享会话", systemImage: "square.and.arrow.up") }
                        Button("删除会话", systemImage: "trash", role: .destructive) { scheduleDeletion(session) }
                    }
                    .accessibilityIdentifier("history.row")
                }
            } footer: {
                Text(footerText)
            }
        }
        .overlay { emptyState }
        .searchable(text: $query, prompt: "搜索标题、原文、译文或语言")
        .navigationTitle("历史")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: String.self) { id in
            HistoryDetailView(store: store, sessionId: id)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if !query.isEmpty {
                        ShareLink("分享搜索结果", item: HistoryExport.text(sessions))
                    }
                    ShareLink("分享全部历史", item: HistoryExport.text(store.library.visibleSessions()))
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
                commitPendingDeletion()
                store.deleteAll()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这台手机上的记录和录音都会删除，已同步到云端的也会在联网后删除，无法恢复。")
        }
        .task { await store.sync() }
        .onDisappear { commitPendingDeletion() }
        // 退到后台后 App 可能直接被系统关掉，等着删的先删掉。
        .onChange(of: scenePhase) { _, phase in if phase == .background { commitPendingDeletion() } }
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
        if sessions.isEmpty {
            if query.isEmpty {
                ContentUnavailableView("暂无本机记录", systemImage: "clock.arrow.circlepath",
                                       description: Text("完成一次翻译后，记录会保存在这里。"))
            } else {
                ContentUnavailableView("没有找到结果", systemImage: "magnifyingglass",
                                       description: Text("没有找到与“\(query)”相关的记录"))
            }
        }
    }

    @ViewBuilder private var undoBar: some View {
        if let pendingDeletion {
            HStack {
                Text(undoText(pendingDeletion))
                    .font(.subheadline)
                    .lineLimit(2)
                Spacer()
                Button("撤销") {
                    deletionTask?.cancel()
                    self.pendingDeletion = nil
                }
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
        "已移除“\(session.displayTitle)”，\(undoSeconds) 秒后删除"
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
        renaming = nil
    }

    /// 先从列表里拿掉，5 秒后真删；期间点「撤销」就放回来。再删别的会话时，上一条立刻删掉。
    private func scheduleDeletion(_ session: HistorySessionRecord) {
        commitPendingDeletion()
        withAnimation { pendingDeletion = session }
        AccessibilityNotification.Announcement(undoText(session) + "，可以撤销").post()
        deletionTask = Task {
            try? await Task.sleep(for: .seconds(undoSeconds))
            guard !Task.isCancelled else { return }
            commitPendingDeletion()
        }
    }

    private func commitPendingDeletion() {
        deletionTask?.cancel()
        deletionTask = nil
        guard let session = pendingDeletion else { return }
        store.delete(session.id)
        withAnimation { pendingDeletion = nil }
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

/// 一次会话的全部记录：每轮「源 → 目标」，下面原文、译文（译文字号更大）。
struct HistoryDetailView: View {
    @ObservedObject var store: HistoryStore
    let sessionId: String

    var body: some View {
        if let session = store.library.session(sessionId) {
            List {
                Section {
                    Text("\(AccountFormat.shortDate(session.createdAt)) · \(HistoryFormat.pairs(session))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach(session.turns) { turn in
                    Section("\(HistoryFormat.language(turn.sourceLanguage)) → \(HistoryFormat.language(turn.targetLanguage))") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("原文").font(.caption).foregroundStyle(.secondary)
                            Text(turn.sourceText).textSelection(.enabled).spoken(turn.sourceText, in: turn.sourceLanguage)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("译文").font(.caption).foregroundStyle(.secondary)
                            Text(turn.translatedText)
                                .font(.title3)
                                .foregroundStyle(LT.Color.accentLight)
                                .textSelection(.enabled)
                                .spoken(turn.translatedText, in: turn.targetLanguage)
                        }
                    }
                }
            }
            .navigationTitle(session.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: HistoryExport.text(session)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("分享会话")
                }
            }
        } else {
            ContentUnavailableView("这条记录已删除", systemImage: "trash")
        }
    }
}

import SwiftUI
import LiveTransCore

/// 菜单里长按一条记录或一个项目，弹出几件能做的事（2026-12-28 Ralph 定，样子参照 ChatGPT：被按的那一行浮起来，菜单贴着它）。
/// 弹出、压暗、震动都是系统的长按菜单。删除、改标题、移动都走 `HistoryStore`，联网后同步到云端。
@MainActor @Observable final class MenuErrand {
    struct Moving: Identifiable { let id: String }

    /// 正在处理的那一条、那个项目。弹窗收走时字还在，所以不清。
    private(set) var record: HistorySessionRecord?
    private(set) var project: HistoryProject?
    var isRenaming = false
    var isDeleting = false
    var isDeletingProject = false
    var moving: Moving?
    var editing: HistoryProject?
    var title = ""
    private(set) var titleError: String?

    func rename(_ session: HistorySessionRecord) {
        record = session
        title = session.title ?? ""
        titleError = nil
        isRenaming = true
    }

    func delete(_ session: HistorySessionRecord) {
        record = session
        isDeleting = true
        Feel.readyToDelete()
    }

    func delete(_ project: HistoryProject) {
        self.project = project
        isDeletingProject = true
        Feel.readyToDelete()
    }

    func saveTitle(to history: HistoryStore) {
        guard let record else { return }
        if let error = HistoryLibrary.titleError(title) {
            // 系统弹窗点按钮就会关，校验不过时带着原因再弹一次。
            titleError = error
            DispatchQueue.main.async { self.isRenaming = true }
            return
        }
        history.rename(record.id, to: title)
        Feel.saved()
    }
}

/// 一条记录能做的事，和记录详情「…」里的一样。
struct MenuRecordItems: View {
    let history: HistoryStore
    let session: HistorySessionRecord
    let errand: MenuErrand

    var body: some View {
        let isRecording = history.isRecording(session.id)
        Button("编辑标题", systemImage: "pencil") { errand.rename(session) }
        Button("移到项目", systemImage: "folder") { errand.moving = .init(id: session.id) }
        HistoryShare(title: "分享会话") { HistoryExport.text(session) }
        Button(isRecording ? "正在录音，停下后再删" : "删除会话", systemImage: "trash", role: .destructive) { errand.delete(session) }
            .disabled(isRecording)
    }
}

/// 一个项目能做的事。
struct MenuProjectItems: View {
    let project: HistoryProject
    let errand: MenuErrand
    let onNewTranslation: () -> Void

    var body: some View {
        Button("在此项目新建翻译", systemImage: "square.and.pencil", action: onNewTranslation)
        Button("编辑项目", systemImage: "slider.horizontal.3") { errand.editing = project }
        Button("删除项目", systemImage: "trash", role: .destructive) { errand.delete(project) }
    }
}

/// 删除前问的那一句，指着被按的那一行（2026-12-28 Ralph 看 ChatGPT 定）。只有一个删除键，点别处就是取消。
/// 用系统的确认弹窗：iOS 26 是从那一行长出来的气泡；更早的系统从屏幕底下出来，自己带「取消」。
struct MenuAsk {
    let title: LocalizedStringKey
    let verb: LocalizedStringKey
    let note: String?
    let isPresented: Binding<Bool>
    let delete: () -> Void
}

extension MenuErrand {
    func asks(_ session: HistorySessionRecord, in history: HistoryStore) -> MenuAsk {
        let isAsked = { self.isDeleting && self.record?.id == session.id }
        // 先读一次，变了这一行才会跟着重画；弹窗每次问的都是现在，不是建这一行时的。
        _ = isAsked()
        return MenuAsk(title: "删除会话？", verb: "删除会话", note: HistoryFormat.deletionNote(session),
                isPresented: Binding { isAsked() } set: { if !$0 { self.isDeleting = false } }) {
            history.delete(session.id)
            Feel.deleted()
        }
    }

    func asks(_ project: HistoryProject, in history: HistoryStore) -> MenuAsk {
        let kept = history.library.sessions(inProject: project.id).count
        let isAsked = { self.isDeletingProject && self.project?.id == project.id }
        _ = isAsked()
        return MenuAsk(title: "删除项目？", verb: "删除项目", note: kept > 0 ? "里面的 \(kept) 条记录会保留。" : nil,
                       isPresented: Binding { isAsked() } set: { if !$0 { self.isDeletingProject = false } }) {
            history.deleteProject(project.id)
            Feel.deleted()
        }
    }
}

/// 长按以后要填的。
struct MenuErrandCovers: ViewModifier {
    @Bindable var errand: MenuErrand
    let history: HistoryStore

    func body(content: Content) -> some View {
        content
            .alert("编辑标题", isPresented: $errand.isRenaming) {
                TextField("会话标题", text: $errand.title)
                Button("保存标题") { errand.saveTitle(to: history) }
                Button("取消", role: .cancel) {}
            } message: {
                if let error = errand.titleError { Text(error) }
            }
            .sheet(item: $errand.moving) { MoveToProjectSheet(store: history, sessionId: $0.id) }
            .sheet(item: $errand.editing) { project in ProjectEditorSheet(store: history, project: project) { _ in } }
    }
}

/// 让一行能长按。浮起来的那一条自己有底，盖得住后面的字；它不跟着菜单的动作走，所以单独画一份。
struct MenuHold<Lifted: View>: ViewModifier {
    let items: (() -> AnyView)?
    let asks: MenuAsk?
    let unit: CGFloat
    @ViewBuilder let lifted: () -> Lifted

    @ViewBuilder func body(content: Content) -> some View {
        if let items, let asks {
            content
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: SideMenuLayout.glowRadius * unit, style: .continuous))
                .contextMenu(menuItems: items) { lifted().background(LT.Color.pressed) }
                .confirmationDialog(asks.title, isPresented: asks.isPresented, titleVisibility: .visible) {
                    Button(asks.verb, role: .destructive, action: asks.delete)
                } message: {
                    if let note = asks.note { Text(note) }
                }
        } else {
            content
        }
    }
}

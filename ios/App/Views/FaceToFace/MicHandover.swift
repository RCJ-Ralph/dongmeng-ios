import SwiftUI
import LiveTransCore

/// 两个人交接：对方还没松手就先按住了话筒，等对方一松手就开始收这一方，不用抬手重按。
struct MicHandover: ViewModifier {
    let held: SubtitleTranscript.Side?
    @Binding var waiting: SubtitleTranscript.Side?
    let start: (SubtitleTranscript.Side) -> Void

    func body(content: Content) -> some View {
        content.onChange(of: held) { _, held in
            guard held == nil, let side = waiting else { return }
            waiting = nil
            start(side)
        }
    }
}

/// 旁白开着时，出错的提示要念出来；胶囊只是换样子，旁白不会自己念。
struct NoticeSpeaker: ViewModifier {
    let notice: CapsuleNotice?
    let reminder: Int
    /// 小键开着、正在进出专注，胶囊还等着。
    var isHeld = false
    /// 小键开着：键会亮边，不能只靠颜色，先说一声（2026-12-27 做进 App，建议，待 Ralph 确认）。
    var isOpen = false
    @State private var isWaiting = false

    func body(content: Content) -> some View {
        content
            .onChange(of: notice) { _, _ in speak() }
            .onChange(of: reminder) { _, _ in speak() }
            .onChange(of: isHeld) { _, isHeld in
                if !isHeld, isWaiting { speak() }
            }
    }

    private func speak() {
        isWaiting = false
        guard let notice, notice.tone == .warning || notice.tone == .danger else { return }
        isWaiting = isHeld
        if isHeld, !isOpen { return }
        AccessibilityNotification.Announcement(isHeld ? "有一条提示" : notice.text).post()
    }
}

import SwiftUI

/// 没取到的那几项：回到 App、网络恢复时再取一次，不用用户退出去再进。已经取到的不动。
private struct RetriesWhenBack: ViewModifier {
    let isMissing: Bool
    let retry: () async -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { again() }
            }
            .onReceive(NotificationCenter.default.publisher(for: HistoryStore.cameOnline)) { _ in again() }
    }

    private func again() {
        guard isMissing else { return }
        Task { await retry() }
    }
}

extension View {
    /// `isMissing`：这一页有没有没取到的。
    func retriesWhenBack(_ isMissing: Bool, _ retry: @escaping () async -> Void) -> some View {
        modifier(RetriesWhenBack(isMissing: isMissing, retry: retry))
    }
}

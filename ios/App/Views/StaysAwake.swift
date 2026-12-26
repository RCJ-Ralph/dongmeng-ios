import SwiftUI
import UIKit

/// 用着的时候不自动熄屏：手机放在两个人中间，说话的间隙一长，系统就会锁屏，对方还得等人解锁。
/// 正在收音时一直亮着；对话开着没人说话，过 5 分钟就交还给系统，免得忘了关把电耗光。
struct StaysAwake: ViewModifier {
    /// 正在收音。
    let isBusy: Bool
    /// 对话还开着，或者正在录音。
    let isOpen: Bool
    /// 最近一句；多一句就重新计时。
    let latest: UUID?

    @State private var isResting = false
    private static let limit: TimeInterval = 300

    private struct Activity: Equatable {
        var isBusy, isOpen: Bool
        var latest: UUID?
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isBusy || (isOpen && !isResting), initial: true) { _, stays in
                UIApplication.shared.isIdleTimerDisabled = stays
            }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .task(id: Activity(isBusy: isBusy, isOpen: isOpen, latest: latest)) {
                isResting = false
                guard isOpen, !isBusy else { return }
                try? await Task.sleep(for: .seconds(Self.limit))
                guard !Task.isCancelled else { return }
                isResting = true
            }
    }
}

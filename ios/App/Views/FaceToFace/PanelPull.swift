import SwiftUI

/// 手指正把控制面板往上拉、往下推：推多少走多少，松手才弹到位（画板「自定义」第四台手机）。
/// 每帧都变，只让跟着面板走的小块去读，整页不跟着重算。
@MainActor @Observable final class PanelPull {
    /// 面板这一刻在哪：0 是一条，1 是完整转盘。nil 是手指没在推。
    var share: CGFloat?

    /// 从一条到完整转盘，手指走这么远（393 画板）。
    private static let reach: CGFloat = 154

    /// `isOpen`：手指没在推时面板该开着。
    func progress(isOpen: Bool) -> CGFloat { share ?? (isOpen ? 1 : 0) }

    /// 从 `start` 起往上推了 `rise`（画板单位），推过头有一点点余量。
    func move(from start: CGFloat, rise: CGFloat) {
        let p = start + rise / Self.reach
        share = p > 1 ? 1 + (1 - exp(-(p - 1) * 2)) * 0.08 : max(0, p)
    }

    /// 松手后停在哪边：位置加上甩出去的一小段。`rise`：每秒往上多少。
    func opens(rise: CGFloat, past half: CGFloat) -> Bool { (share ?? 0) + rise / Self.reach * 0.12 > half }

    /// 松手时的速度，给弹簧接着用。
    func speed(rise: CGFloat, to end: CGFloat) -> CGFloat {
        let rest = end - (share ?? end)
        return abs(rest) < 0.01 ? 0 : max(-20, min(20, rise / Self.reach / rest))
    }
}

/// 跟着面板一起弯的小块：手指推着时跟手，别的时候跟着弹簧。
struct PanelBending<Content: View>: View {
    let pull: PanelPull
    let isOpen: Bool
    let ring: CGFloat
    @ViewBuilder let content: (CGFloat, CGFloat) -> Content

    var body: some View { Bending(progress: pull.progress(isOpen: isOpen), ring: ring, content: content) }
}

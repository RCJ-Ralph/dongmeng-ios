import SwiftUI
import LiveTransCore

/// 状态胶囊：左边图标、中间文字、右边白色按键；要点的提示都用这一种（画板「我方状态胶囊 · 状态规范」，2026-12-25 Ralph 定稿）。
///
/// 高 44，和菜单键一样；白键高 36，上、下、右各留 4。`isCollapsed` 时收成 44 的圆，只剩图标，右边缘不动。
struct NoticeCapsule: View {
    var notice: CapsuleNotice
    var isCollapsed = false
    var onAction: () -> Void = {}
    /// 点文字看原因和错误代码；没有更多可说时是 nil。
    var onDetails: (() -> Void)?
    var onExpand: () -> Void = {}

    private enum L {
        static let height: CGFloat = 44
        static let icon: CGFloat = 20
        static let iconLeading: CGFloat = 12
        static let iconGap: CGFloat = 8
        static let keyHeight: CGFloat = 36
        static let keyInset: CGFloat = 4
        static let keyPadding: CGFloat = 15
        static let keyGap: CGFloat = 12
        static let trailing: CGFloat = 16
    }

    private var isMeter: Bool {
        if case .usage = notice.icon { return true }
        return false
    }

    /// 图标这一格多宽：圆里和胶囊里大小不一样的，跟着收放一起变。
    private var iconSize: CGFloat {
        switch notice.icon {
        case .usage: isCollapsed ? 44 : 36
        case .spinner: isCollapsed ? 26 : 22
        default: L.icon
        }
    }

    private var leading: CGFloat {
        if isCollapsed { return (L.height - iconSize) / 2 }
        return isMeter ? L.keyInset : L.iconLeading
    }

    private var trailing: CGFloat {
        if isCollapsed { return (L.height - iconSize) / 2 }
        return notice.actionTitle == nil ? L.trailing : L.keyInset
    }

    var body: some View {
        HStack(spacing: 0) {
            icon
            CapsuleReveal(progress: isCollapsed ? 0 : 1) {
                HStack(spacing: L.keyGap) {
                    text
                    if let title = notice.actionTitle { key(title) }
                }
                .padding(.leading, isMeter ? 10 : L.iconGap)
                .frame(height: L.height)
            }
            .clipped()
            .opacity(isCollapsed ? 0 : 1)
            .allowsHitTesting(!isCollapsed)
            .accessibilityHidden(isCollapsed)
        }
        .padding(.leading, leading)
        .padding(.trailing, trailing)
        .frame(height: L.height)
        .background { CapsuleGlass(showsEdge: !(isCollapsed && isMeter)) }
        .overlay {
            if isCollapsed {
                Button(action: onExpand) { Color.clear.contentShape(Circle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(notice.text)
                    .accessibilityHint("展开")
                    .accessibilityIdentifier("capsule.notice.circle")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capsule.notice")
    }

    private var icon: some View {
        Group {
            switch notice.icon {
            case .spinner: CapsuleSpinner(size: iconSize)
            case .usage(let percent): UsageMeter(percent: percent, color: notice.tone.color, size: iconSize)
            default: CapsuleIcon(icon: notice.icon, color: notice.tone.color).frame(width: iconSize, height: iconSize)
            }
        }
        .accessibilityHidden(true)
    }

    private var label: some View {
        // 服务器原话可能很长：先缩到 0.8，再长就截断，全文在点开的弹窗里。
        Text(notice.text)
            .font(LTFont.han(15, .medium))
            .foregroundStyle(LT.Color.text)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(height: L.height)
            .contentShape(Rectangle())
    }

    @ViewBuilder private var text: some View {
        if let onDetails {
            Button(action: onDetails) { label }
                .buttonStyle(.plain)
                .accessibilityLabel(notice.text)
                .accessibilityHint("查看详情")
                .accessibilityIdentifier("capsule.notice.text")
        } else {
            label
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(notice.text)
                .accessibilityIdentifier("capsule.notice.text")
        }
    }

    private func key(_ title: String) -> some View {
        Button(action: onAction) {
            Text(title)
                .font(LTFont.han(14, .bold))
                .foregroundStyle(LT.Color.onLight)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, L.keyPadding)
                .frame(height: L.keyHeight)
                .background(Capsule().fill(LT.Color.primaryButton))
                .contentShape(Capsule().inset(by: -L.keyInset))
        }
        .buttonStyle(LTPressStyle())
        .accessibilityIdentifier("capsule.notice.action")
    }
}

/// 胶囊停留多久。截图和界面测试用 `-LTNoticeIdle 60` 放长。
enum NoticeTiming {
    private static let override: Double? = {
        #if DEBUG || PREVIEW_BYPASS
        let value = UserDefaults.standard.double(forKey: "LTNoticeIdle")
        if value > 0 { return value }
        if LaunchScreen.name?.hasPrefix("main-notice") == true { return 600 }
        #endif
        return nil
    }()

    /// 多久没人碰就收成圆。
    static var idle: Double { override ?? 4 }
    /// 「录音已保存到本机」多久后消失。
    static var saved: Double { override ?? 2 }
}

/// 会自己收成圆的胶囊：弹出来 4 秒没人碰就收，点圆再展开。用旁白时不收。
struct CollapsingNotice: View {
    var notice: CapsuleNotice
    /// 数字一变就重新展开、重新计时：按了用不了的话筒，要让人看到原因。
    var reminder = 0
    var onAction: () -> Void
    var onDetails: (() -> Void)?

    @State private var isCollapsed = false
    /// 已经弹过一次的用量提醒；让位给别的状态之后回来，直接是圆。
    @State private var shownUsage: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct IdleKey: Equatable {
        var text: String
        var isCollapsed: Bool
        var reminder: Int
    }

    private var isUsage: Bool {
        if case .usage = notice.icon { return true }
        return false
    }

    var body: some View {
        NoticeCapsule(notice: notice, isCollapsed: isCollapsed, onAction: {
            // 账户已停用：知道了以后只收成圆，提醒还在。去设置也一样，没改权限回来还看得到。
            if notice.staysAfterDismiss || notice.action == .openSettings { setCollapsed(true) }
            if !notice.staysAfterDismiss { onAction() }
        }, onDetails: onDetails, onExpand: { setCollapsed(false) })
        .onChange(of: notice.text) { _, text in
            setCollapsed(isUsage && notice.collapses && shownUsage == text)
        }
        .onChange(of: reminder) { _, _ in setCollapsed(false) }
        .task(id: IdleKey(text: notice.text, isCollapsed: isCollapsed, reminder: reminder)) {
            if isUsage { shownUsage = notice.text }
            guard notice.collapses, !isCollapsed, !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(NoticeTiming.idle))
            guard !Task.isCancelled else { return }
            setCollapsed(true)
        }
    }

    private func setCollapsed(_ collapsed: Bool) {
        guard isCollapsed != collapsed else { return }
        withAnimation(LT.Motion.settle(reduceMotion, 0.42)) { isCollapsed = collapsed }
    }
}

/// 里面的内容按 `progress` 露出多宽；内容自己不压缩、不重排。
private struct CapsuleReveal: Layout {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let size = subviews.first?.sizeThatFits(proposal) else { return .zero }
        return CGSize(width: size.width * min(1, max(0, progress)), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: proposal)
    }
}

/// 胶囊的玻璃底：底下垫页面底色，字幕滚到后面也不透上来；边从左上亮到右下。
struct CapsuleGlass: View {
    var showsEdge = true

    var body: some View {
        let shape = Capsule(style: .circular)
        shape.fill(LT.Color.page)
            .shadow(color: .black.opacity(0.3), radius: 9, y: 6)
            .shadow(color: .black.opacity(0.24), radius: 1.5, y: 1)
            .overlay {
                shape.fill(LinearGradient(colors: [LT.Color.text.opacity(0.22), LT.Color.text.opacity(0.17)],
                                          startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                GeometryReader { proxy in
                    shape.strokeBorder(Self.edge(proxy.size), lineWidth: 0.75)
                }
                .opacity(showsEdge ? 1 : 0)
            }
    }

    /// 画板上是 112° 的线性渐变，起止点按宽高换算。
    private static func edge(_ size: CGSize) -> LinearGradient {
        let w = max(size.width, 1), h = max(size.height, 1)
        let dx: CGFloat = 0.9272, dy: CGFloat = 0.3746
        let half = (w * dx + h * dy) / 2
        return LinearGradient(stops: [
            .init(color: .white.opacity(0.42), location: 0),
            .init(color: .white.opacity(0.20), location: 0.28),
            .init(color: .white.opacity(0.10), location: 0.58),
            .init(color: .white.opacity(0.30), location: 1),
        ], startPoint: UnitPoint(x: 0.5 - half * dx / w, y: 0.5 - half * dy / h),
           endPoint: UnitPoint(x: 0.5 + half * dx / w, y: 0.5 + half * dy / h))
    }
}

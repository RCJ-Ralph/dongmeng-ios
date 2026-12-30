import SwiftUI

/// 设置首页和二级页共用的尺寸与组件。数值都是 393pt 屏上的，只乘「屏幕宽 / 393」（`settingsUnit`）。
/// 尺寸参考 Claude iOS 设置页（Ralph 2026-12-16 指定），和 532 原稿 13:204 ×393/532 只差 1～2pt。
enum SettingsMetrics {
    static let margin: CGFloat = 16
    static let cardWidth: CGFloat = 361
    /// 卡片圆角和用量页、项目页统一（CardRadius，393 屏 26pt）。原来按 Claude 设置页是 24。
    static let radius: CGFloat = CardRadius.at393
    static let rowHeight: CGFloat = 50
    static let icon: CGFloat = 20
    /// 图标左缘、文字左缘，都从卡片左缘量；没有图标的行文字从 iconX 起。
    static let iconX: CGFloat = 17
    static let textX: CGFloat = 55
    static let chevron: CGFloat = 22
    static let chevronRight: CGFloat = 14
    static let valueGap: CGFloat = 8
    static let lineInset: CGFloat = 15
    static let title: CGFloat = 17
    static let value: CGFloat = 17
    static let detail: CGFloat = 13
    static let header: CGFloat = 13
    /// 卡底 → 分组标题顶 20，分组标题底 → 卡顶 8；没有标题时卡与卡之间 24。
    static let headerTop: CGFloat = 20
    static let headerGap: CGFloat = 8
    static let cardGap: CGFloat = 24
    static let close: CGFloat = 44
    /// 全屏打开：关闭键中心离安全区顶 23，和存档、项目几页同一行（2026-12-28 Ralph：设置也全屏）。
    static let closeTop: CGFloat = 1
    /// 画板上标题正中到内容是 28.5，系统导航栏 iOS 26 是 32.5、以前是 22.5：内容往上收或往下让，到同一个高度。
    static let lift: CGFloat = {
        if #available(iOS 26.0, *) { return -4 }
        return 6
    }()
}

private struct SettingsUnitKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    /// 屏幕宽 / 393。
    var settingsUnit: CGFloat {
        get { self[SettingsUnitKey.self] }
        set { self[SettingsUnitKey.self] = newValue }
    }
}

private typealias M = SettingsMetrics

/// 分组：可选标题 + 一张卡片 + 可选脚注。
struct SettingsSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content
    @Environment(\.settingsUnit) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title)
                    .font(LTFont.hanFixed(M.header * u, .bold))
                    .foregroundStyle(LT.Color.secondary)
                    .frame(height: M.header * 1.2 * u, alignment: .leading)
                    .padding(.leading, (M.margin + M.iconX) * u)
                    .padding(.top, M.headerTop * u)
                    .padding(.bottom, M.headerGap * u)
                    .accessibilityAddTraits(.isHeader)
            } else {
                Color.clear.frame(height: M.cardGap * u)
            }
            VStack(spacing: 0) { content }
                .frame(width: M.cardWidth * u)
                .background(RoundedRectangle(cornerRadius: M.radius * u, style: .continuous).fill(LT.Color.card))
                .padding(.leading, M.margin * u)
            if let footer {
                Text(footer)
                    .font(LTFont.hanFixed(M.detail * u))
                    .foregroundStyle(LT.Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: (M.cardWidth - 2 * M.iconX) * u, alignment: .leading)
                    .padding(.leading, (M.margin + M.iconX) * u)
                    .padding(.top, 8 * u)
            }
        }
        .edgeBlurred()
    }
}

/// 一行：可选图标、标题、可选右侧值、可选箭头。点击由外面的 NavigationLink / Button 处理。
struct SettingsRow: View {
    var title: String
    var value: String? = nil
    /// 右边不写字、画一个小图标（17 见方）；旁白仍读 `value`。
    var valueIcon: AnyView? = nil
    var icon: AnyView? = nil
    var titleColor: Color = LT.Color.text
    var chevron = true
    @Environment(\.settingsUnit) private var u

    var body: some View {
        HStack(spacing: 0) {
            if let icon {
                icon.frame(width: M.icon * u, height: M.icon * u)
                    .padding(.leading, M.iconX * u)
                    .padding(.trailing, (M.textX - M.iconX - M.icon) * u)
            } else {
                Color.clear.frame(width: M.iconX * u, height: 1)
            }
            ProjectText.mixed(title, size: M.title * u, latin: true)
                .foregroundStyle(titleColor)
                .lineLimit(1)
            Spacer(minLength: 8 * u)
            if let value, let valueIcon {
                valueIcon
                    .frame(width: 17 * u, height: 17 * u)
                    .accessibilityElement()
                    .accessibilityLabel(value)
                    .padding(.trailing, chevron ? M.valueGap * u : 0)
            } else if let value {
                ProjectText.mixed(value, size: M.value * u, latin: true)
                    .foregroundStyle(LT.Color.value)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.trailing, chevron ? M.valueGap * u : 0)
            }
            if chevron {
                FigmaIcon.chevronRight()
                    .frame(width: M.chevron * u, height: M.chevron * u)
                    .padding(.trailing, M.chevronRight * u)
            } else {
                Color.clear.frame(width: M.iconX * u, height: 1)
            }
        }
        .frame(height: M.rowHeight * u)
        .contentShape(Rectangle())
    }
}

/// 一行：图标、标题、右边一个开关（画板 51×31，圆点 27，离卡边 14）。
struct SettingsToggleRow: View {
    var title: String
    var icon: AnyView
    @Binding var isOn: Bool
    @Environment(\.settingsUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SettingsRow(title: title, icon: icon, chevron: false)
            .overlay(alignment: .trailing) {
                Button { isOn.toggle() } label: {
                    Capsule()
                        .fill(isOn ? LT.Color.success : LT.Color.switchOff)
                        .overlay(alignment: .leading) {
                            Circle()
                                .fill(.white)
                                .shadow(color: .black.opacity(0.25), radius: 3 * u, y: 2 * u)
                                .frame(width: 27 * u, height: 27 * u)
                                .offset(x: (isOn ? 22 : 2) * u)
                        }
                        .frame(width: 51 * u, height: 31 * u)
                        .padding(.horizontal, M.chevronRight * u)
                        .frame(height: M.rowHeight * u)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .animation(reduceMotion ? nil : .timingCurve(0.3, 1.2, 0.5, 1, duration: 0.28), value: isOn)
            }
            .accessibilityRepresentation { Toggle(title, isOn: $isOn) }
    }
}

/// 两行：标题 + 小字说明，右侧可选值。用于设备、使用记录。
struct SettingsDetailRow: View {
    var title: String
    var detail: String
    var value: String? = nil
    @Environment(\.settingsUnit) private var u

    var body: some View {
        HStack(spacing: 8 * u) {
            VStack(alignment: .leading, spacing: 3 * u) {
                ProjectText.mixed(title, size: M.title * u, latin: true)
                    .foregroundStyle(LT.Color.text)
                    .lineLimit(1)
                ProjectText.mixed(detail, size: M.detail * u, latin: true)
                    .foregroundStyle(LT.Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let value {
                ProjectText.mixed(value, size: M.value * u, latin: true)
                    .foregroundStyle(LT.Color.value)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, M.iconX * u)
        .padding(.vertical, 11 * u)
        .frame(minHeight: M.rowHeight * u)
    }
}

/// 卡片里的转圈，居中。
struct CardSpinner: View {
    var body: some View {
        SystemSpot { ProgressView().tint(LT.Color.secondary) }
            .frame(width: 20, height: 20)
            .frame(maxWidth: .infinity)
            .accessibilityElement()
            .accessibilityLabel("正在加载")
    }
}

/// 卡片里的提示文字（加载中、空、出错）。
struct SettingsNote: View {
    var text: String?
    @Environment(\.settingsUnit) private var u

    var body: some View {
        Group {
            if let text {
                Text(text)
                    .font(LTFont.hanFixed(15 * u))
                    .foregroundStyle(LT.Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                CardSpinner()
            }
        }
        .padding(.horizontal, M.iconX * u)
        .padding(.vertical, 15 * u)
        .frame(minHeight: M.rowHeight * u)
    }
}

/// 行间分隔线：有图标的行从文字左缘起，没图标的从 iconX 起。
struct SettingsDivider: View {
    var leading: CGFloat = SettingsMetrics.textX
    @Environment(\.settingsUnit) private var u

    var body: some View {
        LT.Color.divider
            .frame(height: 1)
            .padding(.leading, leading * u)
            .padding(.trailing, M.lineInset * u)
    }
}

/// 二级页外壳：系统导航栏（保留左滑返回和读屏），底色同设置首页，内容是分组卡片。
struct SettingsPage<Content: View>: View {
    var title: String
    /// 第一张卡上面没有分组标题的页面，再往上收这么多（393 画板）。
    var tuck: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    content
                    Color.clear.frame(height: 32)
                }
                .frame(width: proxy.size.width, alignment: .leading)
                .padding(.top, SettingsMetrics.lift - tuck * proxy.size.width / 393)
            }
            .environment(\.settingsUnit, proxy.size.width / 393)
            .edgeBar(proxy.size.width / 393)
        }
        .background(LT.Color.page.ignoresSafeArea())
        .settingsTitle(title)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .settingsBackButton()
    }
}

extension View {
    /// 二级页顶上的标题：画板是 17 号粗体思源黑体；系统自己的那一份还留着，给返回键和旁白用。
    /// 用量几页的画板（第 21 条）是中等粗细，单独传。
    func settingsTitle(_ title: String, weight: LTFont.HanWeight = .bold) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(LTFont.hanFixed(17, weight))
                        .foregroundStyle(LT.Color.text)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }
}

/// 二级页的返回键：44pt 圆形，浅灰半透明底 + 细边，白色 ‹（画布「返回」按钮）。
/// iOS 26 的系统返回键本来就是这个样子，直接用系统的；更早的系统把蓝色「‹ 上一页」换成这个圆钮。
/// 只在被推进来的页面上换（栈底的页面没有返回键）；左滑返回见 SwipeBack.swift。
struct SettingsBackButton: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else if isPresented {
            content
                .navigationBarBackButtonHidden(true)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(LT.Color.text)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(LT.Color.text.opacity(0.12)))
                                .overlay(Circle().strokeBorder(LT.Color.text.opacity(0.25), lineWidth: 0.75))
                                .contentShape(Circle())
                        }
                        .buttonStyle(StatsPressStyle())
                        .accessibilityLabel("返回")
                        .accessibilityIdentifier("settings.back")
                    }
                }
        } else {
            content
        }
    }
}

extension View {
    func settingsBackButton() -> some View { modifier(SettingsBackButton()) }
}

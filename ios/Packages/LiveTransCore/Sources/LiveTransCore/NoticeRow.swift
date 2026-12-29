import CoreGraphics
import Foundation

/// 状态胶囊和菜单键共用的一条线（2026-12-26 Ralph 定：转盘展开时胶囊跟着弧弯，菜单图标跟着转）。
///
/// 面对面收成一条时是底栏上面 12 的直线；转盘长出来时跟着弯成同心的弧，进度和 `PanelBend` 是同一个，
/// 所以一起弯、一起直。位置都用沿线的弧长 `s` 表示：正中是 0，往右为正。单位是屏幕上的 pt。
/// 进专注界面时整行落到最底下，和话筒同一条水平线，商标键滑到左下角（2026-12-27 做进 App）。
public struct NoticeRow: Equatable, Sendable {
    /// 线在屏幕正中的那一点。
    public let apex: CGPoint
    /// 半径的倒数，0 是直线。
    public let curvature: CGFloat
    /// 菜单键的中心。
    public let key: CGFloat
    /// 胶囊的右端。
    public let end: CGFloat
    /// 商标键在平时的位置时离正中多远。
    public let reach: CGFloat
    /// 0 平时，1 专注。
    public let focus: CGFloat

    /// 菜单键的直径，也是胶囊的高。
    public static let height: CGFloat = 44
    /// 胶囊和菜单键之间（2026-12-27 从 8 改成 12，照 Apple 对控件间距的建议）。
    public static let gap: CGFloat = 12
    /// 离底栏（圆盘）多远。
    public static let clearance: CGFloat = 12
    /// 语言名那一圈的外沿比圆盘高多少（393 画板）。
    public static let ringHeight: CGFloat = 39.8
    private static let pageHeight: CGFloat = 852
    /// 专注时这一行的中线，就是我方话筒的中心（393 画板）。
    private static let focusY: CGFloat = 798.88

    /// 面对面我方这一行。`ring`：语言名那一圈长出来多少；`unit`：屏幕宽 / 393；`inset`：菜单键离屏幕右边多远。
    /// `focus`：进专注界面走到哪了。
    public init(bend: PanelBend, ring: CGFloat, size: CGSize, unit: CGFloat, inset: CGFloat, focus: CGFloat = 0) {
        let shown = min(1, max(0, ring)) * bend.progress
        let panel = size.height - (Self.pageHeight - bend.top) * unit
        // 矮屏（iPhone SE）上转盘展开时离中线很近：贴着语言名近一点，不伸到对方那一半去。
        let lift = min(Self.clearance + Self.height / 2 + Self.ringHeight * shown * unit,
                       max(Self.height / 2 + 2 + Self.ringHeight * shown * unit, panel - size.height / 2 - Self.height / 2))
        let edge = bend.curvature / unit
        let curvature = edge / (1 + lift * edge)
        let half = size.width / 2 - inset - Self.height / 2
        self.curvature = curvature
        // 先往旁边走，再往下落。
        let fall = (Self.focusY - PanelBend.flatTop) * unit + Self.clearance + Self.height / 2
        let top = panel - lift
        apex = CGPoint(x: size.width / 2, y: top + fall * pow(max(0, focus), 1.3))
        key = (curvature > 1e-7 ? asin(min(1, half * curvature)) / curvature : half) - 2 * half * focus
        end = key - Self.height / 2 - Self.gap
        reach = half
        self.focus = focus
    }

    /// 单向翻译顶栏那一行：直的，缩放键离屏幕右边 `inset`，胶囊从它左边分裂出来（2026-12-27 做进 App）。
    public init(straightAt y: CGFloat, width: CGFloat, inset: CGFloat) {
        apex = CGPoint(x: width / 2, y: y)
        curvature = 0
        key = width / 2 - inset - Self.height / 2
        end = key - Self.height / 2 - Self.gap
        reach = key
        focus = 0
    }

    /// 商标键自己变成胶囊，从左往右长；平时是从它左边分裂出来的。
    public var isFocused: Bool { focus > 0.5 }

    /// 停稳以后胶囊沿线从哪到哪。`pill`：收成圆时，商标键装着录音时间、拉长了多少。
    public func capsule(length: CGFloat, isCircle: Bool, pill: CGFloat = 0) -> ClosedRange<CGFloat> {
        let size = isCircle ? Self.height : length
        guard isFocused else { return end - size ... end }
        let start = key - Self.height / 2 + (isCircle ? Self.height + Self.gap + pill : 0)
        return start ... start + size
    }

    /// 弧长 `s` 处、往外 `out` 的位置和朝向。
    public func spot(_ s: CGFloat, out: CGFloat = 0) -> PanelBend.Spot {
        let spot = PanelBend.spot(apex: apex, curvature: curvature, arc: s)
        guard out != 0 else { return spot }
        let angle = spot.degrees * .pi / 180
        return PanelBend.Spot(point: CGPoint(x: spot.point.x + out * sin(angle), y: spot.point.y - out * cos(angle)),
                              degrees: spot.degrees)
    }

    /// 沿着线、厚 `thickness`、两头半圆的一条，从 `a` 到 `b`。每一处的厚度都一样。
    public func band(from a: CGFloat, to b: CGFloat, thickness: CGFloat) -> CGPath {
        let radius = max(0, min(thickness, b - a) / 2)
        let half = thickness / 2
        let path = CGMutablePath()
        var isFirst = true
        func add(_ s: CGFloat, _ out: CGFloat) {
            let point = spot(s, out: out).point
            if isFirst { path.move(to: point) } else { path.addLine(to: point) }
            isFirst = false
        }
        func corner(_ s: CGFloat, _ out: CGFloat, _ start: CGFloat) {
            for step in 0...16 {
                let angle = (start + CGFloat(step) / 32) * .pi
                add(s + radius * cos(angle), out + radius * sin(angle))
            }
        }
        func side(_ from: CGFloat, _ to: CGFloat, _ out: CGFloat) {
            let count = max(1, Int((abs(to - from) / 5).rounded(.up)))
            for step in 1..<max(2, count) { add(from + (to - from) * CGFloat(step) / CGFloat(count), out) }
        }
        corner(b - radius, half - radius, 0)
        side(b - radius, a + radius, half)
        corner(a + radius, half - radius, 0.5)
        corner(a + radius, radius - half, 1)
        side(a + radius, b - radius, -half)
        corner(b - radius, radius - half, 1.5)
        path.closeSubpath()
        return path
    }
}

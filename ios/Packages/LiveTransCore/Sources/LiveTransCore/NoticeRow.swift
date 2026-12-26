import CoreGraphics
import Foundation

/// 状态胶囊和菜单键共用的一条线（2026-12-26 Ralph 定：转盘展开时胶囊跟着弧弯，菜单图标跟着转）。
///
/// 面对面收成一条时是底栏上面 12 的直线；转盘长出来时跟着弯成同心的弧，进度和 `PanelBend` 是同一个，
/// 所以一起弯、一起直。位置都用沿线的弧长 `s` 表示：正中是 0，往右为正。单位是屏幕上的 pt。
public struct NoticeRow: Equatable, Sendable {
    /// 线在屏幕正中的那一点。
    public let apex: CGPoint
    /// 半径的倒数，0 是直线。
    public let curvature: CGFloat
    /// 菜单键的中心。
    public let key: CGFloat
    /// 胶囊的右端。
    public let end: CGFloat

    /// 菜单键的直径，也是胶囊的高。
    public static let height: CGFloat = 44
    /// 胶囊和菜单键之间。
    public static let gap: CGFloat = 8
    /// 离底栏（圆盘）多远。
    public static let clearance: CGFloat = 12
    /// 语言名那一圈的外沿比圆盘高多少（393 画板）。
    public static let ringHeight: CGFloat = 39.8
    private static let pageHeight: CGFloat = 852

    /// 面对面我方这一行。`ring`：语言名那一圈长出来多少；`unit`：屏幕宽 / 393；`inset`：菜单键离屏幕右边多远。
    public init(bend: PanelBend, ring: CGFloat, size: CGSize, unit: CGFloat, inset: CGFloat) {
        let shown = min(1, max(0, ring)) * bend.progress
        let lift = Self.clearance + Self.height / 2 + Self.ringHeight * shown * unit
        let edge = bend.curvature / unit
        let curvature = edge / (1 + lift * edge)
        let half = size.width / 2 - inset - Self.height / 2
        self.curvature = curvature
        apex = CGPoint(x: size.width / 2, y: size.height - (Self.pageHeight - bend.top) * unit - lift)
        key = curvature > 1e-7 ? asin(min(1, half * curvature)) / curvature : half
        end = key - Self.height / 2 - Self.gap
    }

    /// 单向播报顶栏那一行：直的，胶囊右端离屏幕右边 `inset`。
    public init(straightAt y: CGFloat, width: CGFloat, inset: CGFloat) {
        apex = CGPoint(x: width / 2, y: y)
        curvature = 0
        end = width / 2 - inset
        key = end - Self.height / 2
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

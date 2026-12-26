import CoreGraphics
import Foundation

/// 面对面对话中，底栏变成转盘的几何（2026-12-25 Ralph 定：几何图形自然演变，不是两个画面互相淡入淡出）。
///
/// 只看一个进度：0 是一条底栏，1 是完整转盘。底栏上沿的两端几乎不动，中间鼓起来；
/// 刻度、语言名、字母、按键槽都是同一条线跟着一起弯。单位是 393 画板 pt。
public struct PanelBend: Equatable, Sendable {
    /// 弹簧可能略微超出 1；小于 0 没有意义，按 0 算。
    public let progress: CGFloat

    public init(_ progress: CGFloat) {
        self.progress = max(0, progress)
    }

    public static let pageWidth: CGFloat = 393
    /// 收起时底栏顶，展开后圆盘顶。
    public static let flatTop: CGFloat = 701
    public static let roundTop: CGFloat = 593
    /// 展开后，圆盘在屏幕两边比正中低多少。
    public static let roundSag: CGFloat = 110.13

    public func mix(_ flat: CGFloat, _ round: CGFloat) -> CGFloat {
        flat + (round - flat) * progress
    }

    /// 进度从 `from` 走到 `to` 时，0 平滑地变成 1。
    public func ramp(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
        let x = min(1, max(0, (progress - from) / (to - from)))
        return x * x * (3 - 2 * x)
    }

    /// 上沿正中的 y。
    public var top: CGFloat { mix(Self.flatTop, Self.roundTop) }
    /// 上沿两端比正中低多少。
    public var sag: CGFloat { Self.roundSag * progress }
    /// 上沿的弯曲程度（半径的倒数），0 是直线。
    public var curvature: CGFloat { Self.curvature(half: Self.pageWidth / 2, sag: sag) }

    /// 半弦长 `half`、拱高 `sag` 的圆弧的曲率。
    public static func curvature(half: CGFloat, sag: CGFloat) -> CGFloat {
        guard sag > 0 else { return 0 }
        return 2 * sag / (half * half + sag * sag)
    }

    /// 和上沿同心、往外 `distance` 的那条弧的曲率。
    public func curvature(outward distance: CGFloat) -> CGFloat {
        curvature / (1 + distance * curvature)
    }

    public struct Spot: Equatable, Sendable {
        public let point: CGPoint
        /// 朝向，顺时针为正，单位度。
        public let degrees: CGFloat
    }

    /// 顶点在 `apex`、曲率 `curvature` 的弧上，从顶点往右走弧长 `arc` 的位置。
    public static func spot(apex: CGPoint, curvature: CGFloat, arc: CGFloat) -> Spot {
        guard curvature > 1e-7 else {
            return Spot(point: CGPoint(x: apex.x + arc, y: apex.y), degrees: 0)
        }
        let angle = arc * curvature
        // 1 − cos 在角度很小时会丢精度，用半角算。
        let half = sin(angle / 2)
        return Spot(point: CGPoint(x: apex.x + sin(angle) / curvature,
                                   y: apex.y + 2 * half * half / curvature),
                    degrees: angle * 180 / .pi)
    }
}

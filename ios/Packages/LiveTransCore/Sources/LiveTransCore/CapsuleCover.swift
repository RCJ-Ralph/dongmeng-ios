import CoreGraphics

/// 面对面那一行胶囊在圆键左边淡掉：淡出的边是圆键的同心弧，不是一条直线（2026-12-28 Ralph 定）。
public enum CapsuleCover {
    /// 圆键的中心在 `CapsuleStage.edge` 右边多少。正中间那一点还是在 `edge` 上淡完，和原来一样。
    public static let center: CGFloat = 33
    /// 从淡完到全亮多长。
    public static let fade: CGFloat = 20
    /// 离圆键中心多远开始淡。
    public static let reach = center + fade

    /// 盖住多少：0 全露，1 全盖。`x`、`y` 从圆键中心量，圆键右半边都盖住。
    public static func alpha(x: CGFloat, y: CGFloat) -> CGFloat {
        guard x < 0 else { return 1 }
        let t = min(1, max(0, (reach - (x * x + y * y).squareRoot()) / fade))
        return t * t * (3 - 2 * t)
    }
}

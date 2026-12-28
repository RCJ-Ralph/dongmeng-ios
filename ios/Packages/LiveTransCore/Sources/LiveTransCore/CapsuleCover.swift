import CoreGraphics

/// 面对面那一行胶囊在圆键左边淡掉：淡出的边是圆键的同心弧，不是一条直线（2026-12-28 Ralph 定）。
public enum CapsuleCover {
    /// 离圆键中心多近就淡完了：圆键半径 22，再空 11。
    public static let clear: CGFloat = 33
    /// 从淡完到全亮多长。
    public static let fade: CGFloat = 34
    /// 离圆键中心多远开始淡。
    public static let reach = clear + fade

    /// 圆弧的圆心：最左边那枚键的中心。商标键展开、消息出来时，跟着左边那枚一起往左走。
    public static func key(fan: CGFloat, notice: CGFloat, page: CGFloat = CapsuleFlow.pageWidth) -> CGFloat {
        page - CapsuleFlow.margin - NoticeRow.height / 2 - (NoticeRow.height + NoticeRow.gap) * max(0, max(fan, notice))
    }

    /// 换模式时商标键长到哪（0 没有，1 长好），淡出就开到哪：从键的中心往外长，和键是一个动作。
    /// `size` 是平时的几成大，`depth` 是多深。总比键先一步：胶囊先在那里化开，键再长出来。
    public static func bloom(_ key: Double) -> (size: CGFloat, depth: CGFloat) {
        (0.3 + 0.7 * CGFloat(ModeSwitch.soft(key, 0, 0.9)), CGFloat(ModeSwitch.soft(key, 0, 0.4)))
    }

    /// 盖住多少：0 全露，1 全盖。`x`、`y` 从圆键中心量，圆键右半边都盖住。
    public static func alpha(x: CGFloat, y: CGFloat) -> CGFloat {
        guard x < 0 else { return 1 }
        let t = min(1, max(0, (reach - (x * x + y * y).squareRoot()) / fade))
        return t * t * (3 - 2 * t)
    }
}

import CoreGraphics

/// 松手时把手指的速度交给弹簧。
public enum Fling {
    /// `interpolatingSpring` 的初速度，按「还要走多远」的倍数算，正的是往终点走。
    /// `speed` 和 `from`、`to` 用同一种单位，每秒走多少；已经到了就没有速度可接。
    public static func initialVelocity(from: CGFloat, to: CGFloat, speed: CGFloat) -> Double {
        let rest = to - from
        return abs(rest) > 0.02 ? Double(speed / rest) : 0
    }
}

import Foundation

/// 商标键这一按算点一下，还是按住。都按触摸自己的时刻算，不看处理到它时是几点：
/// 手机忙一下、松手处理晚了，快快点一下照样展开（2026-12-29）。
public enum KeyTap {
    /// 按住四分之一秒左右就长出缩放键。
    public static let holdDelay = 0.24
    /// 按超过这么久再松手，不算点。
    public static let limit = 0.45

    /// `length`：手指按了多久。`hasGrown`：缩放键已经因为按住长出来了；其实没按到那么久，就是计时赶在松手前面处理了，仍算点。
    public static func isTap(length: Double, hasGrown: Bool) -> Bool {
        hasGrown ? length < holdDelay : length <= limit
    }
}

import Foundation

/// 字幕里的一句离正在看的那句有多远，跟着变多亮、多淡。
/// 滑动时每一帧都要算。五句以外样子已经不变了，就不去读滑到哪，那些行也就不用跟着每帧重画。
public struct RowDepth: Equatable, Sendable {
    public let distance: Double

    /// `index`：第几句；`base`：滑到最前面的是第几句；`fraction`：它滑出去了几分之几，0 到 1。
    /// `fraction` 只在附近十来句才读：读了的行，每一帧都会重画。
    public init(index: Int, base: Int, fraction: @autoclosure () -> Double) {
        let steps = index - base
        distance = steps >= 6 || steps <= -5 ? Double(abs(steps)) : abs(Double(steps) - fraction())
    }

    /// 是不是正在看的那句，0 到 1：颜色、圆圈的大小和实心都看它。
    public var weight: Double { max(0, 1 - distance) }

    /// 面对面：每远一句淡一点，最淡 0.72。
    public var splitOpacity: Double { distance <= 1 ? 1 : max(0.72, 1.07 - distance * 0.07) }

    /// 单向翻译：最淡 0.8。
    public var soloOpacity: Double { distance <= 1 ? 1 : max(0.8, 1.05 - distance * 0.05) }
}

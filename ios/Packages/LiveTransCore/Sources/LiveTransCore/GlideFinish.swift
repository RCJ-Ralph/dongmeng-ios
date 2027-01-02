import Foundation

/// 字幕自己滑到位以后还要再对准一次。滑的途中手来过又走了，那一次就不该对：正在看的已经不是原来那句。
/// 平时手一按，当帧就知道，滑也就停了。App 卡住时，按下、滑、抬起挤在同一帧里到，等 App 看的时候手已经抬了。
public struct GlideFinish: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        /// 手还按着，位置由手定。
        case wait
        /// 照原来的对准一次。
        case align
        /// 手来过，字已经去了别处：从字现在的位置重新认是哪一句，等它停。
        case reread
    }

    private var touched = false

    public init() {}

    /// 开始自己滑。`touching`：这时手是不是正按着。
    public mutating func begin(touching: Bool) { touched = touching }

    /// 手按了下来。
    public mutating func touch() { touched = true }

    /// 滑完了。`moving`：字还在滑；`isThere`：离得最近的就是要对准的那句。
    public func step(touching: Bool, moving: Bool, isThere: Bool) -> Step {
        if touching { return .wait }
        return touched && (moving || !isThere) ? .reread : .align
    }
}

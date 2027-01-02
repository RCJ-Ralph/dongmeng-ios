import Foundation

/// 面对面滑字幕松手以后，字怎么走到位。
///
/// 字跟着中线排。松手时惯性把字往上带，中线又带着它往下走（往回拉时反过来），各走各的，字会先冲出去再退回来。
/// 惯性滑不远时把两段合成一段：照停稳时的位置，一根弹簧直接走过去，只往一边走。弹簧是画板的 0.5 秒、不回弹。
/// 长度往下是正。
public struct SlideCarry: Equatable, Sendable {
    /// 惯性要滑的比这个远，中线那 40 点早就被它盖过去了，不会退回来，让系统照常滑。
    public static let reach = 130.0
    private static let pace = 2 * Double.pi / 0.5
    /// 起步最快是剩下的路乘这个数，再快就冲过头了（画板同一个数）。
    private static let quickest = 12.5

    /// 字在屏幕上还要走多少。
    public private(set) var left: Double
    private var speed: Double

    /// `glide`：惯性还要往旧的滑多少；`fall`：中线还要往下走多少。同号时两样在屏幕上方向相反。
    public static func isNeeded(glide: Double, fall: Double) -> Bool {
        abs(fall) > 1 && glide * fall > 0 && abs(glide) < reach
    }

    /// 轻轻一甩（每秒不到 250 点上下），系统当成没有惯性，字退回最近的一句；底栏却是照手指的速度定收不收的。
    /// 单向往旧的翻时两样在屏幕上同一个方向，`isNeeded` 不管，结果底栏收了、字还在最新一句（53199416058：手指每秒 237，系统交来 0）。
    /// 这时也由 App 带着滑，停在定底栏时算的那一句。`ahead`：照手指的速度还要滑多远；`fall` 同上。
    /// 底栏已经收着、这一下不动时也一样会退回：照手指的速度停的和原地松手停的不是同一句（`turns`），就由 App 带过去；
    /// 是同一句的，系统自己对准就行，照旧。
    public static func isDropped(ahead: Double, fall: Double, turns: Bool = false) -> Bool {
        (turns || abs(fall) > 1) && ahead != 0 && abs(ahead) < reach
    }

    /// `speed`：松手时字每秒往下多少。和要去的方向相反就从停着起步，不往反方向多走。
    public init(left: Double, speed: Double) {
        self.left = left
        let most = left * Self.quickest
        self.speed = left > 0 ? min(max(speed, 0), most) : max(min(speed, 0), most)
    }

    /// 凑成整像素。半页的边走多少，字幕的滚动位置就补多少，两边要用同一个凑好的数：
    /// 各凑各的，快停下来时字会一像素一像素地来回抖。`scale`：一点是几个像素。
    public static func whole(_ length: Double, scale: Double) -> Double { scale > 0 ? (length * scale).rounded() / scale : length }

    public var isDone: Bool { left == 0 }

    /// 走 `dt` 秒，返回这一下往下走了多少。
    public mutating func step(_ dt: Double) -> Double {
        guard left != 0 else { return 0 }
        let start = left, turn = Self.pace * left - speed, fade = exp(-Self.pace * dt)
        left = (start + turn * dt) * fade
        speed = (speed + Self.pace * turn * dt) * fade
        if abs(left) < 0.1, abs(speed) < 5 { left = 0 }
        return start - left
    }
}

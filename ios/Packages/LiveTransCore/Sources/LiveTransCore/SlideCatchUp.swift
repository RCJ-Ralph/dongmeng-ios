import CoreGraphics
import Foundation

/// App 忙的时候，手指一路的动作攒在一起才到。系统从认出「在滑」那一刻才开始算，前面走过的全丢了：
/// 53037974075 里手指拖了 120 点，App 晚了半秒才收到，字一点没动。这里算出丢了多少，好补回去。
/// 平时系统只丢掉起步的 10 点（同一轮 82 下都是），那是正常的，不补。只看上下。
public struct SlideCatchUp: Equatable, Sendable {
    /// 走过这么多系统才认作在滑。
    public static let slop = 10.0

    private var start: Double?
    private var latest: Double?
    private var time: TimeInterval = 0
    /// 手指什么时候走满 `slop` 的。
    private var passed: TimeInterval?

    public init() {}

    /// `fingers`：连这一根在内，按着几根。来过第二根，这一下就整下不补：起点说不清是哪一根的。
    /// 等手指全抬起、重新按下，再从头算。
    public mutating func press(at place: CGPoint, fingers: Int) {
        forget()
        guard fingers == 1 else { return }
        start = Double(place.y)
        latest = start
    }

    /// 被系统收走了，或者已经问过了：不留到下一下。
    public mutating func forget() {
        start = nil
        latest = nil
        passed = nil
        time = 0
    }

    public mutating func move(_ samples: [TouchRest.Sample]) {
        guard let start else { return }
        for sample in samples {
            let y = Double(sample.place.y)
            latest = y
            time = sample.time
            if passed == nil, abs(y - start) >= Self.slop { passed = sample.time }
        }
    }

    /// 刚认出在滑时问，一下只问一次，问完就忘：系统已经算进去 `counted`，还漏了多少，往下是正。
    /// 手指走满 10 点以后 0.1 秒还没认出来，才是 App 忙；漏得不多也不管。
    public mutating func missed(counted: Double) -> Double {
        defer { forget() }
        guard let start, let latest, let passed, time - passed > 0.1 else { return 0 }
        let lost = latest - start - counted
        guard abs(lost) > Self.slop * 2 else { return 0 }
        return lost > 0 ? lost - Self.slop : lost + Self.slop
    }
}

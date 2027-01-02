import CoreGraphics
import Foundation

/// 松手时把手指的速度交给弹簧。
public enum Fling {
    /// `interpolatingSpring` 的初速度，按「还要走多远」的倍数算，正的是往终点走。
    /// `speed` 和 `from`、`to` 用同一种单位，每秒走多少；已经到了就没有速度可接。
    public static func initialVelocity(from: CGFloat, to: CGFloat, speed: CGFloat) -> Double {
        let rest = to - from
        return abs(rest) > 0.02 ? Double(speed / rest) : 0
    }
}

/// 手指最后一次动、最后一次抬起是什么时候，用触摸自己带的时间（主线程忙时事件会晚到，不能用收到的时间）。
public struct TouchRest: Equatable, Sendable {
    /// 手指在某一刻在哪。
    public struct Sample: Equatable, Sendable {
        public var time: TimeInterval
        public var place: CGPoint

        public init(time: TimeInterval, place: CGPoint) {
            self.time = time
            self.place = place
        }
    }

    private var moved: TimeInterval?
    private var place: CGPoint?
    private var lifted: TimeInterval?

    public init() {}

    public mutating func move(at time: TimeInterval) {
        moved = time
        lifted = nil
    }

    /// 一次收到的几个采样，从早到晚。位置真的变了才算动。
    /// 主线程忙时，系统把停着的那段也并进最后一步，盖上最后的时间；只看那个时间，停了 0.2 秒也像刚刚还在动。
    public mutating func move(_ samples: [Sample]) {
        for sample in samples {
            if sample.place != place { moved = sample.time }
            place = sample.place
        }
        lifted = nil
    }

    public mutating func lift(at time: TimeInterval) { lifted = time }

    /// 停住 0.1 秒以上才抬手：手指已经不动了，不该再有惯性。
    public var wasStill: Bool {
        guard let moved, let lifted else { return false }
        return lifted - moved > 0.1
    }
}

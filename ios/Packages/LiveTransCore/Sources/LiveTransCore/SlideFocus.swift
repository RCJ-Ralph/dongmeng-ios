import Foundation

/// 面对面我方那半：滑字幕带着底栏收、放（画板「滑一滑就专注」，2026-12-31 Ralph：「都照画板」）。
///
/// 只管手指推到了几分、松手以后往哪边走；底栏怎么跟上去在 `KeyFan`。长度都是 393×852 画布上的，往上推（看旧的）是正。
public struct SlideFocus: Equatable, Sendable {
    /// 推这么远，底栏从在到收完。
    public static let travel = 110.0
    /// 同一个方向先走满这么多，底栏才动：手抖、刚反过来的那一点不算。
    public static let slop = 8.0
    /// 松手时每秒超过这么多算甩，照甩的方向走，不看过没过半。
    public static let flick = 120.0

    /// 手指把底栏推到了几分，1 是收完；还没推动过是 nil。
    public private(set) var share: Double?
    private var place = 0.0
    private var way = 0.0
    private var run = 0.0

    public init() {}

    /// `place`：从按下算起，一共往上推了多少。`sink`：底栏此刻沉了多少，第一次推动时从这里接着走。
    /// 推到的地方变了才返回新的。
    public mutating func move(to place: Double, sink: Double) -> Double? {
        let step = place - self.place
        self.place = place
        guard step != 0 else { return nil }
        let way = step > 0 ? 1.0 : -1.0
        if way != self.way {
            self.way = way
            run = 0
        }
        run += abs(step)
        guard run > Self.slop else { return nil }
        let before = share ?? min(1, max(0, sink)), next = min(1, max(0, before + step / Self.travel))
        guard next != before else { return nil }
        share = next
        return next
    }

    /// 松手以后底栏收着还是放着。`speed`：松手时每秒往上多少，停住再松手、被系统打断都是 0。
    /// `canTurn`：有旧的可翻；`onLatest`：这一下会停在最新一句，底栏就回来。
    public func staysDown(speed: Double, sink: Double, canTurn: Bool, onLatest: Bool) -> Bool {
        let isFlick = abs(speed) > Self.flick && run > Self.slop
        let isDown = isFlick ? speed > 0 : (share ?? sink) > 0.5
        return isDown && !(canTurn && onLatest)
    }
}

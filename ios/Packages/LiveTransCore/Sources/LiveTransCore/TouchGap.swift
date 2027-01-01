import Foundation

/// 松手偶尔没送到 App（只在测试机上见过，真机没证实）：手指早就抬了，App 还以为按着。下一次点按没有新的「按下」，
/// 直接接在后面，看着像手指停了很久、一步跨到点的地方。真的手指停住再划，中间每一步都报得到。
/// 只用来挡做了就回不来的事（左滑删卡）：认错了也只是要人再滑一次，不会替他删。
public struct TouchGap: Equatable, Sendable {
    /// 停了这么久。
    static let rest: TimeInterval = 1
    /// 一步跨出这么远。
    static let leap = 44.0
    /// 按着不动时手指会轻轻抖，不出这么远都算停着。
    static let still = 3.0

    private struct Place: Equatable, Sendable {
        var x, y: Double
        func far(from other: Place) -> Double { hypot(x - other.x, y - other.y) }
    }

    private var last: Place
    /// 停在哪、从什么时候起。
    private var home: Place
    private var since: TimeInterval
    /// 这一次按着的已经不是原来那根手指了，直到抬起来都作废。
    public private(set) var isBroken = false

    public init(x: Double, y: Double, at time: TimeInterval) {
        last = Place(x: x, y: y)
        home = last
        since = time
    }

    /// 手指走了一步。时刻用触摸自己的，手机忙的时候也不会算错。
    public mutating func move(x: Double, y: Double, at time: TimeInterval) {
        let place = Place(x: x, y: y)
        if place.far(from: last) >= Self.leap, time - since >= Self.rest { isBroken = true }
        last = place
        guard place.far(from: home) > Self.still else { return }
        home = place
        since = time
    }
}

import Foundation

/// 面对面那条中线能拉到哪（2026-12-29 Ralph：「想要随便停，不分档」）。都是 393×852 画布上的长度，从正中量，往下是正。
public struct MidlineLimits: Equatable, Sendable {
    public let low: Double
    public let high: Double

    public init(low: Double, high: Double) {
        self.low = low
        self.high = high
    }

    public func fit(_ offset: Double) -> Double { max(low, min(high, offset)) }

    /// 拉过头越拉越紧，最多再走 34。
    public func banded(_ offset: Double) -> Double {
        let over = offset - fit(offset)
        guard over != 0 else { return offset }
        return offset - over + (over < 0 ? -1 : 1) * 34 * (1 - 1 / (abs(over) * 0.55 / 34 + 1))
    }
}

/// 两头要让开什么。规则：拉到头，小的那一半也放得下三行大字，不被对方话筒、商标键压住；最远不超过画板。
public struct MidlinePage: Equatable, Sendable {
    /// 中线平时在哪，专注时往下多少。
    public static let rest = 386.0, fall = 40.0

    /// 一行大字多高；字号不跟屏幕缩放，所以换算到画布上各屏不一样。
    public var line = 29.0
    /// 对方话筒的底。
    public var micBottom = 104.0
    /// 商标键的顶：平时，和专注时。
    public var keyTop = 645.0
    public var focusKeyTop = 777.0
    /// 还没说话时，两句问候语各多高；说话以后是 nil。
    public var greeting: Greeting?

    public struct Greeting: Equatable, Sendable {
        public var near: Double
        public var far: Double

        public init(near: Double, far: Double) {
            self.near = near
            self.far = far
        }
    }

    public init() {}

    /// `focus`：进专注走到哪了，0…1。
    public func limits(_ focus: Double) -> MidlineLimits {
        let from = limits(isFocused: false)
        guard focus > 0 else { return from }
        let to = limits(isFocused: true)
        return .init(low: from.low + (to.low - from.low) * focus, high: from.high + (to.high - from.high) * focus)
    }

    private func limits(isFocused: Bool) -> MidlineLimits {
        let middle = Self.rest + (isFocused ? Self.fall : 0), bottom = isFocused ? focusKeyTop : keyTop
        // 正文离中线 22；行框底下本来就空着，差 1 不算压住。
        var low = max(isFocused ? -226 : -186, micBottom + 22 + 3 * line - middle)
        var high = min(isFocused ? 240 : 190, bottom + 1 - (middle + 1 + 22 + 3 * line))
        if let greeting {
            // 问候语离中线 30，底下的语言名占 40；上半不顶到状态栏。
            low = max(low, 59 + 30 + greeting.far + 40 - middle)
            high = min(high, isFocused ? 240 : 140, bottom - (middle + 1 + 30 + greeting.near + 40))
        }
        return .init(low: min(0, low), high: max(0, high))
    }
}

extension MidlinePage {
    /// 从哪一段往右划能拉开菜单：中线（`middle`）以下。原来到 540 为止，有 153 高；中线往下拉，这一段跟着往下，
    /// 不碰到底下那排键；拉得再低也不会上下颠倒（Pro Max 能拉到 552，写死 540 会让 App 退出）。
    public static func menuArea(below middle: Double, isFocused: Bool) -> Range<Double> {
        let bottom = isFocused ? 760 : min(640, max(540, middle + 153))
        return middle ..< max(middle, bottom)
    }
}

/// 拉中线时线怎么走、怎么弯、怎么亮，一帧一帧算（画板「中线可拉」脚本，2026-12-29 Ralph 定）。
/// 线当成一根有弹性的弦，分 33 点：手指在哪，哪里就跟手；别的点往后落，停下时从手指往两头抹平。
public struct MidlineMotion: Equatable, Sendable {
    public static let count = 33
    /// 线多宽，两点隔多远。
    public static let width = 328.0
    public static let pitch = width / Double(count - 1)
    /// 按住区半高；线最多过去这么远贴住指尖。
    public static let grab = 22.0

    /// 该震一下的时刻。松手不震。
    public enum Beat: Equatable, Sendable {
        /// 按住、经过正中、拉到头、连点回到正中。
        case grab, middle, end, home
    }

    private struct Hold: Equatable {
        /// 手指的横向位置减去这个，就是 `finger`。
        let shift: Double
        let from: Double
        /// 按下时手指离线多远，和线已经过去了多少。
        let gap: Double
        var lead = 0.0
        var moved = 0.0
        var far = 0.0
        /// 在正中的哪一边。
        var side: Double
    }

    /// 离正中多远。
    public private(set) var offset = 0.0
    /// 亮起来的一段长开了多少，亮度。
    public private(set) var grow = 0.0
    public private(set) var glow = 0.0
    /// 弯和亮以哪里为中心。
    public private(set) var center = 164.0
    /// 松手后往哪儿弹；停着、按着都是 nil。
    public private(set) var home: Double?
    /// 还有东西在动。
    public private(set) var isRunning = false

    private var hold: Hold?
    private var speed = 0.0
    private var growSpeed = 0.0
    private var finger = 164.0
    private var bend = [Double](repeating: 0, count: count)
    private var bendSpeed = [Double](repeating: 0, count: count)
    private var last = 0.0
    private var drift = 0.0
    private var pin = 1.0
    private var limits = MidlineLimits(low: -186, high: 190)
    /// 碰着哪一头；`quiet` 是这次弹回去不用震。
    private var edge = 0
    private var isQuiet = true

    public init() {}

    public var isHeld: Bool { hold != nil }
    /// 动过 3 才算拉。
    public var isTap: Bool { hold.map { $0.far <= 3 } ?? false }
    public var heldFrom: Double? { hold?.from }

    // MARK: - 手指

    /// `x`：按在线上哪里（线的左端是 0）；`gap`：手指在线下面多远；`offset`：线现在在哪。
    public mutating func press(x: Double, gap: Double, at offset: Double, limits: MidlineLimits, isCalm: Bool = false) -> [Beat] {
        self.offset = offset
        self.limits = limits
        home = nil
        speed = 0
        edge = 0
        finger = min(318, max(10, x))
        if !isRunning {
            center = finger
            pin = 1
        }
        var now = Hold(shift: x - finger, from: offset, gap: min(Self.grab, max(-Self.grab, gap)), side: Self.sign(offset))
        if isCalm { now.lead = now.gap }
        hold = now
        var beats = [Beat]()
        if isCalm {
            place(&beats)
            still()
        } else {
            if glow == 0 { grow = 0.04 }
            run()
        }
        return [.grab] + beats
    }

    /// `x` 同上；`moved`：从按下的地方上下走了多少。
    public mutating func drag(x: Double, moved: Double, isCalm: Bool = false) -> [Beat] {
        guard var now = hold else { return [] }
        finger = min(318, max(10, x - now.shift))
        now.moved = moved
        now.far = max(now.far, abs(moved))
        hold = now
        var beats = [Beat]()
        place(&beats)
        if isCalm { still() }
        return beats
    }

    /// 手指走了。`target`：该停的地方，线已经在那儿就不弹。`beats`：弹回正中时震一下。
    public mutating func release(to target: Double, beats: Bool = false, isCalm: Bool = false) -> [Beat] {
        hold = nil
        return go(to: target, beats: beats, isCalm: isCalm)
    }

    /// 弹到 `target`。
    public mutating func go(to target: Double, beats: Bool = false, isCalm: Bool = false) -> [Beat] {
        speed = 0
        isQuiet = !beats
        if isCalm {
            home = nil
            offset = target
            still()
            return beats && target == 0 ? [.home] : []
        }
        home = target == offset ? nil : target
        run()
        return []
    }

    /// 版面自己在挪（进出专注），线跟着它：不弹了。
    public mutating func stop(at offset: Double) {
        home = nil
        speed = 0
        self.offset = offset
        last = offset
    }

    // MARK: - 一帧

    /// 走一帧。返回该震的；`isRunning` 变成 false 就停稳了，不用再走。
    public mutating func step(_ time: Double) -> [Beat] {
        guard isRunning else { return [] }
        var beats = [Beat]()
        if let target = home, hold == nil {
            Self.spring(&offset, &speed, to: target, period: 0.42, damping: 0.86, time)
            if target == 0, !isQuiet, abs(offset) < 1.5 {
                isQuiet = true
                beats.append(.home)
            }
            if abs(offset - target) < 0.15, abs(speed) < 3 {
                offset = target
                speed = 0
                home = nil
            }
        }
        if let hold {
            self.hold?.lead += (hold.gap - hold.lead) * (1 - exp(-time / 0.026))
            place(&beats)
        }
        wave(time)
        Self.spring(&grow, &growSpeed, to: hold != nil || glow > 0.02 ? 1 : 0, period: 0.34, damping: 0.95, time)
        glow += ((hold != nil ? 1 : 0) - glow) * (1 - exp(-time / (hold != nil ? 0.05 : 0.11)))
        if hold == nil, home == nil, abs(drift) < 2, glow < 0.01, isFlat { still() }
        return beats
    }

    private var isFlat: Bool { bend.indices.allSatisfy { abs(bend[$0]) < 0.04 && abs(bendSpeed[$0]) < 1 } }

    private mutating func run() {
        guard !isRunning else { return }
        isRunning = true
        last = offset
    }

    /// 直接到位：不弯、不动。按着时亮着，松手就暗。
    private mutating func still() {
        for index in bend.indices {
            bend[index] = 0
            bendSpeed[index] = 0
        }
        drift = 0
        last = offset
        grow = hold != nil ? 1 : 0
        glow = grow
        growSpeed = 0
        center = finger
        isRunning = false
    }

    private mutating func place(_ beats: inout [Beat]) {
        guard var now = hold else { return }
        let raw = now.from + now.lead + now.moved
        offset = limits.banded(raw)
        defer { hold = now }
        let side = Self.sign(offset)
        guard now.far > 3 else {
            now.side = side
            return
        }
        if side != 0, now.side != 0, side != now.side { beats.append(.middle) }
        if side != 0 { now.side = side }
        let touching = raw <= limits.low ? -1 : raw >= limits.high ? 1 : 0
        if touching != 0, touching != edge {
            edge = touching
            beats.append(.end)
        } else if touching == 0, edge != 0, raw > limits.low + 8, raw < limits.high - 8 {
            edge = 0
        }
    }

    private mutating func wave(_ time: Double) {
        let velocity = min(3000, max(-3000, (offset - last) / time))
        last = offset
        drift += (velocity - drift) * (1 - exp(-time / 0.035))
        pin += ((hold != nil || home != nil ? 1 : 0) - pin) * (1 - exp(-time / 0.05))
        center += (finger - center) * (1 - exp(-time / 0.022))
        let count = Self.count, stiff = 1800.0 * 1800 / (Self.pitch * Self.pitch)
        let held = (0..<count).map { exp(-pow((Double($0) * Self.pitch - center) / 24, 2) * pin) }
        var left = time
        while left > 0 {
            let part = min(left, 0.002)
            for index in 0..<count {
                let near = bend[index > 0 ? index - 1 : 1], far = bend[index < count - 1 ? index + 1 : count - 2]
                let own = bend[index], own2 = bendSpeed[index]
                let pull = stiff * (near + far - 2 * own) - 224 * own - 19 * own2 - 4.6 * drift
                bendSpeed[index] += (pull - held[index] * (40000 * own + 380 * own2)) * part
            }
            for index in 0..<count { bend[index] += bendSpeed[index] * part }
            left -= 0.002
        }
    }

    /// 画出来的弯：每一点离直线多远，最多 12。
    public var curve: [Double] {
        var line = bend
        for _ in 0..<3 {
            let old = line
            for index in old.indices {
                line[index] = (old[index > 0 ? index - 1 : 1] + 2 * old[index] + old[index < old.count - 1 ? index + 1 : old.count - 2]) / 4
            }
        }
        return line.map { 12 * tanh($0 / 12) }
    }

    private static func sign(_ value: Double) -> Double { value > 0 ? 1 : value < 0 ? -1 : 0 }

    private static func spring(_ value: inout Double, _ speed: inout Double, to target: Double, period: Double, damping: Double, _ time: Double) {
        let rate = 2 * Double.pi / period
        var left = time
        while left > 0 {
            let part = min(left, 0.004)
            speed += (-rate * rate * (value - target) - 2 * damping * rate * speed) * part
            value += speed * part
            left -= 0.004
        }
    }
}

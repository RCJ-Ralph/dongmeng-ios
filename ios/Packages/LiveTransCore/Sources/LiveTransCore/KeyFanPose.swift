import CoreGraphics
import Foundation

/// 商标键和小键这一帧怎么画。位置都是屏幕上的点。
public struct KeyFanPose: Equatable, Sendable {
    public struct Key: Equatable, Sendable {
        public let petal: KeyFan.Petal
        /// 圆心；录音键里装着时间时，是最左边那个圆的圆心。
        public let center: CGPoint
        /// 往右拉长了多少，用来装录音时间。
        public let tail: CGFloat
        public let out: CGFloat
        /// 图标：先看不清，出来一半以后才长大、变清楚。
        public let opacity: CGFloat
        public let scale: CGFloat
        public let blur: CGFloat
        /// 手指按着时底色亮起多少。缩放键本来就是白的，不用。
        public let tint: CGFloat
        /// 录音小键：外面那圈橙边、里面的时间看得清多少。
        public let ring: CGFloat
        public let time: CGFloat
        /// 点得到。
        public let isReady: Bool
    }

    /// 小键之间、小键和商标键之间，圆心到圆心。
    public static let pitch: CGFloat = 56
    /// 商标键自己的圆心。
    public let center: CGPoint
    public let keys: [Key]
    /// 融成一团的那几个圆。
    public let drops: [GooField.Drop]
    /// 这一团要不要画；不画时商标键画自己的底。
    public let isDrawn: Bool
    /// 小键出来了（不只是滑过去时的尾巴）。
    public let isFanned: Bool
    /// 缩放键的白色化开多少、从哪里开始淡。
    public let white: CGFloat
    public let whiteStop: CGFloat
    /// 小键后面那一圈压暗：圆心和多深。
    public let shadeCenter: CGPoint
    public let shade: CGFloat

    public static let shadeRadius: CGFloat = 172

    /// `row`：专注走到哪时，商标键在哪一行。`pill`：商标键装着录音时间、拉长了多少；`time`：时间占多宽。
    /// `isDuo`：短频快，正上方那一枚是录音键，不是白的缩放键。
    public init(_ fan: KeyFan, isOpen: Bool, pill: CGFloat = 0, time: CGFloat = 0, isDuo: Bool = false, row: (CGFloat) -> NoticeRow) {
        let line = row(fan.focus), half = line.reach
        let at = line.spot(line.key).point
        center = at
        let petals = KeyFan.Petal.allCases.prefix(fan.count).filter { $0 != .zoom || fan.hasTop }
        let furthest = petals.map { fan.out($0) }.max() ?? 0
        isFanned = fan.isOut && furthest > 0.002
        let lag = (fan.focus - fan.trail) * 2 * half
        isDrawn = isFanned || abs(lag) > 1.5
        let side = 1 - 2 * fan.focus, radius = NoticeRow.height / 2

        let grown: CGFloat = 1 + max(-0.03, fan.swell), thin: CGFloat = 1 - min(0.1, abs(lag) / 500)
        var drops = [GooField.Drop(center: CGPoint(x: at.x + pill, y: at.y), radius: radius * grown * thin, tail: pill)]
        var keys: [Key] = []
        for petal in petals {
            let out = fan.out(petal), o = clamp(out), press = fan.press(petal)
            let place: CGPoint, blend: CGFloat, tail: CGFloat
            switch petal {
            case .zoom:
                place = CGPoint(x: at.x, y: at.y - Self.pitch * out)
                // 按住时留着一截连着，不断开。
                let own = Self.neck(o)
                blend = own + (27 - own) * fan.link * ramp(o, 0.6, 0.88)
                tail = 0
            case .menu:
                place = line.spot(line.key - Self.pitch * side * out).point
                blend = Self.neck(o)
                tail = 0
            case .record:
                place = line.spot(line.key - Self.pitch * side * 2 * out).point
                blend = Self.neck(2 * out - fan.out(.menu))
                tail = time * ramp(out, 0.55, 1)
            }
            let swell: CGFloat = 1 + 0.2 * press
            let shrink: CGFloat = 1 - 0.14 * sin(CGFloat.pi * o)
            drops.append(GooField.Drop(center: CGPoint(x: place.x + tail, y: place.y), radius: radius * shrink * swell,
                                       tail: tail, blend: blend))
            let shown = ramp(out, 0.4, 0.92)
            // 和菜单小键分开了，橙边才合成完整的一圈。
            let isRecord = petal == .record
            let ring = isRecord ? ramp(Self.pitch * (2 * out - fan.out(.menu)), 45, 55) : isDuo && petal == .zoom ? ramp(Self.pitch * out, 45, 55) : 0
            keys.append(Key(petal: petal, center: place, tail: tail, out: out, opacity: shown * fan.fade,
                            scale: (0.55 + 0.45 * shown) * swell, blur: shown < 0.98 ? 3 * (1 - shown) : 0,
                            tint: petal == .zoom && !isDuo ? 0 : 0.34 * clamp(press),
                            ring: ring, time: isRecord && time > 0 ? ramp(tail / time, 0.3, 0.95) : 0, isReady: isOpen && out > 0.6))
        }
        if abs(lag) > 1.5 {
            // 滑过去时拖一点尾巴：尾巴追着商标键，停下时正好并回来。
            let share = min(1, abs(lag) / 40), drop = line.apex.y - row(fan.trail).apex.y
            drops.append(GooField.Drop(center: CGPoint(x: at.x + lag, y: at.y - drop), radius: radius - 7 * share, blend: 44 * share))
        }
        self.keys = keys
        self.drops = GooField.trimmed(drops)

        let zoomed = fan.out(.zoom)
        white = isFanned && !isDuo ? ramp(zoomed, 0.16, 0.62) : 0
        whiteStop = 0.5 + 0.42 * ramp(zoomed, 0.5, 1)
        shadeCenter = CGPoint(x: at.x - 30 * side, y: at.y - 14)
        shade = fan.shade
    }

    /// 两个圆离得多远时，中间那截有多粗：先粗后细，到位正好断开。
    static func neck(_ out: CGFloat) -> CGFloat { 46 * sin(CGFloat.pi * pow(clamp(out), 1.3)) }

    /// 按住商标键滑动时，手指在哪个小键上。`dx` 往小键排开的方向为正，`dy` 往下为正，都从商标键的圆心量。
    public static func target(dx: CGFloat, dy: CGFloat, count: Int, isHolding: Bool, hasTop: Bool = true, time: CGFloat = 0) -> KeyFan.Petal? {
        if abs(dx) < 34, dy < -26 { return hasTop ? .zoom : nil }
        let end = pitch * CGFloat(count - 1) + 34 + (count == 3 ? time : 0)
        guard !isHolding, abs(dy) < 34, dx > 26, dx < end else { return nil }
        return KeyFan.Petal(rawValue: min(count - 1, max(1, Int((dx / pitch).rounded()))))
    }
}

private func clamp(_ value: CGFloat) -> CGFloat { max(0, min(1, value)) }

private func ramp(_ value: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
    let x = clamp((value - a) / (b - a))
    return x * x * (3 - 2 * x)
}

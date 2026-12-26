import CoreGraphics
import Foundation

/// 切换时那根软线这一刻的样子：正中的光标弯下去躺平，分成两截往两边跑，各拐一个弯变成两边的光标，身后留下分隔线。
/// 像彗星：头最亮最粗，往后渐渐细下来、暗下来，到尾巴和身后的线一样粗、一样亮。
public struct SwitchLine: Equatable, Sendable {
    /// 一根竖着的光标：中心和高度。
    public struct Caret: Equatable, Sendable {
        public var center: CGPoint
        public var height: CGFloat

        public init(center: CGPoint, height: CGFloat) {
            self.center = center
            self.height = height
        }
    }

    /// 分隔线：正中在哪，往两边各多长。
    public struct Track: Equatable, Sendable {
        public var center: CGPoint
        public var reach: CGFloat

        public init(center: CGPoint, reach: CGFloat) {
            self.center = center
            self.reach = reach
        }
    }

    /// 渐变上的一点。`gray` 是 0 到 255 的灰度，偏一点点暖。
    public struct Stop: Equatable, Sendable {
        public let location: Double
        public let gray: Double
        public let blue: Double
        /// 外面加粗的那一层在这里多不透明。
        public let glow: Double
    }

    /// 一截线。`points` 从头到尾。
    public struct Strand: Equatable, Sendable {
        public let points: [CGPoint]
        public let opacity: Double
        /// 渐变从头往尾铺到哪。
        public let start: CGPoint
        public let end: CGPoint
        /// 空的就是一根纯色的光标。
        public let stops: [Stop]
    }

    /// 身后的分隔线，左右对称。渐变只铺到 `gradientReach`，两头的圆角在它外面。
    public struct Trail: Equatable, Sendable {
        public let center: CGPoint
        public let reach: CGFloat
        public let gradientReach: CGFloat
        public let stops: [Stop]
    }

    public let strands: [Strand]
    public let trail: Trail?

    /// 光标和线的粗细，身后那条线的粗细。
    public static let width: CGFloat = 2
    public static let thin: CGFloat = 1

    /// 拐弯的半径。
    private static let radius: CGFloat = 18
    private static let arc = CGFloat.pi * radius / 2
    /// 走到这里以前还只有一根，弯过去躺平；以后分成两截。
    private static let split: CGFloat = 0.37

    /// `solo`：正中的光标；`greetsSolo` 为 false 时正中没有光标，线从正中直接跑出来。
    /// `near`、`far`：两边的光标；nil 是那边没有光标可接，跑到头就淡掉。
    public init(progress: Double, solo: Caret, greetsSolo: Bool, near: Caret?, far: Caret?, track: Track) {
        let s = CGFloat(progress)
        // 躺平以前先伸长一点。
        let extra: CGFloat = greetsSolo ? 26 : 0
        if s < Self.split {
            strands = greetsSolo ? [Self.bend(s, solo: solo, extra: extra, track: track)] : []
            trail = nil
            return
        }
        let u = (s - Self.split) / (1 - Self.split)
        // 起步带着弯过去时的速度，不停一下。
        let u2 = u * u, u3 = u2 * u
        let push: CGFloat = greetsSolo ? 0.68 : 0.2
        let ease: CGFloat = (u3 - 2 * u2 + u) * push + soft(u, 0, 1) + 0.16 * (u3 - u2)
        let born: CGFloat = greetsSolo ? 1 : soft(u, 0, 0.12)
        let hot = (48 + 190 * (1 - soft(u, 0.08, 0.92))).rounded()
        let comet = soft(u, 0, 0.16) * (1 - soft(u, 0.78, 1))
        let hasCarets = near != nil && far != nil
        var reach: CGFloat = 0
        var halves: [Strand] = []
        let sides: [(caret: Caret?, side: CGFloat)] = [(near, -1), (far, 1)]
        for (caret, side) in sides {
            let at = caret?.center ?? CGPoint(x: track.center.x + side * track.reach, y: track.center.y)
            let height = caret?.height ?? solo.height
            let settled = solo.height + (height - solo.height) * ease
            let wave: CGFloat = sin(.pi * u)
            let stretch: CGFloat = 1 + 0.6 * wave * wave
            let shrinking: CGFloat = extra * (1 - soft(u, 0, 0.5))
            let length = (settled * stretch + shrinking) * born
            let sx: CGFloat = at.x < track.center.x ? -1 : 1, sy: CGFloat = at.y > track.center.y ? 1 : -1
            let r: CGFloat = hasCarets ? Self.radius : 0
            let flat = abs(at.x - track.center.x) - r
            let drop: CGFloat = Self.arc + abs(at.y - track.center.y) - r + settled / 2
            let end = hasCarets ? flat + drop : flat
            let from = (settled + extra) / 2
            let head = from + (end - from) * ease
            let points = (0...48).map { index -> CGPoint in
                let q = head - 1 - (length - 2) * CGFloat(index) / 48
                let a = clamp((q - flat) / Self.arc) * .pi / 2
                let along: CGFloat = min(q, flat) + r * sin(a)
                let away: CGFloat = hasCarets ? r - r * cos(a) + max(0, q - flat - Self.arc) : 0
                return CGPoint(x: track.center.x + sx * along, y: track.center.y + sy * away)
            }
            halves.append(Self.strand(points, comet: comet, end: hot, opacity: hasCarets ? 1 : Double(1 - soft(u, 0.55, 1))))
            let tail = head - length
            reach = max(reach, tail < flat ? tail : flat + (track.reach - flat) * clamp((tail - flat) / Self.arc))
            if !hasCarets { reach = max(reach, tail + (track.reach - tail) * soft(u, 0.3, 1)) }
        }
        strands = halves
        trail = Self.trail(reach, u: u, hot: hot, comet: comet, track: track)
    }

    /// 靠近中线的那头先顺着小圆弧拐 90 度，剩下的一截跟着滑过去，躺平。在中线下面就往上弯，在上面就往下弯。
    private static func bend(_ s: CGFloat, solo: Caret, extra: CGFloat, track: Track) -> Strand {
        let height = solo.height, y = track.center.y, r = radius
        let side: CGFloat = solo.center.y > y ? 1 : -1
        let slide = soft(s, 0, split * 0.9)
        let grown = clamp((s / split - 0.64) / 0.36)
        let length = height + extra * grown * grown
        let head = (arc + height + extra) * pow(s / split, 1.9)
        let off = (solo.center.y - y - side * (r + height / 2)) * (1 - slide)
        let points = (0...40).map { index -> CGPoint in
            let q = head - 1 - (length - 2) * CGFloat(index) / 40
            let a = clamp(q / arc) * .pi / 2
            let along: CGFloat = r - r * cos(a) + max(0, q - arc)
            let away: CGFloat = r - r * sin(a) + max(0, -q)
            return CGPoint(x: along, y: y + off + side * away)
        }
        let left = points.map(\.x).min() ?? 0, right = points.map(\.x).max() ?? 0
        let move = solo.center.x + (track.center.x - solo.center.x) * slide - (left + right) / 2
        return strand(points.map { CGPoint(x: $0.x + move, y: $0.y) }, comet: 0, end: 249, opacity: 1)
    }

    /// 渐变沿对角方向铺：横着走、竖着走、拐弯时，走过的路和对角方向的进度都一一对应。
    private static func strand(_ points: [CGPoint], comet: CGFloat, end tone: CGFloat, opacity: Double) -> Strand {
        let head = points[0], tail = points[points.count - 1]
        guard comet >= 0.002 else { return Strand(points: points, opacity: opacity, start: head, end: tail, stops: []) }
        let sx: CGFloat = head.x < tail.x ? -1 : 1, sy: CGFloat = head.y < tail.y ? -1 : 1
        let far = max(0.01, (head.x - tail.x) * sx + (head.y - tail.y) * sy)
        let last = points.count - 1
        let stops = (0...16).map { index -> Stop in
            let at = Int((Double(last * index) / 16).rounded())
            let fade = comet * soft(CGFloat(at) / CGFloat(last), 0.06, 1)
            let gray = (249 + (tone - 249) * fade).rounded()
            let across = (head.x - points[at].x) * sx, down = (head.y - points[at].y) * sy
            let way = clamp((across + down) / far)
            return Stop(location: Double(way), gray: Double(gray), blue: Double(gray - 2 + fade.rounded()), glow: Double(1 - fade))
        }
        return Strand(points: points, opacity: opacity, start: head,
                      end: CGPoint(x: head.x - sx * far / 2, y: head.y - sy * far / 2), stops: stops)
    }

    /// 紧跟着的一段还亮，越往正中越早落成分隔线的灰，像余光慢慢收掉。
    private static func trail(_ reach: CGFloat, u: CGFloat, hot: CGFloat, comet: CGFloat, track: Track) -> Trail {
        let span = min(0.5, 150 / max(1, 2 * reach))
        let cool = (48 + (hot - 48) * (1 - soft(u, 0.06, 0.5))).rounded()
        let half = (0..<8).map { index -> Stop in
            let left: CGFloat = pow(1 - CGFloat(index) / 7, 2.2)
            let gray = Double((cool + (hot - cool) * left).rounded())
            return Stop(location: Double(span) * Double(index) / 7, gray: gray, blue: gray - 1, glow: 1)
        }
        let mirrored = half.reversed().map { Stop(location: 1 - $0.location, gray: $0.gray, blue: $0.blue, glow: 1) }
        return Trail(center: track.center, reach: min(track.reach, reach + 2 * comet), gradientReach: max(0, reach),
                     stops: half + mirrored)
    }
}

private func clamp(_ value: CGFloat) -> CGFloat { max(0, min(1, value)) }

private func soft(_ value: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
    let x = clamp((value - from) / (to - from))
    return x * x * (3 - 2 * x)
}

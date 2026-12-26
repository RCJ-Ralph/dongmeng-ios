import CoreGraphics
import Foundation

/// 商标键上的图标：19 个点拼成的商标，点开时合成「×」（画板「专注界面」，2026-12-27 Ralph 定）。
///
/// 每个点先认领「×」上的一处，展开时各自滑过去，两笔从中心往外长；转得快时外圈慢半拍，甩出弧度，慢下来自己绷直。
/// 原点是键心，单位 pt。
public struct KeyMark: Equatable, Sendable {
    public struct Dot: Equatable, Sendable {
        public var center: CGPoint
        public var radius: CGFloat
    }

    public let dots: [Dot]
    /// 「×」的两笔，还没长出来时是空的。
    public let strokes: [[CGPoint]]

    public static let strokeWidth: CGFloat = 2
    static let dotRadius: CGFloat = 1.4
    /// 「×」一笔从中心到末端的一半边长。
    private static let reach: CGFloat = 5.23

    /// 每个点散开时的 x、y，合成「×」时的 x、y。
    private static let places: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (-4.2, -7.275, -5.23, -5.23), (0, -7.275, 3.138, -3.138), (4.2, -7.275, 5.23, -5.23),
        (-6.3, -3.637, -3.138, -3.138), (-2.1, -3.637, -2.092, -2.092), (2.1, -3.637, 2.092, -2.092), (6.3, -3.637, 4.184, -4.184),
        (-8.4, 0, -4.184, -4.184), (-4.2, 0, -2.092, 2.092), (0, 0, 0, 0), (4.2, 0, 2.092, 2.092), (8.4, 0, 4.184, 4.184),
        (-6.3, 3.637, -4.184, 4.184), (-2.1, 3.637, -1.046, 1.046), (2.1, 3.637, 1.046, 1.046), (6.3, 3.637, 3.138, 3.138),
        (-4.2, 7.275, -5.23, 5.23), (0, 7.275, -3.138, 3.138), (4.2, 7.275, 5.23, 5.23),
    ]

    /// `fold`：0 是商标，1 是「×」。`spin`：此刻每秒转多少度，减弱动态效果时传 0。
    /// `bloom`：换到面对面时，点从正中旋着散开到哪了，外圈比里圈慢半拍。
    public init(fold: CGFloat = 0, spin: CGFloat = 0, bloom: CGFloat = 1) {
        let fold = min(1, max(0, fold))
        let lag: CGFloat = -34 * tanh(spin / 520)
        let moved = smooth(fold / 0.85)
        let radius = Self.dotRadius + (Self.strokeWidth / 2 - Self.dotRadius) * moved
        dots = Self.places.map { place -> Dot in
            let x = place.0 + (place.2 - place.0) * moved, y = place.1 + (place.3 - place.1) * moved
            let far = hypot(place.0, place.1) / 8.4, start: CGFloat = 0.16 + 0.22 * far, end: CGFloat = 0.58 + 0.4 * far
            let grown: CGFloat = bloom >= 1 ? 1 : smooth((bloom - start) / (end - start))
            let turn: CGFloat = lag * hypot(x, y) / 7.4 * .pi / 180 - 1.5 * (1 - grown)
            return Dot(center: CGPoint(x: grown * (x * cos(turn) - y * sin(turn)), y: grown * (x * sin(turn) + y * cos(turn))),
                       radius: radius * min(1, 1.6 * grown))
        }
        let length: CGFloat = Self.reach * CGFloat(2).squareRoot() * smooth((fold - 0.35) / 0.6)
        let slants: [CGFloat] = length > 0.05 ? [-45, 45] : []
        strokes = slants.map { slant -> [CGPoint] in
            (-10...10).map { step -> CGPoint in
                let t = CGFloat(step) / 10
                let angle: CGFloat = (lag * abs(t) + slant) * .pi / 180
                return CGPoint(x: length * t * cos(angle), y: length * t * sin(angle))
            }
        }
    }

    /// 拨语言时像咬着转盘的齿轮，过一种语言转六分之一圈。转六分之一圈和原来一样，所以停下来商标总是正的。
    public static func gear(at language: CGFloat) -> CGFloat {
        60 * (language - language.rounded(.down))
    }

    /// 图标整个转多少度。`tilt`：跟着弧线侧过去的；`focus`：滑到左下角的路上滚半圈。
    public static func degrees(tilt: CGFloat, gear: CGFloat = 0, fold: CGFloat = 0, focus: CGFloat = 0) -> CGFloat {
        (tilt + gear) * (1 - fold) + 90 * fold - 180 * focus
    }
}

private func smooth(_ value: CGFloat) -> CGFloat {
    let x = min(1, max(0, value))
    return x * x * (3 - 2 * x)
}

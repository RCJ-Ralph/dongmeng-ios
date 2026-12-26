import CoreGraphics
import Foundation

/// 左上角菜单键里的三条横线怎么变成对方的话筒：上面那条弯成托架，下面两条一条往上弯、一条往下弯，合成话筒身子；
/// 立杆从托架顶上长出来。坐标以图标中心为原点；话筒是给对方看的，所以倒着。
public struct MenuMic: Equatable, Sendable {
    /// 三条线，从上到下。
    public let lines: [[CGPoint]]
    /// 立杆的两头；还没长出来是 nil。
    public let stem: (from: CGPoint, to: CGPoint)?
    public let lineWidth: CGFloat

    public static func == (a: MenuMic, b: MenuMic) -> Bool {
        a.lines == b.lines && a.lineWidth == b.lineWidth && a.stem?.from == b.stem?.from && a.stem?.to == b.stem?.to
    }

    /// `progress`：0 是菜单，1 是话筒。
    public init(_ progress: CGFloat) {
        lines = Self.pairs.map { menu, mic in
            zip(menu, mic).map { CGPoint(x: $0.x + ($1.x - $0.x) * progress, y: $0.y + ($1.y - $0.y) * progress) }
        }
        let x = max(0, min(1, (progress - 0.55) / 0.45)), grown = x * x * (3 - 2 * x)
        let top = -5 - 1.125 * progress
        stem = grown > 0.02 ? (CGPoint(x: 0, y: top), CGPoint(x: 0, y: top - 2.625 * grown)) : nil
        lineWidth = 1.667 - 0.052 * progress
    }

    private static let segments = 36

    private static let pairs: [([CGPoint], [CGPoint])] = [
        (bar(to: 7.27, y: -5), hoop(radius: 6.125, leg: 1.75, y: 0, opens: 1)),
        (bar(to: 2.42, y: 0), hoop(radius: 2.625, leg: 3.0625, y: 0, opens: 1)),
        (bar(to: 4.04, y: 5), hoop(radius: 2.625, leg: 3.0625, y: 6.125, opens: -1)),
    ]

    private static func bar(to x: CGFloat, y: CGFloat) -> [CGPoint] {
        (0...segments).map { CGPoint(x: -7.27 + (x + 7.27) * CGFloat($0) / CGFloat(segments), y: y) }
    }

    /// 一个带两条直腿的半圆，按长度均匀取点。
    private static func hoop(radius r: CGFloat, leg: CGFloat, y: CGFloat, opens: CGFloat) -> [CGPoint] {
        let length = leg * 2 + .pi * r
        return (0...segments).map { index in
            let s = length * CGFloat(index) / CGFloat(segments)
            if s < leg { return CGPoint(x: -r, y: y + (leg - s) * opens) }
            if s > length - leg { return CGPoint(x: r, y: y + (s - length + leg) * opens) }
            let a = (s - leg) / r
            return CGPoint(x: -r * cos(a), y: y - r * sin(a) * opens)
        }
    }
}

/// 模式键外面那个白圈从一枚滑到另一枚：沿着按键槽走，转盘开着时槽是弯的；快的时候稍微拉长一点。
public struct ModeRing: Equatable, Sendable {
    public let center: CGPoint
    public let degrees: Double
    public let stretch: CGSize
    /// 白圈经过互换箭头时，箭头让一让。
    public let arrow: Double

    /// `sag`：两枚键之间那段弧拱起多高。`arrowX`：互换箭头在哪。
    public init(progress: Double, speed: Double, isFace: Bool, solo: CGPoint, face: CGPoint, sag: CGFloat, arrowX: CGFloat) {
        guard abs(progress - (isFace ? 1 : 0)) > 0.0001 || abs(speed) > 0.02 else {
            center = isFace ? face : solo
            degrees = 0
            stretch = CGSize(width: 1, height: 1)
            arrow = 1
            return
        }
        let half = (face.x - solo.x) / 2, sag = max(0.01, sag)
        let radius = (half * half + sag * sag) / (2 * sag)
        let edge = asin(min(1, half / radius))
        let angle = (2 * CGFloat(progress) - 1) * edge
        center = CGPoint(x: (solo.x + face.x) / 2 + radius * sin(angle), y: solo.y + radius * (cos(edge) - cos(angle)))
        degrees = Double(angle) * 180 / .pi
        let fast = min(0.09, abs(CGFloat(speed)) * 0.012)
        stretch = CGSize(width: 1 + fast, height: 1 - fast / 2)
        arrow = Double(max(0, min(1, (abs(center.x - arrowX) - 18) / 26)))
    }
}

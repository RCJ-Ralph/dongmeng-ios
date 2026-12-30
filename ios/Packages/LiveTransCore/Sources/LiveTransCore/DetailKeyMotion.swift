import CoreGraphics
import Foundation

/// 单向翻译菜单键右边的详情键：像水滴一样从菜单键里分裂出来、融回去（2026-12-30 Ralph 看过小样定的）。
/// 右上角的状态胶囊要展开、又会碰到它时，它先融回去，胶囊再出来；胶囊收得差不多了它就回来，不等收完。
public struct DetailKeyMotion: Equatable, Sendable {
    /// 两键圆心隔多远。
    public static let travel: CGFloat = 56
    /// 胶囊收到只比小圆多这么长时，它就可以回来。
    static let nearlyShut: CGFloat = 90

    /// 出来多少：0 完全在菜单键里，1 停稳。会冲过头一点。
    public private(set) var out: CGFloat = 0
    private var velocity: CGFloat = 0

    public init(isOut: Bool = false) { out = isOut ? 1 : 0 }

    /// 胶囊让开了没有。`length`、`open`：胶囊拉满多长、现在拉开了几成；`room`：不碰到详情键最多多长。
    public static func hasRoom(length: CGFloat, open: CGFloat, room: CGFloat) -> Bool {
        length <= room || (length - NoticeRow.height) * open < nearlyShut
    }

    /// 走一帧，返回还要不要再走。
    public mutating func step(_ dt: Double, isOut: Bool, haste: Double = 1) -> Bool {
        let target: CGFloat = isOut ? 1 : 0
        let w = CGFloat(2 * Double.pi / ((isOut ? 0.55 : 0.3) * haste)), z: CGFloat = isOut ? 0.86 : 1
        var rest = dt
        while rest > 0 {
            let h = CGFloat(min(rest, 0.004))
            velocity += (-w * w * (out - target) - 2 * z * w * velocity) * h
            out += velocity * h
            rest -= 0.004
        }
        if out < 0 {
            out = 0
            velocity = max(0, velocity)
        }
        guard abs(out - target) < 0.002, abs(velocity) < 0.02 else { return true }
        out = target
        velocity = 0
        return false
    }

    /// 详情键的圆心离菜单键圆心多远。
    public var distance: CGFloat { Self.travel * out }
    /// 图标浮出来多少。
    public var icon: CGFloat {
        let x = max(0, min(1, (out - 0.4) / 0.45))
        return x * x * (3 - 2 * x)
    }
    /// 胶囊可以出来了。
    public var isClear: Bool { out <= 0.2 }
    /// 点得到了。
    public var isReady: Bool { out > 0.8 }
    /// 两团要一起画：正在分裂、正在融回去。
    public var isMoving: Bool { out > 0.001 && (out != 1 || velocity != 0) }
    /// 断开以后，两个尖角收了多少。
    public var healed: CGFloat { max(0, min(1, cut - 1)) }

    private var cut: CGFloat { 2 * max(0, min(1, (distance - NoticeRow.height) / 12)) }

    /// 轮廓：原点是菜单键圆心，x 朝右。连着是一圈，断开是两圈，第二圈是详情键。
    public func outlines(inset: CGFloat = 0) -> [[CGPoint]] {
        let radius = NoticeRow.height / 2
        return LockGoo(micRadius: radius, lockRadius: radius, distance: distance, length: 0, cut: cut, neck: 9).points(inset: inset)
    }
}

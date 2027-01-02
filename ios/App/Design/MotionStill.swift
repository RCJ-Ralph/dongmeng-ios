import CoreGraphics
import Foundation
import LiveTransCore

/// 截图用：把进出专注、开关菜单停在第几帧（1/60 秒一帧），和画板同一刻并排比。
///
/// `f2f-lines-7-focus-tomenu8`：专注时打开菜单的第 8 帧。`tofocus` 进专注，`tonormal` 退出专注，`tomenu` 打开菜单，
/// `tohome` 关上菜单；前面带 `dial` 就是转盘正收回去。面对面都从小键展开着开始，和真的点进去一样。
struct MotionStill {
    enum Motion: String, CaseIterable {
        case focus = "tofocus", normal = "tonormal", menu = "tomenu", home = "tohome"
    }

    static let current: MotionStill? = {
        #if DEBUG || PREVIEW_BYPASS
        return LaunchScreen.name.flatMap { MotionStill($0) }
        #else
        return nil
        #endif
    }()

    let motion: Motion
    let isFace: Bool
    let isFocused: Bool
    let flow: MenuFlow
    let fan: KeyFan
    /// 转盘还展开多少。
    let bend: CGFloat

    /// 菜单露着，开着或者正在关。
    var showsMenu: Bool { motion == .menu || motion == .home }

    init?(_ screen: String) {
        let parts = screen.split(separator: "-").map(String.init)
        guard parts.count > 2, parts[1] == "lines",
              let (motion, frames) = parts.lazy.compactMap({ part -> (Motion, Int)? in
                  guard let motion = Motion.allCases.first(where: { part.hasPrefix($0.rawValue) }),
                        let frames = Int(part.dropFirst(motion.rawValue.count)) else { return nil }
                  return (motion, frames)
              }).first
        else { return nil }
        let isFace = parts[0] == "f2f", wasFocused = motion == .normal || (motion != .focus && parts.contains("focus"))
        let isFocused = motion == .focus || (motion != .normal && wasFocused)
        let hasFan = isFace && motion != .home && !parts.contains("dial")
        var flow = motion == .home ? MenuFlow(settled: .init(isOpen: true)) : MenuFlow()
        var fan = KeyFan(settled: .init(isOpen: hasFan, isFocused: wasFocused, menuFold: motion == .home ? 1 : 0, hasSwitch: true, hasTop: false))
        var bend: CGFloat = parts.contains("dial") ? 1 : 0, speed: CGFloat = 0
        for frame in 1...max(1, frames) {
            if motion == .menu || motion == .home { _ = flow.step(1.0 / 60, to: .init(isOpen: motion == .menu)) }
            // 小键先收，60 毫秒后才进出专注。
            let turns = !hasFan || frame > 3
            _ = fan.step(1.0 / 60, to: .init(isFocused: turns ? isFocused : wasFocused,
                                             menuFold: motion == .menu ? 1 : max(0, min(1, flow.share)), isHurried: motion == .menu, hasSwitch: true, hasTop: false))
            // `LT.Motion.panel` 那根弹簧。
            let w = 2 * CGFloat.pi / 0.5, h: CGFloat = 1.0 / 240
            for _ in 0..<4 {
                speed += (-w * w * bend - 2 * 0.86 * w * speed) * h
                bend += speed * h
            }
        }
        self.motion = motion
        self.isFace = isFace
        self.isFocused = isFocused
        self.flow = flow
        self.fan = fan
        self.bend = max(0, bend)
    }

    /// 底栏展开多少：平时是 0 或 1，停在半路时是那一刻。
    static func bend(_ isOpen: Bool) -> CGFloat { current?.bend ?? (isOpen ? 1 : 0) }
}

#if DEBUG
import UIKit

/// 只给界面测试看，带 `-LTPageProbe YES` 才有：回到登录页以后偶尔十几秒点不到，查是谁挡着（52840656791、52886402065）。
/// 读屏元素 debug.page：登录页走了几帧、那几枚键多亮、从上往下按下去碰到的是谁、屏幕上还有哪些系统控件和自己写的视图。
/// 读的时候才看一遍，平时什么都不做。只有视图的名字和位置，没有字。
final class PageProbe: UIView {
    static let shared = PageProbe(frame: CGRect(x: 0, y: 1, width: 1, height: 1))
    static let isOn = UserDefaults.standard.bool(forKey: "LTPageProbe")

    var ticks = 0
    private weak var stage: LaunchStage?
    /// 开场走到哪了：主页露出来、落下、放完，各在第几秒、第几帧。
    private var began = 0.0
    private var steps: [String] = []

    func follow(_ stage: LaunchStage) {
        self.stage = stage
        ticks = 0
        began = CACurrentMediaTime()
        steps = []
    }

    func note(_ stage: LaunchStage) {
        guard Self.isOn, stage === self.stage else { return }
        for (isDone, name) in [(stage.isHomeShown, "主页露出来"), (stage.isLanded, "落下"), (stage.isOver, "放完")]
        where isDone && !steps.contains(where: { $0.hasPrefix(name) }) {
            steps.append("\(name) \(String(format: "%.1f", CACurrentMediaTime() - began)) 秒 \(ticks) 帧")
        }
    }

    func show(in window: UIWindow) {
        isAccessibilityElement = true
        accessibilityIdentifier = "debug.page"
        isUserInteractionEnabled = false
        window.addSubview(self)
    }

    override var accessibilityValue: String? {
        get { report() }
        set {}
    }

    private func report() -> String {
        guard let window else { return "不在窗口上" }
        var parts: [String] = []
        if let stage {
            let bright = stage.buttons.map { String(format: "%.2f", $0.opacity) }.joined(separator: "/")
            parts.append("登录页 \(ticks) 帧 能点 \(stage.isOpen) 键 \(bright) 结束 \(stage.isOver)")
        } else {
            parts.append("没有登录页")
        }
        parts.append("开场 \(steps.isEmpty ? "还没露出主页" : steps.joined(separator: "，"))，到现在 \(String(format: "%.1f", CACurrentMediaTime() - began)) 秒")
        let root = window.rootViewController?.view
        parts.append("不给读 \(root?.accessibilityElementsHidden ?? false) 弹着 \(window.rootViewController?.presentedViewController != nil)")
        var hits: [String] = []
        for share in stride(from: 0.5, through: 0.98, by: 0.04) {
            let point = CGPoint(x: window.bounds.midX, y: window.bounds.height * share)
            let name = window.hitTest(point, with: nil).map { Self.name($0) } ?? "没有"
            if hits.last?.hasSuffix(" " + name) != true { hits.append("\(Int(point.y)) \(name)") }
        }
        parts.append("按下去 " + hits.joined(separator: "，"))
        parts.append("旁白摸到 " + touched(in: window).joined(separator: "，"))
        parts.append(atTop(in: window))
        parts.append("打字框 " + fields(in: window).joined(separator: "，"))
        var found: [String] = []
        list(window, in: window, into: &found)
        parts.append("还在的 \(found.count) 个 " + found.prefix(60).joined(separator: "，"))
        return parts.joined(separator: "；")
    }

    /// 旁白的手指摸下去碰到谁。按下去没人挡着、测试工具还说点不到时，看是不是这里挡着（52920594901）。只有种类和位置，没有字。
    private func touched(in window: UIWindow) -> [String] {
        guard #available(iOS 18.0, *) else { return ["系统太旧"] }
        var found: [String] = []
        for share in stride(from: 0.5, through: 0.98, by: 0.04) {
            let point = CGPoint(x: window.bounds.midX, y: window.bounds.height * share)
            var name = "没有"
            if let hit = window.accessibilityHitTest(point, event: nil) as? NSObject {
                let frame = hit.accessibilityFrame
                let isSane = [frame.minX, frame.minY, frame.width, frame.height].allSatisfy { $0.isFinite && abs($0) < 100_000 }
                name = String(String(describing: type(of: hit)).prefix(48))
                    + (isSane ? "(\(Int(frame.minX)) \(Int(frame.minY)) \(Int(frame.width)) \(Int(frame.height)))" : "")
            }
            if found.last?.hasSuffix(" " + name) != true { found.append("\(Int(point.y)) \(name)") }
        }
        return found
    }

    /// 顶上那一条：胶囊在这里。按下去、旁白摸下去碰到谁。
    private func atTop(in window: UIWindow) -> String {
        var found: [String] = []
        for y in stride(from: 50.0, through: 130, by: 20) {
            for share in [0.5, 0.65, 0.8] {
                let point = CGPoint(x: window.bounds.width * share, y: y)
                let hit = window.hitTest(point, with: nil).map { Self.name($0) } ?? "没有"
                var voice = "系统太旧"
                if #available(iOS 18.0, *) {
                    voice = (window.accessibilityHitTest(point, event: nil) as? NSObject).map { String(String(describing: type(of: $0)).prefix(48)) } ?? "没有"
                }
                let words = "\(hit)/\(voice)"
                if found.last?.hasSuffix(" " + words) != true { found.append("(\(Int(point.x)) \(Int(y))) \(words)") }
            }
        }
        return "顶上 " + found.joined(separator: "，")
    }

    /// 每个打字框：光标在不在里面、弹键盘被系统回绝过几次。没有字。
    private func fields(in view: UIView) -> [String] {
        var found: [String] = []
        if let field = view as? LoginTextField { found.append("光标在 \(field.isFirstResponder) 回绝 \(field.refusals) 次") }
        for child in view.subviews { found += fields(in: child) }
        return found
    }

    /// 自己写的视图、系统的控件和滚动的，按从下到上的次序。
    private func list(_ view: UIView, in window: UIWindow, into found: inout [String]) {
        guard !view.isHidden else { return }
        let isOurs = String(reflecting: type(of: view)).hasPrefix("LiveTrans.")
        if view !== self, isOurs || view is UIControl || view is UIScrollView {
            let frame = view.convert(view.bounds, to: window)
            let isSane = [frame.minX, frame.minY, frame.width, frame.height].allSatisfy { $0.isFinite && abs($0) < 100_000 }
            if isSane, frame.intersects(window.bounds) {
                found.append("\(Self.name(view))(\(Int(frame.minX)) \(Int(frame.minY)) \(Int(frame.width)) \(Int(frame.height)) 亮 \(String(format: "%.1f", view.alpha)))")
            }
        }
        for child in view.subviews { list(child, in: window, into: &found) }
    }

    private static func name(_ view: UIView) -> String { String(String(describing: type(of: view)).prefix(48)) }
}
#endif

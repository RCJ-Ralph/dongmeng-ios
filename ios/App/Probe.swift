// 只在测量分支里：数重画次数，记新句子来的那一刻滑行有没有断。
import UIKit
import os

enum Probe {
    private static let log = Logger(subsystem: "lt.diag", category: "probe")
    static let isOldBlink = ProcessInfo.processInfo.arguments.contains("-LTOldBlink")
    static let usesBounds = ProcessInfo.processInfo.arguments.contains("-LTNudgeBounds")
    static var phase = ""
    private static var counts: [String: Int] = [:]
    static func say(_ text: String) { log.fault("ASK \(text, privacy: .public)") }
    static func count(_ name: String) {
        guard !phase.isEmpty else { return }
        counts["\(phase) \(name)", default: 0] += 1
    }
    static func flush(_ why: String) {
        guard !counts.isEmpty else { return }
        say("\(why) \(isOldBlink ? "改前" : "改后") " + counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
        counts = [:]
    }

    private static var ticker: FrameTicker?
    static func follow(_ view: UIScrollView, moved: CGFloat, before: CGFloat) {
        let kind = view.isTracking ? "手指" : view.isDecelerating ? "滑行" : "停着"
        var frames: [String] = [], n = 0
        let start = CACurrentMediaTime()
        ticker = FrameTicker { [weak view] _ in
            guard let view else { return false }
            n += 1
            frames.append(String(format: "%.0f:%.1f%@", (CACurrentMediaTime() - start) * 1000, view.contentOffset.y, view.isDecelerating ? "d" : view.isTracking ? "t" : "s"))
            if n < 40 { return true }
            say(String(format: "补位 %@ 挪 %.1f 从 %.1f ", kind, moved, before) + (usesBounds ? "bounds " : "offset ") + frames.joined(separator: " "))
            return false
        }
    }
}

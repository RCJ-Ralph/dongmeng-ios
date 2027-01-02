#if PERF_PANEL
import Foundation
import LiveTransCore

/// 话筒从叫它开到真的收到声音用了多少毫秒。只在测试包里（`PERF_PANEL`），屏幕上不显示，跟着「复制性能记录」一起复制出去。
/// 只记时间，不记说了什么。
@MainActor
enum MicTiming {
    /// 一次开话筒的几步各在哪一刻。前三个在音频队列上写，开好以后主线程才读。
    final class Steps: @unchecked Sendable {
        let asked = MicTiming.now
        var began = 0.0, ready = 0.0, opened = 0.0
    }

    private(set) static var lines: [String] = []
    private static let kept = 60
    private static let clock: DateFormatter = {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "HH:mm:ss"
        return clock
    }()

    nonisolated static var now: Double { ProcessInfo.processInfo.systemUptime }

    static func opened(_ steps: Steps) {
        add("话筒开好 \(ms(steps.opened - steps.asked)) 毫秒（排队 \(ms(steps.began - steps.asked))，音频会话 \(ms(steps.ready - steps.began))，引擎 \(ms(steps.opened - steps.ready))）")
    }

    /// `samples`：第一段有多长。从按下到这时，除去这一段，就是开头最多少收了多久。
    static func heard(since pressed: Double, wasOpen: Bool, samples: Int) {
        let took = now - pressed, missed = max(0, took - Double(samples) / Double(AudioFormat.sampleRate))
        add("按下到第一段声音 \(ms(took)) 毫秒，开头最多少收 \(ms(missed))（按下时话筒\(wasOpen ? "开着" : "关着")）")
    }

    private static func ms(_ seconds: Double) -> Int { Int((seconds * 1000).rounded()) }

    private static func add(_ line: String) {
        lines.append("\(clock.string(from: Date())) \(line)")
        if lines.count > kept { lines.removeFirst(lines.count - kept) }
    }
}
#endif

import SwiftUI
import UIKit
import Observation

/// 面对面「滑一滑就专注」第 1 步的小试验：手指按着字幕时，底栏、中线一起动，字还 1:1 跟手吗。
/// 只有测试包带 `-LTSlide` 才开；不带时和原来完全一样。第 2 步换成正式的，这个文件里的开关就拿掉。
/// - `fall`：照画板，推过一半中线就往下走，同时补滚动位置。
/// - `wait`：退路，手指按着时中线不动，松手才走。
enum SlideTrial: String {
    case fall, wait

    static let current: SlideTrial? = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "LTSlide").flatMap { SlideTrial(rawValue: $0) }
        #else
        return nil
        #endif
    }()
}

#if DEBUG
/// 只给界面测试看：从按下到松手后 1.2 秒，每次画面排好以后，手指和字幕各在哪、底栏和中线走到几分。
@MainActor @Observable final class SlideTrace {
    static let shared = SlideTrace()

    private struct Spot: Equatable {
        var finger: CGFloat
        var text: CGFloat
        var sink: CGFloat
        var focus: CGFloat
    }

    /// 第一行是总结，第二行是每一次的「手指,字幕,底栏,中线」，都乘了 10（后两个乘 100）。
    private(set) var text = ""
    @ObservationIgnored private var spots: [Spot] = []
    @ObservationIgnored private var lifted: Int?
    @ObservationIgnored private weak var view: UIScrollView?
    @ObservationIgnored private var state: (() -> (CGFloat, CGFloat))?
    @ObservationIgnored private var observer: CFRunLoopObserver?
    @ObservationIgnored private var end: Task<Void, Never>?

    func start(_ view: UIScrollView, state: @escaping () -> (CGFloat, CGFloat)) {
        finish()
        self.view = view
        self.state = state
        spots = []
        lifted = nil
        text = ""
        // 排在 SwiftUI 排版和系统提交画面（2000000）后面，看到的就是这一帧真的画出来的。
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 2_000_001) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.note() }
        }
        self.observer = observer
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    func lift() {
        guard observer != nil, lifted == nil else { return }
        lifted = spots.count
        end = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(1.2))) != nil, !Task.isCancelled else { return }
            self?.finish()
        }
    }

    private func note() {
        guard let view, let state else { return }
        let (sink, focus) = state()
        let finger = lifted == nil ? view.panGestureRecognizer.translation(in: nil).y : spots.last?.finger ?? 0
        let spot = Spot(finger: finger, text: view.convert(CGPoint.zero, to: nil).y, sink: sink, focus: focus)
        if spots.last != spot { spots.append(spot) }
    }

    private func finish() {
        end?.cancel()
        end = nil
        guard let observer else { return }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = nil
        guard let first = spots.first else { return }
        let held = spots.prefix(max(1, lifted ?? spots.count))
        // 字幕走的减去手指走的。
        let gaps = held.map { ($0.text - first.text) - ($0.finger - first.finger) }
        let worst = gaps.map(abs).max() ?? 0
        let jump = zip(gaps.dropFirst(), gaps).map { abs($0 - $1) }.max() ?? 0
        let last = held.last ?? first, still = spots.last ?? first
        var parts: [String] = []
        for (index, spot) in spots.enumerated() {
            if index == lifted { parts.append("|") }
            parts.append(String(format: "%.0f,%.0f,%.0f,%.0f", (spot.finger - first.finger) * 10, (spot.text - first.text) * 10,
                                spot.sink * 100, spot.focus * 100))
        }
        let sums = [worst, jump, last.finger - first.finger, last.text - first.text, last.sink, last.focus, still.sink, still.focus]
        text = "\(held.count) " + sums.map { String(format: "%.3f", $0) }.joined(separator: " ") + "\n" + parts.joined(separator: " ")
    }
}

/// 眼睛看不到的 1×1 元素 debug.slide。
struct SlideTraceElement: View {
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("滑动记录")
            .accessibilityValue(SlideTrace.shared.text)
            .accessibilityIdentifier("debug.slide")
    }
}
#endif

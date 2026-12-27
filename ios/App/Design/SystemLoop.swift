import SwiftUI
import UIKit
import LiveTransCore

/// 一直重复的小动画：呼吸的光、转圈、等待的点。
/// 动作交给系统的合成器去放，App 自己不用每一帧重画：录着音放一小时也几乎不占处理器。
struct Loop: Equatable {
    enum Path: String {
        case opacity
        case scale = "transform.scale"
        case turn = "transform.rotation.z"
    }

    var path: Path
    /// 一轮里平均分布的几个值，首尾一样，中间匀速。
    var values: [Double]
    var period: Double
    /// 从什么时候开始算第一轮。
    var start = Date(timeIntervalSinceReferenceDate: 0)
    /// 慢慢明暗的 30 帧就看不出跳，转圈要 60。
    var rate: Float = 30

    /// 录音光、新句子的点共用的呼吸。
    static func breathing(since start: Date = Date(timeIntervalSinceReferenceDate: 0)) -> Loop {
        Loop(path: .opacity, values: samples(40) { Breathing.opacity(at: $0 * Breathing.period) }, period: Breathing.period, start: start)
    }

    static func samples(_ count: Int, _ value: (Double) -> Double) -> [Double] {
        (0...count).map { value(Double($0) / Double(count)) }
    }

    fileprivate var animation: CAAnimation {
        let animation = CAKeyframeAnimation(keyPath: path.rawValue)
        animation.values = values
        animation.duration = period
        animation.repeatCount = .infinity
        // 进后台再回来还在放。
        animation.isRemovedOnCompletion = false
        animation.timeOffset = max(0, Date().timeIntervalSince(start)).truncatingRemainder(dividingBy: period)
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: min(15, rate), maximum: rate, preferred: rate)
        return animation
    }
}

/// 里面的画面不动，只有这一层在动。只给看，点不到。
struct SystemLoop<Content: View>: UIViewRepresentable {
    let loops: [Loop]
    @ViewBuilder let content: Content

    func makeUIView(context: Context) -> LoopView {
        let host = UIHostingController(rootView: content)
        host.safeAreaRegions = []
        context.coordinator.host = host
        return LoopView(host.view)
    }

    func updateUIView(_ view: LoopView, context: Context) {
        context.coordinator.host?.rootView = content
        view.loops = loops
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LoopView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var host: UIHostingController<Content>?
    }
}

/// 一个圆点，不值得专门装一层 SwiftUI。
struct LoopDot: UIViewRepresentable {
    var color: Color
    let loops: [Loop]

    func makeUIView(context: Context) -> LoopView { LoopView(Dot()) }

    func updateUIView(_ view: LoopView, context: Context) {
        view.inner.backgroundColor = UIColor(color)
        view.loops = loops
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LoopView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    private final class Dot: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            layer.cornerRadius = min(bounds.width, bounds.height) / 2
        }
    }
}

final class LoopView: UIView {
    let inner: UIView
    var loops: [Loop] = [] {
        didSet { if loops != oldValue { play() } }
    }

    init(_ inner: UIView) {
        self.inner = inner
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        inner.backgroundColor = .clear
        addSubview(inner)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 正在放缩放、转动：不能直接设 frame。
        inner.bounds = CGRect(origin: .zero, size: bounds.size)
        inner.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    /// 离开屏幕时系统会把动画拿掉，回来重新放，接着原来的节奏。
    override func didMoveToWindow() {
        super.didMoveToWindow()
        play()
    }

    private func play() {
        inner.layer.removeAllAnimations()
        guard window != nil, !UserDefaults.standard.bool(forKey: "LTNoLoop") else { return }
        for loop in loops { inner.layer.add(loop.animation, forKey: loop.path.rawValue) }
    }
}

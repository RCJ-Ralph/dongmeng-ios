import SwiftUI
import UIKit
import CoreHaptics
import Observation
import LiveTransCore

/// 面对面那条中线：上下拉，自己决定两半各占多少（画板「中线可拉」，2026-12-29 Ralph：「想要随便停，不分档」「可以，做进 App」）。
/// 松手停在哪就是哪，连点两下回正中；平时还是那条细线，不画把手。只在这次打开 App 时记着。
/// 尺寸都是 393×852 画布上的，离正中多远叫 `offset`，往下是正。
@MainActor @Observable final class MidlineStage {
    /// 每帧都变，只让真正要重画的小块去读（`SplitHeight`、`SplitMoving`、`MidlineLine`）。
    private(set) var motion = MidlineMotion()
    /// 上次松手停在哪。专注时能拉得更远：退出专注先夹回来，再进去还在原处。
    private(set) var want = 0.0
    /// 手指按着，或者正弹回去：位置由 `motion` 定；其余时候看 `want`。
    private(set) var isPlaced = false
    /// 线还亮着、弯着。
    private(set) var isLit = false
    /// 两头要让开什么。
    private(set) var page = MidlinePage()
    #if DEBUG
    /// 测试用：一共走了多少帧。`-LTMidlineCount YES` 才记。
    private(set) var frames = 0
    private static let counts = UserDefaults.standard.bool(forKey: "LTMidlineCount")
    #endif

    @ObservationIgnored private var ticker: FrameTicker?
    @ObservationIgnored private var lastTap: Date?
    @ObservationIgnored private let feel = MidlineFeel()
    /// 连点两下，隔这么久以内才算。
    private static let double: TimeInterval = 0.36

    init() {
        #if DEBUG || PREVIEW_BYPASS
        // 截图用：`-LTMidline -173` 一进来就停在那儿。
        want = UserDefaults.standard.double(forKey: "LTMidline")
        #endif
    }

    private var isCalm: Bool { UIAccessibility.isReduceMotionEnabled }

    /// 离正中多远。`focus`：进专注走到哪了，0…1。
    func offset(_ focus: CGFloat) -> CGFloat { CGFloat(isPlaced ? motion.offset : page.limits(Double(focus)).fit(want)) }

    /// 停稳时离正中多远，手指按着时不跟着变。
    func rested(_ focus: CGFloat) -> CGFloat { CGFloat(page.limits(Double(focus)).fit(want)) }

    /// 中线在哪。
    func middle(_ focus: CGFloat) -> CGFloat { CGFloat(MidlinePage.rest + MidlinePage.fall * Double(focus)) + offset(focus) }

    // MARK: - 手指

    /// `point`：按在画布上哪里。
    func press(_ point: CGPoint, focus: CGFloat) {
        let now = offset(focus)
        play(motion.press(x: Double(point.x - MidlineLine.leading), gap: Double(point.y - middle(focus)) - 0.5, at: Double(now),
                          limits: page.limits(Double(focus)), isCalm: isCalm))
        follow()
    }

    /// `x`：手指在画布上的横向位置；`moved`：从按下的地方上下走了多少。
    func drag(x: CGFloat, moved: CGFloat) {
        guard motion.isHeld else { return }
        play(motion.drag(x: Double(x - MidlineLine.leading), moved: Double(moved), isCalm: isCalm))
        follow()
    }

    func release(at time: Date, focus: CGFloat) {
        guard motion.isHeld else { return }
        let limits = page.limits(Double(focus))
        if !motion.isTap {
            lastTap = nil
            let rest = limits.fit(motion.offset)
            want = rest
            play(motion.release(to: rest, isCalm: isCalm))
        } else if let lastTap, time.timeIntervalSince(lastTap) < Self.double {
            self.lastTap = nil
            want = 0
            play(motion.release(to: 0, beats: abs(motion.offset) > 1, isCalm: isCalm))
        } else {
            // 只点了一下：线回到按之前的地方，不震。
            lastTap = time
            play(motion.release(to: limits.fit(motion.heldFrom ?? 0), isCalm: isCalm))
        }
        follow()
        feel.ready()
    }

    /// 这一下不算了：来电、切后台、横着划开了菜单、打开了转盘。线回到按之前的地方。
    func cancel(focus: CGFloat) {
        guard motion.isHeld else { return }
        lastTap = nil
        play(motion.release(to: page.limits(Double(focus)).fit(motion.heldFrom ?? 0), isCalm: isCalm))
        follow()
    }

    /// 旁白上下调。
    func nudge(by step: CGFloat, focus: CGFloat) {
        guard !motion.isHeld else { return }
        let now = Double(offset(focus)), limits = page.limits(Double(focus))
        motion.stop(at: now)
        let rest = limits.fit(limits.fit(want) + Double(step))
        want = rest
        play(motion.go(to: rest, isCalm: isCalm))
        follow()
    }

    // MARK: - 版面变了

    /// 屏幕大小、问候语在不在、问候语几行变了。
    func fit(_ next: MidlinePage, focus: CGFloat) {
        guard next != page else { return }
        let before = offset(focus)
        page = next
        let after = rested(focus)
        guard !motion.isHeld, isSettled, before != after else {
            isSettled = true
            return
        }
        motion.stop(at: Double(before))
        play(motion.go(to: Double(after), isCalm: isCalm))
        follow()
    }

    /// 第一次量好之前不用动画。
    @ObservationIgnored private var isSettled = false

    /// 进出专注，两半跟着版面走，不弹了。
    func refocus(_ focus: CGFloat) {
        guard !motion.isHeld, motion.home != nil else { return }
        motion.stop(at: Double(rested(focus)))
        follow()
    }

    /// 面对面在屏幕上了：把震动备好。
    func ready() { feel.ready() }

    // MARK: - 一帧一帧走

    /// 只在有东西要动的时候跟着屏幕刷新，停稳就歇。
    private func follow() {
        sync()
        guard motion.isRunning, ticker == nil else { return }
        ticker = FrameTicker { [weak self] dt in MainActor.assumeIsolated { self?.tick(dt) ?? false } }
    }

    private func tick(_ dt: Double) -> Bool {
        var next = motion
        let beats = next.step(dt)
        motion = next
        #if DEBUG
        if Self.counts { frames += 1 }
        #endif
        play(beats)
        sync()
        if !next.isRunning { ticker = nil }
        return next.isRunning
    }

    private func sync() {
        let placed = motion.isHeld || motion.home != nil, lit = motion.isRunning || motion.glow > 0
        if isPlaced != placed { isPlaced = placed }
        if isLit != lit { isLit = lit }
    }

    private func play(_ beats: [MidlineMotion.Beat]) {
        for beat in beats { feel.play(beat) }
    }
}

/// 拉中线的震动，一共四处：按住（像被吸住：先轻轻鼓起来，再短促一下）、经过正中、拉到头、连点回到正中。松手不震。
@MainActor final class MidlineFeel {
    /// 按住那一下的轻重，备了三档，换这里就行：鼓起来多强、那一下多强、多脆。
    struct Grip {
        let swell: Float
        let snap: Float
        let edge: Float

        static let light = Grip(swell: 0.3, snap: 0.55, edge: 0.4)
        static let middle = Grip(swell: 0.45, snap: 0.8, edge: 0.5)
        static let heavy = Grip(swell: 0.6, snap: 1, edge: 0.35)
    }

    static let grip = Grip.middle

    private let hasEngine = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var engine: CHHapticEngine?
    private var isOn = false
    /// 手机放不了一小段的，退回单下。
    private let plain = UIImpactFeedbackGenerator(style: .medium)
    private let small = UIImpactFeedbackGenerator(style: .rigid)

    /// 提前开好，按下去那一刻才不慢半拍。一会儿没用，系统会自己关掉。
    func ready() {
        guard hasEngine else { return plain.prepare() }
        if engine == nil {
            engine = try? CHHapticEngine()
            engine?.playsHapticsOnly = true
            engine?.isAutoShutdownEnabled = true
            engine?.stoppedHandler = { [weak self] _ in Task { @MainActor in self?.isOn = false } }
            engine?.resetHandler = { [weak self] in Task { @MainActor in self?.isOn = false } }
        }
        guard !isOn, let engine else { return }
        isOn = true
        engine.start { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor in self?.isOn = false }
        }
    }

    func play(_ beat: MidlineMotion.Beat) {
        guard hasEngine else { return fall(back: beat) }
        do {
            ready()
            guard let engine else { return fall(back: beat) }
            try engine.start()
            isOn = true
            try engine.makePlayer(with: pattern(beat)).start(atTime: CHHapticTimeImmediate)
        } catch {
            isOn = false
            fall(back: beat)
        }
    }

    private func fall(back beat: MidlineMotion.Beat) {
        switch beat {
        case .grab: plain.impactOccurred(intensity: CGFloat(Self.grip.snap))
        case .middle: small.impactOccurred(intensity: 0.5)
        case .end: small.impactOccurred(intensity: 0.6)
        case .home: small.impactOccurred(intensity: 0.5)
        }
    }

    private func pattern(_ beat: MidlineMotion.Beat) throws -> CHHapticPattern {
        func tap(_ strength: Float, _ edge: Float, at time: TimeInterval = 0) -> CHHapticEvent {
            .init(eventType: .hapticTransient, parameters: [.init(parameterID: .hapticIntensity, value: strength),
                                                            .init(parameterID: .hapticSharpness, value: edge)], relativeTime: time)
        }
        switch beat {
        case .middle: return try CHHapticPattern(events: [tap(0.45, 0.6)], parameters: [])
        case .end: return try CHHapticPattern(events: [tap(0.55, 0.3)], parameters: [])
        case .home: return try CHHapticPattern(events: [tap(0.5, 0.5)], parameters: [])
        case .grab:
            let grip = Self.grip
            let swell = CHHapticEvent(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: grip.swell),
                                                                                 .init(parameterID: .hapticSharpness, value: 0.12)],
                                      relativeTime: 0, duration: 0.065)
            let rise = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                .init(relativeTime: 0, value: 0.15), .init(relativeTime: 0.039, value: 0.45), .init(relativeTime: 0.065, value: 1)
            ], relativeTime: 0)
            return try CHHapticPattern(events: [swell, tap(grip.snap, grip.edge, at: 0.073)], parameterCurves: [rise])
        }
    }
}

// MARK: - 两半跟着走

/// 两半的高度：进专注、拉中线都跟着。`sign`：中线往下时变高是 1，变矮是 -1。
struct SplitHeight: ViewModifier {
    let keys: KeyStage
    let pull: MidlineStage
    var width: CGFloat?
    let base: CGFloat
    let grow: CGFloat
    let sign: CGFloat
    let sy: CGFloat
    var alignment: Alignment = .topLeading

    func body(content: Content) -> some View {
        content.frame(width: width, height: max(0, base + grow * keys.focus + sign * pull.offset(keys.focus) * sy), alignment: alignment)
    }
}

/// 拉中线每走一帧，只重画里面这一小块。
struct SplitMoving<Content: View>: View {
    let keys: KeyStage
    let pull: MidlineStage
    @ViewBuilder let content: (_ focus: CGFloat, _ offset: CGFloat) -> Content

    var body: some View { content(keys.focus, pull.offset(keys.focus)) }
}

// MARK: - 线

/// 那条细线。拉的时候弯、从手指处亮起来；平时只有底线。
struct MidlineLine: View {
    let pull: MidlineStage
    let sx: CGFloat
    let sy: CGFloat

    static let leading: CGFloat = 32.5
    static let width: CGFloat = 328
    private static let room = CGSize(width: 12, height: 40)

    var body: some View {
        LT.Color.hairline
            .frame(width: Self.width * sx, height: 1 * sy)
            .opacity(pull.isLit ? 0 : 1)
            .overlay {
                if pull.isLit {
                    bent.frame(width: Self.width * sx + 2 * Self.room.width, height: Self.room.height * sy)
                }
            }
    }

    private var bent: some View {
        let motion = pull.motion
        return Canvas { context, size in
            let curve = motion.curve.map { CGFloat($0) }
            let left = Self.room.width, middle = size.height / 2, pitch = CGFloat(MidlineMotion.pitch)
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: left + x * sx, y: middle + y * sy) }
            var path = Path()
            path.move(to: point(0, curve[0]))
            for index in 1..<(curve.count - 1) {
                let x = CGFloat(index) * pitch
                path.addQuadCurve(to: point(x + pitch / 2, (curve[index] + curve[index + 1]) / 2), control: point(x, curve[index]))
            }
            path.addLine(to: point(Self.width, curve[curve.count - 1]))
            context.stroke(path, with: .color(LT.Color.hairline), lineWidth: 1 * sy)

            let glow = CGFloat(motion.glow), grow = min(1, max(0, CGFloat(motion.grow))), center = CGFloat(motion.center)
            guard glow > 0 else { return }
            let ink = LT.Color.text
            func light(_ stops: [(Double, CGFloat)], reach: CGFloat) -> GraphicsContext.Shading {
                .linearGradient(Gradient(stops: stops.map { .init(color: ink.opacity($0.0), location: $0.1) }),
                                startPoint: point(center - reach, 0), endPoint: point(center + reach, 0))
            }
            // 整条：从手指处往两边长开，手指处最亮。
            var whole = context
            whole.clip(to: Path(CGRect(x: point(center * (1 - grow), 0).x, y: 0, width: Self.width * grow * sx, height: size.height)))
            whole.opacity = Double(0.9 * glow)
            whole.stroke(path, with: light([(0.34, 0), (0.62, 0.28), (1, 0.5), (0.62, 0.72), (0.34, 1)], reach: 200), lineWidth: (1 + 1.1 * glow) * sy)
            // 手指底下那一段再粗一点。
            var near = context
            near.opacity = Double(glow * grow)
            near.stroke(path, with: light([(0, 0), (1, 0.5), (0, 1)], reach: 60), lineWidth: 3.4 * sy)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - 按住的地方

/// 中线上下各 22 能按住拉；有定位条的那一侧让出 44 宽。上下滚字在这以外起手，横着划照旧开菜单。
struct MidlineHandle: View {
    let pull: MidlineStage
    let keys: KeyStage
    let menu: MenuStage
    /// 两头要让开什么。
    let page: MidlinePage
    /// 转盘、存档、菜单开着，正在换模式，都不能拉。
    let isOn: Bool
    let hasFarBar: Bool
    let hasNearBar: Bool
    let sx: CGFloat
    let sy: CGFloat

    /// 手指在上面。来电、切后台会取消手势，那时没有 `onEnded`，靠它复位来收尾。
    @GestureState private var isTouched = false
    /// 这一下已经接住了。
    @State private var isTaken = false

    private var height: CGFloat { max(44, 44 * sy) }

    var body: some View {
        Color.clear
            .frame(width: FaceToFaceLayout.pageWidth * sx, height: height)
            .contentShape(Reach(side: 44 * sx, cutsFar: hasFarBar, cutsNear: hasNearBar))
            .gesture(drag)
            .allowsHitTesting(isOn)
            .onChange(of: isTouched) { _, touched in
                guard !touched else { return }
                isTaken = false
                pull.cancel(focus: keys.focus)
            }
            .onChange(of: isOn, initial: true) { _, isOn in
                if isOn { pull.ready() } else { pull.cancel(focus: keys.focus) }
            }
            .onChange(of: page, initial: true) { _, page in pull.fit(page, focus: keys.focus) }
            .onChange(of: keys.isFocused) { _, _ in pull.refocus(keys.focus) }
            .modifier(Spoken(pull: pull, keys: keys, isOn: isOn, sy: sy))
            .modifier(Place(pull: pull, keys: keys, height: height, sy: sy))
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTouched) { _, touched, _ in touched = true }
            .onChanged { value in
                if !isTaken {
                    isTaken = true
                    pull.press(CGPoint(x: value.startLocation.x / sx, y: value.startLocation.y / sy), focus: keys.focus)
                }
                // 横着划开了菜单，中线回原处。
                if menu.flow.isDragging { return pull.cancel(focus: keys.focus) }
                pull.drag(x: value.location.x / sx, moved: value.translation.height / sy)
            }
            .onEnded { value in
                isTaken = false
                pull.release(at: value.time, focus: keys.focus)
            }
    }

    /// 上半的定位条在屏幕左边，下半的在右边。
    private struct Reach: Shape {
        let side: CGFloat
        let cutsFar: Bool
        let cutsNear: Bool

        func path(in rect: CGRect) -> Path {
            let left = cutsFar ? side : 0, right = cutsNear ? side : 0
            var path = Path(CGRect(x: left, y: 0, width: rect.width - left, height: rect.height / 2))
            path.addRect(CGRect(x: 0, y: rect.height / 2, width: rect.width - right, height: rect.height / 2))
            return path
        }
    }

    /// 跟着中线走。
    private struct Place: ViewModifier {
        let pull: MidlineStage
        let keys: KeyStage
        let height: CGFloat
        let sy: CGFloat

        func body(content: Content) -> some View { content.offset(y: (pull.middle(keys.focus) + 0.5) * sy - height / 2) }
    }

    /// 旁白：上下调，一格 20，读两半各占多少。
    private struct Spoken: ViewModifier {
        let pull: MidlineStage
        let keys: KeyStage
        let isOn: Bool
        let sy: CGFloat

        func body(content: Content) -> some View {
            let focus: CGFloat = keys.isFocused ? 1 : 0
            let far = Int(((CGFloat(MidlinePage.rest + MidlinePage.fall * Double(focus)) + pull.rested(focus)) / FaceToFaceLayout.pageHeight * 100).rounded())
            content
                .accessibilityElement()
                .accessibilityLabel("拉动中线，调两半的大小")
                .accessibilityValue("对方一半占 \(far)%，我方一半占 \(100 - far)%")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: pull.nudge(by: -20, focus: focus)
                    case .decrement: pull.nudge(by: 20, focus: focus)
                    @unknown default: break
                    }
                }
                .accessibilityIdentifier("f2f.midline")
                .accessibilityHidden(!isOn)
        }
    }
}

#if DEBUG
/// 测试用：一共走了多少帧，停稳以后不该再变。
struct MidlineCount: View {
    let pull: MidlineStage
    static let isOn = UserDefaults.standard.bool(forKey: "LTMidlineCount")

    var body: some View {
        if Self.isOn {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel("frames")
                .accessibilityValue("\(pull.frames)")
                .accessibilityIdentifier("debug.midline")
        }
    }
}
#endif

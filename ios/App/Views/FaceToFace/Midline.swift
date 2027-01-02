import SwiftUI
import UIKit
import Observation
import LiveTransCore

/// 面对面那条中线：上下拉，自己决定两半各占多少（画板「中线可拉」，2026-12-29 Ralph：「想要随便停，不分档」「可以，做进 App」）。
/// 松手停在哪就是哪，连点两下回正中；平时还是那条细线，不画把手。只在这次打开 App 时记着。
/// 尺寸都是 393×852 画布上的，离正中多远叫 `offset`，往下是正。
@MainActor @Observable final class MidlineStage {
    /// 弯多少、亮多少，每帧都变：只有画线的 `MidlineLine` 去读。
    private(set) var motion = MidlineMotion()
    /// 线走到哪了，真挪了才变：两半字幕跟着它。线只是在弯、在亮的时候，字幕不用重排。
    private(set) var spot = 0.0
    /// 上次松手停在哪。专注时能拉得更远：退出专注先夹回来，再进去还在原处。
    private(set) var want = 0.0
    /// 手指按着，或者正弹回去：位置由 `spot` 定；其余时候看 `want`。
    private(set) var isPlaced = false
    /// 线还亮着、弯着。
    private(set) var isLit = false
    /// 两头要让开什么。
    private(set) var page = MidlinePage()
    #if DEBUG
    /// 测试用：一共走了多少帧。`-LTMidlineCount YES` 才记。
    private(set) var frames = 0
    /// 其中有多少帧线真的挪了，字幕要重排。
    @ObservationIgnored private var shifts = 0
    /// 测试用：什么时候按下、抬起、被取消。
    private(set) var trace = ""
    func note(_ what: String) {
        guard Self.counts else { return }
        trace += "\(what)\(Int(CACurrentMediaTime() * 1000)) "
    }
    /// 上一次收到这根手指的消息，是手指自己的哪个时刻。
    @ObservationIgnored private var lastHeard = 0.0
    /// 测试用：手指自己的时刻，不是处理到它的时刻。按下、松开、被打断都记；隔了半秒以上又动的也记，
    /// 看得出是不是少收了一次松手，把下一次点按接在了后面。
    func hear(_ finger: TouchWatcher.Finger, height: CGFloat) {
        guard Self.counts else { return }
        let gap = finger.time - lastHeard, at = Int(finger.time * 1000)
        lastHeard = finger.time
        switch finger.phase {
        case .began: trace += "始\(at) "
        case .ended: trace += "终\(at) "
        case .cancelled: trace += "断\(at) "
        case .moved where gap > 0.5: trace += "隔\(Int(gap * 1000))毫秒动到线的\(Int(finger.place.y - height / 2)) "
        default: break
        }
    }
    private static let counts = UserDefaults.standard.bool(forKey: "LTMidlineCount")
    #endif

    @ObservationIgnored private var ticker: FrameTicker?
    @ObservationIgnored private var lastTap: Date?
    /// 按下时两头的范围。
    @ObservationIgnored private var limits = MidlineLimits(low: 0, high: 0)
    /// 连点两下，隔这么久以内才算。
    private static let double: TimeInterval = 0.36

    init() {
        #if DEBUG || PREVIEW_BYPASS
        // 截图用：`-LTMidline 上173`、`-LTMidline 150` 一进来就停在那儿（负号开头的，系统会当成另一个参数名）。
        let place = UserDefaults.standard.string(forKey: "LTMidline") ?? ""
        want = (place.hasPrefix("上") ? -1 : 1) * (Double(place.drop { $0 == "上" }) ?? 0)
        #endif
    }

    private var isCalm: Bool { UIAccessibility.isReduceMotionEnabled }

    /// 离正中多远。`focus`：进专注走到哪了，0…1。
    func offset(_ focus: CGFloat) -> CGFloat { CGFloat(isPlaced ? spot : page.limits(Double(focus)).fit(want)) }

    /// 停稳时离正中多远，手指按着时不跟着变。
    func rested(_ focus: CGFloat) -> CGFloat { CGFloat(page.limits(Double(focus)).fit(want)) }

    /// 中线在哪。
    func middle(_ focus: CGFloat) -> CGFloat { CGFloat(MidlinePage.rest + MidlinePage.fall * Double(focus)) + offset(focus) }

    /// 中线比平时往下多少，屏幕上的，凑成整像素。我方那半从这里排起，字幕的滚动位置也照这个数补：
    /// 两边各自凑整的话，松手后快停下来的那一段，字会一像素一像素地来回抖。
    func drop(_ focus: CGFloat, sy: CGFloat, scale: CGFloat) -> CGFloat {
        let exact: CGFloat = (CGFloat(MidlinePage.fall) * focus + offset(focus)) * sy
        return CGFloat(SlideCarry.whole(Double(exact), scale: Double(scale)))
    }

    // MARK: - 手指

    /// `point`：按在画布上哪里。
    func press(_ point: CGPoint, focus: CGFloat) {
        #if DEBUG
        note("按")
        #endif
        let now = offset(focus)
        limits = page.limits(Double(focus))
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
        #if DEBUG
        note(motion.isTap ? "点" : "抬")
        #endif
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
    }

    /// 这一下不算了：来电、切后台、横着划开了菜单、打开了转盘。线回到按之前的地方。
    func cancel(focus: CGFloat) {
        guard motion.isHeld else { return }
        #if DEBUG
        note("取消")
        #endif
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
        if !next.isRunning {
            ticker = nil
            #if DEBUG
            note("停（\(frames) 帧，挪 \(shifts)）")
            #endif
        }
        return next.isRunning
    }

    private func sync() {
        let placed = motion.isHeld || motion.home != nil, lit = motion.isRunning || motion.glow > 0
        if spot != motion.offset {
            spot = motion.offset
            #if DEBUG
            if Self.counts { shifts += 1 }
            #endif
        }
        if isPlaced != placed { isPlaced = placed }
        if isLit != lit { isLit = lit }
    }

    /// 一共四处：按住（像被吸住）、经过正中、拉到头、连点回到正中。松手不震。
    private func play(_ beats: [MidlineMotion.Beat]) {
        for beat in beats {
            switch beat {
            case .grab: Hand.play(.line)
            case .middle: Hand.play(.middle)
            case .end: Hand.play(.taut)
            case .home: Hand.play(.home)
            }
        }
        // 拉过了头，手里越拉越紧。
        let over = motion.isHeld ? abs(motion.offset - limits.fit(motion.offset)) : 0
        if over > 0.5 { Hand.pull(.taut, to: over / 34) } else { Hand.release(.taut) }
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
    /// 手指推着字幕时底栏和中线不同步：底栏每多沉一份，这一半多露出这么高。平时两个一样，不起作用。
    var reach: CGFloat = 0
    var alignment: Alignment = .topLeading

    func body(content: Content) -> some View {
        content.frame(width: width, height: max(0, base + grow * keys.focus + reach * (keys.sink - keys.focus)
                                                + sign * pull.offset(keys.focus) * sy), alignment: alignment)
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

    /// 手指在上面，记着是什么时候按下的。来电、切后台会取消手势，那时没有 `onEnded`，靠它复位来收尾。
    @GestureState private var touch: Date?
    /// 已经接住的那一下是什么时候按下的。
    @State private var taken: Date?
    @State private var finger = Finger()

    /// 只看不抢：手指自己什么时候按下、离开。变了不用重画。
    private final class Finger {
        var downs = 0
        var isAway = true
        /// 这一次按下已经收过尾：迟来的移动、松手都不再算。
        var isSettled = false
        var last: DragGesture.Value?
        /// 替它收了尾、它自己还没说完的那一次从哪起手：下一次点按可能被并进它里面，都不算。
        var orphan: CGPoint?
    }

    private var height: CGFloat { max(44, 44 * sy) }

    var body: some View {
        Color.clear
            .frame(width: FaceToFaceLayout.pageWidth * sx, height: height)
            .contentShape(Reach(side: 44 * sx, cutsFar: hasFarBar, cutsNear: hasNearBar))
            .gesture(drag)
            .allowsHitTesting(isOn)
            .background {
                watch
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onChange(of: touch) { old, new in
                guard let old, new != old, !Self.losesEnd else { return }
                // 正常抬手时等 `onEnded` 先走；连点两下时这里会来晚，只收上一下，不把刚按下的第二下取消掉。
                DispatchQueue.main.async {
                    guard let taken, taken.timeIntervalSince(old) < 0.02 else { return }
                    self.taken = nil
                    finger.isSettled = true
                    pull.cancel(focus: keys.focus)
                }
            }
            .onChange(of: isOn, initial: true) { _, isOn in
                if !isOn { pull.cancel(focus: keys.focus) }
            }
            .onChange(of: page, initial: true) { _, page in pull.fit(page, focus: keys.focus) }
            .onChange(of: keys.isFocused) { _, _ in pull.refocus(keys.focus) }
            .modifier(Spoken(pull: pull, keys: keys, isOn: isOn, sy: sy))
            .modifier(Place(pull: pull, keys: keys, height: height, sy: sy))
    }

    private var watch: TouchWatch {
        var watch = TouchWatch(onDown: { _ in fingerDown() }, onMove: { _ in }, onUp: { fingerLeft() })
        #if DEBUG
        if MidlineCount.isOn { watch.onTrack = { pull.hear($0, height: height) } }
        #endif
        return watch
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($touch) { value, touch, _ in if touch == nil { touch = value.time } }
            .onChanged { value in follow(value) }
            .onEnded { value in
                guard !Self.losesEnd else { return }
                if finger.orphan == value.startLocation { finger.orphan = nil; return }
                guard taken != nil else { return }
                // 划得快、手机又忙的时候，最后一段移动只在松手里才有。
                follow(value)
                settle(value)
            }
    }

    private func follow(_ value: DragGesture.Value) {
        guard !finger.isSettled, finger.orphan != value.startLocation else { return }
        finger.orphan = nil
        finger.last = value
        if taken == nil {
            taken = value.time
            pull.press(CGPoint(x: value.startLocation.x / sx, y: value.startLocation.y / sy), focus: keys.focus)
        }
        // 横着划开了菜单，中线回原处。
        if menu.flow.isDragging { return pull.cancel(focus: keys.focus) }
        pull.drag(x: value.location.x / sx, moved: value.translation.height / sy)
    }

    private func settle(_ value: DragGesture.Value) {
        taken = nil
        finger.isSettled = true
        pull.release(at: value.time, focus: keys.focus)
    }

    /// 上一次还没松开就又按下来：先把上一次收尾，不接着算成同一次拖动。
    private func fingerDown() {
        #if DEBUG
        pull.note("触")
        #endif
        finger.downs += 1
        if finger.isAway, taken != nil, let last = finger.last { rescue(last) }
        finger.isAway = false
        finger.isSettled = false
        finger.last = nil
    }

    /// 手指已经离开，手势却没说松手：等 0.15 秒，还没收尾就按最后的位置松开。
    private func fingerLeft() {
        #if DEBUG
        pull.note("离")
        #endif
        finger.isAway = true
        let downs = finger.downs
        Task { @MainActor in
            for wait in [0.15, 0.45] {
                try? await Task.sleep(for: .seconds(wait))
                guard finger.downs == downs else { return }
                guard taken != nil, let last = finger.last else { continue }
                #if DEBUG
                pull.note("补")
                #endif
                rescue(last)
            }
        }
    }

    private func rescue(_ last: DragGesture.Value) {
        if !Self.losesEnd { finger.orphan = last.startLocation }
        settle(last)
    }

    #if DEBUG
    /// 测试用：`-LTMidlineLost YES` 当作手势没说松手。
    private static let losesEnd = UserDefaults.standard.bool(forKey: "LTMidlineLost")
    #else
    private static let losesEnd = false
    #endif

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
                .accessibilityHidden(true)
                // 不能拉的时候整块没有：只写 accessibilityHidden(!isOn)，旁白照样读得到。
                .overlay {
                    if isOn {
                        Color.clear
                            .contentShape(Rectangle())
                            .allowsHitTesting(false)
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
                    }
                }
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
                .accessibilityLabel("frames \(pull.trace)")
                .accessibilityValue("\(pull.frames)")
                .accessibilityIdentifier("debug.midline")
        }
    }
}
#endif

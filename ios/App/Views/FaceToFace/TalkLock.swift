import SwiftUI
import UIKit
import Observation
import LiveTransCore

/// 锁定说话（画板「锁定说话」，2026-12-26 Ralph 定）：按住满 0.35 秒，锁从话筒里分裂出来，和话筒一样高，中间还连着一段；
/// 手指往锁那边滑到头就拉断、锁上（对方往右，我方往左），松手也接着听；再点一下话筒或锁，这一句结束，锁融回话筒里。
/// 连着的意思是松手就结束，断开的意思是松手也接着听。
@Observable final class TalkLock {
    /// 一侧那把锁要变成什么样。动作由 `LockMotion` 一帧一帧走过去。
    struct Face: Equatable {
        var isOut = false
        var isShut = false
        /// 往锁那边滑了多少，0 到 1。
        var push: CGFloat = 0
    }

    private(set) var near = Face()
    private(set) var far = Face()
    private(set) var isLocked = false
    /// 两把锁这一帧走到哪。每帧都变，只让真正要重画的小块去读（`LockMoving`）。
    private var nearMotion = LockMotion()
    private var farMotion = LockMotion()
    /// 专注界面走到哪了：我方话筒从圆的变成和对方一样的长条，锁也跟着（`KeyStage`）。
    var focus: CGFloat = 0
    @ObservationIgnored private var lit: [SubtitleTranscript.Side: Bool] = [:]
    @ObservationIgnored private var ticker: FrameTicker?
    @ObservationIgnored private var isStill = false
    @ObservationIgnored private var held: SubtitleTranscript.Side?
    @ObservationIgnored private var reveal: Task<Void, Never>?
    @ObservationIgnored private var resets: [SubtitleTranscript.Side: Task<Void, Never>] = [:]

    /// 滑这么远就锁上。
    static let reach: CGFloat = 44

    init() {}

    /// 截图用：停在动作的某一刻。
    enum Moment: String, CaseIterable {
        /// 锁出来了、往锁那边滑、刚拉断、锁上了、结束时两边刚碰上、正往回吸。
        case offer, slide, snap, lock, touch, melt
    }

    init(showing side: SubtitleTranscript.Side, at moment: Moment) {
        isStill = true
        let open = LockMotion.Goal(isOut: true, isLit: true)
        let slid = LockMotion.Goal(isOut: true, push: 0.8, isLit: true)
        let shut = LockMotion.Goal(isOut: true, isShut: true, push: 1, isLit: true)
        var motion = LockMotion()
        func run(_ goal: LockMotion.Goal, frames: Int) {
            for _ in 0..<frames { _ = motion.step(1.0 / 60, to: goal) }
        }
        switch moment {
        case .offer: motion = LockMotion(settled: open)
        case .slide: motion = LockMotion(settled: slid)
        case .lock: motion = LockMotion(settled: shut)
        case .snap: motion = LockMotion(settled: slid); run(shut, frames: 5)
        case .touch: motion = LockMotion(settled: shut); run(.init(), frames: 5)
        case .melt: motion = LockMotion(settled: shut); run(.init(), frames: 10)
        }
        isLocked = moment == .snap || moment == .lock
        let isBack = moment == .touch || moment == .melt
        let face = Face(isOut: !isBack, isShut: isLocked, push: isLocked ? 1 : moment == .slide ? 0.8 : 0)
        if side == .near { near = face; nearMotion = motion } else { far = face; farMotion = motion }
    }

    private(set) subscript(side: SubtitleTranscript.Side) -> Face {
        get { side == .near ? near : far }
        set {
            guard self[side] != newValue else { return }
            if side == .near { near = newValue } else { far = newValue }
            start()
        }
    }

    func motion(_ side: SubtitleTranscript.Side) -> LockMotion { side == .near ? nearMotion : farMotion }

    /// 话筒和锁这一刻的尺寸。`unit`：我方的跟着屏幕缩放，进了专注就和对方那枚一样大，不缩放。
    func mic(_ side: SubtitleTranscript.Side, unit: CGFloat = 1) -> LockPose.Mic {
        let from = TalkLockKey.mic(side)
        guard side == .near, focus != 0 else { return from }
        let to = TalkLockKey.mic(.far)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b / unit - a) * focus }
        // 锁停的地方不动，话筒往左让。
        return .init(radius: mix(from.radius, to.radius), width: mix(from.width, to.width), home: mix(from.home, to.home),
                     neck: mix(from.neck, to.neck))
    }

    /// 进专注时我方话筒往左挪多少，393 画板坐标：右边离屏幕还是 16。
    func micShift(unit: CGFloat = 1) -> CGFloat {
        typealias L = FaceToFaceLayout
        return (L.pageWidth - (ArchiveTopBarMetrics.inset * unit + L.farMicWidth / 2) / unit - L.archive.x) * focus
    }

    /// 这一方正在说，蓝边亮着。
    func light(_ side: SubtitleTranscript.Side, _ isLit: Bool) {
        guard lit[side] ?? false != isLit else { return }
        lit[side] = isLit
        start()
    }

    private func goal(_ side: SubtitleTranscript.Side) -> LockMotion.Goal {
        let face = self[side]
        return .init(isOut: face.isOut, isShut: face.isShut, push: face.push, isLit: lit[side] ?? false)
    }

    /// 只在有东西要动的时候跟着屏幕刷新，停稳就歇。
    private func start() {
        guard !isStill, ticker == nil else { return }
        let calm = UIAccessibility.isReduceMotionEnabled
        ticker = FrameTicker { [weak self] dt in
            guard let self else { return false }
            var near = nearMotion, far = farMotion
            let nearMoves = near.step(dt, to: goal(.near), isCalm: calm)
            let farMoves = far.step(dt, to: goal(.far), isCalm: calm)
            if near != nearMotion { nearMotion = near }
            if far != farMotion { farMotion = far }
            if !nearMoves, !farMoves { ticker = nil }
            return nearMoves || farMoves
        }
    }

    func isLocked(_ side: SubtitleTranscript.Side) -> Bool { isLocked && self[side].isOut }

    func begin(_ side: SubtitleTranscript.Side) {
        end()
        held = side
        resets[side]?.cancel()
        self[side] = Face()
        reveal = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(0.35))) != nil, !Task.isCancelled else { return }
            self?[side].isOut = true
        }
    }

    /// 手指往锁那边走了 `distance`。刚好滑到头时返回 true。
    func move(_ side: SubtitleTranscript.Side, by distance: CGFloat) -> Bool {
        guard held == side, !isLocked else { return false }
        // 手指已经在滑，锁不用等满 0.35 秒。
        if distance > 6, !self[side].isOut {
            reveal?.cancel()
            self[side].isOut = true
        }
        let push = min(1, max(0, distance / Self.reach))
        self[side].push = push
        return push >= 1
    }

    func lock(_ side: SubtitleTranscript.Side) {
        guard held == side else { return }
        reveal?.cancel()
        isLocked = true
        self[side] = Face(isOut: true, isShut: true, push: 1)
    }

    func end() {
        reveal?.cancel()
        held = nil
        if isLocked { isLocked = false }
        retreat(.near)
        retreat(.far)
    }

    private func retreat(_ side: SubtitleTranscript.Side) {
        guard self[side].isOut else { return }
        self[side].isOut = false
        // 藏好以后再复位，下次出来是没锁的样子。很快又按了一次的，前一次的复位作废。
        resets[side]?.cancel()
        resets[side] = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(0.5))) != nil, !Task.isCancelled else { return }
            guard let self, held != side, !self[side].isOut else { return }
            self[side] = Face()
        }
    }
}

/// 跟着屏幕刷新走，一帧一帧报过了多少秒；`onFrame` 返回 false 就停。
final class FrameTicker: NSObject {
    private let onFrame: (Double) -> Bool
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    /// 屏幕能多快就多快；60 帧的机型还是 60。
    private static let quick = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    private static let relaxed = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
    private static let slow = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)

    /// 没人碰、只是自己慢慢动的时候走 60 帧；放了好一会儿没人碰，或者手机正在省电、发热，走 30 帧。
    enum Pace { case quick, relaxed, slow }
    var pace = Pace.quick {
        didSet {
            guard pace != oldValue else { return }
            link?.preferredFrameRateRange = pace == .quick ? Self.quick : pace == .relaxed ? Self.relaxed : Self.slow
        }
    }

    init(onFrame: @escaping (Double) -> Bool) {
        self.onFrame = onFrame
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = Self.quick
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        // 卡住很久以后也只走一小步，不会一下跳到头。
        let dt = min(0.05, max(0.001, link.targetTimestamp - (last ?? link.timestamp)))
        last = link.targetTimestamp
        if !onFrame(dt) {
            link.invalidate()
            self.link = nil
        }
    }
}

/// 锁每动一帧，只重画里面这一小块。
struct LockMoving<Content: View>: View {
    let lock: TalkLock
    let side: SubtitleTranscript.Side
    @ViewBuilder let content: (LockMotion) -> Content

    var body: some View { content(lock.motion(side)) }
}

/// 锁融进话筒、拉断的那一下，话筒跟着轻轻鼓一下。
struct LockSwell: ViewModifier {
    let lock: TalkLock
    let side: SubtitleTranscript.Side

    func body(content: Content) -> some View {
        content.scaleEffect(1 + max(-0.02, lock.motion(side).swell))
    }
}

/// 锁露出来的时候，话筒和锁由同一团来画，话筒自己的键面先收起来。
struct HidesUnderGoo: ViewModifier {
    let lock: TalkLock
    let side: SubtitleTranscript.Side

    func body(content: Content) -> some View {
        content.opacity(lock.motion(side).isShown ? 0 : 1)
    }
}

/// 话筒自己那一圈蓝边：和锁连着的时候蓝边绕着整团走，断开以后、收短的时候才由它来画。
struct HidesUnderGooEdge: ViewModifier {
    let lock: TalkLock
    let side: SubtitleTranscript.Side
    let isEnding: Bool
    var unit: CGFloat = 1

    func body(content: Content) -> some View {
        let motion = lock.motion(side)
        let isOwn = !motion.isShown || isEnding || LockPose(motion, mic: lock.mic(side, unit: unit)).isSettled
        content.opacity(isOwn ? 1 : 0)
    }
}

/// 话筒和从它里面分裂出来的那把锁：按住时锁挤出来，中间连着一段；往锁那边滑，这一段越拉越细；锁上那一下断开，尖角收圆；
/// 结束时两边先碰上，锁被吸回话筒里。排在话筒底下画，中心就是话筒的中心。形状见 `LockGoo`，动作见 `LockMotion`。
struct TalkLockKey: View {
    let side: SubtitleTranscript.Side
    let lock: TalkLock
    /// 1pt 画板长度在屏幕上的长度。
    var unit: CGFloat = 1
    var isTalking = false
    /// 蓝边正在收短。
    var isEnding = false
    /// 话筒变暗时，和它连着的这一团一起变暗。
    var isDimmed = false
    let onTap: () -> Void

    private var isNear: Bool { side == .near }

    /// 平时的尺寸。对方：锁停在话筒右边隔 8。我方：停在「面对面」键让出来的位置。
    static func mic(_ side: SubtitleTranscript.Side) -> LockPose.Mic {
        typealias L = FaceToFaceLayout
        let key = ArchiveTopBarMetrics.key
        return side == .near
            ? .init(radius: L.keyDiameter / 2, width: L.keyDiameter, home: L.archive.x - L.faceToFace.x, neck: L.nearLockNeck)
            : .init(radius: key / 2, width: L.farMicWidth, home: L.farMicWidth / 2 + L.farLockGap + key / 2, neck: L.farLockNeck)
    }

    var body: some View {
        LockMoving(lock: lock, side: side) { motion in
            let mic = lock.mic(side, unit: unit)
            ZStack {
                if motion.isShown {
                    face(LockPose(motion, mic: mic), mic: mic)
                        .transition(.identity)
                }
            }
            .frame(width: mic.width * unit, height: mic.radius * 2 * unit)
            .modifier(LockSwell(lock: lock, side: side))
            // 每一帧都算好了位置，不要再叠别处的动画。
            .transaction { $0.animation = nil }
        }
        // 外框不跟着变，中心始终是话筒的中心。
        .frame(width: Self.mic(side).width * unit, height: Self.mic(side).radius * 2 * unit)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .overlay {
            // 锁上以后才能点、旁白才读得到；没锁时整层不在。
            if lock.isLocked(side) {
                let mic = lock.mic(side, unit: unit)
                Button(action: onTap) { Color.clear.contentShape(Circle()) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(isNear ? "f2f.lock.near" : "f2f.lock.far")
                    .accessibilityLabel("已锁定，点一下结束这一句")
                    .frame(width: mic.radius * 2 * unit, height: mic.radius * 2 * unit)
                    .offset(x: (isNear ? -1 : 1) * mic.home * unit)
                    .transition(.identity)
            }
        }
        .onChange(of: isTalking && !isEnding, initial: true) { _, isLit in lock.light(side, isLit) }
    }

    /// 对方那枚一直是浮在字上的玻璃；我方的平时长在面板上，进了专注也变成玻璃。
    private var glass: Double { isNear ? Double(min(1, max(0, lock.focus))) : 1 }

    private func face(_ pose: LockPose, mic: LockPose.Mic) -> some View {
        let glass = self.glass, lead = mic.lead
        let body = blob(pose, lead, isLock: false), drop = blob(pose, lead, isLock: true)
        return ZStack {
            if glass > 0 {
                // 字幕就在锁后面，周围淡出一圈，字不会被切断。
                Circle().fill(LT.Color.page).padding(-12).blur(radius: 7)
                    .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
                    .offset(x: (isNear ? -1 : 1) * pose.travel * unit)
                    .opacity(Double(pose.halo) * glass)
                // 垫一层页面底色，字不透上来。
                body.fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4).opacity(glass)
                drop.fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
                    .opacity(Double(pose.lockOpacity) * glass)
            }
            ZStack {
                fill(body, glass)
                fill(drop, glass).opacity(Double(pose.lockOpacity))
                blob(pose, lead, isLock: pose.isSplit).fill(white(pose, mic)).opacity(Double(pose.white))
                if glass > 0 {
                    blob(pose, lead, isLock: false, inset: 0.375).stroke(LT.glassEdge, lineWidth: 0.75).opacity(glass)
                    blob(pose, lead, isLock: true, inset: 0.375).stroke(LT.glassEdge, lineWidth: 0.75)
                        .opacity(Double(pose.rim) * glass)
                }
                if !pose.isSettled, !isEnding {
                    edge(pose, lead).opacity(Double(pose.edge))
                }
                icon(pose)
            }
            .modifier(DimmedMic(isActive: isDimmed))
        }
    }

    @ViewBuilder private func fill(_ shape: GooShape, _ glass: Double) -> some View {
        if isNear {
            shape.fill(LT.Color.pressed)
            // 玻璃叠在页面底色上就是这个颜色。
            if glass > 0 { shape.fill(LT.Color.glassOnPage.opacity(glass)) }
        } else {
            shape.fill(LT.Color.glassTint)
        }
    }

    private func blob(_ pose: LockPose, _ lead: CGFloat, isLock: Bool, inset: CGFloat = 0) -> GooShape {
        GooShape(goo: pose.goo, isLock: isLock, inset: inset, lead: lead, unit: unit, isMirrored: isNear)
    }

    /// 白色从锁那头漫进来，断开以后整个锁才全白。
    private func white(_ pose: LockPose, _ mic: LockPose.Mic) -> LinearGradient {
        func point(_ x: CGFloat) -> UnitPoint {
            let fraction = (mic.lead + x) / mic.width
            return UnitPoint(x: 0.5 + (isNear ? -fraction : fraction), y: 0.5)
        }
        return LinearGradient(colors: [LT.Color.primaryButton.opacity(0), LT.Color.primaryButton],
                              startPoint: point(pose.whiteFrom), endPoint: point(pose.whiteTo))
    }

    /// 沿着整团走的蓝边，粗细和光晕跟话筒自己那一圈（`TalkLight`）一样。
    private func edge(_ pose: LockPose, _ lead: CGFloat) -> some View {
        let style = StrokeStyle(lineWidth: 2.5 * unit, lineJoin: .round)
        let lines = ZStack {
            blob(pose, lead, isLock: false, inset: 1.25).stroke(LT.Color.talk, style: style)
            blob(pose, lead, isLock: true, inset: 1.25).stroke(LT.Color.talk, style: style).opacity(Double(pose.lockEdge))
        }
        return ZStack {
            lines.blur(radius: 3.4 * unit).opacity(0.7)
            lines
        }
    }

    private func icon(_ pose: LockPose) -> some View {
        let size: CGFloat = isNear ? 22 * unit : 20
        // 24 见方的图标线宽 2。
        let style = StrokeStyle(lineWidth: size / 12, lineCap: .round, lineJoin: .round)
        let glyph = LockGlyph(turn: pose.bowTurn, lift: pose.bowLift)
        return ZStack {
            glyph.stroke(LT.Color.icon, style: style).opacity(Double(1 - pose.iconDark))
            glyph.stroke(LT.Color.onLight, style: style).opacity(Double(pose.iconDark))
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(isNear ? 0 : 180))
        .scaleEffect(pose.iconScale)
        .opacity(Double(pose.iconOpacity))
        .offset(x: (isNear ? -1 : 1) * pose.travel * unit)
    }
}

/// `LockGoo` 的一圈轮廓，画在话筒那么大的框里，往锁那边伸出去。
private struct GooShape: Shape {
    let goo: LockGoo
    /// 断开以后的锁那一圈；还连着时是空的。
    let isLock: Bool
    let inset: CGFloat
    /// 话筒中心到靠锁那一端圆心。
    let lead: CGFloat
    let unit: CGFloat
    /// 我方的锁在左边。
    let isMirrored: Bool

    func path(in rect: CGRect) -> Path {
        let contours = goo.outline(inset: inset)
        var path = Path()
        guard let arcs = isLock ? contours.dropFirst().first : contours.first, let first = arcs.first else { return path }
        path.move(to: first.from)
        for arc in arcs where arc.turn != 0 {
            path.addRelativeArc(center: arc.center, radius: arc.radius,
                                startAngle: .radians(Double(arc.start)), delta: .radians(Double(arc.turn)))
        }
        path.closeSubpath()
        return path
            .applying(CGAffineTransform(translationX: lead, y: 0))
            .applying(CGAffineTransform(scaleX: isMirrored ? -unit : unit, y: unit))
            .offsetBy(dx: rect.midX, dy: rect.midY)
    }
}

/// 弹簧走到哪，就按哪个数重画。
struct Springing<Content: View>: View, Animatable {
    var value: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content

    var animatableData: CGFloat {
        get { value }
        set { value = newValue }
    }

    var body: some View { content(value) }
}

/// 24 见方的锁。开着和关着是两个样子：开着时锁扣绕右边那条腿转到锁身外面，关上时转回来扣下去（2026-12-26 Ralph 定）。
private struct LockGlyph: Shape {
    /// -1 开在外面，1 在锁身上方。
    var turn: CGFloat
    /// 锁扣抬起多少，0 是扣下去。
    var lift: CGFloat

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        // 转到正侧面时锁扣是一条线。
        let t = abs(turn) < 0.0125 ? 0.0125 : turn
        let top = 7.5 - lift
        var path = Path(roundedRect: CGRect(x: 5, y: 11, width: 14, height: 10), cornerRadius: 2.4, style: .circular)
        path.move(to: CGPoint(x: 16, y: 11))
        path.addLine(to: CGPoint(x: 16, y: top))
        path.addRelativeArc(center: .zero, radius: 4, startAngle: .zero, delta: .degrees(-180),
                            transform: CGAffineTransform(a: t, b: 0, c: 0, d: 1, tx: 16 - 4 * t, ty: top))
        path.addLine(to: CGPoint(x: 16 - 8 * t, y: 11 - max(0, lift)))
        // 开着时整个图标更宽，往左让一点，看着还在正中。
        return path.applying(CGAffineTransform(translationX: -1.25 * (1 - turn), y: 0))
            .applying(CGAffineTransform(scaleX: s, y: s)).offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// 说话时不会切换模式：我方的锁出来时，「面对面」键滑到「单向播报」的位置，两枚合成一枚，底槽收成一格，
/// 空出来的位置给锁；锁收回时一起回来（2026-12-26 Ralph 定）。
struct ModeMerge {
    /// 走了多少，0 是平时，1 是合在一起。
    let progress: CGFloat
    /// 「面对面」键和底槽的不透明度。
    let opacity: Double
    /// 「单向播报」键淡掉多少。白圈碰到它之前就淡完，底下不透出图标，也没有两个圈叠着。
    let hidden: CGFloat

    /// `out`：锁出来多少。减弱动态效果时键不滑，先淡出，换好位置再淡入。
    init(out: CGFloat, reduceMotion: Bool) {
        let ramp = min(1, max(0, (out - 0.04) / 0.4))
        hidden = ramp * ramp * (3 - 2 * ramp)
        progress = reduceMotion ? (out >= 0.5 ? 1 : 0) : out
        opacity = reduceMotion ? Double(abs(2 * min(1, max(0, out)) - 1)) : 1
    }
}

extension EnvironmentValues {
    /// 我方的锁出来时，底栏的两枚模式键合成一枚，底槽跟着它收。
    var modeKeysLock: TalkLock? {
        get { self[ModeKeysLock.self] }
        set { self[ModeKeysLock.self] = newValue }
    }
}

private struct ModeKeysLock: EnvironmentKey {
    static let defaultValue: TalkLock? = nil
}

#if DEBUG
/// 测试用（`-LTAwayCount YES`）：被通知中心盖住过几次、真的切走过几次、现在回来没有。先后和各在第几秒写在名字里，没过时看得出系统是怎么报的。
struct AwayCount: View {
    static let isOn = UserDefaults.standard.bool(forKey: "LTAwayCount")
    @Environment(\.scenePhase) private var phase
    @State private var covered = 0
    @State private var left = 0
    @State private var trail = ""
    @State private var born = Date()

    var body: some View {
        if Self.isOn {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel("away" + trail)
                .accessibilityValue("盖住 \(covered) 切走 \(left) \(phase == .active ? "在" : "不在")")
                .accessibilityIdentifier("debug.away")
                .onChange(of: phase) { _, now in
                    if now == .inactive { covered += 1 }
                    if now == .background { left += 1 }
                    let name = now == .active ? "在" : now == .inactive ? "盖住" : "切走"
                    trail += String(format: " %.1f", Date().timeIntervalSince(born)) + name
                }
        }
    }
}
#endif

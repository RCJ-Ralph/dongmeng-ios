import SwiftUI
import Observation
import LiveTransCore

/// 锁定说话（画板「锁定说话」，2026-12-26 Ralph 定）：按住满 0.35 秒，锁从话筒后面滑到旁边，和话筒一样高；
/// 手指往锁那边滑到头就锁上（对方往右，我方往左），松手也接着听；再点一下话筒或锁，这一句结束。
@Observable final class TalkLock {
    /// 一侧那把锁的样子。退回话筒后面的路上保持当时的样子，不变色，锁扣也不弹开。
    struct Face: Equatable {
        var isOut = false
        var isShut = false
        /// 往锁那边滑了多少，0 到 1。
        var push: CGFloat = 0
    }

    private(set) var near = Face()
    private(set) var far = Face()
    private(set) var isLocked = false
    @ObservationIgnored private var held: SubtitleTranscript.Side?
    @ObservationIgnored private var reveal: Task<Void, Never>?

    /// 滑这么远就锁上。
    static let reach: CGFloat = 44

    init() {}

    init(showing side: SubtitleTranscript.Side, isLocked: Bool) {
        self.isLocked = isLocked
        self[side] = Face(isOut: true, isShut: isLocked, push: isLocked ? 1 : 0)
    }

    private(set) subscript(side: SubtitleTranscript.Side) -> Face {
        get { side == .near ? near : far }
        set {
            guard self[side] != newValue else { return }
            if side == .near { near = newValue } else { far = newValue }
        }
    }

    func isLocked(_ side: SubtitleTranscript.Side) -> Bool { isLocked && self[side].isOut }

    func begin(_ side: SubtitleTranscript.Side) {
        end()
        held = side
        self[side] = Face()
        reveal = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(0.35))) != nil else { return }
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
        // 藏好以后再复位，下次出来是没锁的样子。
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.5))
            guard let self, held != side, !self[side].isOut else { return }
            self[side] = Face()
        }
    }
}

/// 话筒后面出来的那把锁，圆心就是话筒的圆心；出来以后停在话筒旁边，靠屏幕中间的一侧，上下边和话筒对齐。
/// 每个动作都是弹簧，半路改主意也从当下的位置和速度接着走；数值和画板「锁定说话」一样。
struct TalkLockKey: View {
    let side: SubtitleTranscript.Side
    let lock: TalkLock
    /// 1pt 画板长度在屏幕上的长度。
    var unit: CGFloat = 1
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var state: TalkLock.Face { lock[side] }
    private var isLocked: Bool { lock.isLocked(side) }

    var body: some View {
        Springing(value: state.isOut ? 1 : 0) { out in
            Springing(value: state.isShut ? 1 : 0) { shut in
                Springing(value: state.push) { push in
                    key(out: out, shut: shut, push: push)
                }
                .animation(spring(0.12, 1), value: state.push)
            }
            .animation(spring(0.36, 0.7), value: state.isShut)
        }
        .animation(Self.slide(isOut: state.isOut, reduceMotion: reduceMotion), value: state.isOut)
    }

    /// 锁进出的弹簧。底栏的模式键、底槽和顶上的录音时长跟着它一起动。
    static func slide(isOut: Bool, reduceMotion: Bool) -> Animation {
        if reduceMotion { return .easeInOut(duration: 0.3) }
        return isOut ? .spring(response: 0.4, dampingFraction: 0.8) : .spring(response: 0.32, dampingFraction: 1)
    }

    /// 锁停在离话筒圆心多远的地方。对方：话筒右边隔 8。我方：「面对面」键让出来的位置。
    static func home(_ side: SubtitleTranscript.Side, unit: CGFloat = 1) -> CGFloat {
        typealias L = FaceToFaceLayout
        return side == .near ? (L.faceToFace.x - L.archive.x) * unit
            : L.farMicWidth / 2 + L.farLockGap + ArchiveTopBarMetrics.key / 2
    }

    private func key(out: CGFloat, shut: CGFloat, push: CGFloat) -> some View {
        face(shut: min(1, max(0, shut)), push: min(1, max(0, push)))
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .overlay {
                // 锁上以后才能点、旁白才读得到；没锁时整层不在。
                if isLocked {
                    Button(action: onTap) { Color.clear.contentShape(Circle()) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(side == .near ? "f2f.lock.near" : "f2f.lock.far")
                        .accessibilityLabel("已锁定，点一下结束这一句")
                        .transition(.identity)
                }
            }
            .scaleEffect(scale(out: out, shut: shut))
            .opacity(shown(out))
            .offset(x: travel(out: out, shut: shut, push: push))
    }

    /// 减弱动态效果时我方的锁等模式键淡掉、换好位置再出来。
    private func shown(_ out: CGFloat) -> Double {
        let value: CGFloat = reduceMotion && side == .near ? 2 * out - 1 : out * 2.5
        return Double(min(1, max(0, value)))
    }

    /// 从话筒圆心走了多远。滑的时候跟着手多走一点，锁上时落回原位。
    private func travel(out: CGFloat, shut: CGFloat, push: CGFloat) -> CGFloat {
        let home = Self.home(side, unit: unit)
        guard !reduceMotion else { return home }
        let lead: CGFloat = 6 * unit * push * (1 - shut)
        return home * out + (side == .near ? -lead : lead)
    }

    /// 出来时从七成大长到原样，锁上那一下轻轻鼓一下。
    private func scale(out: CGFloat, shut: CGFloat) -> CGFloat {
        guard !reduceMotion else { return 1 }
        let grown: CGFloat = 0.7 + 0.3 * min(1.1, out)
        let bump: CGFloat = 1 + 0.3 * shut * (1 - shut)
        return grown * bump
    }

    private func spring(_ response: Double, _ damping: Double) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(response: response, dampingFraction: damping)
    }

    private func face(shut: CGFloat, push: CGFloat) -> some View {
        let isNear = side == .near
        let size = isNear ? FaceToFaceLayout.keyDiameter * unit : ArchiveTopBarMetrics.key
        let icon: CGFloat = isNear ? 22 * unit : 20
        // 滑的时候慢慢亮起来，锁上从那一档接着亮到全白。
        let dim = 0.22 * push
        let white = Double(dim + (1 - dim) * shut)
        return ZStack {
            // 键面和旁边的话筒一样：我方是底栏的深灰圆键，对方是玻璃。
            if isNear {
                Circle().fill(LT.Color.pressed)
            } else {
                Circle().fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
                Circle().fill(LT.Color.glassTint)
            }
            Circle().fill(LT.Color.primaryButton).opacity(white)
            if !isNear {
                Circle().strokeBorder(LT.glassEdge, lineWidth: 0.75).opacity(Double(1 - shut))
            }
            ZStack {
                LockGlyph(lift: 3 * (1 - push)).stroke(LT.Color.icon, style: Self.stroke(icon))
                LockGlyph(lift: 3 * (1 - push)).stroke(LT.Color.onLight, style: Self.stroke(icon)).opacity(Double(shut))
            }
            .frame(width: icon, height: icon)
            .rotationEffect(.degrees(isNear ? 0 : 180))
        }
        .frame(width: size, height: size)
        // 对方那半页的字就在锁后面，周围淡出一圈，字不会被切断。
        .background {
            if !isNear { Circle().fill(LT.Color.page).padding(-12).blur(radius: 7) }
        }
        .contentShape(Circle())
    }

    /// 24 见方的图标线宽 2。
    private static func stroke(_ icon: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: icon / 12, lineCap: .round, lineJoin: .round)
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

/// 24 见方的锁。`lift`：锁扣抬起多少，0 是合上。
private struct LockGlyph: Shape {
    var lift: CGFloat

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path(roundedRect: CGRect(x: 5, y: 11, width: 14, height: 10), cornerRadius: 2.4, style: .circular)
        path.move(to: CGPoint(x: 8, y: 11))
        path.addLine(to: CGPoint(x: 8, y: 7.5 - lift))
        path.addArc(center: CGPoint(x: 12, y: 7.5 - lift), radius: 4,
                    startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: 16, y: 11 - lift))
        return path.applying(CGAffineTransform(scaleX: s, y: s)).offsetBy(dx: rect.minX, dy: rect.minY)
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
    /// 我方的锁出来了，底栏的两枚模式键正合成一枚。
    var mergesModeKeys: Bool {
        get { self[MergesModeKeys.self] }
        set { self[MergesModeKeys.self] = newValue }
    }
}

private struct MergesModeKeys: EnvironmentKey {
    static let defaultValue = false
}

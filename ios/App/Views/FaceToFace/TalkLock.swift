import SwiftUI
import Observation
import LiveTransCore

/// 锁定说话（画板「锁定说话」，2026-12-26 Ralph 定）：按住满 0.35 秒，锁从话筒后面出来；手指往屏幕中间推到头就锁上，
/// 松手也接着听；再点一下话筒或锁，这一句结束。
@Observable final class TalkLock {
    /// 一侧那把锁的样子。退回话筒后面的路上保持当时的样子，不变色，锁扣也不弹开。
    struct Face: Equatable {
        var isOut = false
        var isShut = false
        /// 推了多少，0 到 1。
        var push: CGFloat = 0
    }

    private(set) var near = Face()
    private(set) var far = Face()
    private(set) var isLocked = false
    @ObservationIgnored private var held: SubtitleTranscript.Side?
    @ObservationIgnored private var reveal: Task<Void, Never>?

    /// 推这么远就锁上。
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

    /// 手指往屏幕中间走了 `distance`。刚好推到头时返回 true。
    func move(_ side: SubtitleTranscript.Side, by distance: CGFloat) -> Bool {
        guard held == side, !isLocked else { return false }
        // 手指已经在推，锁不用等满 0.35 秒。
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

/// 话筒后面出来的那把锁，圆心就是话筒的圆心；出来以后停在靠屏幕中间的一边。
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
        .animation(state.isOut ? spring(0.4, 0.8) : spring(0.32, 1), value: state.isOut)
    }

    private func key(out: CGFloat, shut: CGFloat, push: CGFloat) -> some View {
        Button(action: onTap) {
            face(shut: min(1, max(0, shut)), push: min(1, max(0, push)))
                .scaleEffect(scale(out: out, shut: shut))
        }
        .buttonStyle(.plain)
        .opacity(Double(min(1, max(0, out * 2.5))))
        .allowsHitTesting(isLocked)
        .accessibilityHidden(!isLocked)
        .accessibilityIdentifier(side == .near ? "f2f.lock.near" : "f2f.lock.far")
        .accessibilityLabel("已锁定，点一下结束这一句")
        .offset(y: travel(out: out, shut: shut, push: push))
    }

    /// 从话筒圆心走了多远。推的时候跟着手多走一点，锁上时落回原位。
    private func travel(out: CGFloat, shut: CGFloat, push: CGFloat) -> CGFloat {
        let home: CGFloat = side == .near ? -63.5 * unit : 53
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
        let size = ArchiveTopBarMetrics.key * unit
        // 推的时候慢慢亮起来，锁上从那一档接着亮到全白。
        let dim = 0.22 * push
        let white = Double(dim + (1 - dim) * shut)
        return ZStack {
            Circle().fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
            Circle().fill(LT.Color.glassTint)
            Circle().fill(LT.Color.primaryButton).opacity(white)
            Circle().strokeBorder(LT.glassEdge, lineWidth: 0.75).opacity(Double(1 - shut))
            ZStack {
                LockGlyph(lift: 3 * (1 - push)).stroke(LT.Color.icon, style: Self.stroke(unit))
                LockGlyph(lift: 3 * (1 - push)).stroke(LT.Color.onLight, style: Self.stroke(unit)).opacity(Double(shut))
            }
            .frame(width: 20 * unit, height: 20 * unit)
            .rotationEffect(.degrees(side == .near ? 0 : 180))
        }
        .frame(width: size, height: size)
        // 对方那半页的字就在锁后面，周围淡出一圈，字不会被切断。
        .background {
            if side == .far { Circle().fill(LT.Color.page).padding(-12).blur(radius: 7) }
        }
        .contentShape(Circle())
    }

    private static func stroke(_ unit: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: 2 * 20 / 24 * unit, lineCap: .round, lineJoin: .round)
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

extension EnvironmentValues {
    /// 我方的锁停在右边语言名的位置，语言名先让开。
    var hidesTargetName: Bool {
        get { self[HidesTargetName.self] }
        set { self[HidesTargetName.self] = newValue }
    }
}

private struct HidesTargetName: EnvironmentKey {
    static let defaultValue = false
}

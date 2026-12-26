import SwiftUI
import Observation
import LiveTransCore

/// 锁定说话（画板「锁定说话」，2026-12-26 Ralph 定）：按住满 0.35 秒，锁从话筒后面出来；手指往屏幕中间推到头就锁上，
/// 松手也接着听；再点一下话筒或锁，这一句结束。
@Observable final class TalkLock {
    /// 哪一侧的锁露在外面。
    private(set) var side: SubtitleTranscript.Side?
    private(set) var isLocked = false
    /// 推了多少，0 到 1。
    private(set) var push: CGFloat = 0
    @ObservationIgnored private var held: SubtitleTranscript.Side?
    @ObservationIgnored private var reveal: Task<Void, Never>?

    /// 推这么远就锁上。
    static let reach: CGFloat = 44

    init(showing side: SubtitleTranscript.Side? = nil, isLocked: Bool = false) {
        self.side = side
        self.isLocked = isLocked
    }

    func begin(_ side: SubtitleTranscript.Side) {
        end()
        held = side
        reveal = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(0.35))) != nil else { return }
            self?.side = side
        }
    }

    /// 手指往屏幕中间走了 `distance`。刚好推到头时返回 true。
    func move(_ side: SubtitleTranscript.Side, by distance: CGFloat) -> Bool {
        guard held == side, !isLocked else { return false }
        // 手指已经在推，锁不用等满 0.35 秒。
        if distance > 6, self.side == nil {
            reveal?.cancel()
            self.side = side
        }
        let push = min(1, max(0, distance / Self.reach))
        if self.push != push { self.push = push }
        return push >= 1
    }

    func lock(_ side: SubtitleTranscript.Side) {
        guard held == side else { return }
        reveal?.cancel()
        self.side = side
        isLocked = true
    }

    func end() {
        reveal?.cancel()
        held = nil
        if side != nil { side = nil }
        if isLocked { isLocked = false }
        if push != 0 { push = 0 }
    }
}

/// 话筒后面出来的那把锁，圆心就是话筒的圆心；出来以后停在靠屏幕中间的一边。
struct TalkLockKey: View {
    let side: SubtitleTranscript.Side
    let lock: TalkLock
    /// 1pt 画板长度在屏幕上的长度。
    var unit: CGFloat = 1
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isOut: Bool { lock.side == side }
    private var isLocked: Bool { isOut && lock.isLocked }
    private var push: CGFloat { isLocked ? 1 : isOut ? lock.push : 0 }
    /// 从话筒圆心走到停的地方。
    private var travel: CGFloat { side == .near ? -63.5 * unit : 53 }

    var body: some View {
        Springing(value: isOut ? 1 : 0) { out in
            Button(action: onTap) {
                Springing(value: isLocked ? 1 : 0) { shut in
                    Springing(value: push) { push in
                        face(shut: min(1, max(0, shut)), push: min(1, max(0, push)))
                            .scaleEffect(scale(out: out, shut: min(1, max(0, shut))))
                    }
                    .animation(spring(0.12, 1), value: push)
                }
                .animation(spring(0.24, 0.62), value: isLocked)
            }
            .buttonStyle(.plain)
            .opacity(Double(min(1, max(0, out * 2.5))))
            .allowsHitTesting(isLocked)
            .accessibilityHidden(!isLocked)
            .accessibilityIdentifier(side == .near ? "f2f.lock.near" : "f2f.lock.far")
            .accessibilityLabel("已锁定，点一下结束这一句")
            .offset(y: travel * (reduceMotion ? 1 : out))
        }
        .animation(isOut ? spring(0.36, 0.74) : spring(0.28, 1), value: isOut)
    }

    /// 出来时从七成大长到原样，锁上那一下鼓一下。
    private func scale(out: CGFloat, shut: CGFloat) -> CGFloat {
        guard !reduceMotion else { return 1 }
        let grown: CGFloat = 0.7 + 0.3 * min(1.1, out)
        let bump: CGFloat = 1 + 0.36 * shut * (1 - shut)
        return grown * bump
    }

    private func spring(_ response: Double, _ damping: Double) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: response, dampingFraction: damping)
    }

    private func face(shut: CGFloat, push: CGFloat) -> some View {
        let size = ArchiveTopBarMetrics.key * unit
        return ZStack {
            Circle().fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
            Circle().fill(LT.Color.glassTint)
            // 推的时候慢慢亮起来，锁上整个变白。
            Circle().fill(LT.Color.primaryButton).opacity(Double(max(shut, push * 0.22)))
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
private struct Springing<Content: View>: View, Animatable {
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

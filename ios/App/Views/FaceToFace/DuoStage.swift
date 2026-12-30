import SwiftUI
import UIKit
import Observation
import LiveTransCore

/// 面对面是讨论还是短频快、这一刻走到哪了（2026-12-29 Ralph 定，规则见 spec.md）。
/// 什么时候换、撞上有人说话怎么办在 `DuoSwitch`；动作由 `DuoMotion` 一帧一帧走过去。用法只记在这次打开里，重开 App 回到 `DuoTalk.opensInDuo`。
@Observable final class DuoStage {
    typealias Side = SubtitleTranscript.Side

    /// 每帧都变，只让真正要重画的小块去读（`DuoMoving`）。
    private(set) var motion: DuoMotion
    private(set) var isDuo: Bool
    /// 换到了短频快，上一句还没收完：左上角那枚先不变。
    private(set) var isLeaving = false
    /// 「翻正」点亮着；等上一句的时候先不转。
    private(set) var isFlipped: Bool
    /// 对方那半真的转过来了。
    private(set) var isTurned: Bool
    /// 对方那半换朝向时淡掉多少（1 是看得见）、歪了多少度。
    private(set) var veil = 1.0
    private(set) var tilt = 0.0
    /// 右边那条底槽和两枚话筒由 `DuoMics` 画着。
    private(set) var showsMics: Bool
    /// 录音键收掉了，已经看不见。
    private(set) var hidesRecord: Bool
    /// 左上角由 `FlipKey` 画着。
    private(set) var showsFlip: Bool
    /// 左上角已经是圆键了，点得到。
    private(set) var canFlip: Bool
    /// 设置里的「左手」：短频快的底栏左右对调。
    private(set) var isLeft: Bool

    @ObservationIgnored private var rules: DuoSwitch
    @ObservationIgnored private var isFace: Bool
    /// 对方的话筒开着。
    private(set) var isFarTalking: Bool
    @ObservationIgnored private var held: Side? {
        didSet { if isFarTalking != (held == .far) { isFarTalking = held == .far } }
    }
    @ObservationIgnored private var slide: DuoSlide?
    @ObservationIgnored private(set) var isTailing = false
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private let lock: TalkLock
    @ObservationIgnored private var ticker: FrameTicker?

    /// 停在某个样子，截图用。
    struct Still {
        var isDuo = false
        var isFlipped = false
        var talking: Side?
    }

    init(isFace: Bool, lock: TalkLock, still: Still? = nil) {
        let isDuo = still?.isDuo ?? DuoTalk.opensInDuo, isFlipped = isDuo && still?.isFlipped == true
        let isLeft = UserDefaults.standard.bool(forKey: DuoTalk.leftKey)
        rules = DuoSwitch(isDuo: isDuo)
        self.isDuo = isDuo
        self.isFace = isFace
        self.isLeft = isLeft
        self.isFlipped = isFlipped
        self.lock = lock
        isTurned = isFlipped
        showsMics = isDuo && isFace
        hidesRecord = isDuo && isFace
        showsFlip = isDuo
        canFlip = isDuo
        let talking = isDuo ? still?.talking : nil
        held = talking
        isFarTalking = talking == .far
        motion = DuoMotion(settled: .init(isSpread: isDuo && isFace, isRound: isDuo, isFlipped: isFlipped, isLeft: isDuo && isFace && isLeft,
                                          side: talking == .far ? 1 : 0, heat: talking == nil ? 0 : 1))
    }

    // MARK: - 换用法

    var canTalk: DuoSwitch.Press { rules.pressed() }

    func ask(_ next: Bool, while talk: DuoSwitch.Talk) -> DuoSwitch.Step {
        let step = rules.ask(next, while: talk)
        publish()
        return step
    }

    /// 没有人在说了。返回 true：先前记下的，这时换过去了。
    func fellQuiet() -> Bool {
        let next = rules.fellQuiet()
        publish()
        return next != nil
    }

    private func publish() {
        if isDuo != rules.isDuo { isDuo = rules.isDuo }
        let leaves = rules.leaving != nil
        if isLeaving != leaves { isLeaving = leaves }
        // 切到讨论自动转回去；切回来恢复原来的朝向。
        run()
    }

    func show(isFace: Bool) {
        guard self.isFace != isFace else { return }
        self.isFace = isFace
        run()
    }

    func use(leftHand: Bool) {
        guard isLeft != leftHand else { return }
        isLeft = leftHand
        run()
    }

    func toggleFlip() {
        guard isDuo, !isLeaving else { return }
        isFlipped.toggle()
        run()
    }

    // MARK: - 圈

    /// 谁的话筒开着；nil 是都没开。
    func hold(_ side: Side?) {
        held = side
        if side == nil {
            slide = nil
            tail?.cancel()
            isTailing = false
        }
        run()
    }

    /// 手指按下去，从我这边开始。
    func beginSlide() {
        tail?.cancel()
        isTailing = false
        slide = DuoSlide()
        held = .near
        run()
    }

    var isSliding: Bool { slide != nil }

    /// 手指往对方那枚走了 `distance`，两枚话筒离 `reach`。刚过界线，返回换到了哪一边。
    func move(_ distance: CGFloat, reach: CGFloat) -> Side? {
        guard var next = slide else { return nil }
        let isCrossing = next.move(Double(distance), reach: Double(reach))
        slide = next
        if isCrossing { held = next.isFar ? .far : .near }
        run()
        return isCrossing ? (next.isFar ? .far : .near) : nil
    }

    /// 手指抬起来：圈马上回到我这边，再多听 0.3 秒，话尾不被切掉。
    func listenOn(_ finish: @escaping @MainActor () -> Void) {
        slide = nil
        isTailing = true
        tail?.cancel()
        tail = Task { @MainActor in
            guard (try? await Task.sleep(for: .seconds(DuoTalk.tail))) != nil, !Task.isCancelled else { return }
            finish()
        }
        run()
    }

    /// 圈顿一下：`DuoMotion.peek` 往对方那边探，`DuoMotion.refuse` 往我这边顿。
    func nudge(_ speed: Double) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        motion.nudge(speed)
        run()
    }

    // MARK: - 一帧一帧走

    /// 锁停的地方正好在对方那枚话筒那里：我方的锁收回去了，底栏再铺开；对方的锁收回去了，左上角再收圆。
    private var goal: DuoMotion.Goal {
        let isMine = rules.leaving == .lock(isNear: true)
        let isSpread = isDuo && isFace && !isMine && (motion.spread > 0.02 || lock.motion(.near).out < 0.06)
        let isRound = isDuo && !isLeaving && (motion.round > 0.02 || lock.motion(.far).out < 0.06)
        // 还在等上一句时，亮着的是左上角那枚，不是这个圈。
        let isLit = held != nil && !isLeaving && isFace && isDuo
        let side = isTailing ? 0 : slide?.share ?? (isLit && held == .far ? 1 : 0)
        return .init(isSpread: isSpread, isRound: isRound, isFlipped: isFlipped && isDuo && !isLeaving, isLeft: isSpread && isLeft,
                     side: side, isTracking: slide?.isTracking == true, heat: isLit ? (isTailing ? 0.5 : 1) : 0)
    }

    /// 锁正在收回去，收完接着变。上一句还没说完时不用等在这里，说完会再叫醒。
    private var waits: Bool {
        let next = goal
        return isDuo && !isLeaving && (isFace && !next.isSpread || !next.isRound)
    }

    private func apply(_ next: DuoMotion, _ goal: DuoMotion.Goal) {
        if motion != next { motion = next }
        let mics = goal.isSpread || next.spread > 0.001 || next.hand > 0.001
        if showsMics != mics { showsMics = mics }
        let hides = goal.isSpread && next.spread > 0.5
        if hidesRecord != hides { hidesRecord = hides }
        let flips = goal.isRound || next.round > 0.001
        if showsFlip != flips { showsFlip = flips }
        let can = goal.isRound && next.round > 0.9
        if canFlip != can { canFlip = can }
    }

    /// 先淡出 0.11 秒、转一点，换了朝向再淡进来 0.2 秒、正过来。
    private func turn(_ dt: Double, isFlipped wanted: Bool, isCalm: Bool) -> Bool {
        if wanted != isTurned {
            veil = max(0, veil - dt / 0.11)
            tilt = isCalm ? 0 : 10 * (1 - veil) * (wanted ? 1 : -1)
            if veil == 0 {
                isTurned = wanted
                tilt = isCalm ? 0 : wanted ? -16 : 16
            }
            return true
        }
        guard veil < 1 || tilt != 0 else { return false }
        veil = min(1, veil + dt / 0.2)
        let next = tilt * exp(-dt / 0.07)
        tilt = isCalm || abs(next) < 0.05 ? 0 : next
        return true
    }

    /// 只在有东西要动的时候跟着屏幕刷新，停稳就歇。
    private func run() {
        guard ticker == nil else { return }
        let isCalm = UIAccessibility.isReduceMotionEnabled
        ticker = FrameTicker { [weak self] dt in
            guard let self else { return false }
            let goal = self.goal
            var next = motion
            let moves = next.step(dt, to: goal, isCalm: isCalm)
            apply(next, goal)
            let turns = turn(dt, isFlipped: goal.isFlipped, isCalm: isCalm)
            let isBusy = moves || turns || waits
            if !isBusy { ticker = nil }
            return isBusy
        }
    }
}

/// 短频快每动一帧，只重画里面这一小块。
struct DuoMoving<Content: View>: View {
    let duo: DuoStage
    @ViewBuilder let content: (DuoMotion) -> Content

    var body: some View { content(duo.motion) }
}

private struct DuoStageKey: EnvironmentKey {
    static let defaultValue: DuoStage? = nil
}

private struct TalkEndingKey: EnvironmentKey {
    static let defaultValue: Double = TalkTurn.ending
}

private struct VoicedLinesKey: EnvironmentKey {
    static let defaultValue: Set<UUID> = []
}

extension EnvironmentValues {
    /// 底部面板的底和底槽靠它知道短频快走到哪了。
    var duoStage: DuoStage? {
        get { self[DuoStageKey.self] }
        set { self[DuoStageKey.self] = newValue }
    }

    /// 蓝边从开始收短到收完要多久：平时 5 秒，换到短频快时 3 秒。
    var talkEnding: Double {
        get { self[TalkEndingKey.self] }
        set { self[TalkEndingKey.self] = newValue }
    }

    /// 短频快里正在念译文的那几句；别的时候是空的。
    var voicedLines: Set<UUID> {
        get { self[VoicedLinesKey.self] }
        set { self[VoicedLinesKey.self] = newValue }
    }
}

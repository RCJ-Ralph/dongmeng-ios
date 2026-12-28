import SwiftUI
import Observation
import LiveTransCore

/// 录音时间这一刻放在哪、键拉长了多少；动作由 `RecordClock` 一帧一帧走过去（画板「专注界面」，2026-12-27 做进 App）。
@Observable final class ClockStage {
    /// 每帧都变，只让真正要重画的小块去读（`ClockMoving`）。
    private(set) var clock = RecordClock()
    /// 还有时间要画：录着，或者停了正在淡出。
    private(set) var isShown = false
    /// 停稳以后商标键拉长多少，点按范围照它算。
    private(set) var pill: CGFloat = 0
    private var start: Date?
    private var stop: Date?

    /// 截图用：时间停在第几秒。
    @ObservationIgnored private let still: Int?
    @ObservationIgnored private var goal = RecordClock.Goal()
    @ObservationIgnored private var hasBegun = false
    @ObservationIgnored private var ticker: FrameTicker?
    @ObservationIgnored private var widening: Task<Void, Never>?

    init(still: Int? = nil) { self.still = still }

    /// 录音什么时候开始的，nil 是没在录；`isCarried`：面对面专注时商标键该不该装着时间。
    struct Input: Equatable {
        var since: Date?
        var isCarried: Bool
        var isFace: Bool
    }

    func show(_ input: Input) {
        if let since = input.since {
            start = since
            stop = nil
        } else if stop == nil {
            stop = Date()
        }
        widening?.cancel()
        let left = RecordClock.wideSeconds - seconds(at: Date())
        if input.since != nil, still == nil, left > 0 {
            // 满 100 分钟多一位数，键跟着变宽。
            widening = Task { @MainActor [weak self] in
                guard (try? await Task.sleep(for: .seconds(left))) != nil, !Task.isCancelled, let self else { return }
                goal.isWide = true
                run()
            }
        }
        let next = RecordClock.Goal(isRecording: input.since != nil, isCarried: input.isCarried,
                                    isWide: start != nil && left <= 0, isFace: input.isFace)
        guard next != goal || !hasBegun else { return }
        goal = next
        if hasBegun {
            run()
        } else {
            // 一进来就在录的，直接在。
            hasBegun = true
            apply(RecordClock(settled: next))
        }
    }

    func seconds(at now: Date) -> Int {
        guard let start else { return 0 }
        return still ?? max(0, Int((stop ?? now).timeIntervalSince(start)))
    }

    /// 从哪一刻起每秒跳一下。
    var origin: Date { start ?? .now }

    private func apply(_ next: RecordClock) {
        if clock != next { clock = next }
        if pill != goal.pill { pill = goal.pill }
        let shows = goal.isRecording || next.shown > 0.002 || next.carry > 0.002
        if isShown != shows { isShown = shows }
    }

    private func run() {
        apply(clock)
        guard ticker == nil else { return }
        let isCalm = UIAccessibility.isReduceMotionEnabled
        ticker = FrameTicker { [weak self] dt in
            guard let self else { return false }
            var next = clock
            let moves = next.step(dt, to: goal, isCalm: isCalm)
            apply(next)
            if !moves { ticker = nil }
            return moves
        }
    }
}

/// 时间、键的长短每动一帧，只重画里面这一小块。
struct ClockMoving<Content: View>: View {
    let clocks: ClockStage
    @ViewBuilder let content: (RecordClock) -> Content

    var body: some View { content(clocks.clock) }
}

/// 录了多久，每秒跳一下。
struct ClockText: View {
    let clocks: ClockStage
    var color: Color = LT.Color.icon

    static func text(_ seconds: Int) -> String { SessionStatus.format(seconds: seconds) }

    var body: some View {
        TimelineView(.periodic(from: clocks.origin, by: 1)) { context in
            Text(Self.text(clocks.seconds(at: context.date)))
                .font(LTFont.soraFixed(FaceToFaceLayout.clockSize, .semibold))
                .monospacedDigit()
                .tracking(-0.15)
                .foregroundStyle(color)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// 面板里的时间：两种语言正中间，转盘展开时在底部正中。点它和点面板别处一样。
struct PanelClock: View {
    let clocks: ClockStage
    let keys: KeyStage
    /// 转盘展开多少。
    let dial: CGFloat
    let unit: CGFloat
    let isFace: Bool

    var body: some View {
        if clocks.isShown {
            ClockMoving(clocks: clocks) { clock in
                FocusMoving(keys: keys) { focus in
                    ClockText(clocks: clocks)
                        .opacity(Double(clock.panelOpacity(focus: focus, dial: dial)))
                }
            }
            .accessibilityHidden(true)
            .overlay {
                // 专注时时间在键里，由那枚键来读。
                if !keys.isFocused {
                    TimelineView(.periodic(from: clocks.origin, by: 1)) { context in
                        Color.clear
                            .accessibilityElement()
                            .accessibilityLabel("录音时长")
                            .accessibilityValue(RecordingName.spoken(Double(clocks.seconds(at: context.date))))
                            .accessibilityAddTraits(.isStaticText)
                            .accessibilityIdentifier(isFace ? "f2f.clock" : "solo.clock")
                    }
                    .transition(.identity)
                    .onAppear { DiagWatch.say("计时 出现") }
                    .onDisappear { DiagWatch.say("计时 拿掉") }
                }
            }
            .position(x: FaceToFaceLayout.pageWidth / 2 * unit, y: RecordClock.panelY(dial: dial) * unit)
            .frame(width: FaceToFaceLayout.pageWidth * unit, height: FaceToFaceLayout.pageHeight * unit)
            .transaction { $0.animation = nil }
            .allowsHitTesting(false)
        }
    }
}

/// 装在键里的时间：从键的左边量 `leading`，字跟着键的边缘露出来，不会伸到键外面。
struct KeyTime: View {
    let clocks: ClockStage
    /// 键拉长了多少。
    let reveal: CGFloat
    let leading: CGFloat
    let opacity: CGFloat
    @Environment(\.isPuffed) private var isPuffed

    var body: some View {
        if opacity > 0.002 {
            ClockText(clocks: clocks)
                .overlay { ClockText(clocks: clocks, color: .white).opacity(isPuffed ? 1 : 0) }
                .animation(.easeInOut(duration: 0.3), value: isPuffed)
                .mask(alignment: .leading) {
                    // 露到 `reveal` 为止，最后 10 化开。
                    HStack(spacing: 0) {
                        Color.black.frame(width: max(0, reveal - 9))
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 10)
                    }
                    .frame(height: NoticeRow.height)
                }
                .offset(x: leading)
                .frame(width: NoticeRow.height + max(0, reveal), height: NoticeRow.height, alignment: .leading)
                .opacity(Double(opacity))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// 时间装在键里时，由那枚键来读。
struct ClockValue: ViewModifier {
    let clocks: ClockStage
    let isOn: Bool

    func body(content: Content) -> some View {
        content.accessibilityValue(isOn ? "录音时长 " + RecordingName.spoken(Double(clocks.seconds(at: .now))) : "")
    }
}

/// 装着时间的键外面那一圈橙色呼吸。
struct RecordRim: View {
    /// 截图用：呼吸冻结在第几秒。
    var frozenAt: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var litSince = Date()

    var body: some View {
        let shape = Capsule(style: .circular)
        let rim = ZStack {
            shape.strokeBorder(LT.Color.accent, lineWidth: 2).blur(radius: 3).opacity(0.7)
            shape.strokeBorder(LT.Color.accent, lineWidth: 2)
        }
        Group {
            if let frozenAt {
                rim.opacity(Breathing.opacity(at: frozenAt))
            } else if reduceMotion {
                rim
            } else {
                SystemLoop(loops: [.breathing(since: litSince)]) { rim }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

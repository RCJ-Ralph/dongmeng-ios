import SwiftUI
import UIKit
import LiveTransCore

/// 单向翻译和面对面共用的底部面板。平时是一条底栏（`466:32400` 的位置和尺寸），点录音键、话筒、模式键以外的任何地方
/// 就展开成完整转盘；4 秒没人碰、点外面、按话筒都缩回。没开始翻译和翻译中是同一套（2026-12-25 Ralph 定，
/// 取代平直刻度尺 `21:15492`；2026-12-26 单向翻译也用它）。换模式时底下不重建，只有白圈沿着槽滑过去。
/// 坐标见 `FaceToFaceLayout`，变形见 `PanelFace`，选语言的规则在 `LanguageDial`。
struct FaceToFaceBar: View {
    let mode: MainMode
    /// 换模式的动画走到哪了，白圈跟着它滑。
    let stage: ModeStage
    @Binding var source: DialLanguage
    @Binding var target: DialLanguage
    @Binding var editing: DialSide?
    /// 语言转盘停在哪，商标键跟着它转。
    let spin: DialSpin
    /// 手指正把面板往上拉、往下推。
    let pull: PanelPull
    /// 进专注时面板往下沉，话筒变成长条留下来；往下划收成一条的面板也能进（2026-12-27 做进 App）。
    let keys: KeyStage
    /// 单向专注时录音键拉长，里面装着录音时间。
    let clocks: ClockStage
    /// 刚打开、还没开始时，底部是弧形、没有语言环；4 秒没动或点了外面就压成一条（2026-12-25 Ralph 定）。
    @Binding var arc: Bool
    var languagesEnabled: Bool
    /// 后端开通的语言代码。没开通的名称画成灰色，点不了，拖动和点字母都跳过。
    var enabledLanguages: Set<String>
    var isRecording: Bool
    /// 录音中，录音键边缘的光呼吸；和有没有人按着话筒无关（2026-12-25 Ralph 定）。
    var isBreathing: Bool
    /// 只给截图入口用：呼吸冻结在第几秒。
    var breathFrozenAt: Double?
    /// 单向翻译只有麦克风开着才能录音，关着时录音键变暗、按不了（2026-12-26 Ralph 定）。
    var canRecord: Bool
    var onRecord: () -> Void
    /// 点了另一枚模式键。
    var onMode: (MainMode) -> Void
    /// 正在录音、正在说话时不能换模式。
    var modeLocked: Bool
    /// 换不了模式时，另一枚模式键变暗。
    var dimsOtherMode: Bool
    /// 我方正在收音。
    var isTalking: Bool
    /// 对方正按着说，我方话筒现在按了没用：变暗。对方锁住了就不算，一按就换我方说。
    var isBlocked: Bool
    /// 麦克风权限关着：话筒变暗，按下去只提示原因（2026-12-26 Ralph 定）。
    var isMicOff: Bool
    /// 我方话筒正按着（含旁白的「轻点两下」）。
    var isHeld: Bool
    /// 锁住以后太久没人说话，蓝边正在收短。
    var isEnding: Bool
    var lock: TalkLock
    var onTalk: (MicTouch) -> Void
    /// 单向翻译的麦克风：点一下开始，再点一下结束，不用按住，也没有锁（2026-12-26 Ralph 定）。
    var onMic: () -> Void
    /// 往后（1）、往前（-1）一张翻译卡是哪一对；只有一张时是 nil。
    var neighbour: (Int) -> CardPair?
    var onPair: (CardPair) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 手指正按在展开的转盘上，这时不计时。
    @GestureState private var isTouchingDial = false
    /// 手指正把面板往下划。来电、切后台会取消手势，那时没有 `onEnded`，靠它复位来收尾。
    @GestureState private var isSinking = false
    @State private var modeTicks = 0
    @State private var swipeTicks = 0
    /// 收成一条时左右划，名字跟着手指走。
    @State private var ownNames = NameSwipe()
    /// 主页点胶囊时也让它滑，所以由主页给。
    @Environment(\.nameSwipe) private var sharedNames
    private var names: NameSwipe { sharedNames ?? ownNames }
    @Environment(\.capsuleStage) private var capsules
    /// 这一下是往上掀开面板，还是横着换卡；往下划由 `keys` 记着。
    @State private var way: Way?

    private enum Way { case open, swipe }
    /// 从弧形开始的这一次：语言环先藏着，点开才长出来，压回一条以后复位。
    @State private var hidesRing: Bool

    private typealias L = FaceToFaceLayout

    init(mode: MainMode,
         stage: ModeStage,
         source: Binding<DialLanguage>,
         target: Binding<DialLanguage>,
         editing: Binding<DialSide?>,
         spin: DialSpin,
         pull: PanelPull,
         keys: KeyStage,
         clocks: ClockStage,
         arc: Binding<Bool> = .constant(false),
         languagesEnabled: Bool,
         enabledLanguages: Set<String>,
         isRecording: Bool,
         isBreathing: Bool = false,
         breathFrozenAt: Double? = nil,
         canRecord: Bool = true,
         onRecord: @escaping () -> Void,
         onMode: @escaping (MainMode) -> Void,
         modeLocked: Bool = false,
         dimsOtherMode: Bool = false,
         isTalking: Bool = false,
         isBlocked: Bool = false,
         isMicOff: Bool = false,
         isHeld: Bool = false,
         isEnding: Bool = false,
         lock: TalkLock,
         onTalk: @escaping (MicTouch) -> Void = { _ in },
         onMic: @escaping () -> Void = {},
         neighbour: @escaping (Int) -> CardPair? = { _ in nil },
         onPair: @escaping (CardPair) -> Void = { _ in }) {
        self.mode = mode
        self.stage = stage
        _source = source
        _target = target
        _editing = editing
        self.spin = spin
        self.pull = pull
        self.keys = keys
        self.clocks = clocks
        _arc = arc
        _hidesRing = State(initialValue: arc.wrappedValue)
        self.languagesEnabled = languagesEnabled
        self.enabledLanguages = enabledLanguages
        self.isRecording = isRecording
        self.isBreathing = isBreathing
        self.breathFrozenAt = breathFrozenAt
        self.onRecord = onRecord
        self.canRecord = canRecord
        self.onMode = onMode
        self.modeLocked = modeLocked
        self.dimsOtherMode = dimsOtherMode
        self.isTalking = isTalking
        self.isBlocked = isBlocked
        self.isMicOff = isMicOff
        self.isHeld = isHeld
        self.isEnding = isEnding
        self.lock = lock
        self.onTalk = onTalk
        self.onMic = onMic
        self.neighbour = neighbour
        self.onPair = onPair
    }

    private var isFace: Bool { mode == .faceToFace }
    private var isExpanded: Bool { editing != nil }
    private var isRound: Bool { isExpanded || arc }

    private var panelProgress: CGFloat {
        #if DEBUG || PREVIEW_BYPASS
        // 截图用：`-LTPanelProgress 0.4` 停在变形的半路。
        if let still = Self.stillProgress { return still }
        #endif
        return pull.progress(isOpen: isRound)
    }

    #if DEBUG || PREVIEW_BYPASS
    private static let stillProgress: CGFloat? = {
        let value = UserDefaults.standard.double(forKey: "LTPanelProgress")
        return value > 0 ? CGFloat(value) : nil
    }()
    #endif

    private struct IdleKey: Equatable {
        var isRound: Bool
        var isTouching: Bool
        var editing: DialSide?
        var source: DialLanguage
        var target: DialLanguage
    }

    /// 碰一下、换一边、换了语言都重新计时。
    private var idleKey: IdleKey {
        IdleKey(isRound: isRound, isTouching: isTouchingDial || isSinking, editing: editing, source: source, target: target)
    }

    private static var idleSeconds: Double {
        #if DEBUG || PREVIEW_BYPASS
        // 界面测试截图慢，用 `-LTPanelIdle 60` 放长。
        let override = UserDefaults.standard.double(forKey: "LTPanelIdle")
        if override > 0 { return override }
        // 停在展开状态的截图入口不自动缩回。
        let screen = UserDefaults.standard.string(forKey: "LTScreen") ?? ""
        if ["main-f2f-dial", "main-f2f-arc", "main-dial", "main-arc", "main-switch", "main-notice", "f2f-lines", "solo-"]
            .contains(where: screen.hasPrefix) { return 600 }
        #endif
        return L.panelIdle
    }

    var body: some View {
        GeometryReader { proxy in
            let u = proxy.size.width / L.pageWidth
            // 旁白的分组只框住面板，不盖住上面的字幕和按键。
            let top = isRound ? L.panelTop : L.barTop
            content(u)
                .frame(width: proxy.size.width, height: (L.pageHeight - top) * u, alignment: .bottomLeading)
                .accessibilityElement(children: .contain)
                // 转盘是个大圆，比面板高出许多；不定住的话分组会盖到左上角，旁白有时摸不到对方话筒。
                // 要写在分组后面：写在前面，专注时会连我方话筒的位置一起撑成整块面板。
                .contentShape(.accessibility, Rectangle())
                .accessibilityLabel(isFace ? "面对面" : "单向翻译")
                .accessibilityValue("\(source.displayName) 和 \(target.displayName)")
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottomLeading)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: modeTicks)
        .sensoryFeedback(.selection, trigger: swipeTicks)
        .task(id: idleKey) {
            // 用旁白时不自动缩回，免得正在听的控件消失。
            guard isRound, !isTouchingDial, !isSinking, !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(Self.idleSeconds))
            guard !Task.isCancelled else { return }
            withAnimation(LT.Motion.panel(reduceMotion)) {
                editing = nil
                arc = false
            }
        }
        .onChange(of: isExpanded) { _, expanded in
            guard expanded, hidesRing || arc else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.32)) {
                hidesRing = false
                arc = false
            }
        }
        .task(id: isRound) {
            // 压平的途中语言环一直藏着，压完再复位，下次点开直接带着语言环展开。
            guard !isRound, hidesRing, (try? await Task.sleep(for: .seconds(0.8))) != nil else { return }
            hidesRing = false
        }
    }

    private func content(_ u: CGFloat) -> some View {
        let board = CGSize(width: L.pageWidth * u, height: L.pageHeight * u)
        // 录音键、话筒、模式键一直是同一枚，展开时跟着槽滑过去：按着话筒缩回面板，手势不会断。
        return ZStack(alignment: .topLeading) {
            dial(board: board)
                .environment(\.modeKeysLock, lock)
                .environment(\.modeStage, stage)
                .environment(\.keyStage, keys)
                .environment(\.nameSwipe, names)
                .allowsHitTesting(isRound)
                .modifier(FocusSink(keys: keys, unit: u))
            // 正往上拉的时候也留着：拿掉的话手势就断了。
            if !isRound || way == .open, !keys.isFocused {
                expandArea(u, board: board)
            }
            modeKeys(u, board: board)
                .modifier(FocusSink(keys: keys, unit: u))
            // 单向的录音键专注时留在左下角，面对面的收进商标键里。
            if isFace {
                recordKey(u, board: board)
                    .offset(slide(from: L.record, to: DialLayout.record, u))
                    .modifier(FocusSink(keys: keys, unit: u))
                    .transition(.identity)
            } else {
                recordKey(u, board: board)
                    .offset(slide(from: L.record, to: DialLayout.record, u))
                    .modifier(FocusShift(keys: keys, shift: Self.recordShift(u)))
                    .transition(.identity)
            }
            // 锁从话筒里分裂出来：话筒的键面和锁是同一团，画在话筒图标底下。
            DialSpot(center: CGPoint(x: L.archive.x * u, y: L.archive.y * u), board: board) {
                TalkLockKey(side: .near, lock: lock, unit: u, isTalking: isTalking, isEnding: isEnding,
                            isDimmed: isBlocked || isMicOff) { onTalk(.toggle) }
                    .modifier(HeldScale(isHeld: isHeld && !lock.near.isOut))
            }
            .offset(slide(from: L.archive, to: DialLayout.archive, u))
            .modifier(MicShift(lock: lock, unit: u))
            nearMic(u, board: board)
                .offset(slide(from: L.archive, to: DialLayout.archive, u))
                .modifier(MicShift(lock: lock, unit: u))
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
        .onChange(of: isSinking) { _, sinking in
            // 正常松手时等 `onEnded` 先走。
            if !sinking {
                DispatchQueue.main.async {
                    keys.endSink(isCancelled: true)
                    names.back()
                    // 来电、切后台打断的：停在近的那一边。
                    if way == .open { release(rise: 0, past: 0.4) }
                    way = nil
                }
            }
        }
    }

    /// 单向进专注时，录音键的中心挪到左边距 16、和话筒同一行。
    private static func recordShift(_ u: CGFloat) -> CGSize {
        CGSize(width: ArchiveTopBarMetrics.inset * u + ArchiveTopBarMetrics.key / 2 - L.record.x * u, height: (L.archive.y - L.record.y) * u)
    }

    private func slide(from: CGPoint, to: CGPoint, _ u: CGFloat) -> CGSize {
        CGSize(width: (to.x - from.x) * u * panelProgress, height: (to.y - from.y) * u * panelProgress)
    }

    // MARK: - 面板

    /// 收成一条时，点任何地方（录音键、话筒、模式键在它上面，不算）都展开转盘。
    private func expandArea(_ u: CGFloat, board: CGSize) -> some View {
        Color.clear
            .frame(width: board.width, height: L.barHeight * u)
            .contentShape(PanelTapShape(unit: u, isFace: isFace, hasLock: lock.near.isOut), eoFill: true)
            .gesture(press(u))
            .offset(y: L.barTop * u)
            // 旁白走两侧的语言代码，不多出一个没有名字的按钮。
            .accessibilityHidden(true)
    }

    /// 点一下展开转盘。往下划：面板跟着手指走，划过一半松手就进专注，没划够弹回；快甩一下也算。
    /// 往上划：转盘跟着手指上来，过四成松手就开；开着时往下推跟着下去，过一半收起。左右划：换成上一张、下一张翻译卡（2026-12-27 做进 App）。
    /// 点和划由同一个手势认：系统的「点」容许手指挪 45 左右，分开写时慢慢划一小段会被当成点，面板也不跟手。
    private func press(_ u: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isSinking) { _, sinking, _ in sinking = true }
            .onChanged { value in
                let move = value.translation
                if way == nil, !keys.fan.isDragging {
                    if move.height < -Self.openSlop, -move.height > abs(move.width) {
                        guard languagesEnabled else { return }
                        way = .open
                        pull.move(from: 0, rise: 0)
                        expand(value.startLocation.x < L.panelSourceWidth * u ? .source : .target)
                    } else if languagesEnabled, abs(move.width) > Self.sinkSlop, abs(move.width) > abs(move.height), neighbour(1) != nil {
                        way = .swipe
                    }
                }
                if way == .swipe { return follow(move.width) }
                if way == .open { return pull.move(from: 0, rise: (-move.height - Self.openSlop) / u) }
                guard way == nil, keys.fan.isDragging || (move.height > Self.sinkSlop && move.height > abs(move.width)) else { return }
                keys.sink(by: (move.height - Self.sinkSlop) / u)
            }
            .onEnded { value in
                if keys.fan.isDragging {
                    keys.endSink(isCancelled: false)
                } else if way == .swipe {
                    turn(value)
                } else if way == .open {
                    release(rise: -value.velocity.height / u, past: 0.4)
                } else if way == nil, hypot(value.translation.width, value.translation.height) < Self.sinkSlop {
                    expand(value.startLocation.x < L.panelSourceWidth * u ? .source : .target, isTap: true)
                }
            }
    }

    private static let sinkSlop: CGFloat = 8
    private static let openSlop: CGFloat = 8

    /// 推面板松手：过了 `half` 就开，不到就收，带着手指的速度走完。
    private func release(rise: CGFloat, past half: CGFloat) {
        guard pull.share != nil else { return }
        let opens = pull.opens(rise: rise, past: half) && isRound
        withAnimation(LT.Motion.panel(reduceMotion, speed: pull.speed(rise: rise, to: opens ? 1 : 0))) {
            pull.share = nil
            if !opens {
                editing = nil
                arc = false
            }
        }
    }

    /// 会变的那边名字跟着手指，另一边只轻轻带一下。
    private func follow(_ distance: CGFloat) {
        guard let next = neighbour(distance < 0 ? 1 : -1) else { return }
        names.follow(distance, sides: .init(source: next.sourceLanguage != source.id, target: next.targetLanguage != target.id))
    }

    /// 划过 44，或者快甩一下，就换过去。
    private func turn(_ value: DragGesture.Value) {
        let distance = value.translation.width, speed = value.velocity.width
        let goes = abs(distance) > 44 || (abs(speed) > 450 && speed * distance > 0)
        let step = distance < 0 ? 1 : -1
        guard goes, languagesEnabled, let next = neighbour(step) else { return names.back() }
        swipeTicks += 1
        names.turn(step) { onPair(next) }
    }

    /// 一条和完整转盘是同一个画面，按 `panelProgress` 连续变形。
    private func dial(board: CGSize) -> some View {
        LanguageDial(source: $source,
                     target: $target,
                     editing: $editing,
                     spin: spin,
                     languagesEnabled: languagesEnabled,
                     enabledLanguages: enabledLanguages,
                     panel: panelProgress,
                     ring: hidesRing ? 0 : 1,
                     isRound: isRound,
                     onPull: { pull.move(from: 1, rise: -$0) },
                     onPullEnd: { release(rise: -$0, past: 0.5) })
            .frame(width: board.width, height: board.height)
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .updating($isTouchingDial) { _, touching, _ in touching = true })
            // 弧形上字母、代码以外的地方也能点开；它们自己的点按优先。
            .gesture(SpatialTapGesture().onEnded { tap in
                expand(tap.location.x < L.panelSourceWidth * board.width / L.pageWidth ? .source : .target, isTap: true)
            }, including: isExpanded ? .subviews : .all)
    }

    // MARK: - 按键

    /// 两枚模式键。我方的锁出来时合成「面对面」一枚，见 `ModeMerge`。
    private func modeKeys(_ u: CGFloat, board: CGSize) -> some View {
        LockMoving(lock: lock, side: .near) { motion in
            mergedKeys(ModeMerge(out: motion.out, reduceMotion: reduceMotion), u, board: board)
        }
    }

    private func mergedKeys(_ merge: ModeMerge, _ u: CGFloat, board: CGSize) -> some View {
        let shift = (L.broadcast.x - L.faceToFace.x) * u * merge.progress
        return ZStack(alignment: .topLeading) {
            broadcastKey(merge, u, board: board)
                .offset(slide(from: L.broadcast, to: DialLayout.broadcast, u))
            faceKey(u, board: board)
                .opacity(merge.opacity)
                .offset(x: shift)
                .offset(slide(from: L.faceToFace, to: DialLayout.faceToFace, u))
            // 白圈只有一个，换模式时从一枚键滑到另一枚；锁出来时跟着「面对面」键走。
            ModeRingArt(stage: stage, panel: panelProgress, unit: u)
                .frame(width: board.width, height: board.height)
                .opacity(merge.opacity)
                .offset(x: shift)
        }
    }

    private func broadcastKey(_ merge: ModeMerge, _ u: CGFloat, board: CGSize) -> some View {
        DialSpot(center: CGPoint(x: L.broadcast.x * u, y: L.broadcast.y * u), board: board) {
            let art = ModeKeyArt.broadcast.frame(width: L.broadcastArt * u, height: L.broadcastArt * u)
            ZStack {
                // 合成一枚以后只剩画面：直接在按键上写 accessibilityHidden，旁白照样读得到。
                if lock.near.isOut {
                    art.accessibilityHidden(true).transition(.identity)
                } else {
                    modeKey(.broadcast) { art }
                        .accessibilityIdentifier(isFace ? "f2f.mode.broadcast" : "dial.mode.broadcast")
                        .accessibilityLabel("单向翻译")
                        .accessibilityHint(isFace ? "切换到单向翻译" : "当前模式")
                        .transition(.identity)
                }
            }
            .scaleEffect(reduceMotion ? 1 : 1 - 0.12 * merge.hidden)
            .opacity(Double(1 - merge.hidden))
        }
    }

    private func faceKey(_ u: CGFloat, board: CGSize) -> some View {
        DialSpot(center: CGPoint(x: L.faceToFace.x * u, y: L.faceToFace.y * u), board: board) {
            modeKey(.faceToFace) { ModeKeyArt.face.frame(width: L.broadcastArt * u, height: L.broadcastArt * u) }
                .accessibilityIdentifier(isFace ? "f2f.mode.facetoface" : "dial.mode.facetoface")
                .accessibilityLabel("面对面")
                .accessibilityHint(isFace ? "当前模式" : "切换到面对面翻译")
        }
    }

    /// 一枚模式键。正选着的那枚点不到，点它和点底栏别处一样，展开转盘。
    private func modeKey(_ key: MainMode, @ViewBuilder art: () -> some View) -> some View {
        let isCurrent = key == mode
        let art = art()
        return Button {
            guard !isCurrent else { return }
            modeTicks += 1
            onMode(key)
        } label: {
            art.contentShape(Circle())
        }
        .buttonStyle(LTPressStyle())
        .disabled(modeLocked && !isCurrent)
        .allowsHitTesting(!isCurrent)
        .opacity(dimsOtherMode && !isCurrent ? 0.38 : 1)
        .animation(.easeOut(duration: 0.2), value: dimsOtherMode)
        .accessibilityAddTraits(isCurrent ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    /// 录音键：停了自动保存。面对面随时能录，和话筒各管各的（2026-12-25 Ralph 定）；单向翻译要麦克风开着才能录。键面见 `RecordKeyFace`。
    private func recordKey(_ u: CGFloat, board: CGSize) -> some View {
        DialSpot(center: CGPoint(x: L.record.x * u, y: L.record.y * u), board: board) {
            Button(action: onRecord) {
                FocusMoving(keys: keys) { focus in
                    ClockMoving(clocks: clocks) { clock in
                        let z = isFace ? 0 : focus, key = clock.recordKey(focus: z)
                        RecordKeyFace(isLit: isBreathing,
                                      frozenAt: breathFrozenAt,
                                      unit: u,
                                      focus: z,
                                      stretch: key.stretch,
                                      time: key.opacity,
                                      clocks: clocks)
                            .contentShape(RecordReach(share: z, stretch: key.stretch))
                            .contentShape(.accessibility, RecordReach(share: z, stretch: key.stretch, margin: 0))
                    }
                }
                .frame(width: L.keyDiameter * u, height: L.keyDiameter * u)
            }
            .buttonStyle(LTPressStyle())
            .disabled(!canRecord)
            .opacity(canRecord ? 1 : 0.38)
            .animation(.easeOut(duration: 0.3), value: canRecord)
            .accessibilityIdentifier(isFace ? "f2f.record" : "dial.record")
            .accessibilityLabel(isRecording ? "停止录音" : "开始录音")
            .modifier(ClockValue(clocks: clocks, isOn: isRecording && !isFace && keys.isFocused))
            .accessibilityHint(canRecord ? "" : "打开麦克风以后才能录音")
        }
    }

    /// 右下角的话筒，一直在存档键原来的位置。面对面是我方话筒：没开始对话时按住它就开始，并直接说这一句（2026-12-25 Ralph 定）；
    /// 单向翻译点一下开始、再点一下结束（2026-12-26 Ralph 定）。存档从侧边菜单进。
    private func nearMic(_ u: CGFloat, board: CGSize) -> some View {
        DialSpot(center: CGPoint(x: L.archive.x * u, y: L.archive.y * u), board: board) {
            ZStack {
                if isFace {
                    micFace(u)
                        .modifier(TalkKey(side: .near, isTalking: isTalking, isHeld: isHeld, isLocked: lock.isLocked(.near),
                                          isBlocked: isBlocked, isOff: isMicOff, touch: onTalk))
                        .transition(.identity)
                } else {
                    Button(action: onMic) { micFace(u) }
                        .buttonStyle(LTPressStyle())
                        .accessibilityIdentifier("solo.mic")
                        .accessibilityLabel(isTalking ? "停止翻译" : "开始翻译")
                        .accessibilityValue(isMicOff ? TranslationController.microphoneDenied : "")
                        .accessibilityHint(isMicOff ? "到设置里打开麦克风权限后才能用" : "")
                        .accessibilityAddTraits(isTalking ? AccessibilityTraits.isSelected : AccessibilityTraits())
                        .transition(.identity)
                }
            }
            .modifier(DimmedMic(isActive: isBlocked || isMicOff))
            .modifier(LockSwell(lock: lock, side: .near))
            .modifier(HeldScale(isHeld: isHeld && !lock.near.isOut))
        }
    }

    private func micFace(_ u: CGFloat) -> some View {
        FocusMoving(keys: keys) { focus in
            let mic = lock.mic(.near, unit: u), glass = Double(min(1, max(0, focus)))
            let icon = 19.207 * u + (21 - 19.207 * u) * focus
            ZStack {
                ZStack {
                    let shape = Capsule(style: .circular)
                    if glass > 0 { shape.fill(LT.Color.page).shadow(color: .black.opacity(0.28 * glass), radius: 7, y: 4) }
                    shape.fill(LT.Color.pressed)
                    if glass > 0 {
                        shape.fill(LT.Color.glassOnPage.opacity(glass))
                        shape.strokeBorder(LT.glassEdge, lineWidth: 0.75).opacity(glass)
                    }
                }
                .modifier(HidesUnderGoo(lock: lock, side: .near))
                FigmaIcon.mic(color: LT.Color.icon)
                    .frame(width: icon, height: icon)
                    .modifier(LaunchIcon())
                TalkEdge(isTalking: isTalking, isEnding: isEnding, unit: u)
                    .modifier(HidesUnderGooEdge(lock: lock, side: .near, isEnding: isEnding, unit: u))
            }
            .frame(width: mic.width * u, height: mic.radius * 2 * u)
            // 专注时在屏幕角上，点按范围一直到屏幕边。
            .contentShape(MicReach(share: focus))
            .contentShape(.accessibility, Capsule(style: .circular))
        }
    }

    /// 点开的：上面有胶囊时等它们先让开 0.15 秒。往上划的跟着手，不等。
    private func expand(_ side: DialSide, isTap: Bool = false) {
        guard languagesEnabled else { return }
        modeTicks += 1
        withAnimation(LT.Motion.panel(reduceMotion).delay(isTap && !reduceMotion ? capsules?.headStart ?? 0 : 0)) { editing = side }
    }
}

/// 底栏里能点开转盘的地方：整条，挖掉录音键、另一枚模式键、话筒和出来了的锁。
/// 只靠排在它们下面不够：话筒用不了时轻点一下，这里也会收到，提示原因的同时面板弹了出来。
private struct PanelTapShape: Shape {
    let unit: CGFloat
    let isFace: Bool
    var hasLock = false

    func path(in rect: CGRect) -> Path {
        typealias L = FaceToFaceLayout
        var path = Path(rect)
        var holes = [(L.record, L.keyDiameter), (isFace ? L.broadcast : L.faceToFace, L.broadcastArt), (L.archive, L.keyDiameter)]
        if hasLock { holes.append((L.faceToFace, L.keyDiameter)) }
        for (center, size) in holes {
            path.addEllipse(in: CGRect(x: (center.x - size / 2) * unit, y: (center.y - L.barTop - size / 2) * unit,
                                       width: size * unit, height: size * unit))
        }
        return path
    }
}

/// 我方话筒和它的锁：进专注时往左让，变成和对方那枚对称。
private struct MicShift: ViewModifier {
    let lock: TalkLock
    let unit: CGFloat

    func body(content: Content) -> some View {
        content.offset(x: lock.micShift(unit: unit) * unit)
    }
}

/// 录音键点得到的地方：平时就是那个圆，专注时缩小了，点按范围一直到屏幕边。
private struct RecordReach: Shape {
    let share: CGFloat
    /// 装着时间，往右拉长了多少。`rect` 的正中一直是最左边那个圆的圆心。
    let stretch: CGFloat
    /// 比看到的多出来的一圈要不要：手指要，旁白的框不要。
    var margin: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        guard share > 0.5 else { return Path(ellipseIn: rect) }
        let key = ArchiveTopBarMetrics.key
        let spot = CGRect(x: rect.midX - key / 2, y: rect.midY - key / 2, width: key + stretch, height: key)
        return ReachShape(top: 14, right: 14, bottom: 28, left: 16, share: margin).path(in: spot)
    }
}

/// 我方话筒点得到的地方：平时就是那个圆，专注时比看到的大一圈。
private struct MicReach: Shape {
    let share: CGFloat

    func path(in rect: CGRect) -> Path {
        guard share > 0.5 else { return Path(ellipseIn: rect) }
        return ReachShape(top: 14, right: 16, bottom: 28, left: 14).path(in: rect)
    }
}

/// 手指在话筒上做了什么。
enum MicTouch {
    case down
    /// 往锁那边走了多远，反方向是负的。
    case move(CGFloat)
    case up
    /// 旁白轻点两下、或者点了锁：没在说就开始并锁住，在说就结束。
    case toggle
}

/// 按住说话键的手势和旁白，右下角（我方）和左上角（对方）共用。
struct TalkKey: ViewModifier {
    let side: SubtitleTranscript.Side
    let isTalking: Bool
    let isHeld: Bool
    var isLocked = false
    /// 另一方正按着说，现在按了没用。
    var isBlocked = false
    var isOff = false
    let touch: (MicTouch) -> Void

    func body(content: Content) -> some View {
        content
            .modifier(MicPress(inward: side == .near ? -1 : 1, touch: touch))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(side == .near ? "f2f.mic.near" : "f2f.mic.far")
            .accessibilityLabel(side == .near ? "我方话筒" : "对方话筒")
            .accessibilityValue(isOff ? TranslationController.microphoneDenied : isLocked ? "已锁定，正在说" : isTalking ? "正在说" : isBlocked ? "另一方正在说" : "按住说话")
            .accessibilityHint(isOff ? "到设置里打开麦克风权限后才能用" : isHeld ? "轻点两下停止收音" : "轻点两下开始收音")
            .accessibilityAction { touch(.toggle) }
            .accessibilityAddTraits(isTalking ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}

/// 按住说话键时整枚（连键底）缩到 0.96，和其他按键一样；锁挤出来时回到原来大小。
struct HeldScale: ViewModifier {
    let isHeld: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isHeld && !reduceMotion ? 0.96 : 1)
            .animation(LT.Motion.noticePress(reduceMotion), value: isHeld)
    }
}

/// 这只话筒现在按了没用就变暗：另一方正按着说（2026-12-25 Ralph 定；锁住了就不暗，一按就换人说，2026-12-26），或者麦克风权限关着（两只一起暗，2026-12-26 Ralph 定）。
struct DimmedMic: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isActive ? 0.38 : 1)
            .animation(.easeOut(duration: 0.2), value: isActive)
    }
}

/// 零距离按下，系统取消手势时 GestureState 也会复位。每个话筒独立跟踪一根手指。
struct MicPress: ViewModifier {
    /// 锁在哪边：我方在左是 -1，对方在右是 1。
    let inward: CGFloat
    let touch: (MicTouch) -> Void
    @GestureState private var pressed = false
    @State private var sentDown = false

    func body(content: Content) -> some View {
        content
            // 面板缩回时话筒自己也在动，按整个屏幕量才准。
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($pressed) { _, state, _ in state = true }
                .onChanged { value in
                    if !sentDown {
                        sentDown = true
                        touch(.down)
                    }
                    touch(.move(value.translation.width * inward))
                }
                .onEnded { _ in release() })
            .onChange(of: pressed) { _, down in
                if !down { release() }
            }
    }

    private func release() {
        guard sentDown else { return }
        sentDown = false
        touch(.up)
    }
}

/// 底栏里的两个模式键，都是 59.0977 见方、底圆 r 29.5；选中的白圈另画，见 `ModeRingArt`。
private enum ModeKeyArt {
    private static let size: CGFloat = 59.0977
    private static let center: CGFloat = 29.5

    /// 单向翻译键，路径取自 `466:32400` 的导出图。
    /// 这枚图标的导出路径比画面上的字形大约 1.31 倍：字形 18.0×16.3，缩 0.76，中心落在键心下 0.45。
    private static let person: Path = {
        let k: CGFloat = 0.76
        var path = Path()
        for d in FigmaIcon.BroadcastButton.icon { path.addPath(SVGPath.parse(d)) }
        return path.applying(CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: center - k * 34.87, ty: center - k * 35.40 + 0.45))
    }()

    /// 面对面键：两个完整的人，和存档、菜单里记录前面的一样（2026-12-26 Ralph 定）。
    /// 放大到 1.12 倍，和旁边单向键的图标一样宽；图形中心（9.6, 9.9）落在键心。
    private static let pair: Path = {
        let k: CGFloat = 1.12
        return ModeIcon.pair.applying(CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: center - 9.6 * k, ty: center - 9.9 * k))
    }()

    static var broadcast: some View { key(person, stroke: 1.47744 * 0.76) }
    static var face: some View { key(pair, stroke: 1.47744) }

    private static func key(_ icon: Path, stroke: CGFloat) -> some View {
        Canvas { context, canvas in
            let s = canvas.width / size, r = center * s
            context.fill(Path(ellipseIn: CGRect(x: 0, y: 0, width: r * 2, height: r * 2)), with: .color(LT.Color.pressed))
            context.stroke(icon.applying(CGAffineTransform(scaleX: s, y: s)), with: .color(LT.Color.icon),
                           style: StrokeStyle(lineWidth: stroke * s, lineCap: .round, lineJoin: .round))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

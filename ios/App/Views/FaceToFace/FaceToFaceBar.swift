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
    /// 进专注时面板往下沉，话筒变成长条留下来（2026-12-27 做进 App）。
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
    /// 面对面的两种用法：讨论，或者短频快（右边换成两枚话筒，录音键收进标志键）。
    let duo: DuoStage
    var onDuo: (DuoTouch) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 手指正按在展开的转盘上，这时不计时。
    @GestureState private var isTouchingDial = false
    @GestureState private var isPeeking = false
    @Environment(\.capsuleStage) private var capsules
    /// 从弧形开始的这一次：语言环先藏着，点开才长出来，压回一条以后复位。
    @State private var hidesRing: Bool

    private typealias L = FaceToFaceLayout

    init(mode: MainMode,
         stage: ModeStage,
         source: Binding<DialLanguage>,
         target: Binding<DialLanguage>,
         editing: Binding<DialSide?>,
         spin: DialSpin,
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
         duo: DuoStage,
         onDuo: @escaping (DuoTouch) -> Void = { _ in }) {
        self.mode = mode
        self.stage = stage
        _source = source
        _target = target
        _editing = editing
        self.spin = spin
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
        self.duo = duo
        self.onDuo = onDuo
    }

    private var isFace: Bool { mode == .faceToFace }
    private var isExpanded: Bool { editing != nil }
    private var isRound: Bool { isExpanded || arc }

    private var panelProgress: CGFloat {
        #if DEBUG || PREVIEW_BYPASS
        // 截图用：`-LTPanelProgress 0.4` 停在变形的半路。
        if let still = Self.stillProgress ?? MotionStill.current?.bend { return still }
        #endif
        return isRound ? 1 : 0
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
        IdleKey(isRound: isRound, isTouching: isTouchingDial, editing: editing, source: source, target: target)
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
                // 见 `PanelBending`：过渡绑在「面板开没开」上。
                .animation(LT.Motion.panel(reduceMotion).delay(isRound && !reduceMotion ? capsules?.headStart ?? 0 : 0), value: isRound)
        }
        .task(id: idleKey) {
            // 用旁白时不自动缩回，免得正在听的控件消失。
            guard isRound, !isTouchingDial, !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(Self.idleSeconds))
            guard !Task.isCancelled else { return }
            withAnimation(LT.Motion.panel(reduceMotion)) {
                editing = nil
                arc = false
            }
        }
        .onChange(of: isExpanded) { _, expanded in
            guard expanded, hidesRing || arc else { return }
            withAnimation(reduceMotion ? nil : LT.Motion.appear) {
                hidesRing = false
                arc = false
            }
        }
        .task(id: isRound) {
            // 压平的途中语言环一直藏着，压完再复位，下次点开直接带着语言环展开。
            guard !isRound, hidesRing, (try? await Task.sleep(for: .seconds(0.8))) != nil, !Task.isCancelled else { return }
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
                .environment(\.duoStage, duo)
                .allowsHitTesting(isRound)
                .modifier(FocusSink(keys: keys, unit: u))
            if !isRound, !keys.isFocused {
                expandArea(u, board: board)
                    .allowsHitTesting(!keys.isFresh)
            }
            if keys.isFocused { if isFace { raiseSpot(u) } else { soloRaise(u, board: board) } }
            modeKeys(u, board: board)
                .modifier(DuoShift(duo: duo, part: .modes, dial: panelProgress, unit: u))
                .modifier(FocusSink(keys: keys, unit: u))
            // 单向的录音键专注时留在左下角，面对面的收进商标键里。
            if isFace {
                if !duo.hidesRecord {
                    recordKey(u, board: board)
                        .offset(slide(from: L.record, to: DialLayout.record, u))
                        .modifier(DuoShift(duo: duo, part: .record, dial: panelProgress, unit: u))
                        .modifier(FocusSink(keys: keys, unit: u))
                        .transition(.identity)
                }
            } else {
                recordKey(u, board: board)
                    .offset(slide(from: L.record, to: DialLayout.record, u))
                    .modifier(DuoShift(duo: duo, part: .record, dial: panelProgress, unit: u))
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
            if duo.showsMics {
                DuoMicsArt(duo: duo, dial: panelProgress, unit: u, isOff: isMicOff).transition(.identity)
            }
            if isFace, duo.isDuo, duo.showsMics, !isRound { farPeek(u, board: board) }
            nearMic(u, board: board)
                .offset(nearSlide(u))
                .modifier(MicShift(lock: lock, unit: u))
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }

    /// 单向进专注时，录音键的中心挪到左边距 16、和话筒同一行。
    private static func recordShift(_ u: CGFloat) -> CGSize {
        CGSize(width: ArchiveTopBarMetrics.inset * u + ArchiveTopBarMetrics.key / 2 - L.record.x * u, height: (L.archive.y - L.record.y) * u)
    }

    private func slide(from: CGPoint, to: CGPoint, _ u: CGFloat) -> CGSize {
        CGSize(width: (to.x - from.x) * u * panelProgress, height: (to.y - from.y) * u * panelProgress)
    }

    /// 我的话筒点得到的地方：短频快左手时在左边。
    private var isLeft: Bool { isFace && duo.isDuo && duo.isLeft && duo.showsMics }

    private func nearSlide(_ u: CGFloat) -> CGSize {
        let slide = self.slide(from: L.archive, to: DialLayout.archive, u)
        guard isLeft else { return slide }
        return CGSize(width: (restingPose.near - L.archive.x) * u - slide.width, height: slide.height)
    }

    /// 短频快停稳时两枚话筒、模式键在哪。
    private var restingPose: DuoBarPose { DuoBarPose(DuoMotion(settled: .init(isSpread: true, isLeft: duo.isLeft))) }

    /// 对方那枚话筒要从我这枚滑过去；直接按它，圈往那边探一下。
    private func farPeek(_ u: CGFloat, board: CGSize) -> some View {
        DialSpot(center: CGPoint(x: restingPose.far * u, y: L.archive.y * u), board: board) {
            Color.clear
                .frame(width: 66 * u, height: 66 * u)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($isPeeking) { _, peeking, _ in peeking = true })
                .onChange(of: isPeeking) { _, peeking in if peeking { onDuo(.peek) } }
                .modifier(DuoTalkKey(side: .far, isTalking: duo.isFarTalking, isOff: isMicOff, isLeft: duo.isLeft, touch: onDuo))
        }
    }

    // MARK: - 面板

    /// 收成一条时，点任何地方（录音键、话筒、模式键在它上面，不算）都展开转盘。
    private func expandArea(_ u: CGFloat, board: CGSize) -> some View {
        Color.clear
            .frame(width: board.width, height: L.barHeight * u)
            .contentShape(PanelTapShape(unit: u, isFace: isFace, hasLock: lock.near.isOut,
                                        duo: isFace && duo.isDuo && duo.showsMics ? restingPose : nil), eoFill: true)
            .gesture(press(u))
            .offset(y: L.barTop * u)
            // 旁白走两侧的语言代码，不多出一个没有名字的按钮。
            .accessibilityHidden(true)
    }

    /// 底栏收着时底下空着的那块，只给旁白：手指点的由字幕那边管（`SplitRoll.onTap`）。
    private func raiseSpot(_ u: CGFloat) -> some View {
        let key = ArchiveTopBarMetrics.key, inset = ArchiveTopBarMetrics.inset + key + 16
        let taken: CGFloat = 2 * ArchiveTopBarMetrics.inset + key + L.farMicWidth + 32
        let width: CGFloat = L.pageWidth - taken
        return Color.clear
            .frame(width: width * u, height: key * u)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("退出专注")
            .accessibilityIdentifier("f2f.raise")
            .accessibilityAction { keys.setFocus(false) }
            .allowsHitTesting(false)
            .offset(x: inset * u, y: (L.archive.y - key / 2) * u)
    }

    /// 单向：底栏收着时，点一下底下空着的地方它就回来；开着旁白是双击（2026-12-31 Ralph 定）。
    /// 录音键、话筒画在它上面，点它们照旧。旁白只框住两枚键中间那截。
    private func soloRaise(_ u: CGFloat, board: CGSize) -> some View {
        let key = ArchiveTopBarMetrics.key, left = ArchiveTopBarMetrics.inset + key + 16
        let right: CGFloat = L.pageWidth - ArchiveTopBarMetrics.inset - L.farMicWidth - 16
        let height: CGFloat = (L.pageHeight - L.raiseTop) * u
        let gap = CGRect(x: left * u, y: (L.archive.y - key / 2 - L.raiseTop) * u, width: (right - left) * u, height: key * u)
        return Color.clear
            .frame(width: board.width, height: height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                guard hypot(value.translation.width, value.translation.height) < 8 else { return }
                raiseBar()
            })
            .contentShape(.accessibility, Path(gap))
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("显示底部面板")
            .accessibilityIdentifier("solo.raise")
            .accessibilityAction { raiseBar() }
            .offset(y: L.raiseTop * u)
    }

    private func raiseBar() {
        guard keys.isFocused else { return }
        Hand.play(.barUp)
        keys.setFocus(false)
    }

    /// 只有点一下：展开转盘。往哪边划都不做事（2026-12-27 Ralph 把往下划进专注、左右划换卡都去掉了）。
    /// 不用系统的「点」：它容许手指挪 45 左右，慢慢划一小段会被当成点。
    private func press(_ u: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // 按在语言名上和按键一样，碰到就震；别处要点成了才震，见 `expand`。
                let start = CGPoint(x: value.startLocation.x / u, y: value.startLocation.y / u + L.barTop)
                if languagesEnabled, side(at: start) != .neither { Hand.press() }
            }
            .onEnded { value in
                guard hypot(value.translation.width, value.translation.height) < 8 else { return }
                expand(side(at: CGPoint(x: value.startLocation.x / u, y: value.startLocation.y / u + L.barTop)))
            }
    }

    /// 底栏上点在哪种语言的名字上，就是改那一边；点别处只是展开，两边都不亮。
    private func side(at point: CGPoint) -> DialSide {
        guard abs(point.y - L.codeCenterY) < 22 else { return .neither }
        if point.x < L.codeLeading + 2 * L.codePadding + PanelFace.nameWidth(source.displayName) + 8 { return .source }
        if point.x > L.codeTrailing - 2 * L.codePadding - PanelFace.nameWidth(target.displayName) - 8 { return .target }
        return .neither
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
                     isRound: isRound)
            .frame(width: board.width, height: board.height)
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .updating($isTouchingDial) { _, touching, _ in touching = true })
            // 弧形上字母、代码以外的地方也能点开；它们自己的点按优先。
            .gesture(TapGesture().onEnded { expand(.neither) }, including: isExpanded ? .subviews : .all)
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
            Hand.press()
            onMode(key)
        } label: {
            art.contentShape(Circle())
        }
        .buttonStyle(FeltStyle(LTPressStyle()))
        .disabled(modeLocked && !isCurrent)
        .allowsHitTesting(!isCurrent)
        .opacity(dimsOtherMode && !isCurrent ? 0.38 : 1)
        .animation(LT.Motion.quick, value: dimsOtherMode)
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
            // 整枚一起变淡；几层各自变淡叠起来，圈会比圆心亮。
            .compositingGroup()
            .opacity(canRecord ? 1 : 0.38)
            .animation(LT.Motion.appear, value: canRecord)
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
                    if duo.isDuo {
                        nearFace(u)
                            .modifier(DuoPress(isLeft: duo.isLeft, unit: u, touch: onDuo))
                            .modifier(DuoTalkKey(side: .near, isTalking: isTalking, isOff: isMicOff, isLeft: duo.isLeft, touch: onDuo))
                            .transition(.identity)
                    } else {
                        nearFace(u)
                            .modifier(TalkKey(side: .near, isTalking: isTalking, isHeld: isHeld, isLocked: lock.isLocked(.near),
                                              isBlocked: isBlocked, isOff: isMicOff, touch: onTalk))
                            .transition(.identity)
                    }
                } else {
                    Button(action: onMic) { nearFace(u) }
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
            .modifier(HeldScale(isHeld: isHeld && !lock.near.isOut && !duo.showsMics))
        }
    }

    /// 两枚话筒由 `DuoMicsArt` 画着的时候，这里只留点按的地方。
    private func nearFace(_ u: CGFloat) -> some View {
        ZStack {
            if duo.showsMics {
                Color.clear
                    .frame(width: L.keyDiameter * u, height: L.keyDiameter * u)
                    .contentShape(Circle())
                    .transition(.identity)
            }
            micFace(u).opacity(duo.showsMics ? 0 : 1)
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

    /// 上面有胶囊时等它们先让开 0.15 秒。
    private func expand(_ side: DialSide) {
        guard languagesEnabled else { return }
        Hand.press()
        withAnimation(LT.Motion.panel(reduceMotion).delay(!reduceMotion ? capsules?.headStart ?? 0 : 0)) { editing = side }
    }
}

/// 底栏里能点开转盘的地方：整条，挖掉录音键、另一枚模式键、话筒和出来了的锁。
/// 只靠排在它们下面不够：话筒用不了时轻点一下，这里也会收到，提示原因的同时面板弹了出来。
private struct PanelTapShape: Shape {
    let unit: CGFloat
    let isFace: Bool
    var hasLock = false
    /// 短频快：左边两枚模式键让开了，右边是两枚话筒，录音键收走了。
    var duo: DuoBarPose?

    func path(in rect: CGRect) -> Path {
        typealias L = FaceToFaceLayout
        var path = Path(rect)
        var holes = [(L.record, L.keyDiameter), (isFace ? L.broadcast : L.faceToFace, L.broadcastArt), (L.archive, L.keyDiameter)]
        if hasLock { holes.append((L.faceToFace, L.keyDiameter)) }
        if let duo {
            holes = [(CGPoint(x: L.broadcast.x + duo.slotOffset, y: L.broadcast.y), L.broadcastArt),
                     (CGPoint(x: duo.near, y: L.archive.y), L.keyDiameter), (CGPoint(x: duo.far, y: L.archive.y), L.keyDiameter)]
        }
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
            .compositingGroup()
            .opacity(isActive ? 0.38 : 1)
            .animation(LT.Motion.quick, value: isActive)
    }
}

/// 测试用：`-LTMicStall 2`，按下话筒以后 App 卡这么久。正式包里什么都不做。
enum MicStall {
    static func wait() {
        #if DEBUG
        let stall = UserDefaults.standard.double(forKey: "LTMicStall")
        if stall > 0 { Thread.sleep(forTimeInterval: stall) }
        #endif
    }

    /// 卡住的那几条测试里，把系统报来的手势记进 Documents/mic.txt：什么时候、滑了多远。
    static func note(_ what: String, _ value: DragGesture.Value) {
        #if DEBUG
        guard UserDefaults.standard.double(forKey: "LTMicStall") > 0 else { return }
        let file = URL.documentsDirectory.appending(path: "mic.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let line = String(format: "%@ 手指%.3f 现在%.3f 滑%.0f\n", what, value.time.timeIntervalSince1970, Date().timeIntervalSince1970, value.translation.width)
        try? Data((old + line).utf8).write(to: file)
        #endif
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
                        MicStall.wait()
                    }
                    touch(.move(value.translation.width * inward))
                }
                .onEnded { value in
                    // 手机忙的时候，最后一段滑动只在松手里才有：先走到那儿，该锁的锁上，再松开。
                    if sentDown { touch(.move(value.translation.width * inward)) }
                    release()
                })
            .onChange(of: pressed) { _, down in
                // 正常松手时等 `onEnded` 先走，只有取消才轮到这里。
                if !down { DispatchQueue.main.async { release() } }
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

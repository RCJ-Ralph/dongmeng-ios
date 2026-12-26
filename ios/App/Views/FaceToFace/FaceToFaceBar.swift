import SwiftUI
import UIKit
import LiveTransCore

/// 面对面模式的底部面板。平时是一条底栏（`466:32400` 的位置和尺寸），点录音键、话筒、模式键以外的任何地方
/// 就展开成完整转盘；4 秒没人碰、点外面、按话筒都缩回。没开始翻译和翻译中是同一套（2026-12-25 Ralph 定，
/// 取代平直刻度尺 `21:15492`）。坐标见 `FaceToFaceLayout`，变形见 `PanelFace`，选语言的规则在 `LanguageDial`。
struct FaceToFaceBar: View {
    @Binding var source: DialLanguage
    @Binding var target: DialLanguage
    @Binding var editing: DialSide?
    /// 刚切进面对面、还没开始时，底部是弧形、没有语言环；4 秒没动或点了外面就压成一条（2026-12-25 Ralph 定）。
    @Binding var arc: Bool
    var languagesEnabled: Bool
    /// 后端开通的语言代码。没开通的名称画成灰色，点不了，拖动和点字母都跳过。
    var enabledLanguages: Set<String>
    var isRecording: Bool
    /// 录音中，录音键边缘的光呼吸；和有没有人按着话筒无关（2026-12-25 Ralph 定）。
    var isBreathing: Bool
    /// 只给截图入口用：呼吸冻结在第几秒。
    var breathFrozenAt: Double?
    var onRecord: () -> Void
    /// 点单向播报键：回到语言转盘（设计稿注释：无动画）。
    var onBroadcast: () -> Void
    /// 正在录音、正在说话时不能换模式。
    var modeLocked: Bool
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 手指正按在展开的转盘上，这时不计时。
    @GestureState private var isTouchingDial = false
    @State private var modeTicks = 0
    /// 从弧形开始的这一次：语言环先藏着，点开才长出来，压回一条以后复位。
    @State private var hidesRing: Bool

    private typealias L = FaceToFaceLayout

    init(source: Binding<DialLanguage>,
         target: Binding<DialLanguage>,
         editing: Binding<DialSide?>,
         arc: Binding<Bool> = .constant(false),
         languagesEnabled: Bool,
         enabledLanguages: Set<String>,
         isRecording: Bool,
         isBreathing: Bool = false,
         breathFrozenAt: Double? = nil,
         onRecord: @escaping () -> Void,
         onBroadcast: @escaping () -> Void,
         modeLocked: Bool = false,
         isTalking: Bool = false,
         isBlocked: Bool = false,
         isMicOff: Bool = false,
         isHeld: Bool = false,
         isEnding: Bool = false,
         lock: TalkLock,
         onTalk: @escaping (MicTouch) -> Void = { _ in }) {
        _source = source
        _target = target
        _editing = editing
        _arc = arc
        _hidesRing = State(initialValue: arc.wrappedValue)
        self.languagesEnabled = languagesEnabled
        self.enabledLanguages = enabledLanguages
        self.isRecording = isRecording
        self.isBreathing = isBreathing
        self.breathFrozenAt = breathFrozenAt
        self.onRecord = onRecord
        self.onBroadcast = onBroadcast
        self.modeLocked = modeLocked
        self.isTalking = isTalking
        self.isBlocked = isBlocked
        self.isMicOff = isMicOff
        self.isHeld = isHeld
        self.isEnding = isEnding
        self.lock = lock
        self.onTalk = onTalk
    }

    private var isExpanded: Bool { editing != nil }
    private var isRound: Bool { isExpanded || arc }

    private var panelProgress: CGFloat {
        #if DEBUG || PREVIEW_BYPASS
        // 截图用：`-LTPanelProgress 0.4` 停在变形的半路。
        if let still = Self.stillProgress { return still }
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
        if screen.hasPrefix("main-f2f-dial") || screen == "main-f2f-arc" || screen.hasPrefix("main-notice")
            || screen.hasPrefix("f2f-lines") { return 600 }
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
                .accessibilityLabel("面对面")
                .accessibilityValue("\(source.displayName) 和 \(target.displayName)")
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottomLeading)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: modeTicks)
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
                .environment(\.mergesModeKeys, lock.near.isOut)
                .allowsHitTesting(isRound)
            if !isRound {
                expandArea(u, board: board)
            }
            modeKeys(u, board: board)
            recordKey(u, board: board)
                .offset(slide(from: L.record, to: DialLayout.record, u))
            // 锁从话筒后面出来，所以先画。
            DialSpot(center: CGPoint(x: L.archive.x * u, y: L.archive.y * u), board: board) {
                TalkLockKey(side: .near, lock: lock, unit: u) { onTalk(.toggle) }
            }
            .offset(slide(from: L.archive, to: DialLayout.archive, u))
            nearMic(u, board: board)
                .offset(slide(from: L.archive, to: DialLayout.archive, u))
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }

    private func slide(from: CGPoint, to: CGPoint, _ u: CGFloat) -> CGSize {
        CGSize(width: (to.x - from.x) * u * panelProgress, height: (to.y - from.y) * u * panelProgress)
    }

    // MARK: - 面板

    /// 收成一条时，点任何地方（录音键、话筒、模式键在它上面，不算）都展开转盘。
    private func expandArea(_ u: CGFloat, board: CGSize) -> some View {
        Color.clear
            .frame(width: board.width, height: L.barHeight * u)
            .contentShape(PanelTapShape(unit: u, hasLock: lock.near.isOut), eoFill: true)
            .onTapGesture { location in
                expand(location.x < L.panelSourceWidth * u ? .source : .target)
            }
            .offset(y: L.barTop * u)
            // 旁白走两侧的语言代码，不多出一个没有名字的按钮。
            .accessibilityHidden(true)
    }

    /// 一条和完整转盘是同一个画面，按 `panelProgress` 连续变形；选语言的规则和单向播报同一套。
    private func dial(board: CGSize) -> some View {
        LanguageDial(source: $source,
                     target: $target,
                     editing: $editing,
                     languagesEnabled: languagesEnabled,
                     enabledLanguages: enabledLanguages,
                     isRecording: isRecording,
                     onRecord: {},
                     onArchive: {},
                     panel: panelProgress,
                     ring: hidesRing ? 0 : 1,
                     isRound: isRound)
            .frame(width: board.width, height: board.height)
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .updating($isTouchingDial) { _, touching, _ in touching = true })
            // 弧形上字母、代码以外的地方也能点开；它们自己的点按优先。
            .gesture(SpatialTapGesture().onEnded { tap in
                expand(tap.location.x < L.panelSourceWidth * board.width / L.pageWidth ? .source : .target)
            }, including: isExpanded ? .subviews : .all)
    }

    // MARK: - 按键

    /// 两枚模式键。我方的锁出来时合成「面对面」一枚，见 `ModeMerge`。
    private func modeKeys(_ u: CGFloat, board: CGSize) -> some View {
        Springing(value: lock.near.isOut ? 1 : 0) { out in
            mergedKeys(ModeMerge(out: out, reduceMotion: reduceMotion), u, board: board)
        }
        .animation(TalkLockKey.slide(isOut: lock.near.isOut, reduceMotion: reduceMotion), value: lock.near.isOut)
    }

    private func mergedKeys(_ merge: ModeMerge, _ u: CGFloat, board: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            broadcastKey(merge, u, board: board)
                .offset(slide(from: L.broadcast, to: DialLayout.broadcast, u))
            faceKey(u, board: board)
                .opacity(merge.opacity)
                .offset(x: (L.broadcast.x - L.faceToFace.x) * u * merge.progress)
                .offset(slide(from: L.faceToFace, to: DialLayout.faceToFace, u))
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
                    Button {
                        modeTicks += 1
                        onBroadcast()
                    } label: {
                        art.contentShape(Circle())
                    }
                    .buttonStyle(LTPressStyle())
                    // 录音中、说话中不能换模式；样子不变。
                    .disabled(modeLocked)
                    .accessibilityIdentifier("f2f.mode.broadcast")
                    .accessibilityLabel("单向播报")
                    .accessibilityHint("切换到单向播报")
                    .transition(.identity)
                }
            }
            .scaleEffect(reduceMotion ? 1 : 1 - 0.12 * merge.hidden)
            .opacity(Double(1 - merge.hidden))
        }
    }

    private func faceKey(_ u: CGFloat, board: CGSize) -> some View {
        DialSpot(center: CGPoint(x: L.faceToFace.x * u, y: L.faceToFace.y * u), board: board) {
            ModeKeyArt.faceSelected
                .frame(width: L.faceArt * u, height: L.faceArt * u)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityIdentifier("f2f.mode.facetoface")
                .accessibilityLabel("面对面")
                .accessibilityAddTraits(.isSelected)
                .accessibilityHint("当前模式")
        }
    }

    /// 录音键：随时开始、随时停，停了自动保存；和话筒各管各的（2026-12-25 Ralph 定）。键面见 `RecordKeyFace`（和单向转盘共用）。
    private func recordKey(_ u: CGFloat, board: CGSize) -> some View {
        DialSpot(center: CGPoint(x: L.record.x * u, y: L.record.y * u), board: board) {
            Button(action: onRecord) {
                RecordKeyFace(isLit: isBreathing,
                              frozenAt: breathFrozenAt,
                              unit: u)
                    .frame(width: L.keyDiameter * u, height: L.keyDiameter * u)
                    .contentShape(Circle())
            }
            .buttonStyle(LTPressStyle())
            .accessibilityIdentifier("f2f.record")
            .accessibilityLabel(isRecording ? "停止录音" : "开始录音")
        }
    }

    /// 我方话筒，一直在存档键原来的位置：没开始对话时按住它就开始，并直接说这一句（2026-12-25 Ralph 定）。
    /// 存档从侧边菜单进。
    private func nearMic(_ u: CGFloat, board: CGSize) -> some View {
        let diameter = L.keyDiameter * u
        return DialSpot(center: CGPoint(x: L.archive.x * u, y: L.archive.y * u), board: board) {
            ZStack {
                Circle().fill(LT.Color.pressed)
                FigmaIcon.mic(color: LT.Color.icon)
                    .frame(width: 19.207 * u, height: 19.207 * u)
                TalkEdge(isTalking: isTalking, isEnding: isEnding, unit: u)
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
            .modifier(TalkKey(side: .near, isTalking: isTalking, isHeld: isHeld, isLocked: lock.isLocked(.near),
                              isBlocked: isBlocked, isOff: isMicOff, touch: onTalk))
            .modifier(DimmedMic(isActive: isBlocked || isMicOff))
            .modifier(HeldScale(isHeld: isHeld && !lock.isLocked))
        }
    }

    private func expand(_ side: DialSide) {
        guard languagesEnabled else { return }
        modeTicks += 1
        withAnimation(LT.Motion.panel(reduceMotion)) { editing = side }
    }
}

/// 底栏里能点开转盘的地方：整条，挖掉录音键、单向播报键、话筒和出来了的锁。
/// 只靠排在它们下面不够：话筒用不了时轻点一下，这里也会收到，提示原因的同时面板弹了出来。
private struct PanelTapShape: Shape {
    let unit: CGFloat
    var hasLock = false

    func path(in rect: CGRect) -> Path {
        typealias L = FaceToFaceLayout
        var path = Path(rect)
        var holes = [(L.record, L.keyDiameter), (L.broadcast, L.broadcastArt), (L.archive, L.keyDiameter)]
        if hasLock { holes.append((L.faceToFace, L.keyDiameter)) }
        for (center, size) in holes {
            path.addEllipse(in: CGRect(x: (center.x - size / 2) * unit, y: (center.y - L.barTop - size / 2) * unit,
                                       width: size * unit, height: size * unit))
        }
        return path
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

/// 按住说话键时整枚（连键底）缩到 0.96，和其他按键一样。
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

/// 面对面底栏里的两个模式键，路径取自 `466:32400` 的导出图，原样画。
private enum ModeKeyArt {
    /// 单向播报键（未选中）：59.0977 见方，底圆 r 29.5。
    /// 这枚图标的导出路径比画面上的字形大约 1.31 倍（转盘的单向键也是这样）。
    /// 沿用转盘已验收的画法：字形 18.0×16.3，缩 0.76，中心落在键心下 0.45。
    static var broadcast: some View {
        Canvas { context, size in
            let s = size.width / 59.0977
            let c: CGFloat = 29.5
            let r = 29.5 * s
            let circle = Path(ellipseIn: CGRect(x: c * s - r, y: c * s - r, width: r * 2, height: r * 2))
            context.fill(circle, with: .color(LT.Color.pressed))
            let k: CGFloat = 0.76
            let a = k * s
            let tx = (c - k * 34.87) * s
            let ty = (c - k * 35.40) * s + 0.45 * s
            let transform = CGAffineTransform(scaleX: a, y: a).translatedBy(x: tx / a, y: ty / a)
            let style = StrokeStyle(lineWidth: 1.47744 * a, lineCap: .round, lineJoin: .round)
            for d in FigmaIcon.BroadcastButton.icon {
                context.stroke(SVGPath.parse(d).applying(transform), with: .color(LT.Color.icon), style: style)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// 面对面键（选中）：63.4323 见方，底圆 r 29.8694，环宽 3.69361。
    /// 环的颜色按 Figma 原稿用白色 `#F9F9F7`（DECISIONS.md 2026-11-27，Ralph 决定）。
    /// 只限面对面底栏；单向转盘的选中模式环仍是 `#C3C2B7`，不在这个文件里。
    static var faceSelected: some View {
        KeyArt(viewBox: 63.4323, center: 31.7162, radius: 29.8694, ring: 3.69361, ringColor: LT.Color.text, icon: [
            "M37.0179 39.4187C37.0179 37.7207 36.3433 36.0923 35.1427 34.8916C33.942 33.691 32.3136 33.0164 30.6156 33.0164C28.9176 33.0164 27.2892 33.691 26.0885 34.8916C24.8879 36.0923 24.2133 37.7207 24.2133 39.4187",
            "M34.617 29.015C34.617 31.225 32.8255 33.0164 30.6156 33.0164C28.4057 33.0164 26.6142 31.225 26.6142 29.015C26.6142 26.8051 28.4057 25.0136 30.6156 25.0136C32.8255 25.0136 34.617 26.8051 34.617 29.015Z",
            "M40.219 38.6184C40.219 35.9215 38.6184 33.4166 37.0179 32.2162C37.544 31.8214 37.9647 31.3031 38.2427 30.707C38.5208 30.111 38.6476 29.4556 38.612 28.7988C38.5764 28.142 38.3795 27.5042 38.0386 26.9417C37.6977 26.3792 37.2234 25.9094 36.6577 25.5738",
        ])
    }
}

private struct KeyArt: View {
    var viewBox: CGFloat
    var center: CGFloat
    var radius: CGFloat
    var ring: CGFloat?
    /// 选中环颜色。面对面键用 `#F9F9F7`；默认跟图标同色 `#C3C2B7`。
    var ringColor: SwiftUI.Color = LT.Color.icon
    var icon: [String]

    var body: some View {
        Canvas { context, size in
            let s = size.width / viewBox
            let c = center * s
            let r = radius * s
            let circle = Path(ellipseIn: CGRect(x: c - r, y: c - r, width: r * 2, height: r * 2))
            context.fill(circle, with: .color(LT.Color.pressed))
            if let ring {
                context.stroke(circle, with: .color(ringColor), lineWidth: ring * s)
            }
            let transform = CGAffineTransform(scaleX: s, y: s)
            let style = StrokeStyle(lineWidth: 1.47744 * s, lineCap: .round, lineJoin: .round)
            for d in icon {
                context.stroke(SVGPath.parse(d).applying(transform), with: .color(LT.Color.icon), style: style)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

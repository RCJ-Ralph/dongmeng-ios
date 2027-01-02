import SwiftUI
import UIKit
import Observation
import UIKit.UIGestureRecognizerSubclass
import LiveTransCore

/// 胶囊停留多久。截图和界面测试用 `-LTNoticeIdle 60` 放长。
enum NoticeTiming {
    private static let override: Double? = {
        #if DEBUG || PREVIEW_BYPASS
        let value = UserDefaults.standard.double(forKey: "LTNoticeIdle")
        if value > 0 { return value }
        if let screen = LaunchScreen.name, screen.hasPrefix("main-notice") || screen.hasPrefix("f2f-lines") || screen.hasPrefix("solo-") {
            return screen.hasSuffix("-circle") ? 0.5 : 600
        }
        #endif
        return nil
    }()

    /// 展开以后多久没人碰就收成圆：带按钮的 4 秒，不用点的 1.4 秒（2026-12-27 Ralph 定）。nil 是不自己收。
    static func idle(_ notice: CapsuleNotice, isFocused: Bool) -> Double? {
        notice.dwell(isFocused: isFocused).map { seconds in
            // 耳机那团选完以后那两小段，截图时照走。
            notice.headphones != nil && seconds < 3 ? seconds : override ?? seconds
        }
    }
    /// 「录音已保存到本机」多久后消失。
    static var saved: Double { override ?? CapsuleNotice.glance }
}

/// 转盘展开多少（`progress`）、语言名那一圈长出来多少（`ring`），一帧一帧传给里面，好让胶囊、菜单键和转盘一起弯。
struct Bending<Content: View>: View, Animatable {
    var progress: CGFloat
    var ring: CGFloat
    @ViewBuilder let content: (CGFloat, CGFloat) -> Content

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, ring) }
        set { (progress, ring) = (newValue.first, newValue.second) }
    }

    var body: some View { content(progress, ring) }
}

/// 跟着底部面板一起弯的东西。过渡直接绑在「面板开没开」上，不靠外面的 `withAnimation` 一层层传下来：
/// 主屏同一刻还有别的状态在变，传到这里时动画已经丢了，面板会一下跳到位（2026-12-28 Ralph 真机发现）。
struct PanelBending<Content: View>: View {
    var isOpen: Bool
    var ring: CGFloat
    /// 上面有胶囊时，等它们先让开这么久。
    var headStart: Double = 0
    @ViewBuilder let content: (CGFloat, CGFloat) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Bending(progress: MotionStill.bend(isOpen), ring: ring, content: content)
            .animation(LT.Motion.panel(reduceMotion).delay(isOpen && !reduceMotion ? headStart : 0), value: isOpen)
    }
}

/// 胶囊这一刻画成什么样，动作由 `NoticeMotion` 一帧一帧走过去。
/// 菜单键和胶囊共用一份：连着的时候是同一团，菜单键的底也由这一团来画。
@Observable final class NoticeStage {
    /// 每帧都变，只让真正要重画的小块去读（`NoticeMoving`）。
    private(set) var motion = NoticeMotion()
    /// 正画着的那一种，换的时候才变。提醒圆正合回一整条时已经是那条提醒，见 `NoticeMotion.facing`。
    private(set) var notice: CapsuleNotice?
    /// 右端那一团画的是哪一种，和排在耳机小圆左边、收成圆的那条提醒。
    private(set) var main: CapsuleNotice?
    private(set) var side: CapsuleNotice?
    /// 正画着的那一种收成了圆。
    private(set) var isCircle = false
    /// 还和菜单键连着。
    private(set) var isJoined = false
    /// 专注时商标键已经变成了胶囊，这时点的是胶囊。
    private(set) var isCovering = false
    /// 单向右上角那一行走到哪了；这时 `motion` 是空的。
    private(set) var solo = SoloNoticeMotion()
    /// 单向正画着的提醒和耳机，换的时候才变。
    private(set) var soloNotice: CapsuleNotice?
    private(set) var soloEar: CapsuleNotice?
    @ObservationIgnored private var goal = NoticeMotion.Goal()
    @ObservationIgnored private var style = NoticeMotion.Style.split
    /// 单向要去哪；nil 是在面对面。
    @ObservationIgnored private var soloGoal: SoloNoticeMotion.Goal?
    @ObservationIgnored private var isCalm = false
    @ObservationIgnored private var ticker: FrameTicker?
    @ObservationIgnored private var firstShown: CFTimeInterval?

    private enum Moment: String, CaseIterable { case split, melt, fold }

    /// 截图用：停在分裂的第几帧（`main-notice-split-16`），或者收回的第几帧（`main-notice-melt-16`）；
    /// 接在对照画板的那几屏后面写成 `f2f-lines-7-timeout-split16`，`fold` 是收成圆。
    @ObservationIgnored private let still: (moment: Moment, frames: Int)? = {
        #if DEBUG || PREVIEW_BYPASS
        for (prefix, moment) in [("main-notice-split-", Moment.split), ("main-notice-melt-", .melt)] {
            if let name = LaunchScreen.name, name.hasPrefix(prefix), let frames = Int(name.dropFirst(prefix.count)) {
                return (moment, frames)
            }
        }
        if let part = LaunchScreen.name?.split(separator: "-").last, LaunchScreen.name?.contains("-lines-") == true {
            for moment in Moment.allCases where part.hasPrefix(moment.rawValue) {
                if let frames = Int(part.dropFirst(moment.rawValue.count)) { return (moment, frames) }
            }
        }
        #endif
        return nil
    }()

    func show(_ goal: NoticeMotion.Goal, style: NoticeMotion.Style) {
        let isFirst = firstShown == nil
        let wasSolo = soloGoal != nil
        guard isFirst || wasSolo || goal != self.goal || style != self.style else { return }
        let now = CACurrentMediaTime()
        firstShown = firstShown ?? now
        let changesPlace = wasSolo || style != self.style
        self.goal = goal
        self.style = style
        if wasSolo {
            soloGoal = nil
            applySolo(SoloNoticeMotion())
        }
        if let still {
            guard goal.notice != nil else { return }
            var motion = NoticeMotion(), next = goal
            switch still.moment {
            case .split: motion = NoticeMotion(settled: .init(isFocused: goal.isFocused), style: style)
            case .melt:
                motion = NoticeMotion(settled: goal, style: style)
                next = .init(isFocused: goal.isFocused)
            case .fold:
                motion = NoticeMotion(settled: goal, style: style)
                next.isOpen = false
            }
            for _ in 0..<still.frames { _ = motion.step(1.0 / 60, to: next, style: style) }
            apply(motion)
            return
        }
        // 一进来就有的、换到另一种模式的，直接在，不演出来的过程。
        if changesPlace || now - (firstShown ?? now) < 0.4 {
            apply(NoticeMotion(settled: goal, style: style))
        } else {
            apply(motion)
            start()
        }
    }

    private func apply(_ next: NoticeMotion) {
        if motion != next { motion = next }
        let facing = next.facing
        if notice != facing { notice = facing }
        if main != next.notice { main = next.notice }
        if side != next.side { side = next.side }
        if isJoined != next.isJoined { isJoined = next.isJoined }
        let covers = next.gone > 0.5
        if isCovering != covers { isCovering = covers }
        // 正给下一种让位的，保持当时的样子。
        if next.isComing, goal.notice?.text == facing?.text, isCircle == goal.isOpen { isCircle = !goal.isOpen }
    }

    /// 单向右上角那一行。
    func show(solo goal: SoloNoticeMotion.Goal, isCalm: Bool) {
        guard goal != soloGoal || isCalm != self.isCalm else { return }
        let now = CACurrentMediaTime(), isNew = soloGoal == nil
        firstShown = firstShown ?? now
        if isNew {
            // 面对面那一份先清掉，切回去时按那时候的来。
            self.goal = .init()
            style = .split
            apply(NoticeMotion())
        }
        soloGoal = goal
        self.isCalm = isCalm
        if let still {
            guard goal.notice != nil else { return }
            var motion = SoloNoticeMotion(settled: goal, isCalm: isCalm), next = goal
            switch still.moment {
            case .split: motion = SoloNoticeMotion()
            case .melt: next = .init()
            case .fold: next.isOpen = false
            }
            for _ in 0..<still.frames { _ = motion.step(1.0 / 60, to: next, isCalm: isCalm) }
            applySolo(motion)
            return
        }
        // 一进来就有的、刚换到单向的，直接在，不演出来的过程。
        if isNew || now - (firstShown ?? now) < 0.4 {
            applySolo(SoloNoticeMotion(settled: goal, isCalm: isCalm))
        } else {
            start()
        }
    }

    private func applySolo(_ next: SoloNoticeMotion) {
        if solo != next { solo = next }
        if soloNotice != next.notice { soloNotice = next.notice }
        if soloEar != next.ear { soloEar = next.ear }
        let facing = next.notice ?? next.ear
        if notice != facing { notice = facing }
        guard let soloGoal, soloGoal.notice != nil || soloGoal.ear != nil else { return }
        let isRound = soloGoal.notice != nil ? !soloGoal.isOpen : !soloGoal.isEarOpen
        if isCircle != isRound { isCircle = isRound }
    }

    /// 手指推着耳机那枚白键，1:1 跟手。
    func grab(_ knob: CGFloat, speed: CGFloat) {
        var next = motion
        next.grab(knob, speed: speed)
        apply(next)
        start()
    }

    /// 松手接着走；没按着时轻推一下，让人看出能滑。
    func letGo(speed: CGFloat) {
        var next = motion
        next.release(speed: speed)
        apply(next)
        start()
    }

    /// 只在有东西要动的时候跟着屏幕刷新，停稳就歇。
    private func start() {
        guard ticker == nil else { return }
        ticker = FrameTicker { [weak self] dt in
            guard let self else { return false }
            let moves: Bool
            if let soloGoal {
                var next = solo
                moves = next.step(dt, to: soloGoal, isCalm: isCalm)
                applySolo(next)
            } else {
                var next = motion
                moves = next.step(dt, to: goal, style: style)
                apply(next)
            }
            if !moves { ticker = nil }
            return moves
        }
    }
}

/// 胶囊每动一帧，只重画里面这一小块。
struct NoticeMoving<Content: View>: View {
    let stage: NoticeStage
    @ViewBuilder let content: (NoticeMotion) -> Content

    var body: some View { content(stage.motion) }
}

/// 单向那一行每动一帧，只重画里面这一小块。
struct SoloNoticeMoving<Content: View>: View {
    let stage: NoticeStage
    @ViewBuilder let content: (SoloNoticeMotion) -> Content

    var body: some View { content(stage.solo) }
}

/// 菜单键、商标键的玻璃底。给了 `stage` 的（面对面的商标键）和胶囊连着的时候由那一团来画，它自己先收起来；
/// 单向的菜单键不给：那边胶囊在右上角原地出来，和它不相干。
struct MenuKeyFace: View {
    var stage: NoticeStage?

    var body: some View {
        ZStack {
            // 阴影画在底色那层：画在玻璃上会透上来把键压暗，外面那圈又被底色盖住。
            Capsule(style: .circular).fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
            Capsule(style: .circular).fill(LT.Color.glassTint)
            // 466:31136 的玻璃边：大约 0.7pt。左上最亮，右下还有一圈淡的反光。
            // 色标挪到 `LT.glassEdgeStops`（数值没变），状态胶囊也用同一套。
            Capsule(style: .circular).strokeBorder(LT.glassEdge, lineWidth: 0.75)
        }
        .opacity(stage?.isJoined == true ? 0 : 1)
        .transaction { $0.animation = nil }
    }
}

/// 现在有哪几种状态，一变就重新排；弹出来的那一种读给旁白听。
struct NoticeFeed: ViewModifier {
    let active: [CapsuleNotice]
    /// 数字一变就把「没权限」重新展开：按了用不了的话筒，要让人看到原因。
    let reminder: Int
    @Binding var queue: NoticeQueue
    /// 胶囊正等着（小键开着、正在进出专注），和小键是不是开着。
    let isHeld: Bool
    let isOpen: Bool
    /// 正在收音：手机不自己震。
    let isListening: Bool
    /// 一打开 App 就有的不震。
    @State private var opened = Date()
    /// 刚按了用不了的话筒，那一下已经震过，胶囊接着冒出来时不再震。
    @State private var remindedAt = Date.distantPast
    @State private var bell = NoticeBell()

    /// 换了一个、被盖住、露出来，都要重新看要不要震。
    private struct Showing: Equatable {
        let front: NoticeQueue.Front?
        let isHidden: Bool
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: active, initial: true) { _, active in queue.update(active) }
            .onChange(of: reminder) { _, _ in
                remindedAt = Date()
                // 同一下触摸也算「点了别处」，等它处理完再展开，不然刚展开又被收回去。
                DispatchQueue.main.async { queue.remindMicrophone() }
            }
            .onChange(of: Showing(front: queue.front, isHidden: isHeld), initial: true) { _, showing in
                guard bell.rings(showing.front, isHidden: showing.isHidden, isListening: isListening), Date().timeIntervalSince(opened) > 1,
                      Date().timeIntervalSince(remindedAt) > 0.5 else { return }
                Hand.play(.no)
            }
            // 按了用不了的话筒，也震一下。
            .feel(.no, trigger: reminder)
            .modifier(NoticeSpeaker(notice: queue.front.flatMap { $0.isCircle ? nil : $0.notice }, reminder: reminder,
                                    isHeld: isHeld, isOpen: isOpen))
    }
}

/// 状态胶囊：左边图标、中间文字、右边白色按键；要点的提示都用这一种（画板「我方状态胶囊 · 状态规范」，2026-12-25 Ralph 定稿）。
///
/// 高 44，和菜单键一样；白键高 36，上、下、右各留 4。整枚沿着 `row` 画：线直它就直，线弯它就弯（2026-12-26 Ralph 定）。
///
/// 出来时从菜单键里分裂出来，还连着就开始拉长，收回时倒过来融回去（2026-12-26 Ralph 定）；4 秒没人碰、或者点了别处，就收成圆，
/// 点圆再展开。手指按着不计时。全是弹簧，半路改主意也从当下的样子接着走。用旁白时不自己收。同时有几种时先说哪个见 `NoticeQueue`。
///
/// 这是面对面的；单向右上角那一行是 `SoloNoticeCapsule`。
struct NoticeCapsule: View {
    /// nil 就是现在没有要说的。
    var front: NoticeQueue.Front?
    let stage: NoticeStage
    /// 面对面专注时商标键装着录音时间，收成的圆排在它右边。
    let clocks: ClockStage
    let row: NoticeRow
    let size: CGSize
    /// 最多多长。
    let maxLength: CGFloat
    /// 排在耳机小圆左边、收成圆的那条提醒。
    var side: CapsuleNotice?
    /// 说明弹窗开着：点弹窗里的键不算点了别处，也不计时。
    var isExplaining = false
    /// 出来、收回快多少：侧边菜单打开时要赶紧收。
    var haste: Double = 1
    /// 第一次问耳机怎么戴：白键自己轻轻动一下。
    var nudges = false
    /// true 是停够了，false 是点了别处、或者点了那句提示。
    var onFold: (Bool) -> Void
    var onOpen: () -> Void
    /// 按了白键。传的是眼睛看到的那一种，它可能正往回收、下一种已经在排着了。
    var onAction: (CapsuleNotice) -> Void
    /// 点文字看原因和错误代码。
    var onDetails: (CapsuleNotice) -> Void
    /// 点了左边收成圆的那条提醒。
    var onSide: () -> Void = {}
    /// 选了耳机怎么戴。
    var onUse: (HeadphoneUse) -> Void = { _ in }
    /// 手指按在胶囊上、离开了。
    var onHold: (Bool) -> Void = { _ in }

    @State private var isPressed = false
    /// 上一次手指什么时候按下、抬起，这一种什么时候冒出来的：防误触用。
    @State private var touch = NoticeTouchBox()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var fontScale: CGFloat = 1

    private struct IdleKey: Equatable {
        var turn: Int?
        var isCircle: Bool?
        var isPressed: Bool
        var isExplaining: Bool
    }

    private struct NudgeKey: Equatable {
        var turn: Int?
        var isOn: Bool
    }

    private func layout(_ notice: CapsuleNotice) -> NoticeFace {
        NoticeFace(notice, scale: fontScale, maxLength: maxLength)
    }

    private var goal: NoticeMotion.Goal {
        guard let front else { return .init(isHeld: isPressed, isFocused: row.isFocused, haste: haste) }
        return .init(notice: front.notice, isOpen: !front.isCircle, isHeld: isPressed, length: layout(front.notice).length,
                     isFocused: row.isFocused, haste: haste, side: side)
    }

    /// 停稳以后胶囊沿线从哪到哪。
    private func range(_ notice: CapsuleNotice) -> ClosedRange<CGFloat> {
        row.capsule(length: layout(notice).length, isCircle: stage.isCircle, pill: clocks.pill)
    }

    /// 停稳以后左边那个提醒圆。
    private var sideRange: ClosedRange<CGFloat>? {
        guard side != nil, stage.side != nil, stage.isCircle else { return nil }
        let end = row.end - NoticeRow.height - NoticeRow.gap
        return end - NoticeRow.height ... end
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let shown = stage.notice {
                let face = layout(shown), main = stage.main.map { layout($0) } ?? face, side = stage.side.map { layout($0) }
                NoticeMoving(stage: stage) { motion in
                    NoticeArt(motion: motion, face: main, side: side, row: row, size: size, pill: clocks.clock.pill(focus: row.focus))
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                controls(face)
                    .allowsHitTesting(front != nil)
            }
            #if DEBUG
            if NoticeLog.isOn {
                Color.clear.frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel("看触摸")
                    .accessibilityValue(touch.log.text)
                    .accessibilityIdentifier("debug.notice")
            }
            #endif
            TouchWatch(onDown: touchDown, onMove: touchMoved, onUp: { isPressed = false }, onTime: { time, isDown in
                touch.log.note(isDown ? "按" : "松", at: time)
                if isDown { touch.state.press(at: time) } else { touch.state.release(at: time, seen: ProcessInfo.processInfo.systemUptime) }
            }, onTrack: track)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onChange(of: goal, initial: true) { _, goal in
            stage.show(goal, style: reduceMotion ? .calm : .split)
        }
        .onChange(of: isPressed) { _, isPressed in onHold(isPressed) }
        .onChange(of: front?.turn) { _, turn in
            // 自己冒出来的才算；点圆展开的，接着就能按。
            if turn != nil, !touch.opens { touch.state.appear(at: ProcessInfo.processInfo.systemUptime) }
            touch.opens = false
        }
        .task(id: IdleKey(turn: front?.turn, isCircle: front?.isCircle, isPressed: isPressed, isExplaining: isExplaining)) {
            guard let front, let idle = NoticeTiming.idle(front.notice, isFocused: row.isFocused), !front.isCircle, !isPressed,
                  !isExplaining, !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(idle))
            guard !Task.isCancelled else { return }
            onFold(true)
        }
        .task(id: NudgeKey(turn: front?.turn, isOn: nudges && !isPressed)) {
            guard nudges, !isPressed, !reduceMotion, !UIAccessibility.isVoiceOverRunning, front?.notice.headphones?.knob == 1,
                  (try? await Task.sleep(for: .seconds(HeadphoneCapsule.nudgeDelay))) != nil, !Task.isCancelled else { return }
            stage.letGo(speed: HeadphoneCapsule.nudgeSpeed)
        }
    }

    // MARK: - 点按

    /// 看不见的点按区域，形状和停稳以后的样子一样；旁白也认这几块。
    private func controls(_ face: NoticeFace) -> some View {
        let notice = face.notice
        let range = range(notice), start = range.lowerBound, end = range.upperBound
        let whole = row.band(from: start, to: end, thickness: NoticeRow.height)
        let aside = sideRange.map { row.band(from: $0.lowerBound, to: $0.upperBound, thickness: NoticeRow.height) }
        let box = aside.map { whole.boundingBoxOfPath.union($0.boundingBoxOfPath) } ?? whole.boundingBoxOfPath
        return ZStack(alignment: .topLeading) {
            if let aside, let side {
                area(aside, in: box) { shape in
                    Button {
                        touch.tap {
                            touch.opens = true
                            onSide()
                        }
                    } label: { Color.clear.contentShape(shape) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(side.text)
                        .accessibilityHint("展开")
                        .accessibilityIdentifier("capsule.notice.circle")
                }
            }
            if stage.isCircle {
                area(whole, in: box) { shape in
                    Button {
                        touch.tap {
                            guard front?.notice.text == notice.text, front?.isCircle == true else { return }
                            Hand.press()
                            touch.opens = true
                            onOpen()
                        }
                    } label: { Color.clear.contentShape(shape) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(notice.text)
                        .accessibilityValue(notice.headphones.map(\.spokenAsCircle) ?? "")
                        .accessibilityHint("展开")
                        .accessibilityIdentifier(notice.headphones == nil ? "capsule.notice.circle" : "capsule.ear.circle")
                }
            } else if let ear = notice.headphones {
                ears(face, ear, from: start, to: end, in: box)
            } else {
                let textEnd = face.keyLength > 0 ? end - NoticeFace.keyInset - face.keyLength : end
                area(row.band(from: start, to: textEnd, thickness: NoticeRow.height), in: box) { shape in
                    if notice.explanation != nil {
                        Button { touch.tap { onDetails(notice) } } label: { Color.clear.contentShape(shape) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(notice.text)
                            .accessibilityHint("查看详情")
                            .accessibilityIdentifier("capsule.notice.text")
                    } else {
                        Color.clear
                            .contentShape(shape)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(notice.text)
                            .accessibilityAddTraits(.isStaticText)
                            .accessibilityIdentifier("capsule.notice.text")
                    }
                }
                if let title = notice.actionTitle {
                    // 白键四周 4 的边也算按键。
                    area(row.band(from: textEnd, to: end, thickness: NoticeRow.height), in: box) { shape in
                        Button { touch.tap { onAction(notice) } } label: { Color.clear.contentShape(shape) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(title)
                            .accessibilityIdentifier("capsule.notice.action")
                    }
                }
            }
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capsule.notice")
        .offset(x: box.minX, y: box.minY)
    }

    /// 耳机那团：左右两格选怎么戴；一句提示的，点了就收。
    @ViewBuilder private func ears(_ face: NoticeFace, _ ear: HeadphoneFace, from start: CGFloat, to end: CGFloat, in box: CGRect) -> some View {
        if ear.canChoose {
            let isWide = ear.layout == .full || ear.use == .oneEach
            let option: CGFloat = isWide ? face.option : NoticeFace.smallOption
            let middle: CGFloat = start + NoticeFace.keyInset + option
            half(.oneEach, ear, from: start, to: middle, in: box)
            half(.onlyMe, ear, from: middle, to: end, in: box)
        } else {
            area(row.band(from: start, to: end, thickness: NoticeRow.height), in: box) { shape in
                Button { touch.tap { onFold(false) } } label: { Color.clear.contentShape(shape) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ear.spoken)
                    .accessibilityHint("收起")
                    .accessibilityIdentifier("capsule.ear.tip")
            }
        }
    }

    /// 其中一格。
    private func half(_ use: HeadphoneUse, _ ear: HeadphoneFace, from start: CGFloat, to end: CGFloat, in box: CGRect) -> some View {
        area(row.band(from: start, to: end, thickness: NoticeRow.height), in: box) { shape in
            Button {
                touch.tap {
                    touch.opens = true
                    onUse(use)
                }
            } label: { Color.clear.contentShape(shape) }
                .buttonStyle(.plain)
                .accessibilityLabel(use.title)
                .accessibilityHint(use.detail(isSwapped: ear.isSwapped))
                .accessibilityAddTraits(ear.use == use ? .isSelected : [])
                .accessibilityIdentifier("capsule.ear.\(use.rawValue)")
        }
    }

    private func area(_ path: CGPath, in box: CGRect, @ViewBuilder content: (Path) -> some View) -> some View {
        let frame = path.boundingBoxOfPath
        return content(Path(path).offsetBy(dx: -frame.minX, dy: -frame.minY))
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX - box.minX, y: frame.minY - box.minY)
    }

    /// 手指落在屏幕上任何地方都会来一下；不影响别的按键和滚动。
    private func touchDown(_ point: CGPoint) {
        #if DEBUG
        // 测试用：按下以后 App 卡这么久。
        let stall = UserDefaults.standard.double(forKey: "LTNoticeStall")
        if stall > 0 { Thread.sleep(forTimeInterval: stall) }
        #endif
        guard let front, let shown = stage.notice, !isExplaining else { return }
        let range = range(shown)
        if row.band(from: range.lowerBound, to: range.upperBound, thickness: NoticeRow.height).contains(point) {
            isPressed = true
            if front.isCircle { Hand.press() }
        } else if let side = sideRange, row.band(from: side.lowerBound, to: side.upperBound, thickness: NoticeRow.height).contains(point) {
            isPressed = true
            Hand.press()
        } else if front.notice.collapses || row.isFocused, front.notice.tone != .success, !front.isCircle, !UIAccessibility.isVoiceOverRunning {
            onFold(false)
        }
    }

    /// 按在耳机那团哪里都能推白键：1:1 跟手，快速一拨也算；收成小圆时往左滑，直接拉开接着滑（2026-12-30 Ralph 定）。
    private func track(_ finger: TouchWatcher.Finger) {
        switch finger.phase {
        case .began:
            // 前一根还按着时，后来的不管。
            guard touch.slide == nil || !isPressed else { return }
            touch.finger = nil
            touch.slide = nil
            guard let front, let ear = front.notice.headphones, stage.notice?.headphones != nil, !isExplaining,
                  front.isCircle ? ear.layout == .full || ear.layout == .short : ear.canChoose else { return }
            let range = range(front.notice)
            guard row.band(from: range.lowerBound, to: range.upperBound, thickness: NoticeRow.height).contains(finger.place) else { return }
            touch.finger = finger.id
            touch.slide = HeadphoneSlide(at: finger.place.x, time: finger.time, isCircle: front.isCircle)
        case .moved, .ended, .cancelled:
            guard finger.id == touch.finger, var slide = touch.slide else { return }
            defer {
                touch.slide = slide
                // 滑过的这一下不再算点，等下一次按下才清掉。
                if finger.phase != .moved { touch.finger = nil }
            }
            guard let front, let ear = front.notice.headphones else { return }
            // 说到一半被别的换掉了：这一下作废。
            guard front.isCircle || ear.canChoose else { return stage.letGo(speed: 0) }
            // 手机忙的时候，整个滑动可能只在松手里才有：也算滑过，不当成点。
            if slide.starts(at: finger.place.x), finger.phase != .cancelled {
                slide.begin(at: finger.place.x, time: finger.time, knob: stage.motion.knob)
                if front.isCircle {
                    touch.opens = true
                    onOpen()
                }
            }
            guard slide.isSliding else { return }
            let run = ear.layout == .full ? layout(front.notice).option : NoticeFace.smallOption
            let (knob, speed) = slide.move(to: finger.place.x, time: finger.time, run: run)
            guard finger.phase != .moved else { return stage.grab(knob, speed: speed) }
            let (use, last) = slide.end(time: finger.time, isCancelled: finger.phase == .cancelled)
            stage.letGo(speed: last)
            onUse(use)
        default: break
        }
    }

    /// 手指滑出去就松开，和系统按键一样：看得出这一下不算数了。
    private func touchMoved(_ point: CGPoint) {
        guard isPressed, touch.slide?.isSliding != true, let shown = stage.notice else { return }
        if let side = sideRange, row.band(from: side.lowerBound, to: side.upperBound, thickness: NoticeRow.height).contains(point) { return }
        let range = range(shown), slack: CGFloat = 24
        if !row.band(from: range.lowerBound - slack, to: range.upperBound + slack, thickness: NoticeRow.height + slack * 2).contains(point) {
            isPressed = false
        }
    }
}

/// 这一下算不算点见核心包的 `NoticeTouch`。只给动作用，不影响画面，所以不用观察。
@MainActor final class NoticeTouchBox {
    var state = NoticeTouch()
    /// 刚点了圆，接下来那次展开是自己要的。
    var opens = false
    /// 正推着耳机那枚白键的那根手指。
    var finger: ObjectIdentifier?
    var slide: HeadphoneSlide?
    let log = NoticeLog()

    /// 算点才做。系统先叫到按键、松手的时刻还没记下时，等这一轮触摸都处理完再看。
    func tap(_ action: @escaping @MainActor () -> Void) {
        guard !UIAccessibility.isVoiceOverRunning else { return action() }
        guard slide?.isSliding != true else { return }
        log.note(state.isDown ? "键" : "键(已松)")
        guard state.isDown else {
            if state.isTap(now: ProcessInfo.processInfo.systemUptime) { action() } else { log.note("不算") }
            return
        }
        DispatchQueue.main.async { [self] in
            if state.isTap(now: ProcessInfo.processInfo.systemUptime) { action() } else { log.note("不算") }
        }
    }
}

/// 测试用：`-LTNoticeLog YES` 记下手指什么时候按下、离开，系统什么时候叫到按键。括号里是手指自己的时刻。正式包里什么都不做。
@MainActor @Observable final class NoticeLog {
    static let isOn = UserDefaults.standard.bool(forKey: "LTNoticeLog")
    private(set) var text = ""

    func note(_ what: String, at time: TimeInterval? = nil) {
        #if DEBUG
        guard Self.isOn else { return }
        text += "\(what)\(Int(ProcessInfo.processInfo.systemUptime * 1000))" + (time.map { "(\(Int($0 * 1000)))" } ?? "") + " "
        #endif
    }
}

extension CapsuleNotice {
    var isUsage: Bool {
        if case .usage = icon { return true }
        return false
    }
}

// MARK: - 尺寸

/// 一种提示排好以后的样子：每个字多宽、在哪。字一个一个放，才能沿着弧走。
struct NoticeFace {
    struct Glyph: Identifiable {
        let id: Int
        let text: String
        /// 字的正中，从这一行字的左端量。
        let middle: CGFloat
    }

    struct Line {
        var glyphs: [Glyph] = []
        var width: CGFloat = 0
        var fontSize: CGFloat = 0
        /// 行框的中心比基线高多少。
        var rise: CGFloat = 0

        init() {}

        init(_ text: String, weight: LTFont.HanWeight, fontSize: CGFloat) {
            self.fontSize = fontSize
            let font = UIFont(name: weight.name, size: fontSize) ?? .systemFont(ofSize: fontSize)
            rise = (font.ascender + font.descender) / 2
            for (index, character) in text.enumerated() {
                let string = String(character)
                let advance = (string as NSString).size(withAttributes: [.font: font]).width
                glyphs.append(Glyph(id: index, text: string, middle: width + advance / 2))
                width += advance
            }
        }
    }

    /// 图标：左边距、展开时多大、收成圆时多大、到字的间距。
    struct Icon {
        let inset, open, shut, gap: CGFloat
    }

    static let keyInset: CGFloat = 4
    static let keyPadding: CGFloat = 15
    static let keyGap: CGFloat = 12
    static let trailing: CGFloat = 16
    /// 基线比中线低多少（画板 15 号字 5.4、14 号字 5.1），标题和白键的字正好在同一条中线上。
    static let textDrop: CGFloat = 5.4 / 15
    static let keyDrop: CGFloat = 5.1 / 14

    let notice: CapsuleNotice
    let icon: Icon
    let text: Line
    let key: Line
    /// 白键多长，没有就是 0。
    let keyLength: CGFloat
    let length: CGFloat
    /// 耳机那团：「一人一只」「只有我戴」灰的、盖在白键上黑的，选中那一格多宽。
    let options: [Line]
    let chosen: [Line]
    let option: CGFloat

    /// 只留图标的那一格，也是这时白键来回走多远。
    static let smallOption: CGFloat = 44
    /// 一格里图标、字从哪里开始。
    static let optionIcon: CGFloat = 12, optionText: CGFloat = 38

    init(_ notice: CapsuleNotice, scale: CGFloat, maxLength: CGFloat) {
        self.notice = notice
        icon = switch notice.icon {
        case .usage: Icon(inset: 4, open: 36, shut: 44, gap: 10)
        case .spinner: Icon(inset: 12, open: 22, shut: 26, gap: 8)
        default: Icon(inset: 12, open: 20, shut: 20, gap: 8)
        }
        // 胶囊高度固定，系统字号再大也只放大到 1.2 倍。
        let scale = min(1.2, max(0.85, scale))
        if let ear = notice.headphones {
            func made(_ size: CGFloat) -> (length: CGFloat, option: CGFloat, tip: Line) {
                let option = Line(HeadphoneUse.onlyMe.title, weight: .bold, fontSize: size).width + Self.optionText + 14
                let tip = Line(ear.tip, weight: .medium, fontSize: size)
                let inset = Self.keyInset
                let length = if ear.isTip {
                    inset + Self.optionText + tip.width + (ear.layout == .solo ? 14 : 10)
                } else {
                    switch ear.layout {
                    case .full: inset * 2 + option * 2
                    case .short: inset * 2 + option + Self.smallOption
                    case .single, .solo: inset * 2 + option
                    }
                }
                return (length, option, tip)
            }
            // 窄屏、专注时放不下就把字收小一点。
            var size = 14 * scale, sized = made(size)
            while sized.length > maxLength, size > 10 {
                size -= 0.5
                sized = made(size)
            }
            let titles = [HeadphoneUse.oneEach.title, HeadphoneUse.onlyMe.title]
            options = titles.map { Line($0, weight: .medium, fontSize: size) }
            chosen = titles.map { Line($0, weight: .bold, fontSize: size) }
            option = sized.option
            text = sized.tip
            length = sized.length
            key = Line()
            keyLength = 0
            return
        }
        options = []
        chosen = []
        option = 0
        key = notice.actionTitle.map { Line($0, weight: .bold, fontSize: 14 * scale) } ?? Line()
        keyLength = notice.actionTitle == nil ? 0 : key.width + Self.keyPadding * 2
        let around = icon.inset + icon.open + icon.gap + (keyLength > 0 ? Self.keyGap + keyLength + Self.keyInset : Self.trailing)
        let room = max(0, maxLength - around)
        // 窄屏（375）放不下最长的几种、服务器原话很长：先缩到 0.8，再长就截断，全文在点开的弹窗里。
        var line = Line(notice.text, weight: .medium, fontSize: 15 * scale)
        if line.width > room {
            let fontSize = 15 * scale * max(0.8, room / line.width)
            line = Line(notice.text, weight: .medium, fontSize: fontSize)
            var kept = notice.text
            while line.width > room + 0.5, !kept.isEmpty {
                kept.removeLast()
                line = Line(kept + "…", weight: .medium, fontSize: fontSize)
            }
        }
        text = line
        length = around + line.width
    }
}

// MARK: - 画

/// 画胶囊要用的几样：一团玻璃、图标、字、白键。面对面和单向都用这一份。
struct NoticePaint {
    let row: NoticeRow
    let size: CGSize
    /// 换一种提示时，旧字淡掉、新字浮出来多少。
    var ink: CGFloat = 1
    /// 拉长得快时，字在边缘化开得宽一点。
    var softness: CGFloat = 0

    private func clamp(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
    private func ramp(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let t = clamp((x - a) / (b - a))
        return t * t * (3 - 2 * t)
    }
    /// 从一个数到另一个数。
    private func mix(_ shut: CGFloat, _ wide: CGFloat, _ x: CGFloat) -> CGFloat { shut + (wide - shut) * x }

    static let shineStops: [Gradient.Stop] = [
        .init(color: .white.opacity(0.42), location: 0),
        .init(color: .white.opacity(0.20), location: 0.28),
        .init(color: .white.opacity(0.10), location: 0.58),
        .init(color: .white.opacity(0.30), location: 1),
    ]

    func unit(_ x: CGFloat, _ y: CGFloat) -> UnitPoint {
        UnitPoint(x: x / size.width, y: y / size.height)
    }

    func path(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }

    func tint(_ blob: NoticePose.Blob, _ top: CGFloat, _ bottom: CGFloat) -> some View {
        path(blob.outline).fill(LinearGradient(colors: [LT.Color.text.opacity(top), LT.Color.text.opacity(bottom)],
                                               startPoint: unit(blob.fill.from.x, blob.fill.from.y),
                                               endPoint: unit(blob.fill.to.x, blob.fill.to.y)))
    }

    func shine(_ blob: NoticePose.Blob) -> some View {
        path(blob.rim).stroke(LinearGradient(stops: Self.shineStops, startPoint: unit(blob.shine.from.x, blob.shine.from.y),
                                             endPoint: unit(blob.shine.to.x, blob.shine.to.y)), lineWidth: 0.75)
    }

    func icon(_ face: NoticeFace, _ start: CGFloat, open: CGFloat, grown: CGFloat = 1) -> some View {
        let side = mix(face.icon.shut, face.icon.open, max(0, open))
        let inset = mix((NoticeRow.height - face.icon.shut) / 2, face.icon.inset, max(0, open))
        return Group {
            switch face.notice.icon {
            case .spinner: CapsuleSpinner(size: side)
            case .usage(let percent): UsageMeter(percent: percent, color: face.notice.tone.color, size: side)
            default: CapsuleIcon(icon: face.notice.icon, color: face.notice.tone.color).frame(width: side, height: side)
            }
        }
        .scaleEffect(0.6 + 0.4 * grown)
        .modifier(OnRow(spot: row.spot(start + inset + side / 2)))
    }

    /// 现在拉到全长的几成。
    func share(_ face: NoticeFace, _ start: CGFloat, _ end: CGFloat) -> CGFloat { (end - start) / max(1, face.length) }

    /// 字跟着长度浮现：到全长约七成开始，九成五全亮，不会被边缘切一半（2026-12-30 Ralph 定）。
    func line(_ face: NoticeFace, _ start: CGFloat, _ end: CGFloat) -> some View {
        let from = start + face.icon.inset + face.icon.open + face.icon.gap
        // 白键一直在右端，字到它左边 12 为止，拉长途中也不钻到键底下。
        let room = end - (face.keyLength > 0 ? NoticeFace.keyInset + face.keyLength + NoticeFace.keyGap : NoticeFace.trailing)
        let shade = ramp(share(face, start, end), 0.7, 0.95) * clamp(ink)
        let out = face.text.rise - NoticeFace.textDrop * face.text.fontSize
        return ForEach(face.text.glyphs) { glyph in
            let s = from + glyph.middle
            Text(glyph.text)
                .font(LTFont.hanFixed(face.text.fontSize, .medium))
                .foregroundStyle(LT.Color.text)
                .fixedSize()
                .modifier(OnRow(spot: row.spot(s, out: out)))
                // 还没拉到的地方，字从右边淡出来；拉得快时化开得宽一点，不是一个字一个字地冒。
                .opacity(shade * clamp((room - s + 4) / (8 + softness)))
        }
    }

    /// 白键接近全长才出现，收起时先淡掉。
    @ViewBuilder func key(_ face: NoticeFace, _ start: CGFloat, _ end: CGFloat) -> some View {
        if face.keyLength > 0 {
            let right = end - NoticeFace.keyInset
            let left = right - face.keyLength
            let out = face.key.rise - NoticeFace.keyDrop * face.key.fontSize
            ZStack(alignment: .topLeading) {
                Path(row.band(from: left, to: right, thickness: NoticeRow.height - NoticeFace.keyInset * 2))
                    .fill(LT.Color.primaryButton)
                ForEach(face.key.glyphs) { glyph in
                    Text(glyph.text)
                        .font(LTFont.hanFixed(face.key.fontSize, .bold))
                        .foregroundStyle(LT.Color.onLight)
                        .fixedSize()
                        .modifier(OnRow(spot: row.spot(left + NoticeFace.keyPadding + glyph.middle, out: out)))
                }
            }
            .opacity(ramp(share(face, start, end), 0.93, 0.995) * clamp(ink))
        }
    }

    func words(_ line: NoticeFace.Line, from: CGFloat, weight: LTFont.HanWeight, color: Color, drop: CGFloat) -> some View {
        let out = line.rise - NoticeFace.keyDrop * line.fontSize - drop
        return ForEach(line.glyphs) { glyph in
            Text(glyph.text)
                .font(LTFont.hanFixed(line.fontSize, weight))
                .foregroundStyle(color)
                .fixedSize()
                .modifier(OnRow(spot: row.spot(from + glyph.middle, out: out)))
        }
    }
}

/// 照着这一帧的动作画。弯多少在 `row` 里。
private struct NoticeArt: View {
    let motion: NoticeMotion
    let face: NoticeFace
    /// 排在耳机小圆左边的那条提醒；正从中间拉细时是一整条。
    let side: NoticeFace?
    let row: NoticeRow
    let size: CGSize
    private let pose: NoticePose
    private let pair: NoticePair?

    /// `pill`：专注时商标键装着录音时间、拉长了多少。
    init(motion: NoticeMotion, face: NoticeFace, side: NoticeFace?, row: NoticeRow, size: CGSize, pill: CGFloat) {
        self.motion = motion
        self.face = face
        self.side = side
        pair = side == nil ? nil : NoticePair(motion, row: row)
        self.row = row
        self.size = size
        pose = NoticePose(motion, row: row, pill: pill)
    }

    private static let height = NoticeRow.height
    private var paint: NoticePaint { NoticePaint(row: row, size: size, ink: motion.ink, softness: motion.softness) }

    private func clamp(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
    private func ramp(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let t = clamp((x - a) / (b - a))
        return t * t * (3 - 2 * t)
    }
    /// 从一个数到另一个数。
    private func mix(_ shut: CGFloat, _ wide: CGFloat, _ x: CGFloat) -> CGFloat { shut + (wide - shut) * x }

    var body: some View {
        let start = pose.start, end = pose.end
        let middle = row.spot((start + end) / 2).point
        return ZStack(alignment: .topLeading) {
            if let pair, pair.isLone, let circle = pair.blobs.first {
                drops([circle], healed: pair.healed).opacity(pair.opacity)
            }
            if !pose.merged.isEmpty {
                whole(start, end)
            } else if let menu = pose.menu {
                goo(menu, pose.drop)
            } else if let pair, !pair.isLone {
                drops(pair.blobs, healed: pair.healed)
            } else {
                glass(start, end)
            }
            if let side, let pair {
                let apart = NoticeRow.height + NoticeRow.gap, long = max(1, motion.length - Self.height)
                paint.icon(side, pair.center - Self.height / 2, open: motion.isPinched ? clamp((motion.open - apart / long) / max(0.01, 1 - apart / long)) : 0)
                    .opacity(pair.icon * pair.opacity)
            }
            if motion.isPinched, let side, let pair {
                paint.line(side, start, end)
                paint.key(side, start, end)
                ears(end - Self.height, end, open: 0, full: face.length).opacity(pair.earIcon)
            } else if face.notice.headphones != nil {
                ears(start, end, open: motion.open, full: motion.length).opacity(pose.icon * clamp(motion.ink))
            } else {
                // 从菜单键里挤出来时，图标跟着长出来。
                paint.icon(face, start, open: motion.open, grown: pose.icon).opacity(pose.icon * clamp(motion.ink))
                paint.line(face, start, end)
                paint.key(face, start, end)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .scaleEffect(1 - 0.03 * motion.press, anchor: UnitPoint(x: middle.x / size.width, y: middle.y / size.height))
        .compositingGroup()
        .opacity(motion.opacity)
        // 每一帧的位置都已经算好，不再叠别处的动画。
        .transaction { $0.animation = nil }
    }

    /// 专注时商标键变成的胶囊，或者正要分成两个的那一团。
    @ViewBuilder private func whole(_ start: CGFloat, _ end: CGFloat) -> some View {
        let body = paths(pose.merged), y = row.apex.y, half = Self.height / 2
        let left = min(row.spot(start).point.x, row.spot(row.key - half).point.x)
        let right = max(row.spot(end).point.x, row.spot(row.key + half).point.x)
        body.fill(LT.Color.page)
            .shadow(color: .black.opacity(0.3), radius: 9, y: 6)
            .shadow(color: .black.opacity(0.24), radius: 1.5, y: 1)
        body.fill(LinearGradient(colors: [LT.Color.text.opacity(0.22), LT.Color.text.opacity(0.17)],
                                 startPoint: paint.unit(0, y - half), endPoint: paint.unit(0, y + half)))
        paths(pose.mergedRim)
            .stroke(LinearGradient(stops: NoticePaint.shineStops, startPoint: paint.unit(left, y - half), endPoint: paint.unit(right, y + half)),
                    lineWidth: 0.75)
    }

    private func paths(_ outlines: [[CGPoint]]) -> Path {
        var whole = Path()
        for points in outlines { whole.addPath(paint.path(points)) }
        return whole
    }

    /// 和菜单键连着的一整团，或者刚断开、尖角还没收完的两团。
    @ViewBuilder private func goo(_ menu: NoticePose.Blob, _ drop: NoticePose.Blob?) -> some View {
        let body = paint.path(menu.outline), w = pose.blend, m = pose.healed
        body.fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
        if let drop {
            paint.path(drop.outline).fill(LT.Color.page)
                .shadow(color: .black.opacity(0.3), radius: 9, y: 6)
                .shadow(color: .black.opacity(0.24 * m), radius: 1.5, y: 1)
            paint.tint(drop, 0.22, 0.17)
        }
        paint.tint(menu, 0.2 + 0.02 * w, 0.2 - 0.03 * w)
        // 菜单键自己的亮边慢慢变成整团的亮边，断开以后再变回来。
        let key = row.spot(row.key).point
        paint.path(menu.rim).stroke(AngularGradient(stops: LT.glassEdgeStops, center: paint.unit(key.x, key.y),
                                              startAngle: .degrees(0), endAngle: .degrees(360)), lineWidth: 0.75)
            .opacity(1 - w)
        paint.shine(menu).opacity(w)
        if let drop {
            // 用量圈收成圆时，圈本身就是边。
            paint.shine(drop).opacity(face.notice.isUsage ? max(1 - m, clamp(motion.open * 3)) : 1)
        }
    }

    /// 耳机小圆和它左边的提醒圆：连着的一团，或者断开的两团。
    private func drops(_ blobs: [NoticePose.Blob], healed: CGFloat) -> some View {
        ForEach(blobs.indices, id: \.self) { index in
            let blob = blobs[index]
            paint.path(blob.outline).fill(LT.Color.page)
                .shadow(color: .black.opacity(0.3), radius: 9, y: 6)
                .shadow(color: .black.opacity(0.24), radius: 1.5, y: 1)
            paint.tint(blob, 0.22, 0.17)
            // 用量圈收成圆时，圈本身就是边。
            paint.shine(blob).opacity(side?.notice.isUsage == true && index == blobs.count - 1 ? 1 - healed : 1)
        }
    }

    /// 玻璃底：底下垫页面底色，字幕滚到后面也不透上来；边从左上亮到右下。
    @ViewBuilder private func glass(_ start: CGFloat, _ end: CGFloat) -> some View {
        let band = Path(row.band(from: start, to: end, thickness: Self.height))
        let left = row.spot(start).point, right = row.spot(end).point
        let top = min(left.y, right.y, row.apex.y) - Self.height / 2
        let bottom = max(left.y, right.y) + Self.height / 2
        band.fill(LT.Color.page)
            .shadow(color: .black.opacity(0.3), radius: 9, y: 6)
            .shadow(color: .black.opacity(0.24), radius: 1.5, y: 1)
        band.fill(LinearGradient(colors: [LT.Color.text.opacity(0.22), LT.Color.text.opacity(0.17)],
                                 startPoint: paint.unit(0, top), endPoint: paint.unit(0, bottom)))
        Path(row.band(from: start + 0.375, to: end - 0.375, thickness: Self.height - 0.75))
            .stroke(LinearGradient(stops: NoticePaint.shineStops, startPoint: paint.unit(left.x, top), endPoint: paint.unit(right.x, bottom)),
                    lineWidth: 0.75)
            // 用量圈收成圆时，圈本身就是边。
            .opacity(face.notice.isUsage ? clamp(motion.open * 3) : 1)
    }

    // MARK: 耳机那团

    /// 这一刻两格、白键、那句提示各在哪、多淡。照小样算（2026-12-30 Ralph 定）：
    /// 位置从全长时的左端量；缩短时选中的那一格往中间收，最后只剩它的图标在圆里。
    private struct EarPose {
        /// 画哪几格：0 是「一人一只」，1 是「只有我戴」。
        var shown: [Int] = [0, 1]
        var places: [CGFloat] = [0, 0]
        var shades: [CGFloat] = [1, 1]
        /// 名字多淡；图标一直跟着那一格。
        var names: [CGFloat] = [0, 0]
        /// 从灰变白多少。
        var brights: [CGFloat] = [0, 0]
        var tipPlace: CGFloat = 0
        var tipShade: CGFloat = 0
        var white: CGFloat = 0
        var whiteStart: CGFloat = 0
        var whiteEnd: CGFloat = 0
        var whiteThickness: CGFloat = 0
    }

    private func earPose(_ ear: HeadphoneFace, _ start: CGFloat, _ end: CGFloat, open: CGFloat, full: CGFloat) -> EarPose {
        var pose = EarPose()
        let long = end - start, knob = motion.knob, t = clamp(knob), tip = motion.tip
        let inset = NoticeFace.keyInset, wide = face.option, small = NoticeFace.smallOption
        let isFull = ear.layout == .full, isAlone = ear.layout == .single || ear.layout == .solo
        // 左边那格多宽、白键来回走多远。
        var left: CGFloat = 0, run: CGFloat = 0
        if isFull {
            (left, run) = (wide, wide)
        } else if !isAlone {
            (left, run) = (mix(wide, small, t), small)
        }
        let low = (full - long) * t + inset * open
        let second = max((inset + left) * (1 - tip * t), low)
        let shift = start - (full - long) * t
        // 拉开三成以后别的才出来。
        let shade = clamp((open - 0.3) / 0.6), away = shade * (1 - ramp(tip, 0, 0.45)), named = shade * (1 - ramp(tip, 0, 0.5))
        pose.shown = isAlone ? [1] : [0, 1]
        pose.places = [shift + inset * mix(open, 1, t), shift + second + 26 * tip * (1 - t)]
        // 选中的一直在，另一格跟着拉开浮出来。
        pose.shades = [max(away, 1 - ramp(t, 0.35, 0.65)), max(away, ramp(t, 0.35, 0.65))]
        pose.names = isFull || isAlone ? [named, named] : [named * ramp(1 - t, 0.5, 0.95), named * ramp(t, 0.5, 0.95)]
        let bright = max(tip, 1 - shade)
        pose.brights = [bright * (1 - t), bright * t]
        pose.tipPlace = pose.places[t > 0.5 ? 1 : 0] + NoticeFace.optionText
        pose.tipShade = ramp(tip, 0.4, 1) * ramp(open, 0.35, 0.9)
        guard ear.layout != .solo else { return pose }
        pose.white = shade * (1 - ramp(tip, 0.12, 0.85))
        // 走得快时往后拖长一点，推过头时压扁一点；换成提示时往两边摊开。
        let pace = motion.knobSpeed * run, over = (knob - t) * run, stretch = min(9, abs(pace) * 0.014)
        var from = inset + run * t, to = from + wide
        if pace > 0 { from -= stretch } else { to += stretch }
        if over > 0 { from += min(7, over / 2) } else { to += max(-7, over / 2) }
        let far = low - inset * open + long
        pose.whiteStart = shift + mix(max(inset, from, low), 0, tip)
        pose.whiteEnd = shift + mix(max(low + 30, min(to, far - inset)), far, tip)
        pose.whiteThickness = Self.height - 2 * inset * (1 - tip)
        return pose
    }

    /// 左右两格、滑来滑去的白键、换成的那句提示。
    @ViewBuilder private func ears(_ start: CGFloat, _ end: CGFloat, open: CGFloat, full: CGFloat) -> some View {
        if let ear = face.notice.headphones {
            let pose = earPose(ear, start, end, open: open, full: full)
            ZStack(alignment: .topLeading) {
                ForEach(pose.shown, id: \.self) { index in
                    option(index, at: pose.places[index], ear, bright: pose.brights[index], named: pose.names[index], isChosen: false)
                        .opacity(pose.shades[index])
                }
                if pose.tipShade > 0.001 {
                    paint.words(face.text, from: pose.tipPlace, weight: .medium, color: LT.Color.text, drop: 9 * (1 - motion.tip)).opacity(pose.tipShade)
                }
                if pose.white > 0.001 {
                    let band = Path(row.band(from: pose.whiteStart, to: pose.whiteEnd, thickness: pose.whiteThickness))
                    ZStack(alignment: .topLeading) {
                        band.fill(LT.Color.primaryButton)
                        ForEach(pose.shown, id: \.self) { index in
                            option(index, at: pose.places[index], ear, bright: 0, named: pose.names[index], isChosen: true)
                                .opacity(pose.shades[index])
                        }
                    }
                    .mask { band }
                    .opacity(pose.white)
                }
            }
            .mask { Path(row.band(from: start, to: end, thickness: Self.height)) }
        }
    }

    /// 一格：耳机图标和名字。`isChosen` 是盖在白键上的那一层黑的。
    private func option(_ index: Int, at place: CGFloat, _ ear: HeadphoneFace, bright: CGFloat, named: CGFloat, isChosen: Bool) -> some View {
        let color = isChosen ? LT.Color.onLight : Self.shaded(bright), line = (isChosen ? face.chosen : face.options)[index]
        // 正在出声的是现在这种戴法，只亮它那一格。
        let isLit = (index == 0) == (ear.use == .oneEach)
        return ZStack(alignment: .topLeading) {
            HeadphoneIcon(isSplit: index == 0, isLeftLit: isLit && ear.isLeftLit, isRightLit: isLit && ear.isRightLit, color: color)
                .frame(width: 20, height: 20)
                .modifier(OnRow(spot: row.spot(place + NoticeFace.optionIcon + 10)))
            if named > 0.001 {
                paint.words(line, from: place + NoticeFace.optionText, weight: isChosen ? .bold : .medium, color: color, drop: -7 * motion.tip)
                    .opacity(named)
            }
        }
    }

    /// 没选中的灰（#B6B5AB）到选中的白（#F9F9F7）。
    private static func shaded(_ x: CGFloat) -> Color {
        func at(_ a: Double, _ b: Double) -> Double { (a + (b - a) * Double(min(1, max(0, x)))) / 255 }
        return Color(.sRGB, red: at(182, 249), green: at(181, 249), blue: at(171, 247))
    }
}

/// 放到线上：中心在那一点，朝向跟着线转。
struct OnRow: ViewModifier {
    let spot: PanelBend.Spot

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(Double(spot.degrees)))
            .position(spot.point)
    }
}

// MARK: - 看手指落在哪

/// 只看不抢：手指一落下、全部抬起时各说一声，别的按键、滚动照常。
struct TouchWatch: UIViewRepresentable {
    var onDown: (CGPoint) -> Void
    var onMove: (CGPoint) -> Void
    var onUp: () -> Void
    /// 手指自己的时刻，不是处理到它的时刻：什么时候按下（true）、全离开（false）。在另外几个前面叫。
    var onTime: (TimeInterval, Bool) -> Void = { _, _ in }
    /// 每一根手指走的每一步。在 `onDown`、`onUp` 前面叫。
    var onTrack: (TouchWatcher.Finger) -> Void = { _ in }

    func makeUIView(context: Context) -> WatchView { WatchView() }

    func updateUIView(_ view: WatchView, context: Context) {
        view.watcher.onDown = onDown
        view.watcher.onMove = onMove
        view.watcher.onUp = onUp
        view.watcher.onTime = onTime
        view.watcher.onTrack = onTrack
    }

    final class WatchView: UIView, UIGestureRecognizerDelegate {
        let watcher = TouchWatcher()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            watcher.host = self
            watcher.delegate = self
            watcher.cancelsTouchesInView = false
            watcher.delaysTouchesBegan = false
            watcher.delaysTouchesEnded = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            watcher.view?.removeGestureRecognizer(watcher)
            window?.addGestureRecognizer(watcher)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

final class TouchWatcher: UIGestureRecognizer {
    weak var host: UIView?
    var onDown: ((CGPoint) -> Void)?
    var onMove: ((CGPoint) -> Void)?
    var onUp: (() -> Void)?
    var onTime: ((TimeInterval, Bool) -> Void)?
    var onTrack: ((Finger) -> Void)?

    struct Finger {
        let id: ObjectIdentifier
        let place: CGPoint
        /// 手指自己的时刻。
        let time: TimeInterval
        let phase: UITouch.Phase
    }

    private func track(_ touches: Set<UITouch>, _ phase: UITouch.Phase) {
        guard let onTrack else { return }
        for touch in touches { onTrack(Finger(id: ObjectIdentifier(touch), place: touch.location(in: host), time: touch.timestamp, phase: phase)) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        Hand.touched(at: event.timestamp)
        onTime?(event.timestamp, true)
        track(touches, .began)
        for touch in touches { onDown?(touch.location(in: host)) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        track(touches, .moved)
        for touch in touches { onMove?(touch.location(in: host)) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        track(touches, .ended)
        finish(event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        track(touches, .cancelled)
        finish(event)
    }

    private func finish(_ event: UIEvent) {
        let isDown = event.allTouches?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
        guard !isDown else { return }
        onTime?(event.timestamp, false)
        onUp?()
        state = .failed
    }
}

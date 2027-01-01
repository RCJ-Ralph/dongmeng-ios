import SwiftUI
import LiveTransCore

/// 单向翻译右上角那一行：状态提醒在右，耳机小圆在左（2026-12-31 Ralph 定，画板「单向滑动专注」）。
///
/// 提醒原地由小变大，成形了往左展开；4 秒没人碰、或者点了别处，收成圆留着，点圆再展开。耳机连着时多一个小圆，从提醒身上
/// 像水滴一样分出来，拔掉再合回去；提醒展开时把它往左推，放不下就先合进去。动作见 `SoloNoticeMotion`。
struct SoloNoticeCapsule: View {
    /// nil 就是现在没有要说的。
    var front: NoticeQueue.Front?
    /// 连着的耳机。
    var ear: NoticeQueue.Front?
    let stage: NoticeStage
    let row: NoticeRow
    /// 这一行最右边在哪。
    let right: CGFloat
    let size: CGSize
    /// 最多多长。
    let maxLength: CGFloat
    /// 说明弹窗开着：点弹窗里的键不算点了别处，也不计时。
    var isExplaining = false
    /// 侧边菜单打开时收得快一点。
    var haste: Double = 1
    var onFold: () -> Void
    var onOpen: () -> Void
    /// 按了白键，传的是眼睛看到的那一种。
    var onAction: (CapsuleNotice) -> Void
    /// 点文字看原因和错误代码。
    var onDetails: (CapsuleNotice) -> Void
    var onEarOpen: () -> Void
    /// true 是停够了，false 是点了别处、或者点了那句提示。
    var onEarFold: (Bool) -> Void
    /// 手指按在哪一个上、离开了。
    var onHold: (Bool) -> Void = { _ in }

    @State private var held: SoloNoticeMotion.Part?
    /// 上一次手指什么时候按下、抬起，这一种什么时候冒出来的：防误触用。
    @State private var touch = NoticeTouchBox()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var fontScale: CGFloat = 1

    private struct IdleKey: Equatable {
        var turn: Int?
        var isCircle: Bool?
        var isHeld: Bool
        var isExplaining: Bool
    }

    private func layout(_ notice: CapsuleNotice) -> NoticeFace {
        NoticeFace(notice, scale: fontScale, maxLength: maxLength)
    }

    private var goal: SoloNoticeMotion.Goal {
        var goal = SoloNoticeMotion.Goal(held: held, haste: haste)
        if let front {
            goal.notice = front.notice
            goal.isOpen = !front.isCircle
            goal.length = layout(front.notice).length
            goal.fits = SoloNoticeMotion.fits(goal.length, in: maxLength)
        }
        if let ear {
            goal.ear = ear.notice
            goal.isEarOpen = !ear.isCircle
            goal.earLength = layout(ear.notice).length
        }
        return goal
    }

    private func key(_ front: NoticeQueue.Front?, _ part: SoloNoticeMotion.Part) -> IdleKey {
        IdleKey(turn: front?.turn, isCircle: front?.isCircle, isHeld: held == part, isExplaining: isExplaining)
    }

    var body: some View {
        let goal = self.goal
        let places = goal.places(right: right)
        ZStack(alignment: .topLeading) {
            if stage.soloNotice != nil || stage.soloEar != nil {
                let notice = stage.soloNotice.map { layout($0) }, ear = stage.soloEar.map { layout($0) }
                SoloNoticeMoving(stage: stage) { motion in
                    SoloNoticeArt(motion: motion, notice: notice, ear: ear, row: row, right: right, size: size)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            if let range = places.ear, let ear { earControls(ear, range) }
            if let range = places.notice, let front { controls(front, range) }
            #if DEBUG
            if NoticeLog.isOn {
                Color.clear.frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel("看触摸")
                    .accessibilityValue(touch.log.text)
                    .accessibilityIdentifier("debug.notice")
            }
            #endif
            TouchWatch(onDown: touchDown, onMove: touchMoved, onUp: { held = nil }, onTime: { time, isDown in
                touch.log.note(isDown ? "按" : "松", at: time)
                if isDown { touch.state.press(at: time) } else { touch.state.release(at: time, seen: ProcessInfo.processInfo.systemUptime) }
            })
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onChange(of: goal, initial: true) { _, goal in stage.show(solo: goal, isCalm: reduceMotion) }
        .onChange(of: reduceMotion) { _, isCalm in stage.show(solo: self.goal, isCalm: isCalm) }
        .onChange(of: held != nil) { _, isHeld in onHold(isHeld) }
        .onChange(of: front?.turn) { _, turn in appeared(turn) }
        .onChange(of: ear?.turn) { _, turn in appeared(turn) }
        .task(id: key(front, .notice)) {
            guard await rests(front, .notice) else { return }
            onFold()
        }
        .task(id: key(ear, .ear)) {
            guard await rests(ear, .ear) else { return }
            onEarFold(true)
        }
    }

    /// 自己冒出来的才算；点圆展开的，接着就能按。
    private func appeared(_ turn: Int?) {
        if turn != nil, !touch.opens { touch.state.appear(at: ProcessInfo.processInfo.systemUptime) }
        touch.opens = false
    }

    /// 展开以后停够了、一直没人碰。
    @MainActor private func rests(_ front: NoticeQueue.Front?, _ part: SoloNoticeMotion.Part) async -> Bool {
        guard let front, let idle = NoticeTiming.idle(front.notice, isFocused: false), !front.isCircle, held != part,
              !isExplaining, !UIAccessibility.isVoiceOverRunning else { return false }
        try? await Task.sleep(for: .seconds(idle))
        return !Task.isCancelled
    }

    // MARK: - 点按

    /// 看不见的点按区域，形状和停稳以后的样子一样；旁白也认这几块。
    private func controls(_ front: NoticeQueue.Front, _ range: ClosedRange<CGFloat>) -> some View {
        let notice = front.notice, face = layout(notice), end = range.upperBound
        return ZStack(alignment: .topLeading) {
            if front.isCircle {
                area(range, in: range) { shape in
                    Button {
                        touch.tap {
                            guard self.front?.notice.text == notice.text, self.front?.isCircle == true else { return }
                            touch.opens = true
                            onOpen()
                        }
                    } label: { Color.clear.contentShape(shape) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(notice.text)
                        .accessibilityHint("展开")
                        .accessibilityIdentifier("capsule.notice.circle")
                }
            } else {
                let textEnd = face.keyLength > 0 ? end - NoticeFace.keyInset - face.keyLength : end
                area(range.lowerBound ... textEnd, in: range) { shape in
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
                    area(textEnd ... end, in: range) { shape in
                        Button { touch.tap { onAction(notice) } } label: { Color.clear.contentShape(shape) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(title)
                            .accessibilityIdentifier("capsule.notice.action")
                    }
                }
            }
        }
        .frame(width: range.upperBound - range.lowerBound, height: NoticeRow.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capsule.notice")
        .offset(x: range.lowerBound, y: row.apex.y - NoticeRow.height / 2)
    }

    /// 耳机小圆，点开只说一句「通过耳机播放」。
    private func earControls(_ ear: NoticeQueue.Front, _ range: ClosedRange<CGFloat>) -> some View {
        let face = ear.notice.headphones, isCircle = ear.isCircle
        return area(range, in: range) { shape in
            Button {
                touch.tap {
                    guard self.ear?.isCircle == isCircle else { return }
                    guard isCircle else { return onEarFold(false) }
                    touch.opens = true
                    onEarOpen()
                }
            } label: { Color.clear.contentShape(shape) }
                .buttonStyle(.plain)
                .accessibilityLabel(isCircle ? ear.notice.text : face?.spoken ?? "")
                .accessibilityValue(isCircle ? face?.spokenAsCircle ?? "" : "")
                .accessibilityHint(isCircle ? "展开" : "收起")
                .accessibilityIdentifier(isCircle ? "capsule.ear.circle" : "capsule.ear.tip")
        }
        .offset(x: range.lowerBound, y: row.apex.y - NoticeRow.height / 2)
    }

    /// 从哪到哪的一段，两头半圆。
    private func area(_ part: ClosedRange<CGFloat>, in whole: ClosedRange<CGFloat>, @ViewBuilder content: (Path) -> some View) -> some View {
        let width = part.upperBound - part.lowerBound
        let shape = Path(roundedRect: CGRect(x: 0, y: 0, width: width, height: NoticeRow.height), cornerRadius: NoticeRow.height / 2,
                         style: .circular)
        return content(shape)
            .frame(width: width, height: NoticeRow.height)
            .offset(x: part.lowerBound - whole.lowerBound)
    }

    private func isOn(_ point: CGPoint, _ range: ClosedRange<CGFloat>?, slack: CGFloat = 0) -> Bool {
        guard let range else { return false }
        let radius = NoticeRow.height / 2 + slack
        let box = CGRect(x: range.lowerBound - slack, y: row.apex.y - radius,
                         width: range.upperBound - range.lowerBound + slack * 2, height: radius * 2)
        return Path(roundedRect: box, cornerRadius: radius, style: .circular).contains(point)
    }

    /// 手指落在屏幕上任何地方都会来一下；不影响别的按键和滚动。
    private func touchDown(_ point: CGPoint) {
        #if DEBUG
        // 测试用：按下以后 App 卡这么久。
        let stall = UserDefaults.standard.double(forKey: "LTNoticeStall")
        if stall > 0 { Thread.sleep(forTimeInterval: stall) }
        #endif
        guard !isExplaining else { return }
        let places = goal.places(right: right)
        if let front, isOn(point, places.notice) {
            held = .notice
            if front.isCircle { Hand.press() }
            if ear?.isCircle == false { onEarFold(false) }
            return
        }
        // 提醒展开着时，点耳机小圆也算点了别处：先把提醒收起来。
        let isOpen = front.map { !$0.isCircle } ?? false
        if let ear, !isOpen, isOn(point, places.ear) {
            held = .ear
            if ear.isCircle { Hand.press() }
            return
        }
        guard !UIAccessibility.isVoiceOverRunning else { return }
        if let front, isOpen, front.notice.collapses, front.notice.tone != .success { onFold() }
        if ear?.isCircle == false { onEarFold(false) }
    }

    /// 手指滑出去就松开，和系统按键一样：看得出这一下不算数了。
    private func touchMoved(_ point: CGPoint) {
        guard let part = held else { return }
        let places = goal.places(right: right)
        if !isOn(point, part == .notice ? places.notice : places.ear, slack: 24) { held = nil }
    }
}

/// 照着这一帧的动作画。
private struct SoloNoticeArt: View {
    let motion: SoloNoticeMotion
    let notice: NoticeFace?
    let ear: NoticeFace?
    let row: NoticeRow
    let size: CGSize
    private let pose: SoloNoticePose

    init(motion: SoloNoticeMotion, notice: NoticeFace?, ear: NoticeFace?, row: NoticeRow, right: CGFloat, size: CGSize) {
        self.motion = motion
        self.notice = notice
        self.ear = ear
        self.row = row
        self.size = size
        pose = SoloNoticePose(motion, right: right, y: row.apex.y)
    }

    private var paint: NoticePaint { NoticePaint(row: row, size: size, ink: motion.ink, softness: motion.softness) }

    private func ramp(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// 屏幕上的 x 换成沿线的位置。
    private func along(_ x: CGFloat) -> CGFloat { x - row.apex.x }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(pose.blobs.indices, id: \.self) { index in
                glass(index)
                    .opacity(pose.blobs.count > 1 ? pose.opacities[index] : pose.opacities.max() ?? 1)
            }
            if let ear, let range = pose.ear {
                words(ear, range)
                    .opacity(pose.earIcon * (motion.notice == nil ? motion.ink : 1) * (pose.opacities.last ?? 1))
            }
            if let notice, let range = pose.notice {
                let start = along(range.lowerBound), end = along(range.upperBound)
                ZStack(alignment: .topLeading) {
                    paint.icon(notice, start, open: motion.open, grown: pose.noticeIcon).opacity(pose.noticeIcon * motion.ink)
                    paint.line(notice, start, end)
                    paint.key(notice, start, end)
                }
                .opacity(pose.opacities.first ?? 1)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .scaleEffect(pose.scale * (1 - 0.03 * motion.press), anchor: anchor)
        .compositingGroup()
        .opacity(pose.opacity)
        // 每一帧的位置都已经算好，不再叠别处的动画。
        .transaction { $0.animation = nil }
    }

    /// 出来、收走以右端的圆心为准；按下时以按着的那一个的正中为准。
    private var anchor: UnitPoint {
        guard pose.scale >= 0.999, motion.press > 0.001, let range = motion.pressed == .ear ? pose.ear : pose.notice else {
            return paint.unit(pose.anchor.x, pose.anchor.y)
        }
        return paint.unit((range.lowerBound + range.upperBound) / 2, pose.anchor.y)
    }

    /// 一团玻璃。两团时右边的在前。
    private func glass(_ index: Int) -> some View {
        let blob = pose.blobs[index]
        var edge: CGFloat = 1
        if index == 0, notice?.notice.isUsage == true {
            // 用量圈收成圆时，圈本身就是边。
            let joined: CGFloat = pose.blobs.count > 1 ? 1 - pose.healed : motion.isPair ? 1 : 0
            edge = max(joined, min(1, max(0, motion.open * 3)))
        }
        return ZStack(alignment: .topLeading) {
            paint.path(blob.outline).fill(LT.Color.page)
                .shadow(color: .black.opacity(0.3), radius: 9, y: 6)
                .shadow(color: .black.opacity(0.24), radius: 1.5, y: 1)
            paint.tint(blob, 0.22, 0.17)
            paint.shine(blob).opacity(edge)
        }
    }

    /// 耳机图标和「通过耳机播放」。图标不分哪只在出声，一直是一种颜色；字亮白。
    private func words(_ face: NoticeFace, _ range: ClosedRange<CGFloat>) -> some View {
        let open = max(0, motion.earOpen), from = along(range.lowerBound) + NoticeFace.keyInset * open
        return ZStack(alignment: .topLeading) {
            HeadphoneIcon(color: LT.Color.icon)
                .frame(width: 20, height: 20)
                .scaleEffect(0.6 + 0.4 * pose.earIcon)
                .modifier(OnRow(spot: row.spot(from + NoticeFace.optionIcon + 10)))
            if open > 0.3 {
                paint.words(face.text, from: from + NoticeFace.optionText, weight: .medium, color: LT.Color.text, drop: 0)
                    .opacity(ramp(open, 0.35, 0.9))
            }
        }
        .mask {
            Path(roundedRect: CGRect(x: range.lowerBound, y: row.apex.y - NoticeRow.height / 2,
                                     width: range.upperBound - range.lowerBound, height: NoticeRow.height),
                 cornerRadius: NoticeRow.height / 2, style: .circular)
        }
    }
}

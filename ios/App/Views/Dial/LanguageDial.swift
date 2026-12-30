import SwiftUI
import UIKit
import LiveTransCore

/// 语言转盘：外圈 27 种语言，内圈 A–Z 字母环，两者一起转。单向翻译和面对面的底部面板共用，画面在 `PanelFace`，
/// 按键在 `FaceToFaceBar`，这里管选语言的规则和拖动。
/// 点两侧的语言代码打开转盘；再点正在编辑的一侧就收起。
struct LanguageDial: View {
    @Binding var source: DialLanguage
    @Binding var target: DialLanguage
    @Binding var editing: DialSide?
    var languagesEnabled: Bool
    /// 后端开通的语言代码。没开通的照样显示，但画成灰色，点不了，拖动和点字母都跳过。
    var enabledLanguages: Set<String>
    /// 0 是一条底栏，1 是完整转盘。
    var panel: CGFloat
    /// 面板的语言环长出来多少，见 `PanelFace.ring`。
    var ring: CGFloat
    /// 面板的底是圆的（展开着，或者刚打开的弧形）。
    var isRound: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 停在哪、手指多拖了多少，见 `DialSpin`。
    let spin: DialSpin
    private var position: CGFloat {
        get { spin.position }
        nonmutating set { spin.position = newValue }
    }
    private var drag: CGFloat {
        get { spin.drag }
        nonmutating set { spin.drag = newValue }
    }
    @State private var iconAngle: Double = 0

    init(source: Binding<DialLanguage>,
         target: Binding<DialLanguage>,
         editing: Binding<DialSide?>,
         spin: DialSpin,
         languagesEnabled: Bool,
         enabledLanguages: Set<String>,
         panel: CGFloat,
         ring: CGFloat = 1,
         isRound: Bool = true) {
        _source = source
        _target = target
        _editing = editing
        self.languagesEnabled = languagesEnabled
        self.enabledLanguages = enabledLanguages
        self.panel = panel
        self.ring = ring
        self.isRound = isRound
        self.spin = spin
    }

    private var displayIndex: CGFloat { spin.index }
    /// 字母环走到哪，见 `LetterRows`。
    private var shownLetter: CGFloat {
        letterDrag.map { $0 + 26 * CGFloat(letterTurn) } ?? DialLanguage.letterPosition(at: displayIndex)
    }
    private var activeLanguage: DialLanguage {
        switch editing {
        case .source: source
        case .target, .neither, nil: target
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = DialLayout(width: proxy.size.width, open: editing != nil)
            panelFace(layout)
                .background {
                    ZStack {
                        Springing(value: displayIndex) { note($0, at: \.drawn) }
                        Springing(value: shownLetter) { note($0, at: \.drawnLetter) }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .clipped()
                // 只有弧形、没有语言环时，圆收到底的边上。
                .contentShape(DialBandShape(radius: editing == nil ? 240 : 296))
                .simultaneousGesture(dragGesture(layout))
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { value in
                    if value.translation == .zero { touch.began() }
                })
        }
        .background {
            TouchWatch(onDown: { _ in fingerDown() }, onMove: { _ in }, onUp: { fingerLeft() })
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        #if DEBUG
        .overlay(alignment: .topLeading) { DialCountView() }
        #endif
        .onChange(of: isDragging) { _, dragging in
            DialLog.add(dragging ? "拖" : "停")
            if !dragging, !DialLog.losesEnd { endRingDrag() }
        }
        .onChange(of: anchoredIndex) { _, _ in
            // 点语言、松手时 `position` 已经在路上了；走到这里的是展开、收起、换一边。
            rest()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("语言转盘")
        .accessibilityValue("\(source.displayName) 译成 \(target.displayName)")
    }

    private var anchoredIndex: Int { DialLanguage.index(of: activeLanguage) }

    /// 语言环首尾相接：同一种语言取离现在最近的那个位置，从中文到阿拉伯语只转一格，不倒着绕一圈。
    private func nearest(_ index: Int) -> CGFloat {
        let count = CGFloat(DialLanguage.dialOrder.count)
        var delta = (CGFloat(index) - position).truncatingRemainder(dividingBy: count)
        if delta > count / 2 { delta -= count }
        if delta < -count / 2 { delta += count }
        return position + delta
    }

    /// 记下这一帧画到哪，不触发重画。
    private func note(_ value: CGFloat, at place: ReferenceWritableKeyPath<DialSpin, CGFloat>) -> some View {
        spin[keyPath: place] = value
        return Color.clear.frame(width: 0, height: 0)
    }

    /// 拖动没算数时，转回正选着的那一种。
    private func rest() {
        guard drag == 0, abs(position - nearest(anchoredIndex)) > 0.01 else { return }
        withAnimation(LT.Motion.turn(reduceMotion)) { position = nearest(anchoredIndex) }
    }

    // MARK: - 画面

    private var openMotion: Animation { LT.Motion.panel(reduceMotion) }

    private func panelFace(_ layout: DialLayout) -> some View {
        PanelFace(progress: panel,
                  position: displayIndex,
                  letter: shownLetter,
                  letterRow: letterDrag == nil ? nil : letterTurn,
                  iconAngle: iconAngle,
                  ring: ring,
                  unit: layout.unit,
                  source: source,
                  target: target,
                  editing: editing,
                  isRound: isRound,
                  languagesEnabled: languagesEnabled,
                  enabledLanguages: enabledLanguages,
                  onSelect: {
                      guard touch.takesTap() else { return }
                      select($0)
                  },
                  onNudge: { if languagesEnabled { nudge(by: $0) } },
                  onLetter: {
                      guard touch.takesTap() else { return }
                      jump(toLetterIndex: $0)
                  },
                  onSide: { tap($0) },
                  onSwap: { swap() })
    }

    /// 选中语言在名字带子上的转角。刻度、语言名、外圈拖动都按它走。
    private var nameRotation: CGFloat { NameTrack.degrees(at: displayIndex) }

    /// 外圈语言名的字号（393 画板）。
    static let nameSize: CGFloat = 12.55

    /// 按 393 画板量的语言名排布（单位是画板 pt）。字距、字号不改。
    static func nameArc(_ language: DialLanguage, size: CGFloat = nameSize) -> ArcLabel {
        ArcLabel.make(language.displayName, fontName: LTFont.HanWeight.bold.name, size: size,
                      widthScale: labelScale(language).width)
    }

    /// 外圈语言名排成一条带子：每个名字用自然宽度（字距、字号都不改），相邻两个名字字与字之间的空隙都一样大。
    /// 选中的语言转到 0°，其余名字和刻度按弧长差摆。选哪种语言、哪种界面语言都是这一条规则，
    /// 名字长了只是占更长的弧，不会压到旁边。整圈首尾相接（语言环是环，字母环才不接）。
    enum NameTrack {
        /// 相邻名字字与字之间的空隙（393 画板 pt）。设计稿中文界面、英语选中时五处量出来 22.9–24.4，取平均；
        /// 用这一个数排，和设计稿各处差不到 0.8pt。选中名在胶囊里，胶囊左右各 8.19 的留白算在这个空隙里。
        static let gap: CGFloat = 23.6
        /// 按 393 画板量好的名字，只量一次；面板变形时每帧都要用。
        static let labels: [ArcLabel] = DialLanguage.dialOrder.map { LanguageDial.nameArc($0) }
        static func label(_ language: DialLanguage) -> ArcLabel { labels[DialLanguage.index(of: language)] }
        static let widths: [CGFloat] = labels.map(\.length)
        /// 每个名字中点在带子上的弧长位置（第 0 个是 0）。
        static let stops: [CGFloat] = {
            var result: [CGFloat] = [0]
            for index in 1..<widths.count { result.append(result[index - 1] + step(index - 1)) }
            return result
        }()
        static let total: CGFloat = stops[stops.count - 1] + step(stops.count - 1)
        static let arcPerDegree = DialLayout.nameRadius * .pi / 180

        /// 第 `index` 个名字中点到下一个名字中点的弧长（最后一个接回第一个）。
        static func step(_ index: Int) -> CGFloat {
            widths[index] / 2 + gap + widths[(index + 1) % widths.count] / 2
        }

        /// 下标（可以是小数、可以超出一圈）→ 带子上的角度。
        static func degrees(at index: CGFloat) -> CGFloat {
            let count = CGFloat(widths.count)
            let whole = floor(index)
            let cycles = floor(whole / count)
            let slot = min(widths.count - 1, max(0, Int(whole - cycles * count)))
            let arc = cycles * total + stops[slot] + (index - whole) * step(slot)
            return arc / arcPerDegree
        }

        /// `degrees(at:)` 反过来：角度 → 小数下标。
        static func index(atDegrees degrees: CGFloat) -> CGFloat {
            let arc = degrees * arcPerDegree
            let cycles = floor(arc / total)
            let rest = arc - cycles * total
            var slot = stops.count - 1
            while slot > 0, stops[slot] > rest { slot -= 1 }
            return cycles * CGFloat(widths.count) + CGFloat(slot) + (rest - stops[slot]) / step(slot)
        }
    }

    /// 设计稿只露出选中名左边三个、右边两个。超出这段角度就淡出，拖动时名字从两头慢慢出现、消失。
    static func nameVisibility(_ angle: CGFloat) -> Double {
        let left: CGFloat = -44
        let right: CGFloat = 28
        let fade: CGFloat = 6
        if angle < left { return Double(max(0, 1 - (left - angle) / fade)) }
        if angle > right { return Double(max(0, 1 - (angle - right) / fade)) }
        return 1
    }

    // MARK: - 手势

    // 两个环各转各的（设计稿 `10_交互逻辑图/02_页面数据与接口清单.md`、`09_可交互演示/Full.dc.html` 的 ddown/dmove/dup）：
    // - 外圈语言名：只在转盘打开时能拖，按手指绕圆心转过的角度 1:1 跟手，松手吸到最近的语言。
    // - 内圈字母环：上方 ±38° 内能拖，收起时一拖就打开。每 8.5° 一个字母，两头（A、Z）不接，拖过头有阻尼回弹。
    //   松手取最近的字母，外圈转到该字母下的第一种语言（空字母规则同点按）。
    // 手指转过的角度累计不到 1.5° 不算拖，点按交给语言名和字母自己的点按。

    private enum Ring { case language, letter }

    private struct RingDrag {
        var ring: Ring
        /// 改的是哪一方。拖到一半面板被另一个人收起来，就不能再算数。
        var side: DialSide
        /// 上一帧手指的角度（0° 在正上方，顺时针为正）。
        var last: CGFloat
        /// 顺时针为正的累计转角。
        var acc: CGFloat = 0
        /// 来回转过的总角度，判断是不是点按。
        var moved: CGFloat = 0
        var startRotation: CGFloat
        var startLetter: CGFloat
        /// 起手时停在外圈哪里、是第几种，和这一次字母对语言的换算。
        var startPosition: CGFloat
        var startIndex: Int
        var gear: LetterGear
        /// 转到一半按上来的：外圈比字母对着的位置多走了多少，拖过一个字母就补平。
        var lead: CGFloat
    }

    /// 手指在转盘上。来电、切后台会取消手势，那时没有 `onEnded`，靠它复位来收尾。
    @GestureState private var isDragging = false
    @State private var ringDrag: RingDrag?
    /// 环跟着手指走，按在哪个字母、哪个名字上拖，松手时手指底下还是它，按键会当成点了它。
    @State private var touch = DialTouch()
    /// 按下的位置不在任何一个环上：这次手势整个不理。
    @State private var dragRejected = false
    /// 拖字母环时字母环的位置（0 = A，25 = Z，可以略超出两头）。
    @State private var letterDrag: CGFloat?
    /// 拖的是第几排字母。拖过头也不换排。
    @State private var letterTurn = 0
    @State private var lastLetterMarker = Int.min
    /// 新的一次拖动开始后，上一次松手动画的收尾不再动 `letterDrag`。
    @State private var ringGeneration = 0
    @State private var lastMarker = Int.min

    /// 画板单位（393）的环带。设计稿 532 帧里外圈 328–400、内圈 244–302，乘 0.738722。
    private static let languageBand: ClosedRange<CGFloat> = 242...296
    private static let letterBand: ClosedRange<CGFloat> = 180...223
    private static let letterBandSweep: CGFloat = 38
    private static let tapThreshold: CGFloat = 1.5

    private func dragGesture(_ layout: DialLayout) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                DialLog.add(ringDrag == nil ? "起" : "动")
                follow(value, layout)
            }
            .onEnded { value in
                DialLog.add("完[\(Int(value.location.x)),\(Int(value.location.y))]")
                guard !DialLog.losesEnd else { return }
                // 划得快、手机又忙的时候，最后一段移动只在松手里才有。
                if touch.orphan == value.startLocation { touch.orphan = nil; return }
                follow(value, layout)
                endRingDrag()
            }
    }

    private func follow(_ value: DragGesture.Value, _ layout: DialLayout) {
        guard languagesEnabled, !dragRejected, !touch.isSettled, touch.orphan != value.startLocation else { return }
        touch.orphan = nil
        if ringDrag == nil {
            guard let hit = ringUnder(value.startLocation, layout) else {
                dragRejected = true
                return
            }
            touch.start = value.startLocation
            beginRingDrag(hit, at: value.startLocation, layout)
        }
        trackRingDrag(to: value.location, layout)
    }

    private func rescue() {
        if !DialLog.losesEnd, ringDrag != nil { touch.orphan = touch.start }
        endRingDrag()
    }

    /// 上一次还没归位就又按下来：先把上一次收尾，不从旧的角度接着算。
    private func fingerDown() {
        DialLog.add("按")
        touch.downs += 1
        if touch.isAway, ringDrag != nil || dragRejected { rescue() }
        touch.isAway = false
        touch.isSettled = false
    }

    /// 手指已经离开，手势却没说松手（或者先说完、又补来一段拖动）：转盘会一直停在半路。等它一会儿，还没归位就自己收尾。
    private func fingerLeft() {
        DialLog.add("离")
        touch.isAway = true
        let downs = touch.downs
        Task { @MainActor in
            for wait in [0.15, 0.45] {
                try? await Task.sleep(for: .seconds(wait))
                guard touch.downs == downs else { return }
                guard ringDrag != nil || dragRejected else { continue }
                DialLog.add("补")
                rescue()
            }
        }
    }

    /// 松手或手势被打断：停在最近的语言、字母上。没有在拖时什么都不做。
    private func endRingDrag() {
        dragRejected = false
        touch.ended()
        guard let state = ringDrag else { return }
        ringDrag = nil
        touch.isSettled = true
        #if DEBUG
        DialCount.shared.ends += 1
        #endif
        guard languagesEnabled, editing == state.side else {
            drag = 0
            letterDrag = nil
            rest()
            return
        }
        let isTap = state.moved < Self.tapThreshold
        switch state.ring {
        case .language:
            if isTap {
                drag = 0
                rest()
            } else {
                settleLanguageDrag()
            }
        case .letter:
            if !isTap, let value = letterDrag {
                settleLetterDrag(at: min(25, max(0, Int(value.rounded()))))
            } else {
                letterDrag = nil
                drag = 0
                rest()
            }
        }
    }

    /// 屏幕点 → 相对转盘圆心的半径（画板单位）和角度（0° 在正上方，顺时针为正，和 `DialLayout.polar` 一样）。
    private func dialPolar(_ point: CGPoint, _ layout: DialLayout) -> (radius: CGFloat, angle: CGFloat) {
        let dx = point.x / layout.unit - DialLayout.nameCenter.x
        let dy = point.y / layout.unit - DialLayout.nameCenter.y
        return (hypot(dx, dy), atan2(dx, -dy) * 180 / .pi)
    }

    private func ringUnder(_ point: CGPoint, _ layout: DialLayout) -> Ring? {
        let polar = dialPolar(point, layout)
        if editing != nil, Self.languageBand.contains(polar.radius) { return .language }
        if Self.letterBand.contains(polar.radius), abs(polar.angle) < Self.letterBandSweep { return .letter }
        return nil
    }

    private func beginRingDrag(_ ring: Ring, at point: CGPoint, _ layout: DialLayout) {
        ringGeneration += 1
        let order = DialLanguage.dialOrder
        var start = CGFloat(activeLanguage.letterIndex)
        var index = DialLanguage.index(of: activeLanguage)
        // 还在转的时候按上来：停在眼前转到的地方，从那里接着拖。
        let drawn = spin.drawn, isSpinning = abs(drawn - displayIndex) > 0.01 || letterDrag != nil
        if isSpinning {
            index = ((Int(drawn.rounded()) % order.count) + order.count) % order.count
            let turn = letterDrag == nil ? LetterRows.row(at: Double(spin.drawnLetter)) : letterTurn
            start = CGFloat(LetterRows.place(of: Double(spin.drawnLetter), in: turn))
            letterTurn = turn
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                position = drawn
                drag = 0
                letterDrag = ring == .letter ? start : nil
            }
        }
        if !isSpinning { letterTurn = LetterRows.row(at: Double(DialLanguage.letterPosition(at: position))) }
        let gear = LetterGear(letters: order.map(\.letterIndex), enabled: order.map { $0.isEnabled(in: enabledLanguages) }, current: index)
        ringDrag = RingDrag(ring: ring, side: editing ?? .target,
                            last: dialPolar(point, layout).angle,
                            startRotation: nameRotation,
                            startLetter: start,
                            startPosition: nearest(index),
                            startIndex: index,
                            gear: gear,
                            lead: isSpinning ? drawn - nearest(index) - CGFloat(gear.index(at: Double(start))) + CGFloat(index) : 0)
        lastMarker = Int(displayIndex.rounded())
        lastLetterMarker = Int(start.rounded())
        if ring == .letter, editing == nil {
            withAnimation(openMotion) { editing = .target }
        }
    }

    private func trackRingDrag(to point: CGPoint, _ layout: DialLayout) {
        guard var state = ringDrag else { return }
        let angle = dialPolar(point, layout).angle
        let step = Self.wrapDegrees(angle - state.last)
        state.last = angle
        state.acc += step
        state.moved += abs(step)
        ringDrag = state
        guard state.moved >= Self.tapThreshold else { return }
        touch.moved()
        if editing == .neither {
            aim()
            state.side = .target
            ringDrag = state
        }
        switch state.ring {
        case .language:
            // 手指顺时针转多少度，语言名就顺时针转多少度，也就是选中转角减少这么多。
            drag = NameTrack.index(atDegrees: state.startRotation - state.acc) - position
            tickIfNeeded()
        case .letter:
            var w = state.startLetter - state.acc / DialLayout.letterStep
            if w < 0 { w *= 0.35 }
            if w > 25 { w = 25 + (w - 25) * 0.35 }
            // 靠近整格时走得慢、过半后快，手上有一格一格的感觉。
            let whole = w.rounded()
            let fraction = w - whole
            w = whole + fraction * abs(fraction) * 2
            letterDrag = w
            // 外圈同时跟着转，松手前就看得到会落在哪种语言（2026-12-25 Ralph 定）。
            let lead = state.lead * max(0, 1 - abs(state.acc) / DialLayout.letterStep)
            drag = state.startPosition + CGFloat(state.gear.index(at: Double(w))) - CGFloat(state.startIndex) + lead - position
            let marker = min(25, max(0, Int(w.rounded())))
            if marker != lastLetterMarker {
                lastLetterMarker = marker
                Hand.tick(.letter)
            }
        }
    }

    /// 外圈松手：吸到最近的语言；停在没开通的语言上时，顺着拖动方向跳到下一种已开通的。
    private func settleLanguageDrag() {
        let raw = position + drag
        let direction = drag < 0 ? -1 : 1
        let landed = Int(raw.rounded())
        let targetIndex = DialLanguage.enabledIndex(from: landed, direction: direction, enabled: enabledLanguages) ?? landed
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            position = raw
            drag = 0
        }
        withAnimation(LT.Motion.letter(reduceMotion)) {
            position = CGFloat(targetIndex)
        }
        // 顺势跳到下一种已开通的语言时补一下；对调有自己的震动。
        if !apply(index: targetIndex), targetIndex != lastMarker { Hand.tick() }
    }

    /// 字母环松手：选这个字母下的第一种语言（空字母规则同点按），字母环和外圈一起转到位，
    /// 转完再把字母环交回给语言（那时两边位置相同，不会跳）。
    private func settleLetterDrag(at index: Int) {
        let letter = Character(UnicodeScalar(UInt8(65 + index)))
        let first = DialLanguage.first(startingAt: letter, enabled: enabledLanguages, current: activeLanguage)
        // 拖出去又拖回原来的字母：还是原来那种，不换成这个字母下的第一种。
        let landed = first.letterIndex == activeLanguage.letterIndex ? activeLanguage : first
        let languageIndex = DialLanguage.index(of: landed)
        let generation = ringGeneration
        // 外圈已经跟到附近了，从那里接着走到位。
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            position += drag
            drag = 0
        }
        withAnimation(LT.Motion.letter(reduceMotion)) {
            letterDrag = CGFloat(landed.letterIndex)
            position = nearest(languageIndex)
        } completion: {
            if ringGeneration == generation { letterDrag = nil }
        }
        if landed != activeLanguage { apply(index: languageIndex) }
    }

    /// 角度差折到 (−180, 180]，手指越过正下方时不会突然跳一圈。
    private static func wrapDegrees(_ degrees: CGFloat) -> CGFloat {
        var value = degrees.truncatingRemainder(dividingBy: 360)
        if value > 180 { value -= 360 }
        if value <= -180 { value += 360 }
        return value
    }

    private func tickIfNeeded() {
        let marker = Int(displayIndex.rounded())
        if marker != lastMarker {
            // 换了字母的那一格重一点，手上数得出过了几个字母。
            let isLetter = DialLanguage.at(marker).letterIndex != DialLanguage.at(lastMarker).letterIndex
            lastMarker = marker
            Hand.tick(isLetter ? .letter : .dial)
        }
    }

    /// 没点过哪一边就直接转、直接选：改的是右边，这一刻亮起来。
    private func aim() {
        guard editing == .neither else { return }
        withAnimation(openMotion) { editing = .target }
    }

    private func nudge(by step: Int) {
        aim()
        let start = Int(position.rounded()) + step
        guard let next = DialLanguage.enabledIndex(from: start, direction: step, enabled: enabledLanguages) else { return }
        withAnimation(LT.Motion.letter(reduceMotion)) { position = CGFloat(next) }
        if !apply(index: next) { Hand.tick() }
    }

    private func select(_ language: DialLanguage) {
        guard languagesEnabled, language.isEnabled(in: enabledLanguages) else { return }
        aim()
        let index = DialLanguage.index(of: language)
        withAnimation(LT.Motion.letter(reduceMotion)) { position = nearest(index) }
        if !apply(index: index) { Hand.tick() }
    }

    private func jump(toLetterIndex index: Int) {
        guard languagesEnabled else { return }
        // 弧形上点字母：语言环长出来，看得到选中了哪种。
        if editing == nil { withAnimation(openMotion) { editing = .target } }
        aim()
        let letter = Character(UnicodeScalar(65 + normalizedLetter(index))!)
        // 空字母落回当前语言所在的字母时保持不动；落到别的字母照常选那个字母下的第一种。
        let landed = DialLanguage.first(startingAt: letter, enabled: enabledLanguages, current: activeLanguage)
        guard landed != activeLanguage else { return }
        select(landed)
    }

    /// −25°、−12° 的字框高出 0.67pt，+12° 的越南语宽出 0.67pt。只收这三处。
    /// 这三处是对着中文设计稿量的，只认中文名；其他界面语言统一收 0.975。
    static func labelScale(_ language: DialLanguage) -> CGSize {
        switch language.displayName {
        case "印地语": return CGSize(width: 0.975, height: 0.948)
        case "印尼语": return CGSize(width: 0.975, height: 0.937)
        case "越南语": return CGSize(width: 0.985, height: 0.975)
        default: return CGSize(width: 0.975, height: 0.975)
        }
    }

    /// 选到对面那种语言时改成对调，返回 true：对调自己会震，调用方不再震一下。
    @discardableResult
    private func apply(index: Int) -> Bool {
        let language = DialLanguage.at(index)
        switch editing {
        case .source:
            guard language != source else { return false }
            if language == target { swap(); return true }
            source = language
        case .target, .neither, nil:
            guard language != target else { return false }
            if language == source { swap(); return true }
            target = language
        }
        return false
    }

    private func tap(_ side: DialSide) {
        guard languagesEnabled else { return }
        if editing == nil {
            withAnimation(openMotion) { editing = side }
            Hand.press()
        } else if editing == side {
            withAnimation(openMotion) { editing = nil }
        } else {
            withAnimation(openMotion) { editing = side }
            Hand.tick()
        }
    }

    private func swap() {
        guard languagesEnabled else { return }
        let newSource = target
        let newTarget = source
        Hand.play(.swap)
        let active = editing == .source ? newSource : newTarget
        withAnimation(LT.Motion.swap(reduceMotion)) {
            source = newSource
            target = newTarget
            iconAngle += 180
            drag = 0
            position = nearest(DialLanguage.index(of: active))
        }
    }

    private func normalizedLetter(_ index: Int) -> Int {
        ((index % 26) + 26) % 26
    }
}

/// 这一次触摸已经把环拖动了，松手时带出来的那一下点按不算。变了不用重画，所以不用 @State 的值。
@MainActor
private final class DialTouch {
    /// 按下过几次。
    var downs = 0
    /// 手指都离开了。
    var isAway = true
    /// 这一次按下已经收过尾：迟来的移动、松手都不再算。
    var isSettled = false
    /// 正在拖的这一次从哪起手；替它收了尾、它自己还没说完的记在 `orphan`：下一次点按可能被并进它里面，都不算。
    var start: CGPoint?
    var orphan: CGPoint?
    private var hasMoved = false
    /// 手指还在上面时是 nil。
    private var endedAt: Date?

    func began() {
        hasMoved = false
        endedAt = nil
    }

    func moved() {
        hasMoved = true
        endedAt = nil
    }

    func ended() {
        guard endedAt == nil else { return }
        endedAt = Date()
        #if DEBUG
        // 测试用：刚松手主线程就卡住，点按送来得晚。
        let stall = UserDefaults.standard.double(forKey: "LTDialStall")
        if hasMoved, stall > 0 { Thread.sleep(forTimeInterval: stall) }
        #endif
    }

    /// 点按跟着松手送来，主线程忙的时候会晚很多，所以不看过了多久：拖过以后的那一下就是松手带出来的，不算。
    /// 再点会先「按下」，不受影响。旁白、切换控制点按没有「按下」，松手过一会儿就放行。
    func takesTap() -> Bool {
        guard hasMoved else { return true }
        guard let endedAt else { return false }
        if UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning {
            return Date().timeIntervalSince(endedAt) > 0.35
        }
        hasMoved = false
        return false
    }
}

/// 测试用：`-LTDialLost YES` 当作手势没说松手；`-LTDialLog YES` 把几件事的先后写进文件。正式包里什么都不做。
@MainActor
private enum DialLog {
    #if DEBUG
    static let losesEnd = UserDefaults.standard.bool(forKey: "LTDialLost")
    private static let isOn = UserDefaults.standard.bool(forKey: "LTDialLog")
    private static let file = URL.documentsDirectory.appending(path: "dial.txt")
    private static var text = ((try? String(contentsOf: file, encoding: .utf8)) ?? "") + "\n"
    static func add(_ what: String) {
        guard isOn else { return }
        text += String(format: "%.3f%@ ", ProcessInfo.processInfo.systemUptime, what)
        try? Data(text.utf8).write(to: file)
    }
    #else
    static let losesEnd = false
    static func add(_ what: String) {}
    #endif
}

#if DEBUG
/// 测试用（`-LTDialCount YES`）：拖了几次、都收了尾。模拟器有时晚几秒才把触摸交给 App，没收到就量，量的是没动过的样子。
@MainActor
@Observable
private final class DialCount {
    static let shared = DialCount()
    static let isOn = UserDefaults.standard.bool(forKey: "LTDialCount")
    var ends = 0
}

private struct DialCountView: View {
    var body: some View {
        if DialCount.isOn {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel("dial")
                .accessibilityValue("\(DialCount.shared.ends)")
                .accessibilityIdentifier("debug.dial")
        }
    }
}
#endif

/// 只让转盘下半部接到拖动手势，问候语和菜单仍能点。
private struct DialBandShape: Shape {
    /// 只认语言名外沿以内的圆，圆外（两边的角落）算点在转盘外面。
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let unit = rect.width / DialLayout.pageWidth
        let radius = radius * unit
        return Path(ellipseIn: CGRect(x: DialLayout.nameCenter.x * unit - radius,
                                      y: DialLayout.nameCenter.y * unit - radius,
                                      width: radius * 2, height: radius * 2))
    }
}

/// 透明底板不接点击，只有居中的控件接。避免 `.position()` 把命中区铺满整屏。
/// 底栏也用它摆控件。
struct DialSpot<Content: View>: View {
    var center: CGPoint
    var board: CGSize
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            content()
                .fixedSize()
                .alignmentGuide(.leading) { dim in dim[HorizontalAlignment.center] - center.x }
                .alignmentGuide(.top) { dim in dim[VerticalAlignment.center] - center.y }
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }
}

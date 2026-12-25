import SwiftUI
import UIKit

/// 单向播报的语言转盘：外圈 27 种语言，内圈 A–Z 字母环，两者一起转。
/// 点两侧的语言代码打开转盘；再点正在编辑的一侧、或点问候语区域，就收起。
struct LanguageDial: View {
    @Binding var source: DialLanguage
    @Binding var target: DialLanguage
    @Binding var editing: DialSide?
    var languagesEnabled: Bool
    /// 后端开通的语言代码。没开通的照样显示，但画成灰色，点不了，拖动和点字母都跳过。
    var enabledLanguages: Set<String>
    /// 会话进行中（含已暂停）。
    var isRecording: Bool
    /// 已暂停：键上回到橙色圆点（Figma 21:6237，和待机一样），点一下继续。
    var isPaused: Bool
    /// 正在录音（胶囊「录音中」）时，键边缘的光按 `Breathing` 呼吸；已暂停、待机、只翻译不录音都没有光。
    var isBreathing: Bool
    /// 只给截图入口用：呼吸冻结在第几秒。
    var breathFrozenAt: Double?
    var onRecord: () -> Void
    var onArchive: () -> Void
    /// 点面对面键：主界面换成面对面底栏（466:32400）。
    var onFaceToFace: () -> Void
    /// 面对面对话中的面板：0 是一条底栏，1 是完整转盘，画面交给 `PanelFace`，按键由 `FaceToFaceBar` 画。
    /// 单向播报为 nil。
    var panel: CGFloat?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: CGFloat
    @State private var drag: CGFloat = 0
    @State private var swapProgress: CGFloat = 0
    @State private var iconAngle: Double = 0
    @State private var selectionTicks = 0
    @State private var swapTicks = 0
    @State private var modeTicks = 0

    init(source: Binding<DialLanguage>,
         target: Binding<DialLanguage>,
         editing: Binding<DialSide?>,
         languagesEnabled: Bool,
         enabledLanguages: Set<String>,
         isRecording: Bool,
         isPaused: Bool = false,
         isBreathing: Bool = false,
         breathFrozenAt: Double? = nil,
         onRecord: @escaping () -> Void,
         onArchive: @escaping () -> Void,
         onFaceToFace: @escaping () -> Void = {},
         panel: CGFloat? = nil) {
        _source = source
        _target = target
        _editing = editing
        self.languagesEnabled = languagesEnabled
        self.enabledLanguages = enabledLanguages
        self.isRecording = isRecording
        self.isPaused = isPaused
        self.isBreathing = isBreathing
        self.breathFrozenAt = breathFrozenAt
        self.onRecord = onRecord
        self.onArchive = onArchive
        self.onFaceToFace = onFaceToFace
        self.panel = panel
        let initial = editing.wrappedValue == .source ? source.wrappedValue : target.wrappedValue
        _position = State(initialValue: CGFloat(DialLanguage.index(of: initial)))
    }

    private var displayIndex: CGFloat { position + drag }
    private var activeLanguage: DialLanguage {
        switch editing {
        case .source: source
        case .target, nil: target
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = DialLayout(width: proxy.size.width, open: editing != nil)
            Group {
                if let panel {
                    panelFace(panel, layout)
                } else {
                    dial(layout)
                }
            }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .clipped()
                .contentShape(DialBandShape(isRound: panel != nil))
                .simultaneousGesture(dragGesture(layout))
        }
        .sensoryFeedback(.selection, trigger: selectionTicks)
        .sensoryFeedback(.impact(weight: .light), trigger: swapTicks)
        .sensoryFeedback(.impact(weight: .light), trigger: modeTicks)
        .onChange(of: anchoredIndex) { _, newIndex in
            guard drag == 0, abs(position - CGFloat(newIndex)) > 0.01 else { return }
            withAnimation(LT.Motion.letter(reduceMotion)) { position = CGFloat(newIndex) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("语言转盘")
        .accessibilityValue("\(source.displayName) 译成 \(target.displayName)")
        .accessibilityAdjustableAction { direction in
            guard languagesEnabled else { return }
            switch direction {
            case .increment: nudge(by: 1)
            case .decrement: nudge(by: -1)
            default: break
            }
        }
    }

    private var anchoredIndex: Int { DialLanguage.index(of: activeLanguage) }

    // MARK: - 画面

    /// 展开、收起面板用弹簧；单向播报的转盘仍是原来的曲线。
    private var openMotion: Animation {
        panel == nil ? LT.Motion.expand(reduceMotion) : LT.Motion.panel(reduceMotion)
    }

    private func panelFace(_ progress: CGFloat, _ layout: DialLayout) -> some View {
        PanelFace(progress: progress,
                  position: displayIndex,
                  letter: letterDrag ?? DialLanguage.letterPosition(at: displayIndex),
                  iconAngle: iconAngle,
                  unit: layout.unit,
                  source: source,
                  target: target,
                  editing: editing,
                  languagesEnabled: languagesEnabled,
                  enabledLanguages: enabledLanguages,
                  onSelect: { select($0) },
                  onLetter: { jump(toLetterIndex: $0) },
                  onSide: { tap($0) },
                  onSwap: { swap() },
                  onClose: {
                      guard languagesEnabled else { return }
                      withAnimation(openMotion) { editing = nil }
                  })
    }

    private func dial(_ layout: DialLayout) -> some View {
        let board = layout.s(DialLayout.pageHeight)
        let boardSize = CGSize(width: layout.width, height: board)
        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                paintChrome(context, layout)
                if layout.open { paintTicks(context, layout) }
                if layout.open { paintPointer(context, layout) }
            }
            .frame(width: layout.width, height: board)
            .allowsHitTesting(false)
            if editing != nil {
                languageNames(layout)
                selectedName(layout)
            }
            letterRing(layout)
            // 按左右两侧区分视图：交换时胶囊留在原位，只换里面的语言（Ralph 2026-12-16）。
            // 以前按语言区分，SwiftUI 会把 CHN 从左边整个移到右边，看起来像两个按钮对调了位置。
            ForEach([DialSide.source, .target], id: \.self) { side in
                codeChip(layout, language: side == .source ? source : target, side: side)
            }
            swapButton(layout)
            modeButton(layout, left: true)
            modeButton(layout, left: false)
            cornerButton(layout, center: DialLayout.record, isRecord: true)
            cornerButton(layout, center: DialLayout.archive, isRecord: false)
        }
        .frame(width: boardSize.width, height: boardSize.height, alignment: .topLeading)
    }

    /// 把控件中心放到画板坐标上。命中区域只有控件本身，不用 `.position()`（那会铺满父层）。
    private func spot<V: View>(_ point: CGPoint, _ layout: DialLayout, @ViewBuilder _ content: @escaping () -> V) -> some View {
        DialSpot(center: point,
                 board: CGSize(width: layout.width, height: layout.s(DialLayout.pageHeight)),
                 content: content)
    }

    /// 圆盘、缺口、按键槽都在固定 393 画板里画，大圆超出屏幕的部分由外层裁掉。
    private func paintChrome(_ context: GraphicsContext, _ layout: DialLayout) {
        let dial = Path(ellipseIn: CGRect(
            x: layout.s(DialLayout.dialCenter.x - DialLayout.dialRadiusX),
            y: layout.s(DialLayout.dialCenter.y - DialLayout.dialRadiusY),
            width: layout.s(DialLayout.dialRadiusX * 2),
            height: layout.s(DialLayout.dialRadiusY * 2)))
        context.fill(dial, with: .color(LT.Color.sheet))

        for center in [DialLayout.leftNotch, DialLayout.rightNotch] {
            let d = layout.s(DialLayout.notchRadius * 2)
            let notch = Path(ellipseIn: CGRect(x: layout.s(center.x) - d / 2,
                                               y: layout.s(center.y) - d / 2,
                                               width: d, height: d))
            context.fill(notch, with: .color(LT.Color.well))
        }

        // 按键槽用导出的贝塞尔，盒子在 (74.55, 652.84)。圆头线宽 76.088。
        let slot = SVGPath.parse("M38.0451 68.599C61.7413 48.856 91.6084 38.0442 122.451 38.0442C153.295 38.0442 183.162 48.856 206.858 68.599")
        let placed = slot.applying(CGAffineTransform(scaleX: layout.unit, y: layout.unit).translatedBy(x: 74.55, y: 652.84))
        context.stroke(placed,
                       with: .color(LT.Color.well),
                       style: StrokeStyle(lineWidth: layout.s(DialLayout.slotWidth), lineCap: .round, lineJoin: .round))
    }

    /// 348 根等长刻度，间距 1.0345°，没有长短交替。
    private func paintTicks(_ context: GraphicsContext, _ layout: DialLayout) {
        let count = 348
        let shift = nameRotation
        for index in 0..<count {
            var angle = CGFloat(index) * DialLayout.tickPitch - shift
            while angle > 180 { angle -= 360 }
            while angle < -180 { angle += 360 }
            var path = Path()
            path.move(to: layout.polar(DialLayout.tickCenter, DialLayout.tickInner, angle))
            path.addLine(to: layout.polar(DialLayout.tickCenter, DialLayout.tickOuter, angle))
            context.stroke(path,
                           with: .color(LT.Color.disabled),
                           style: StrokeStyle(lineWidth: layout.s(DialLayout.tickWidth), lineCap: .butt))
        }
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

    private func languageNames(_ layout: DialLayout) -> some View {
        let selected = Int(displayIndex.rounded())
        let here = nameRotation
        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: layout.width, height: layout.s(DialLayout.pageHeight))
                .allowsHitTesting(false)
            // 选中的那个在胶囊里，不在弧上再画一遍。
            ForEach(Array((selected - 6)...(selected + 6)), id: \.self) { index in
                let angle = NameTrack.degrees(at: CGFloat(index)) - here
                let visibility = Self.nameVisibility(angle)
                if index != selected, visibility > 0 {
                    arcName(layout, language: DialLanguage.at(index), angle: angle, visibility: visibility)
                }
            }
        }
        .frame(width: layout.width, height: layout.s(DialLayout.pageHeight), alignment: .topLeading)
    }

    /// 一个语言名：逐字沿弧摆（设计稿的 textPath），整行中点在 `angle`。
    /// 字本身不接点击；另放一块沿切线的透明条接点按和读屏。
    @ViewBuilder
    private func arcName(_ layout: DialLayout, language: DialLanguage, angle: CGFloat, visibility: Double) -> some View {
        let usable = language.isEnabled(in: enabledLanguages)
        let size = layout.s(Self.nameSize)
        let arc = Self.nameArc(language, size: size)
        let radius = DialLayout.nameRadius
        let screenRadius = layout.s(radius)
        let shown = visibility > 0.5
        ForEach(Array(arc.glyphs.enumerated()), id: \.offset) { item in
            let glyphAngle = angle + item.element.offset / screenRadius * 180 / .pi
            Text(item.element.text)
                .font(LTFont.hanFixed(size, .bold))
                // 没开通：只换成 text/disabled（#4A4946），字号、位置不变。
                .foregroundStyle(usable ? LT.Color.secondary : LT.Color.disabled)
                .fixedSize()
                // 黑体在这个字号上会偏大一档，收到 0.975 后墨迹框落进画板 0.5pt。
                .scaleEffect(Self.labelScale(language))
                .rotationEffect(.degrees(glyphAngle))
                .position(layout.polar(DialLayout.nameCenter, radius, glyphAngle))
                .opacity(visibility)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        if shown {
            spot(layout.polar(DialLayout.nameCenter, radius, angle), layout) {
                Color.clear
                    .frame(width: arc.length, height: layout.s(22))
                    .contentShape(Rectangle())
                    .rotationEffect(.degrees(angle))
                    .onTapGesture { select(language) }
                    .accessibilityElement()
                    .accessibilityLabel(language.displayName)
                    .accessibilityValue(usable ? "" : "未开通")
                    .accessibilityAddTraits(.isButton)
            }
        }
    }

    private func selectedName(_ layout: DialLayout) -> some View {
        let language = DialLanguage.at(Int(displayIndex.rounded()))
        // 高度和左右留白沿用英语胶囊；宽度跟着全文走，不截断。中心仍在指针正上方。
        return spot(layout.p(DialLayout.namePill.x, DialLayout.namePill.y), layout) {
            Text(language.displayName)
                .font(LTFont.hanFixed(layout.s(12.3), .bold))
                .foregroundStyle(LT.Color.onLight)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, layout.s(8.19))
                .frame(height: layout.s(22.97))
                .background(Capsule().fill(LT.Color.icon))
                .contentShape(Capsule())
                .accessibilityIdentifier("dial.selectedLanguage")
                .accessibilityLabel(language.displayName)
                .accessibilityAddTraits(.isSelected)
                .onTapGesture {
                    guard languagesEnabled else { return }
                    withAnimation(LT.Motion.expand(reduceMotion)) { editing = nil }
                }
        }
    }

    /// 细杆在上，三角尖朝上、底边在 y 608.9。
    private func paintPointer(_ context: GraphicsContext, _ layout: DialLayout) {
        // 532 组件本地坐标。显式换算，避免矩阵乘法把平移和缩放的顺序弄反。
        func place(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            layout.p((x + 258) * 0.738722, (y + 752) * 0.738722 - 4.626)
        }
        var path = Path()
        path.move(to: place(7, 34))
        path.addLine(to: place(9, 34))
        path.addLine(to: place(9, 68))
        path.addLine(to: place(16, 78.5))
        path.addLine(to: place(0, 78.5))
        path.addLine(to: place(7, 68))
        path.closeSubpath()
        context.fill(path, with: .color(LT.Color.accent))
    }

    private func letterRing(_ layout: DialLayout) -> some View {
        // 拖字母环时字母环自己转（`letterDrag`），外圈等松手再跟过去；平时跟着当前语言的首字母。
        let letterPos = letterDrag ?? DialLanguage.letterPosition(at: displayIndex)
        // 不绕回：Y 旁边是 Z，不再把 A、B 接到 Z 后面。
        let selected = min(25, max(0, Int(letterPos.rounded())))
        let box = layout.s(29.549)
        let boardH = layout.s(DialLayout.pageHeight)
        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: layout.width, height: boardH)
                .allowsHitTesting(false)
            ForEach(0..<26, id: \.self) { index in
                let delta = CGFloat(index) - letterPos
                let angle = delta * DialLayout.letterStep
                // 最外一档放到 ±4，V 旁边才能点到 Z。不把 Z 再绕回 A。
                if abs(delta) > 0.45, abs(delta) <= 4.15 {
                    let point = layout.polar(DialLayout.letterCenter, DialLayout.letterRadius, angle)
                    let glyph = letterString(index)
                    Button {
                        jump(toLetterIndex: index)
                    } label: {
                        Text(glyph)
                            .font(LTFont.soraFixed(layout.s(layout.open ? 10.34 : 11), .bold))
                            .foregroundStyle(LT.Color.placeholder)
                            .opacity(letterOpacity(abs(delta)))
                            .frame(width: box, height: box)
                    }
                    .buttonStyle(.plain)
                    .frame(width: box, height: box)
                    .contentShape(Rectangle())
                    .fixedSize()
                    .rotationEffect(.degrees(angle))
                    .offset(x: point.x - box / 2, y: point.y - box / 2)
                    .accessibilityIdentifier("dial.letter.\(glyph)")
                    .accessibilityLabel(glyph)
                }
            }
            let chip = layout.s(DialLayout.letterChipSize)
            let chipPoint = layout.p(DialLayout.letterChip.x, DialLayout.letterChip.y)
            Text(letterString(selected))
                .font(LTFont.soraFixed(layout.s(layout.open ? 10.34 : 11), .bold))
                .foregroundStyle(LT.Color.onLight)
                .frame(width: chip, height: chip)
                .background(Circle().fill(LT.Color.icon))
                .offset(x: chipPoint.x - chip / 2, y: chipPoint.y - chip / 2)
                .accessibilityIdentifier("dial.selectedLetter")
                .accessibilityLabel(letterString(selected))
                .accessibilityAddTraits(.isSelected)
        }
        .frame(width: layout.width, height: boardH, alignment: .topLeading)
    }

    private func letterOpacity(_ distance: CGFloat) -> Double {
        if distance < 0.5 { return 1 }
        if distance < 1.5 { return 0.75 }
        if distance < 2.5 { return 0.45 }
        if distance < 4.5 { return 0.15 }
        return 0
    }

    private func codeChip(_ layout: DialLayout, language: DialLanguage, side: DialSide) -> some View {
        let selected = editing == side
        let place = codePlace(side)
        let fontSize: CGFloat = selected ? 11.82 : 12.558
        return spot(layout.p(place.point.x, place.point.y), layout) {
            Text(language.code)
                .font(LTFont.soraFixed(layout.s(fontSize), .semibold))
                .tracking(layout.s(0.1477))
                .foregroundStyle(selected ? LT.Color.onLight : LT.Color.archiveSecondary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, layout.s(selected ? 10.84 : 0))
                .frame(height: layout.s(selected ? 23.64 : 20))
                // 未选中的 CHN / USA 墨迹比画板大约 0.67pt，绕中心收到 0.975。
                .scaleEffect(selected ? 1 : 0.975)
                .background {
                    if selected {
                        ZStack {
                            Capsule().fill(LT.Color.primaryButton)
                            Capsule().strokeBorder(LT.Color.accent, lineWidth: layout.s(1.48))
                        }
                    }
                }
                .rotationEffect(.degrees(place.rotation))
                .contentShape(Capsule())
                .onTapGesture { tap(side) }
                .accessibilityIdentifier(side == .source ? "dial.sourceCode" : "dial.targetCode")
                .accessibilityLabel(language.code)
                .accessibilityAddTraits(selected ? .isSelected : AccessibilityTraits())
        }
    }

    /// 静止时 CHN −50°、USA +50°。对调时两边对换，截图时 swapProgress 为 0。
    private func codePlace(_ side: DialSide) -> (point: CGPoint, rotation: CGFloat) {
        // 源语言选中时留在左边（以前误用 usaPill，点 CHN 会飞到右边和 USA 叠在一起）。
        let sourcePoint = editing == .source ? DialLayout.chnPill : DialLayout.chn
        let targetPoint = editing == .target ? DialLayout.usaPill : DialLayout.usa
        let t = swapProgress
        if side == .source {
            return (mix(sourcePoint, targetPoint, t), -DialLayout.codeRotation + DialLayout.codeRotation * 2 * t)
        }
        return (mix(targetPoint, sourcePoint, t), DialLayout.codeRotation - DialLayout.codeRotation * 2 * t)
    }

    private func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    private func swapButton(_ layout: DialLayout) -> some View {
        spot(layout.p(DialLayout.swap.x, DialLayout.swap.y), layout) {
            Button(action: swap) {
                FigmaIcon.swap()
                    .frame(width: layout.s(DialLayout.swapSize), height: layout.s(DialLayout.swapSize))
                    .rotationEffect(.degrees(iconAngle))
                    .frame(width: layout.s(41.368), height: layout.s(41.368))
                    .contentShape(Circle())
            }
            .buttonStyle(LTPressStyle())
            .disabled(!languagesEnabled)
            .accessibilityIdentifier("dial.swap")
            .accessibilityLabel("交换源语言和目标语言")
        }
    }

    private func modeButton(_ layout: DialLayout, left: Bool) -> some View {
        // 转盘只在单向模式出现，选中的永远是左键。点右键换到面对面底栏。
        let selected = left
        // 导出的 viewBox 已是 393pt 尺寸（63.43 / 59.10），再乘屏幕宽 / 393。
        let side = left ? 63.4323 : 59.0977
        let center = CGPoint(x: left ? DialLayout.broadcast.x : DialLayout.faceToFace.x,
                             y: DialLayout.broadcast.y)
        return spot(layout.p(center.x, center.y), layout) {
            Button {
                guard !left else { return }
                modeTicks += 1
                onFaceToFace()
            } label: {
                Group {
                    if left {
                        FigmaIcon.BroadcastButton(showsRing: selected)
                    } else {
                        FigmaIcon.FaceToFaceButton(showsRing: selected)
                    }
                }
                .frame(width: layout.s(side), height: layout.s(side))
                .contentShape(Circle())
            }
            .buttonStyle(LTPressStyle())
            .accessibilityIdentifier(left ? "dial.mode.broadcast" : "dial.mode.facetoface")
            .accessibilityLabel(left ? "单向播报" : "面对面")
            .accessibilityAddTraits(selected ? .isSelected : AccessibilityTraits())
            .accessibilityHint(left ? "当前模式" : "切换到面对面")
        }
    }

    private func cornerButton(_ layout: DialLayout, center: CGPoint, isRecord: Bool) -> some View {
        spot(layout.p(center.x, center.y), layout) {
        Button(action: isRecord ? onRecord : onArchive) {
            ZStack {
                if isRecord {
                    RecordKeyFace(isLit: isBreathing,
                                  frozenAt: breathFrozenAt,
                                  unit: layout.s(1))
                } else {
                    Circle().fill(LT.Color.pressed)
                    FigmaIcon.folder()
                        .frame(width: layout.s(19.207), height: layout.s(19.207))
                }
            }
            .frame(width: layout.s(DialLayout.keyDiameter), height: layout.s(DialLayout.keyDiameter))
            .contentShape(Circle())
        }
        .buttonStyle(LTPressStyle())
        .accessibilityIdentifier(isRecord ? "dial.record" : "dial.archive")
        // 单向播报会话中，这个键是暂停 / 继续；结束走状态胶囊里的「结束并保存」。
        .accessibilityLabel(isRecord ? (isRecording ? (isPaused ? "继续翻译" : "暂停翻译") : "开始翻译") : "存档")
        }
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
        /// 上一帧手指的角度（0° 在正上方，顺时针为正）。
        var last: CGFloat
        /// 顺时针为正的累计转角。
        var acc: CGFloat = 0
        /// 来回转过的总角度，判断是不是点按。
        var moved: CGFloat = 0
        var startRotation: CGFloat
        var startLetter: CGFloat
    }

    @State private var ringDrag: RingDrag?
    /// 按下的位置不在任何一个环上：这次手势整个不理。
    @State private var dragRejected = false
    /// 拖字母环时字母环的位置（0 = A，25 = Z，可以略超出两头）。
    @State private var letterDrag: CGFloat?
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
            .onChanged { value in
                guard languagesEnabled, !dragRejected else { return }
                if ringDrag == nil {
                    guard let hit = ringUnder(value.startLocation, layout) else {
                        dragRejected = true
                        return
                    }
                    beginRingDrag(hit, at: value.startLocation, layout)
                }
                trackRingDrag(to: value.location, layout)
            }
            .onEnded { _ in
                dragRejected = false
                guard let state = ringDrag else { return }
                ringDrag = nil
                guard languagesEnabled else {
                    drag = 0
                    letterDrag = nil
                    return
                }
                let isTap = state.moved < Self.tapThreshold
                switch state.ring {
                case .language:
                    if isTap { drag = 0 } else { settleLanguageDrag() }
                case .letter:
                    if !isTap, let value = letterDrag {
                        settleLetterDrag(at: min(25, max(0, Int(value.rounded()))))
                    } else {
                        letterDrag = nil
                    }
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
        let start = CGFloat(activeLanguage.letterIndex)
        ringDrag = RingDrag(ring: ring,
                            last: dialPolar(point, layout).angle,
                            startRotation: nameRotation,
                            startLetter: start)
        lastMarker = Int(displayIndex.rounded())
        lastLetterMarker = activeLanguage.letterIndex
        if ring == .letter, editing == nil {
            withAnimation(LT.Motion.expand(reduceMotion)) { editing = .target }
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
            let marker = min(25, max(0, Int(w.rounded())))
            if marker != lastLetterMarker {
                lastLetterMarker = marker
                selectionTicks += 1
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
        apply(index: targetIndex)
    }

    /// 字母环松手：选这个字母下的第一种语言（空字母规则同点按），字母环和外圈一起转到位，
    /// 转完再把字母环交回给语言（那时两边位置相同，不会跳）。
    private func settleLetterDrag(at index: Int) {
        let letter = Character(UnicodeScalar(UInt8(65 + index)))
        let landed = DialLanguage.first(startingAt: letter, enabled: enabledLanguages, current: activeLanguage)
        let languageIndex = DialLanguage.index(of: landed)
        let generation = ringGeneration
        withAnimation(LT.Motion.letter(reduceMotion)) {
            letterDrag = CGFloat(landed.letterIndex)
            if landed != activeLanguage { position = CGFloat(languageIndex) }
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
            lastMarker = marker
            selectionTicks += 1
        }
    }

    private func nudge(by step: Int) {
        let start = Int(position.rounded()) + step
        guard let next = DialLanguage.enabledIndex(from: start, direction: step, enabled: enabledLanguages) else { return }
        withAnimation(LT.Motion.letter(reduceMotion)) { position = CGFloat(next) }
        apply(index: next)
        selectionTicks += 1
    }

    private func select(_ language: DialLanguage) {
        guard languagesEnabled, language.isEnabled(in: enabledLanguages) else { return }
        let index = DialLanguage.index(of: language)
        withAnimation(LT.Motion.letter(reduceMotion)) { position = CGFloat(index) }
        apply(index: index)
        selectionTicks += 1
    }

    private func jump(toLetterIndex index: Int) {
        guard languagesEnabled else { return }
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

    private func apply(index: Int) {
        let language = DialLanguage.at(index)
        switch editing {
        case .source:
            guard language != source else { return }
            if language == target { swap(); return }
            source = language
        case .target, nil:
            guard language != target else { return }
            if language == source { swap(); return }
            target = language
        }
    }

    private func tap(_ side: DialSide) {
        guard languagesEnabled else { return }
        if editing == nil {
            withAnimation(openMotion) { editing = side }
            selectionTicks += 1
        } else if editing == side {
            withAnimation(openMotion) { editing = nil }
        } else {
            withAnimation(openMotion) { editing = side }
            selectionTicks += 1
        }
    }

    private func swap() {
        guard languagesEnabled else { return }
        let newSource = target
        let newTarget = source
        swapTicks += 1
        let active = editing == .source ? newSource : newTarget
        withAnimation(LT.Motion.swap(reduceMotion)) {
            source = newSource
            target = newTarget
            iconAngle += 180
            swapProgress = 0
            drag = 0
            position = CGFloat(DialLanguage.index(of: active))
        }
    }

    private func letterString(_ index: Int) -> String {
        String(UnicodeScalar(65 + normalizedLetter(index))!)
    }

    private func normalizedLetter(_ index: Int) -> Int {
        ((index % 26) + 26) % 26
    }
}

/// 只让转盘下半部接到拖动手势，问候语和菜单仍能点。
private struct DialBandShape: Shape {
    /// 只认语言名外沿以内的圆，圆外（两边的角落）算点在转盘外面。
    var isRound = false

    func path(in rect: CGRect) -> Path {
        if isRound {
            let unit = rect.width / DialLayout.pageWidth
            let radius: CGFloat = 296 * unit
            return Path(ellipseIn: CGRect(x: DialLayout.nameCenter.x * unit - radius,
                                          y: DialLayout.nameCenter.y * unit - radius,
                                          width: radius * 2, height: radius * 2))
        }
        return Path(CGRect(x: 0, y: rect.height * 0.58, width: rect.width, height: rect.height * 0.42))
    }
}

/// 透明底板不接点击，只有居中的控件接。避免 `.position()` 把命中区铺满整屏。
/// 面对面底栏也用它摆控件。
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

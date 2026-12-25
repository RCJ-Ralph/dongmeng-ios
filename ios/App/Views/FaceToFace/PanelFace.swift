import SwiftUI
import UIKit
import LiveTransCore

/// 面对面对话中的面板：一条底栏和完整转盘是同一个画面，按 `progress` 连续变形。
/// 每一帧都由四个数算出来，SwiftUI 只插值这四个数，所以圆弧、刻度、文字始终对得上。
/// 选语言的规则和拖动在 `LanguageDial`，按键在 `FaceToFaceBar`。
struct PanelFace: View, Animatable {
    /// 0 收起，1 展开。
    var progress: CGFloat
    /// 停在哪种语言（小数下标）。
    var position: CGFloat
    /// 字母条的位置（0 = A，25 = Z）。
    var letter: CGFloat
    /// 互换图标转过的角度。
    var iconAngle: Double

    let unit: CGFloat
    let source: DialLanguage
    let target: DialLanguage
    let editing: DialSide?
    let languagesEnabled: Bool
    let enabledLanguages: Set<String>
    let onSelect: (DialLanguage) -> Void
    let onLetter: (Int) -> Void
    let onSide: (DialSide) -> Void
    let onSwap: () -> Void
    let onClose: () -> Void

    typealias Pair = AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, Double>>
    var animatableData: Pair {
        get { Pair(AnimatablePair(progress, position), AnimatablePair(letter, iconAngle)) }
        set {
            progress = newValue.first.first
            position = newValue.first.second
            letter = newValue.second.first
            iconAngle = newValue.second.second
        }
    }

    private typealias D = DialLayout
    private typealias F = FaceToFaceLayout

    private var bend: PanelBend { PanelBend(progress) }
    private var isOpen: Bool { editing != nil }
    private var board: CGSize { CGSize(width: D.pageWidth * unit, height: D.pageHeight * unit) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: board.width, height: board.height)
                .allowsHitTesting(false)
            scrim
            chrome
            if progress > 0.02 {
                names
                selectedName
            }
            letters
            code(.source)
            code(.target)
            if progress > 0.02 {
                swapButton
            }
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }

    // MARK: - 底

    /// 语言名直接排在页面底色上。这块底色跟着弧顶一起升，字幕先淡掉，名字才出来。
    private var scrim: some View {
        LinearGradient(stops: [.init(color: LT.Color.page.opacity(0), location: 0),
                               .init(color: LT.Color.page, location: 0.27),
                               .init(color: LT.Color.page, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(width: board.width, height: 230 * unit)
            .offset(y: (486 + 108 * (1 - min(1, bend.progress))) * unit)
            .opacity(bend.ramp(0, 0.3))
            .allowsHitTesting(false)
    }

    /// 只画 560 以下，每帧少画一半以上的面积。
    private static let chromeTop: CGFloat = 560

    private var chrome: some View {
        Canvas { context, _ in
            var board = context
            board.scaleBy(x: unit, y: unit)
            board.translateBy(x: 0, y: -Self.chromeTop)
            paintSheet(board)
            paintSlot(board)
            if bend.progress > 0.02 {
                paintTicks(board)
                paintPointer(board)
            }
        }
        .frame(width: board.width, height: (D.pageHeight - Self.chromeTop) * unit)
        .offset(y: Self.chromeTop * unit)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 顶点在 `(centerX, top)`、半弦长 `half`、拱高 `sag` 的一段弧，从左到右。
    private static func addArch(_ path: inout Path, centerX: CGFloat, top: CGFloat, half: CGFloat, sag: CGFloat) {
        guard sag > 0.05 else {
            path.move(to: CGPoint(x: centerX - half, y: top + sag))
            path.addLine(to: CGPoint(x: centerX + half, y: top + sag))
            return
        }
        let radius = 1 / PanelBend.curvature(half: half, sag: sag)
        let sweep = Double(asin(min(1, half / radius)))
        path.addArc(center: CGPoint(x: centerX, y: top + radius),
                    radius: radius,
                    startAngle: .radians(-.pi / 2 - sweep),
                    endAngle: .radians(-.pi / 2 + sweep),
                    clockwise: false)
    }

    /// 底栏上沿的两端几乎不动，中间鼓成圆盘；两边角上的深色圆从按键底下长出来。
    private func paintSheet(_ context: GraphicsContext) {
        var sheet = Path()
        Self.addArch(&sheet, centerX: D.pageWidth / 2, top: bend.top, half: D.pageWidth / 2, sag: bend.sag)
        sheet.addLine(to: CGPoint(x: D.pageWidth, y: D.pageHeight + 1))
        sheet.addLine(to: CGPoint(x: 0, y: D.pageHeight + 1))
        sheet.closeSubpath()
        context.fill(sheet, with: .color(LT.Color.sheet))

        let radius = bend.mix(30, D.notchRadius)
        for (key, notch) in [(F.record, D.leftNotch), (F.archive, D.rightNotch)] {
            let x = bend.mix(key.x, notch.x)
            let y = bend.mix(key.y, notch.y)
            let circle = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: circle), with: .color(LT.Color.well))
        }
    }

    /// 按键槽：直的胶囊弯成圆头弧。
    private func paintSlot(_ context: GraphicsContext) {
        var slot = Path()
        Self.addArch(&slot,
                     centerX: bend.mix(F.slot.x, D.slotCenter.x),
                     top: bend.mix(F.slot.y, 690.9),
                     half: bend.mix((F.slotWidth - F.slotHeight) / 2, 84.41),
                     sag: 30.55 * bend.progress)
        context.stroke(slot, with: .color(LT.Color.well),
                       style: StrokeStyle(lineWidth: bend.mix(F.slotHeight, D.slotWidth), lineCap: .round))
    }

    /// 刻度从弧沿长出来，展开后和转盘的刻度重合。
    private func paintTicks(_ context: GraphicsContext) {
        let curvature = bend.curvature(outward: 6 * bend.progress)
        let apex = CGPoint(x: D.tickCenter.x, y: bend.top - 7.4 * bend.progress)
        let half = D.tickLength / 2 * min(1, bend.progress)
        let pitch = D.tickRadius * D.tickPitch * .pi / 180
        let turn = LanguageDial.NameTrack.degrees(at: position) * .pi / 180 * D.tickRadius
        let phase = turn.truncatingRemainder(dividingBy: pitch)
        var ticks = Path()
        for index in -78...78 {
            let spot = PanelBend.spot(apex: apex, curvature: curvature, arc: CGFloat(index) * pitch - phase)
            guard spot.point.x > -4, spot.point.x < D.pageWidth + 4 else { continue }
            let angle = spot.degrees * .pi / 180
            let dx = sin(angle) * half
            let dy = -cos(angle) * half
            ticks.move(to: CGPoint(x: spot.point.x - dx, y: spot.point.y - dy))
            ticks.addLine(to: CGPoint(x: spot.point.x + dx, y: spot.point.y + dy))
        }
        var faded = context
        faded.opacity = Double(bend.ramp(0.05, 0.5))
        faded.stroke(ticks, with: .color(LT.Color.disabled), style: StrokeStyle(lineWidth: D.tickWidth, lineCap: .butt))
    }

    /// 指针以三角底边为根，从弧沿里长出来。
    private func paintPointer(_ context: GraphicsContext) {
        let x = D.pageWidth / 2
        let stem = D.pointerStemWidth / 2
        let base = D.pointerBaseWidth / 2
        var path = Path()
        path.move(to: CGPoint(x: -stem, y: D.pointerStemTop - D.pointerBase))
        path.addLine(to: CGPoint(x: stem, y: D.pointerStemTop - D.pointerBase))
        path.addLine(to: CGPoint(x: stem, y: D.pointerApex - D.pointerBase))
        path.addLine(to: CGPoint(x: base, y: 0))
        path.addLine(to: CGPoint(x: -base, y: 0))
        path.addLine(to: CGPoint(x: -stem, y: D.pointerApex - D.pointerBase))
        path.closeSubpath()
        var pointer = context
        pointer.opacity = Double(bend.ramp(0.1, 0.5))
        pointer.translateBy(x: x, y: D.pointerBase + bend.top - PanelBend.roundTop)
        let scale = bend.ramp(0.1, 0.95)
        pointer.scaleBy(x: scale, y: scale)
        pointer.fill(path, with: .color(LT.Color.accent))
    }

    // MARK: - 语言名

    private var nameOpacity: CGFloat { bend.ramp(0.3, 0.95) }
    private var nameApex: CGPoint {
        CGPoint(x: D.nameCenter.x, y: bend.top - bend.mix(13, 29.7))
    }

    private var names: some View {
        let selected = Int(position.rounded())
        let here = LanguageDial.NameTrack.degrees(at: position)
        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: board.width, height: board.height)
                .allowsHitTesting(false)
            ForEach(Array((selected - 6)...(selected + 6)), id: \.self) { index in
                let angle = LanguageDial.NameTrack.degrees(at: CGFloat(index)) - here
                let visibility = LanguageDial.nameVisibility(angle)
                if index != selected, visibility > 0 {
                    name(DialLanguage.at(index), angle: angle, visibility: visibility)
                }
            }
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
        .accessibilityHidden(!isOpen)
    }

    @ViewBuilder
    private func name(_ language: DialLanguage, angle: CGFloat, visibility: Double) -> some View {
        let usable = language.isEnabled(in: enabledLanguages)
        let label = LanguageDial.NameTrack.label(language)
        let curvature = bend.curvature(outward: 28.3)
        let arc = angle * LanguageDial.NameTrack.arcPerDegree
        let opacity = visibility * Double(nameOpacity)
        ForEach(Array(label.glyphs.enumerated()), id: \.offset) { item in
            let spot = PanelBend.spot(apex: nameApex, curvature: curvature, arc: arc + item.element.offset)
            Text(item.element.text)
                .font(LTFont.hanFixed(LanguageDial.nameSize * unit, .bold))
                .foregroundStyle(usable ? LT.Color.secondary : LT.Color.disabled)
                .fixedSize()
                .scaleEffect(LanguageDial.labelScale(language))
                .rotationEffect(.degrees(Double(spot.degrees)))
                .position(x: spot.point.x * unit, y: spot.point.y * unit)
                .opacity(opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        if visibility > 0.5 {
            let middle = PanelBend.spot(apex: nameApex, curvature: curvature, arc: arc)
            spot(middle.point) {
                Color.clear
                    .frame(width: label.length * unit, height: 22 * unit)
                    .contentShape(Rectangle())
                    .rotationEffect(.degrees(Double(middle.degrees)))
                    .onTapGesture { onSelect(language) }
                    .accessibilityElement()
                    .accessibilityLabel(language.displayName)
                    .accessibilityValue(usable ? "" : "未开通")
                    .accessibilityAddTraits(.isButton)
            }
        }
    }

    private var selectedName: some View {
        let language = DialLanguage.at(Int(position.rounded()))
        return spot(CGPoint(x: D.namePill.x, y: nameApex.y + 0.13)) {
            Text(language.displayName)
                .font(LTFont.hanFixed(12.3 * unit, .bold))
                .foregroundStyle(LT.Color.onLight)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8.19 * unit)
                .frame(height: 22.97 * unit)
                .background(Capsule().fill(LT.Color.icon))
                .contentShape(Capsule())
                .accessibilityIdentifier("dial.selectedLanguage")
                .accessibilityLabel(language.displayName)
                .accessibilityAddTraits(.isSelected)
                .onTapGesture(perform: onClose)
                .scaleEffect(bend.mix(0.8, 1))
        }
        .opacity(Double(nameOpacity))
        .accessibilityHidden(!isOpen)
    }

    // MARK: - 字母

    /// 间距一直是一个字母，只是从直的弯成弧。
    private var letters: some View {
        let box = 29.549 * unit
        let apex = CGPoint(x: bend.mix(F.letterX, D.letterCenter.x),
                           y: bend.mix(F.letterY, D.letterCenter.y - D.letterRadius))
        let curvature = bend.progress / D.letterRadius
        let step = bend.mix(F.letterPitch, D.letterRadius * D.letterStep * .pi / 180)
        let scale = bend.mix(1, 0.94)
        let prefix = isOpen ? "dial" : "f2f"
        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: board.width, height: board.height)
                .allowsHitTesting(false)
            ForEach(0..<26, id: \.self) { index in
                let delta = CGFloat(index) - letter
                let opacity = letterOpacity(abs(delta))
                if abs(delta) > 0.45, opacity > 0.005 {
                    let spot = PanelBend.spot(apex: apex, curvature: curvature, arc: delta * step)
                    let glyph = Self.glyph(index)
                    Button { onLetter(index) } label: {
                        Text(glyph)
                            .font(LTFont.soraFixed(F.letterSize * unit, .bold))
                            .foregroundStyle(LT.Color.placeholder)
                            .scaleEffect(scale)
                            .opacity(opacity)
                            .frame(width: box, height: box)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .rotationEffect(.degrees(Double(spot.degrees)))
                    .offset(x: spot.point.x * unit - box / 2, y: spot.point.y * unit - box / 2)
                    .accessibilityIdentifier("\(prefix).letter.\(glyph)")
                    .accessibilityLabel(glyph)
                }
            }
            chip(scale: scale, prefix: prefix)
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }

    private func chip(scale: CGFloat, prefix: String) -> some View {
        let glyph = Self.glyph(Int(letter.rounded()))
        let size = D.letterChipSize * unit
        let center = CGPoint(x: bend.mix(F.chip.x, D.letterChip.x), y: bend.mix(F.chip.y, D.letterChip.y))
        // 收起时字比圆片低 0.28，展开后两个中心重合。
        let nudge = (F.letterY - F.chip.y) * (1 - min(1, bend.progress))
        return Text(glyph)
            .font(LTFont.soraFixed(F.letterSize * unit, .bold))
            .foregroundStyle(LT.Color.onLight)
            .scaleEffect(scale)
            .offset(y: nudge * unit)
            .frame(width: size, height: size)
            .background(Circle().fill(LT.Color.icon))
            .offset(x: center.x * unit - size / 2, y: center.y * unit - size / 2)
            .accessibilityIdentifier("\(prefix).selectedLetter")
            .accessibilityLabel(glyph)
            .accessibilityAddTraits(.isSelected)
    }

    /// 最外一档（±4）只有转盘上有，跟着展开慢慢出来。
    private func letterOpacity(_ distance: CGFloat) -> Double {
        if distance < 1.5 { return 0.75 }
        if distance < 2.5 { return 0.45 }
        if distance < 3.5 { return 0.15 }
        if distance <= 4.15 { return 0.15 * Double(min(1, bend.progress)) }
        return 0
    }

    private static func glyph(_ index: Int) -> String {
        String(UnicodeScalar(UInt8(65 + min(25, max(0, index)))))
    }

    // MARK: - 两侧语言代码

    private static let codeFont = UIFont(name: LTFont.SoraWeight.semibold.name, size: FaceToFaceLayout.codeSize)

    private static func codeWidth(_ code: String) -> CGFloat {
        guard let codeFont else { return 32 }
        return (code as NSString).size(withAttributes: [.font: codeFont, .kern: FaceToFaceLayout.codeTracking]).width
    }

    /// 收起时左边以左缘、右边以右缘为准（同 `FaceToFaceBar.codeRow`），展开后落到转盘两侧。
    private func code(_ side: DialSide) -> some View {
        let language = side == .source ? source : target
        let selected = editing == side
        let width = Self.codeWidth(language.code)
        let flatX = side == .source
            ? F.codeLeading + F.codePadding + width * F.codeInkScale / 2
            : F.codeTrailing - F.codePadding - width / 2
        let round = side == .source
            ? (selected ? D.chnPill : D.chn)
            : (selected ? D.usaPill : D.usa)
        let center = CGPoint(x: bend.mix(flatX, round.x), y: bend.mix(F.codeCenterY, round.y))
        let turn = (side == .source ? -D.codeRotation : D.codeRotation) * bend.progress
        // 选中时转盘用 11.82 的字；同一行字只缩放，不换字号，途中不会跳。
        let scale = selected ? 11.82 / F.codeSize : bend.mix(F.codeInkScale, 0.975)
        let prefix = isOpen ? "dial" : "f2f"
        return spot(center) {
            Text(language.code)
                .font(LTFont.soraFixed(F.codeSize * unit, .semibold))
                .tracking(F.codeTracking * unit)
                .foregroundStyle(selected ? LT.Color.onLight : LT.Color.archiveSecondary)
                .lineLimit(1)
                .fixedSize()
                .scaleEffect(scale)
                .frame(width: (width * 11.82 / F.codeSize + 21.68) * unit, height: 23.64 * unit)
                .background {
                    ZStack {
                        Capsule().fill(LT.Color.primaryButton)
                        Capsule().strokeBorder(LT.Color.accent, lineWidth: 1.48 * unit)
                    }
                    .opacity(selected ? 1 : 0)
                }
                .animation(.easeOut(duration: 0.25), value: selected)
                .contentShape(Capsule())
                .onTapGesture { onSide(side) }
                .rotationEffect(.degrees(Double(turn)))
                .accessibilityIdentifier(side == .source ? "\(prefix).sourceCode" : "\(prefix).targetCode")
                .accessibilityLabel(language.code)
                .accessibilityAddTraits(selected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
        }
    }

    // MARK: - 互换

    private var swapButton: some View {
        spot(CGPoint(x: bend.mix(D.pageWidth / 2, D.swap.x), y: bend.mix(F.slot.y, D.swap.y))) {
            Button(action: onSwap) {
                FigmaIcon.swap()
                    .frame(width: D.swapSize * unit, height: D.swapSize * unit)
                    .rotationEffect(.degrees(iconAngle))
                    .frame(width: 41.368 * unit, height: 41.368 * unit)
                    .contentShape(Circle())
            }
            .buttonStyle(LTPressStyle())
            .disabled(!languagesEnabled)
            .scaleEffect(bend.mix(0.5, 1))
            .accessibilityIdentifier("dial.swap")
            .accessibilityLabel("交换源语言和目标语言")
        }
        .opacity(Double(bend.ramp(0.3, 0.95)))
        .accessibilityHidden(!isOpen)
    }

    private func spot<V: View>(_ point: CGPoint, @ViewBuilder _ content: @escaping () -> V) -> some View {
        DialSpot(center: CGPoint(x: point.x * unit, y: point.y * unit), board: board, content: content)
    }
}

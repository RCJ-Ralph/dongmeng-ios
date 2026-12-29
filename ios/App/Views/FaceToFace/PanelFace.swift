import SwiftUI
import UIKit
import LiveTransCore

/// 单向翻译和面对面共用的底部面板：一条底栏和完整转盘是同一个画面，按 `progress` 连续变形。
/// 每一帧都由五个数算出来，SwiftUI 只插值这五个数，所以圆弧、刻度、文字始终对得上。
/// 选语言的规则和拖动在 `LanguageDial`，按键在 `FaceToFaceBar`。
struct PanelFace: View, Animatable {
    /// 0 收起，1 展开。
    var progress: CGFloat
    /// 停在哪种语言（小数下标）。
    var position: CGFloat
    /// 字母条走到哪（0 = A，25 = Z，26 = 下一排的 A），见 `LetterRows`。
    var letter: CGFloat
    /// 手指拖着字母时定住的那一排；不拖时是 nil，走过一半自己换。
    var letterRow: Int?
    /// 互换图标转过的角度。
    var iconAngle: Double
    /// 语言环（刻度、指针、语言名）长出来多少。刚打开、刚切过来时只有弧形底，是 0；点开后到 1。
    var ring: CGFloat = 1

    let unit: CGFloat
    let source: DialLanguage
    let target: DialLanguage
    let editing: DialSide?
    /// 底是圆的：展开着，或者刚打开的弧形。
    let isRound: Bool
    let languagesEnabled: Bool
    let enabledLanguages: Set<String>
    let onSelect: (DialLanguage) -> Void
    /// 旁白在圆牌上上下划，见 `NameBelt`。
    var onNudge: ((Int) -> Void)?
    let onLetter: (Int) -> Void
    let onSide: (DialSide) -> Void
    let onSwap: () -> Void
    @Environment(\.modeKeysLock) private var modeKeysLock
    @Environment(\.modeStage) private var modeStage
    @Environment(\.keyStage) private var keyStage
    @Environment(\.duoStage) private var duoStage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    typealias Pair = AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, Double>>
    var animatableData: Pair {
        get { Pair(AnimatablePair(progress, position), AnimatablePair(AnimatablePair(letter, ring), iconAngle)) }
        set {
            progress = newValue.first.first
            position = newValue.first.second
            letter = newValue.second.first.first
            ring = newValue.second.first.second
            iconAngle = newValue.second.second
        }
    }

    private typealias D = DialLayout
    private typealias F = FaceToFaceLayout

    private var bend: PanelBend { PanelBend(progress) }
    private var isOpen: Bool { editing != nil }
    /// 弹簧可能略微超出 1。
    private var ringShown: CGFloat { min(1, max(0, ring)) }
    private var board: CGSize { CGSize(width: D.pageWidth * unit, height: D.pageHeight * unit) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: board.width, height: board.height)
                .allowsHitTesting(false)
            // 单向翻译的字幕自己在语言名上方淡掉，不用再压一层。
            if modeStage?.isFace != false { scrim }
            chrome
            // 弧形上没有语言环：藏着的时候不留在那里，免得看不见却点得到、旁白读得到。
            if progress > 0.02, ringShown > 0.005 {
                names.transition(.identity)
            }
            // 选语言交给展开的转盘，收成一条时不放字母条（2026-12-25 Ralph 定）。
            if progress > 0.02 {
                letters
            }
            Group {
                code(.source)
                code(.target)
            }
            .modifier(FocusFade(keys: keyStage))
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
            .opacity(bend.ramp(0, 0.3) * ringShown)
            .allowsHitTesting(false)
    }

    /// 只画 560 以下，每帧少画一半以上的面积。
    private static let chromeTop: CGFloat = 560

    private var chrome: some View {
        ZStack {
            if let duoStage {
                DuoMoving(duo: duoStage) { motion in chromeLayers(DuoBarPose(motion, dial: progress)) }
            } else {
                chromeLayers(DuoBarPose(DuoMotion(), dial: progress))
            }
        }
    }

    private func chromeLayers(_ duo: DuoBarPose) -> some View {
        ZStack {
            if let modeKeysLock {
                LockMoving(lock: modeKeysLock, side: .near) { motion in
                    chromeBoard(ModeMerge(out: motion.out, reduceMotion: reduceMotion), duo)
                }
            } else {
                chromeBoard(ModeMerge(out: 0, reduceMotion: reduceMotion), duo)
            }
        }
    }

    private func chromeBoard(_ merge: ModeMerge, _ duo: DuoBarPose) -> some View {
        Canvas { context, _ in
            var board = context
            board.scaleBy(x: unit, y: unit)
            board.translateBy(x: 0, y: -Self.chromeTop)
            paintSheet(board, duo)
            paintSlot(board, merge: merge, shift: duo.slotOffset)
            if bend.progress > 0.02, ringShown > 0.005 {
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
    private func paintSheet(_ context: GraphicsContext, _ duo: DuoBarPose) {
        var sheet = Path()
        Self.addArch(&sheet, centerX: D.pageWidth / 2, top: bend.top, half: D.pageWidth / 2, sag: bend.sag)
        sheet.addLine(to: CGPoint(x: D.pageWidth, y: D.pageHeight + 1))
        sheet.addLine(to: CGPoint(x: 0, y: D.pageHeight + 1))
        sheet.closeSubpath()
        context.fill(sheet, with: .color(LT.Color.sheet))

        let radius = bend.mix(30, D.notchRadius)
        for (key, notch, opacity) in [(F.record, D.leftNotch, duo.leftNotch), (F.archive, D.rightNotch, duo.rightNotch)] where opacity > 0.003 {
            let x = bend.mix(key.x, notch.x)
            let y = bend.mix(key.y, notch.y)
            let circle = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
            var faded = context
            faded.opacity = opacity
            faded.fill(Path(ellipseIn: circle), with: .color(LT.Color.well))
        }
    }

    /// 按键槽：直的胶囊弯成圆头弧。两枚模式键合成一枚时，右边那头跟着「面对面」键收过来，只剩一格。
    private func paintSlot(_ context: GraphicsContext, merge: ModeMerge, shift: CGFloat) {
        let left = 1.5 * merge.progress
        let right = 104.92 * merge.progress
        var faded = context
        faded.opacity = merge.opacity
        var slot = Path()
        Self.addArch(&slot,
                     centerX: bend.mix(F.slot.x, D.slotCenter.x) - (left + right) / 2 + shift,
                     top: bend.mix(F.slot.y, 690.9),
                     half: max(0.4, bend.mix((F.slotWidth - F.slotHeight) / 2, 84.41) + (left - right) / 2),
                     sag: 30.55 * bend.progress)
        faded.stroke(slot, with: .color(LT.Color.well),
                     style: StrokeStyle(lineWidth: bend.mix(F.slotHeight, D.slotWidth), lineCap: .round))
    }

    /// 刻度从弧沿长出来，展开后和转盘的刻度重合。
    private func paintTicks(_ context: GraphicsContext) {
        let curvature = bend.curvature(outward: 6 * bend.progress)
        let apex = CGPoint(x: D.tickCenter.x, y: bend.top - 7.4 * bend.progress)
        let half = D.tickLength / 2 * min(1, bend.progress) * ringShown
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
        let scale = bend.ramp(0.1, 0.95) * ringShown
        pointer.scaleBy(x: scale, y: scale)
        pointer.fill(path, with: .color(LT.Color.accent))
    }

    // MARK: - 语言名

    private var names: some View {
        NameBelt(bend: bend, position: position, unit: unit, enabledLanguages: enabledLanguages, onSelect: onSelect, onNudge: onNudge)
            .offset(y: 12 * (1 - ringShown) * unit)
            .opacity(Double(bend.ramp(0.3, 0.95) * ringShown))
            .accessibilityHidden(!isOpen)
    }

    // MARK: - 字母

    private var letters: some View {
        LetterBelt(bend: bend, letter: letter, row: letterRow ?? LetterRows.row(at: Double(letter)), isHeld: letterRow != nil,
                   unit: unit, fontSize: F.letterSize * bend.mix(1, 0.94),
                   prefix: isRound ? "dial" : "f2f", onLetter: onLetter)
            .opacity(Double(bend.ramp(0.25, 0.85)))
            .accessibilityHidden(!isRound)
    }

    // MARK: - 两侧语言代码

    private static let codeFont = UIFont(name: LTFont.SoraWeight.semibold.name, size: FaceToFaceLayout.codeSize)

    private static func codeWidth(_ code: String) -> CGFloat {
        guard let codeFont else { return 32 }
        return (code as NSString).size(withAttributes: [.font: codeFont, .kern: FaceToFaceLayout.codeTracking]).width
    }

    private static let nameFont = UIFont(name: LTFont.HanWeight.medium.name, size: FaceToFaceLayout.nameSize)

    static func nameWidth(_ name: String) -> CGFloat {
        guard let nameFont else { return FaceToFaceLayout.nameSize * CGFloat(name.count) }
        return (name as NSString).size(withAttributes: [.font: nameFont]).width
    }

    /// 收成一条时写完整的语言名，左边以左缘、右边以右缘为准；
    /// 展开时在途中换成三字母代码，落到转盘两侧（弧上放不下全名）。
    private func code(_ side: DialSide) -> some View {
        let language = side == .source ? source : target
        let selected = editing == side
        let width = Self.codeWidth(language.code)
        let nameWidth = Self.nameWidth(language.displayName)
        let flatX = side == .source
            ? F.codeLeading + F.codePadding + nameWidth / 2
            : F.codeTrailing - F.codePadding - nameWidth / 2
        let round = side == .source
            ? (selected ? D.chnPill : D.chn)
            : (selected ? D.usaPill : D.usa)
        let center = CGPoint(x: bend.mix(flatX, round.x), y: bend.mix(F.codeCenterY, round.y))
        let turn = (side == .source ? -D.codeRotation : D.codeRotation) * bend.progress
        // 选中时转盘用 11.82 的字；同一行字只缩放，不换字号，途中不会跳。
        let scale = selected ? 11.82 / F.codeSize : bend.mix(F.codeInkScale, 0.975)
        let prefix = isRound ? "dial" : "f2f"
        return spot(center) {
            Text(language.code)
                .font(LTFont.soraFixed(F.codeSize * unit, .semibold))
                .tracking(F.codeTracking * unit)
                .foregroundStyle(selected ? LT.Color.onLight : LT.Color.archiveSecondary)
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.opacity)
                .animation(LT.Motion.quick, value: language.code)
                // Sora 的行框中心比大写字母中心低，不补就偏上。
                .offset(y: F.codeSize * F.codeDrop * unit)
                .scaleEffect(scale)
                .opacity(Double(bend.ramp(0.2, 0.5)))
                .frame(width: (width * 11.82 / F.codeSize + 21.68) * unit, height: 23.64 * unit)
                .background {
                    ZStack {
                        Capsule().fill(LT.Color.primaryButton)
                        Capsule().strokeBorder(LT.Color.accent, lineWidth: 1.48 * unit)
                    }
                    .opacity(selected ? 1 : 0)
                }
                .overlay {
                    NameLabel(name: language.displayName, size: F.nameSize * unit)
                        .opacity(Double(1 - bend.ramp(0.02, 0.22)))
                }
                .animation(LT.Motion.appear, value: selected)
                .contentShape(Capsule())
                .onTapGesture { onSide(side) }
                .rotationEffect(.degrees(Double(turn)))
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier(side == .source ? "\(prefix).sourceCode" : "\(prefix).targetCode")
                .accessibilityLabel(language.displayName)
                // 弧上只放得下三字母代码；旁白读语言名，不逐个字母念。
                .accessibilityValue(isRound ? language.code : "")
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
            // 加在按键上：加在外面那层，旁白认到的就是整个屏幕。
            .accessibilityHidden(!isRound)
        }
        .modifier(ArrowGivesWay(stage: modeStage, panel: progress))
        .opacity(Double(bend.ramp(0.3, 0.95)))
    }

    private func spot<V: View>(_ point: CGPoint, @ViewBuilder _ content: @escaping () -> V) -> some View {
        DialSpot(center: CGPoint(x: point.x * unit, y: point.y * unit), board: board, content: content)
    }
}

import SwiftUI
import UIKit
import LiveTransCore

/// 面对面模式的底栏：空闲 `466:32400`，选语言 `21:15492`。坐标见 `FaceToFaceLayout`。
///
/// 语言顺序和字母规则跟转盘共用 `DialLanguage`：中文界面按拼音，英文界面按英文名；
/// 点没有语言的字母，跳到最近的有语言的字母。平直刻度尺不绕回。
/// 点两侧语言代码打开刻度尺；点正在改的那一侧收起，点另一侧换过去改它。
/// 点名称或字母选中。名称条、字母条都跟手拖（设计稿 `09_可交互演示/Full.dc.html` 的 down/move/up、ldown/lmove/lup，
/// 2026-12-06 Ralph 定：改成跟手，不再一次只挪一格）：
/// - 名称条按手指 1:1 平移，两头最多再拖出约 22pt，松手吸到最近的语言（没开通的顺着方向跳过）。
/// - 字母条每 29.37pt 一个字母，靠近整格走得慢，A、Z 两头有阻尼；松手选该字母下的第一种语言。收起时一拖就打开。
struct FaceToFaceBar: View {
    @Binding var source: DialLanguage
    @Binding var target: DialLanguage
    @Binding var editing: DialSide?
    var languagesEnabled: Bool
    /// 后端开通的语言代码。没开通的名称画成灰色，点不了，拖动和点字母都跳过。
    var enabledLanguages: Set<String>
    var isRecording: Bool
    /// 对话进行中，录音键边缘的光呼吸（2026-12-25 Ralph 定）。
    var isBreathing: Bool
    /// 只给截图入口用：呼吸冻结在第几秒。
    var breathFrozenAt: Double?
    var onRecord: () -> Void
    var onArchive: () -> Void
    /// 点单向播报键：回到语言转盘（设计稿注释：无动画）。
    var onBroadcast: () -> Void
    /// 对话期间存档键变成我方话筒；录音键和两个模式键位置不变（2026-12-25 Ralph 定）。
    /// 对方话筒在右上角，见 `MainView.conversationKey`。
    var inConversation: Bool
    /// 我方正在收音。
    var isTalking: Bool
    /// 对方正在说：一次只收一个人的音，我方话筒先变暗。
    var isOtherTalking: Bool
    /// 我方话筒正按着（含旁白的「轻点两下」）。
    var isHeld: Bool
    /// 我方话筒：true 为按下，false 为松开或中断。
    var onTalk: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 手指正按在展开的转盘上，这时不计时。
    @GestureState private var isTouchingDial = false
    /// 面板刚开始往回压，还没压平。
    @State private var panelLingers = false
    /// 刻度尺和字母条停在哪种语言上（`DialLanguage.dialOrder` 的下标，动画时是小数）。
    @State private var position: CGFloat
    @State private var selectionTicks = 0
    @State private var modeTicks = 0
    /// 拖名称条时停在哪（小数下标，可以略超出两头）。松手后交回 `position`。
    @State private var rulerDrag: CGFloat?
    /// 拖字母条时字母条的位置（0 = A，25 = Z，可以略超出两头）。
    @State private var letterDrag: CGFloat?
    @State private var dragBase: CGFloat = 0
    @State private var dragMarker = Int.min
    /// 新的一次拖动开始后，上一次松手动画的收尾不再动 `letterDrag`。
    @State private var dragGeneration = 0

    private typealias L = FaceToFaceLayout

    init(source: Binding<DialLanguage>,
         target: Binding<DialLanguage>,
         editing: Binding<DialSide?>,
         languagesEnabled: Bool,
         enabledLanguages: Set<String>,
         isRecording: Bool,
         isBreathing: Bool = false,
         breathFrozenAt: Double? = nil,
         onRecord: @escaping () -> Void,
         onArchive: @escaping () -> Void,
         onBroadcast: @escaping () -> Void,
         inConversation: Bool = false,
         isTalking: Bool = false,
         isOtherTalking: Bool = false,
         isHeld: Bool = false,
         onTalk: @escaping (Bool) -> Void = { _ in }) {
        _source = source
        _target = target
        _editing = editing
        self.languagesEnabled = languagesEnabled
        self.enabledLanguages = enabledLanguages
        self.isRecording = isRecording
        self.isBreathing = isBreathing
        self.breathFrozenAt = breathFrozenAt
        self.onRecord = onRecord
        self.onArchive = onArchive
        self.onBroadcast = onBroadcast
        self.inConversation = inConversation
        self.isTalking = isTalking
        self.isOtherTalking = isOtherTalking
        self.isHeld = isHeld
        self.onTalk = onTalk
        let initial = editing.wrappedValue == .source ? source.wrappedValue : target.wrappedValue
        _position = State(initialValue: CGFloat(DialLanguage.index(of: initial)))
    }

    private var activeLanguage: DialLanguage {
        editing == .source ? source : target
    }

    /// 对话中点开的是完整转盘；没在对话时仍是平直刻度尺（`21:15492`）。
    private var isExpanded: Bool { inConversation && editing != nil }
    private var showsRuler: Bool { !inConversation && editing != nil }

    /// 展开着结束对话：先压回一条，再换成平时的底栏。
    private var showsPanel: Bool { (inConversation || panelLingers) && !showsRuler }

    private var panelProgress: CGFloat {
        #if DEBUG || PREVIEW_BYPASS
        // 截图用：`-LTPanelProgress 0.4` 停在变形的半路。
        if let still = Self.stillProgress, inConversation { return still }
        #endif
        return isExpanded ? 1 : 0
    }

    #if DEBUG || PREVIEW_BYPASS
    private static let stillProgress: CGFloat? = {
        let value = UserDefaults.standard.double(forKey: "LTPanelProgress")
        return value > 0 ? CGFloat(value) : nil
    }()
    #endif

    private struct IdleKey: Equatable {
        var isExpanded: Bool
        var isTouching: Bool
        var editing: DialSide?
        var source: DialLanguage
        var target: DialLanguage
    }

    /// 碰一下、换一边、换了语言都重新计时。
    private var idleKey: IdleKey {
        IdleKey(isExpanded: isExpanded, isTouching: isTouchingDial, editing: editing, source: source, target: target)
    }

    private static var idleSeconds: Double {
        #if DEBUG || PREVIEW_BYPASS
        // 界面测试截图慢，用 `-LTPanelIdle 60` 放长。
        let override = UserDefaults.standard.double(forKey: "LTPanelIdle")
        if override > 0 { return override }
        #endif
        return L.panelIdle
    }

    private var anchoredIndex: Int { DialLanguage.index(of: activeLanguage) }
    private var lastIndex: Int { DialLanguage.dialOrder.count - 1 }
    private var clampedPosition: CGFloat { min(max(displayPosition, 0), CGFloat(lastIndex)) }
    /// 名称条实际停的位置：拖动中跟手，否则是 `position`。
    private var displayPosition: CGFloat { rulerDrag ?? position }

    var body: some View {
        GeometryReader { proxy in
            let u = proxy.size.width / L.pageWidth
            // 旁白的分组只框住底栏（打开选语言时到刻度尺顶），不盖住上面的字幕和按键。
            let top = isExpanded ? L.panelTop : (showsRuler ? L.rulerTop : L.barTop)
            content(u)
                .frame(width: proxy.size.width, height: (L.pageHeight - top) * u, alignment: .bottomLeading)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("面对面")
                .accessibilityValue("\(source.displayName) 和 \(target.displayName)")
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottomLeading)
        }
        .sensoryFeedback(.selection, trigger: selectionTicks)
        .sensoryFeedback(.impact(weight: .light), trigger: modeTicks)
        .onChange(of: anchoredIndex) { _, newIndex in
            withAnimation(LT.Motion.letter(reduceMotion)) { position = CGFloat(newIndex) }
        }
        .task(id: idleKey) {
            // 用旁白时不自动缩回，免得正在听的控件消失。
            guard isExpanded, !isTouchingDial, !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(Self.idleSeconds))
            guard !Task.isCancelled else { return }
            withAnimation(LT.Motion.panel(reduceMotion)) { editing = nil }
        }
        .task(id: isExpanded) {
            if isExpanded {
                panelLingers = true
            } else if panelLingers {
                try? await Task.sleep(for: .seconds(0.9))
                if !Task.isCancelled { panelLingers = false }
            }
        }
    }

    private func content(_ u: CGFloat) -> some View {
        let board = CGSize(width: L.pageWidth * u, height: L.pageHeight * u)
        // 录音键、话筒、模式键一直是同一枚，展开时跟着槽滑过去：按着话筒缩回面板，手势不会断。
        return ZStack(alignment: .topLeading) {
            // 对话开始和结束时两种画法换手，收起的样子一模一样，不加过渡。
            if showsPanel {
                dial(board: board)
                    .allowsHitTesting(isExpanded)
                    .transition(.identity)
            } else {
                flatRow(u, board: board)
                    .transition(.identity)
            }
            broadcastKey(u, board: board)
                .offset(slide(from: L.broadcast, to: DialLayout.broadcast, u))
            faceKey(u, board: board)
                .offset(slide(from: L.faceToFace, to: DialLayout.faceToFace, u))
            if inConversation, !isExpanded {
                expandArea(u, board: board)
            }
            recordKey(u, board: board)
                .offset(slide(from: L.record, to: DialLayout.record, u))
            archiveKey(u, board: board)
                .offset(slide(from: L.archive, to: DialLayout.archive, u))
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }

    private func slide(from: CGPoint, to: CGPoint, _ u: CGFloat) -> CGSize {
        CGSize(width: (to.x - from.x) * u * panelProgress, height: (to.y - from.y) * u * panelProgress)
    }

    /// 没在对话时的底栏：底板、按键槽、字母条、语言代码，选语言时还有刻度尺。
    private func flatRow(_ u: CGFloat, board: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                paintBar(context, u)
                paintSlot(context, u)
            }
            .frame(width: board.width, height: board.height)
            .allowsHitTesting(false)
            if showsRuler {
                ruler(u, board: board)
            }
            letterStrip(u, board: board)
            codeRow(u, board: board)
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }

    // MARK: - 对话中的面板

    /// 对话中点底栏的任何地方（录音键、话筒在它上面，不算）都展开转盘。
    private func expandArea(_ u: CGFloat, board: CGSize) -> some View {
        Color.clear
            .frame(width: board.width, height: L.barHeight * u)
            .contentShape(Rectangle())
            .onTapGesture { location in
                tap(location.x < L.panelSourceWidth * u ? .source : .target)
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
                     panel: panelProgress)
            .frame(width: board.width, height: board.height)
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .updating($isTouchingDial) { _, touching, _ in touching = true })
    }

    // MARK: - 底栏和按键槽

    private func paintBar(_ context: GraphicsContext, _ u: CGFloat) {
        let bar = CGRect(x: 0, y: L.barTop * u, width: L.pageWidth * u, height: L.barHeight * u)
        context.fill(Path(bar), with: .color(LT.Color.sheet))
    }

    private func paintSlot(_ context: GraphicsContext, _ u: CGFloat) {
        let slot = CGRect(x: (L.slot.x - L.slotWidth / 2) * u,
                          y: (L.slot.y - L.slotHeight / 2) * u,
                          width: L.slotWidth * u,
                          height: L.slotHeight * u)
        context.fill(Path(roundedRect: slot, cornerRadius: slot.height / 2), with: .color(LT.Color.well))
    }

    // MARK: - 刻度尺（选语言时）

    private func ruler(_ u: CGFloat, board: CGSize) -> some View {
        let order = DialLanguage.dialOrder
        let font = UIFont(name: LTFont.HanWeight.bold.name, size: L.nameSize * u)
        let widths = order.map {
            Self.textWidth($0.displayName, font: font, kern: L.nameTracking * u) + 2 * L.namePadding * u
        }
        let gap = L.nameGap * u
        var lefts: [CGFloat] = []
        var cursor: CGFloat = 0
        for width in widths {
            lefts.append(cursor)
            cursor += width + gap
        }
        let starts = lefts
        let centers = zip(starts, widths).map { $0 + $1 / 2 }
        // 停住的语言中心对准画板中线（指针）。拖过两头时按端上那一格的间距往外推。
        let shift = L.pageWidth / 2 * u - Self.center(at: displayPosition, centers: centers)
        let selected = Int(clampedPosition.rounded())
        let windowHeight = L.nameWindowHeight * u
        // 名称胶囊在 62 高的视窗里顶部留 8（532），换成 5.91。
        let pillTop = (L.nameCenterY - L.nameHeight / 2 - L.rulerTop) * u

        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                paintTicks(context, u)
                paintPointer(context, u)
            }
            .frame(width: board.width, height: board.height)
            .allowsHitTesting(false)

            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(width: board.width, height: windowHeight)
                ForEach(Array(order.enumerated()), id: \.element.id) { index, language in
                    namePill(language, selected: index == selected, width: widths[index], u: u)
                        .padding(.top, pillTop)
                        .frame(width: widths[index] + gap, height: windowHeight, alignment: .top)
                        .contentShape(Rectangle())
                        .onTapGesture { select(language) }
                        .offset(x: shift + starts[index] - gap / 2)
                }
            }
            .frame(width: board.width, height: windowHeight, alignment: .topLeading)
            .clipped()
            // 名称本身接点按；从名称上拖也要跟手，所以拖动和点按同时识别。
            .contentShape(Rectangle())
            .simultaneousGesture(nameDrag(centers: centers, u: u))
            .offset(y: L.rulerTop * u)
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }

    private func namePill(_ language: DialLanguage, selected: Bool, width: CGFloat, u: CGFloat) -> some View {
        Text(language.displayName)
            .font(LTFont.hanFixed(L.nameSize * u, .bold))
            .tracking(L.nameTracking * u)
            // 没开通：只换成 text/disabled（#4A4946），字号、宽度不变。
            .foregroundStyle(selected ? LT.Color.onLight
                             : (language.isEnabled(in: enabledLanguages) ? LT.Color.secondary : LT.Color.disabled))
            .lineLimit(1)
            .fixedSize()
            .frame(width: width, height: L.nameHeight * u)
            .background {
                if selected {
                    Capsule().fill(LT.Color.icon)
                }
            }
            .accessibilityIdentifier(selected ? "f2f.selectedLanguage" : "f2f.name.\(language.id)")
            .accessibilityLabel(language.displayName)
            .accessibilityValue(language.isEnabled(in: enabledLanguages) ? "" : "未开通")
            .accessibilityAddTraits(selected ? .isSelected : AccessibilityTraits())
    }

    /// 刻度带：等距短线，没有长短之分。
    private func paintTicks(_ context: GraphicsContext, _ u: CGFloat) {
        let width = L.tickWidth * u
        for index in 0..<L.tickCount {
            let x = CGFloat(index) * L.tickPitch * u
            let rect = CGRect(x: x - width / 2,
                              y: L.tickTop * u,
                              width: width,
                              height: (L.tickBottom - L.tickTop) * u)
            context.fill(Path(rect), with: .color(LT.Color.disabled))
        }
    }

    /// 单端指针：细杆在上，三角尖朝上，底边压在底栏顶上。整根一条矢量。
    private func paintPointer(_ context: GraphicsContext, _ u: CGFloat) {
        func place(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let p = L.from532(x + L.pointerOrigin.x, y + L.pointerOrigin.y)
            return CGPoint(x: p.x * u, y: p.y * u)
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

    // MARK: - 字母条

    private func letterStrip(_ u: CGFloat, board: CGSize) -> some View {
        let open = showsRuler
        let letterPos = letterDrag ?? DialLanguage.letterPosition(at: clampedPosition)
        let selectedLetter = min(25, max(0, Int(letterPos.rounded())))
        let baseX = open ? L.openLetterX : L.letterX
        let glyphY = (open ? L.openLetterY : L.letterY) * u
        let fontSize = (open ? L.openLetterSize : L.letterSize) * u
        let hitW = L.letterHit * u
        let hitH = (open ? L.openLetterHitHeight : L.letterHit) * u
        let bandHeight = L.openLetterHitHeight * u
        let bandCenter = (open ? L.openLetterY : L.chip.y) * u
        let chipCenter = open ? CGPoint(x: L.openLetterX, y: L.openLetterY) : L.chip
        let chip = L.chipSize * u

        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: board.width, height: board.height)
                .allowsHitTesting(false)
            // 整条字母带接拖动；字母会随拖动出现、消失，手势挂在不变的外层上，拖的过程不会断。
            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(width: board.width, height: bandHeight)
                    .contentShape(Rectangle())
                    .offset(y: bandCenter - bandHeight / 2)
                ForEach(0..<26, id: \.self) { index in
                    let delta = CGFloat(index) - letterPos
                    if abs(delta) > 0.45, abs(delta) < 3.5 {
                        let glyph = Self.letter(index)
                        Button {
                            jump(toLetter: index)
                        } label: {
                            Text(glyph)
                                .font(LTFont.soraFixed(fontSize, .bold))
                                .foregroundStyle(open ? LT.Color.archiveSecondary : LT.Color.placeholder)
                                .opacity(Self.letterOpacity(abs(delta)))
                                .frame(width: hitW, height: hitH)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .offset(x: (baseX + delta * L.letterPitch) * u - hitW / 2, y: glyphY - hitH / 2)
                        .accessibilityIdentifier("f2f.letter.\(glyph)")
                        .accessibilityLabel(glyph)
                    }
                }
            }
            .frame(width: board.width, height: board.height, alignment: .topLeading)
            .simultaneousGesture(letterDragGesture(u))
            Circle()
                .fill(LT.Color.icon)
                .frame(width: chip, height: chip)
                .offset(x: chipCenter.x * u - chip / 2, y: chipCenter.y * u - chip / 2)
                .allowsHitTesting(false)
            Text(Self.letter(selectedLetter))
                .font(LTFont.soraFixed(fontSize, .bold))
                .foregroundStyle(LT.Color.onLight)
                .frame(width: chip, height: hitH)
                .offset(x: chipCenter.x * u - chip / 2, y: glyphY - hitH / 2)
                .allowsHitTesting(false)
                .accessibilityIdentifier("f2f.selectedLetter")
                .accessibilityLabel(Self.letter(selectedLetter))
                .accessibilityAddTraits(.isSelected)
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }

    // MARK: - 两侧语言代码

    private func codeRow(_ u: CGFloat, board: CGSize) -> some View {
        let open = showsRuler
        let hit = L.codeHitHeight * u
        let centerY = (open ? L.codeOpenCenterY : L.codeCenterY) * u
        let trailing = (L.pageWidth - (open ? L.codeOpenTrailing : L.codeTrailing)) * u
        return HStack(spacing: 0) {
            codePill(source, side: .source, open: open, u: u, hit: hit)
            Spacer(minLength: 0)
            codePill(target, side: .target, open: open, u: u, hit: hit)
        }
        .padding(.leading, L.codeLeading * u)
        .padding(.trailing, trailing)
        .frame(width: board.width, height: hit)
        .offset(y: centerY - hit / 2)
    }

    private func codePill(_ language: DialLanguage, side: DialSide, open: Bool, u: CGFloat, hit: CGFloat) -> some View {
        let selected = open && editing == side
        // 选语言时两只胶囊都带 2（532）的描边位，没选中的那只描边透明。
        let border = open ? L.codeBorder * u : 0
        return Text(language.code)
            .font(LTFont.soraFixed(L.codeSize * u, .semibold))
            .tracking(L.codeTracking * u)
            .foregroundStyle(selected ? LT.Color.onLight : LT.Color.archiveSecondary)
            .lineLimit(1)
            .fixedSize()
            // 只在显示上缩字，布局宽度不变。左边以左缘为准，右边以中心为准。
            .scaleEffect(L.codeInkScale, anchor: side == .source ? UnitPoint.leading : UnitPoint.center)
            .padding(.horizontal, L.codePadding * u + border)
            .frame(height: (open ? L.codeOpenHeight : L.codeHeight) * u)
            .background {
                if selected {
                    ZStack {
                        Capsule().fill(LT.Color.primaryButton)
                        Capsule().strokeBorder(LT.Color.accent, lineWidth: L.codeBorder * u)
                    }
                    .padding(side == .target ? Edge.Set.leading : Edge.Set.trailing, L.codePillTrim * u)
                }
            }
            .frame(height: hit)
            .contentShape(Rectangle())
            .onTapGesture { tap(side) }
            .accessibilityIdentifier(side == .source ? "f2f.sourceCode" : "f2f.targetCode")
            .accessibilityLabel(language.code)
            .accessibilityAddTraits(selected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
    }

    // MARK: - 按键

    private func broadcastKey(_ u: CGFloat, board: CGSize) -> some View {
        DialSpot(center: CGPoint(x: L.broadcast.x * u, y: L.broadcast.y * u), board: board) {
            Button {
                modeTicks += 1
                onBroadcast()
            } label: {
                ModeKeyArt.broadcast
                    .frame(width: L.broadcastArt * u, height: L.broadcastArt * u)
                    .contentShape(Circle())
            }
            .buttonStyle(LTPressStyle())
            // 对话中不能换模式，先点录音键结束；样子不变。
            .disabled(inConversation)
            .accessibilityIdentifier("f2f.mode.broadcast")
            .accessibilityLabel("单向播报")
            .accessibilityHint("切换到单向播报")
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

    /// 录音键：管整段对话的开始和结束。键面见 `RecordKeyFace`（和单向转盘共用）。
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
            .accessibilityLabel(isRecording ? "停止翻译" : "开始翻译")
        }
    }

    /// 存档键；对话中变成我方话筒，结束后变回来。井 65.008 `#2A2A29` 一直在，只换里面的图标。
    private func archiveKey(_ u: CGFloat, board: CGSize) -> some View {
        let diameter = L.keyDiameter * u
        return DialSpot(center: CGPoint(x: L.archive.x * u, y: L.archive.y * u), board: board) {
            ZStack {
                Circle().fill(LT.Color.pressed)
                if inConversation {
                    ZStack {
                        FigmaIcon.mic(color: LT.Color.icon)
                            .frame(width: 19.207 * u, height: 19.207 * u)
                        if isTalking {
                            TalkLight(unit: u)
                        }
                    }
                    .frame(width: diameter, height: diameter)
                    .contentShape(Circle())
                    .modifier(TalkKey(side: .near, isTalking: isTalking, isHeld: isHeld, press: onTalk))
                    .transition(swapTransition)
                } else {
                    Button(action: onArchive) {
                        FigmaIcon.folder()
                            .frame(width: 19.207 * u, height: 19.207 * u)
                            .frame(width: diameter, height: diameter)
                            .contentShape(Circle())
                    }
                    .buttonStyle(LTPressStyle())
                    .accessibilityIdentifier("f2f.archive")
                    .accessibilityLabel("存档")
                    .transition(swapTransition)
                }
            }
            .frame(width: diameter, height: diameter)
            .modifier(OtherTalking(isActive: isOtherTalking))
            .modifier(HeldScale(isHeld: isHeld))
            .animation(LT.Motion.letter(reduceMotion), value: inConversation)
        }
    }

    private var swapTransition: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity)
    }

    // MARK: - 交互

    /// 名称条跟手：手指往左拖，名称条往左走，指针下换成后面的语言。
    private func nameDrag(centers: [CGFloat], u: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                guard languagesEnabled else { return }
                if rulerDrag == nil {
                    dragGeneration += 1
                    dragBase = Self.center(at: clampedPosition, centers: centers)
                    dragMarker = Int(clampedPosition.rounded())
                }
                let overscroll = L.nameOverscroll * u
                let lower = centers[0] - overscroll
                let upper = centers[centers.count - 1] + overscroll
                let x = min(max(dragBase - value.translation.width, lower), upper)
                let index = Self.index(atCenter: x, centers: centers)
                rulerDrag = index
                let marker = Int(min(max(index, 0), CGFloat(lastIndex)).rounded())
                if marker != dragMarker {
                    dragMarker = marker
                    selectionTicks += 1
                }
            }
            .onEnded { value in
                guard let raw = rulerDrag else { return }
                guard languagesEnabled else { rulerDrag = nil; return }
                let direction = value.translation.width > 0 ? -1 : 1
                let landed = Int(min(max(raw, 0), CGFloat(lastIndex)).rounded())
                // 停在没开通的语言上：顺着拖动方向找下一种开通的；那边没有就往回找。
                let usable = DialLanguage.at(landed).isEnabled(in: enabledLanguages)
                let targetIndex = usable ? landed
                    : (DialLanguage.enabledIndexClamped(after: landed, direction: direction, enabled: enabledLanguages)
                       ?? DialLanguage.enabledIndexClamped(after: landed, direction: -direction, enabled: enabledLanguages)
                       ?? anchoredIndex)
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    position = raw
                    rulerDrag = nil
                }
                withAnimation(LT.Motion.letter(reduceMotion)) { position = CGFloat(targetIndex) }
                select(DialLanguage.at(targetIndex), tick: false)
            }
    }

    /// 字母条跟手：每 `letterPitch` 一个字母，两头阻尼；松手选这个字母下的第一种语言。
    private func letterDragGesture(_ u: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                guard languagesEnabled else { return }
                if letterDrag == nil {
                    dragGeneration += 1
                    dragBase = CGFloat(activeLanguage.letterIndex)
                    dragMarker = activeLanguage.letterIndex
                    if editing == nil {
                        withAnimation(LT.Motion.expand(reduceMotion)) { editing = .target }
                    }
                }
                var w = dragBase - value.translation.width / (L.letterPitch * u)
                if w < 0 { w *= 0.35 }
                if w > 25 { w = 25 + (w - 25) * 0.35 }
                // 靠近整格时走得慢、过半后快，手上有一格一格的感觉。
                let whole = w.rounded()
                let fraction = w - whole
                w = whole + fraction * abs(fraction) * 2
                letterDrag = w
                let marker = min(25, max(0, Int(w.rounded())))
                if marker != dragMarker {
                    dragMarker = marker
                    selectionTicks += 1
                }
            }
            .onEnded { _ in
                guard let value = letterDrag else { return }
                guard languagesEnabled else { letterDrag = nil; return }
                let index = min(25, max(0, Int(value.rounded())))
                let letter = Character(UnicodeScalar(UInt8(65 + index)))
                let landed = DialLanguage.first(startingAt: letter, enabled: enabledLanguages, current: activeLanguage)
                let generation = dragGeneration
                withAnimation(LT.Motion.letter(reduceMotion)) {
                    letterDrag = CGFloat(landed.letterIndex)
                } completion: {
                    // 动画结束时字母条和语言对得上，交回给语言，不会跳。
                    if dragGeneration == generation { letterDrag = nil }
                }
                if landed != activeLanguage { select(landed, tick: false) }
            }
    }

    /// 小数下标 → 名称条上的中心位置。超出两头时按端上那一格的间距往外推。
    private static func center(at position: CGFloat, centers: [CGFloat]) -> CGFloat {
        let last = centers.count - 1
        guard last > 0 else { return centers.first ?? 0 }
        if position <= 0 { return centers[0] + position * (centers[1] - centers[0]) }
        if position >= CGFloat(last) { return centers[last] + (position - CGFloat(last)) * (centers[last] - centers[last - 1]) }
        let i0 = Int(floor(position))
        let fraction = position - CGFloat(i0)
        return centers[i0] + (centers[i0 + 1] - centers[i0]) * fraction
    }

    /// `center(at:)` 反过来：名称条上的位置 → 小数下标。
    private static func index(atCenter x: CGFloat, centers: [CGFloat]) -> CGFloat {
        let last = centers.count - 1
        guard last > 0 else { return 0 }
        if x <= centers[0] { return (x - centers[0]) / (centers[1] - centers[0]) }
        if x >= centers[last] { return CGFloat(last) + (x - centers[last]) / (centers[last] - centers[last - 1]) }
        var i = 0
        while i < last - 1, centers[i + 1] <= x { i += 1 }
        return CGFloat(i) + (x - centers[i]) / (centers[i + 1] - centers[i])
    }

    private func jump(toLetter index: Int) {
        guard languagesEnabled else { return }
        let letter = Character(UnicodeScalar(UInt8(65 + index)))
        // 空字母落回当前语言所在的字母时保持不动（同转盘）。
        let landed = DialLanguage.first(startingAt: letter, enabled: enabledLanguages, current: activeLanguage)
        guard landed != activeLanguage else { return }
        select(landed)
    }

    /// 选中某种语言。选到另一侧正在用的语言时，两侧对调。
    /// `tick`：拖动时每过一格已经震过，松手选中不再多震一下。
    private func select(_ language: DialLanguage, tick: Bool = true) {
        guard languagesEnabled, language.isEnabled(in: enabledLanguages) else { return }
        switch editing {
        case .source:
            guard language != source else { return }
            if language == target { swapSides() } else { source = language }
        case .target, nil:
            guard language != target else { return }
            if language == source { swapSides() } else { target = language }
        }
        if tick { selectionTicks += 1 }
    }

    private func swapSides() {
        withAnimation(LT.Motion.swap(reduceMotion)) {
            let oldSource = source
            source = target
            target = oldSource
        }
    }

    private func tap(_ side: DialSide) {
        guard languagesEnabled else { return }
        let next: DialSide? = editing == side ? nil : side
        withAnimation(inConversation ? LT.Motion.panel(reduceMotion) : LT.Motion.expand(reduceMotion)) { editing = next }
        if next != nil { selectionTicks += 1 }
    }

    // MARK: - 小工具

    private static func letter(_ index: Int) -> String {
        String(UnicodeScalar(UInt8(65 + min(25, max(0, index)))))
    }

    private static func letterOpacity(_ distance: CGFloat) -> Double {
        if distance < 0.5 { return 1 }
        if distance < 1.5 { return 0.75 }
        if distance < 2.5 { return 0.45 }
        if distance < 3.5 { return 0.15 }
        return 0
    }

    /// 按设计稿的自动宽度算文字宽：字形宽度加每个字的字距。
    private static func textWidth(_ text: String, font: UIFont?, kern: CGFloat) -> CGFloat {
        guard let font else { return 0 }
        return (text as NSString).size(withAttributes: [.font: font, .kern: kern]).width
    }
}

/// 按住说话键的手势和旁白，右下角（我方）和右上角（对方）共用。
struct TalkKey: ViewModifier {
    let side: SubtitleTranscript.Side
    let isTalking: Bool
    let isHeld: Bool
    let press: (Bool) -> Void

    func body(content: Content) -> some View {
        content
            .modifier(MicPress(changed: press))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(side == .near ? "f2f.mic.near" : "f2f.mic.far")
            .accessibilityLabel(side == .near ? "我方话筒" : "对方话筒")
            .accessibilityValue(isTalking ? "正在说" : "按住说话")
            .accessibilityHint(isHeld ? "轻点两下停止收音" : "轻点两下开始收音")
            .accessibilityAction { press(!isHeld) }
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
            .animation(isHeld ? nil : LT.Motion.press(reduceMotion), value: isHeld)
    }
}

/// 另一方正在说时，这一侧话筒变暗（2026-12-25 Ralph 定）。
struct OtherTalking: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isActive ? 0.38 : 1)
            .animation(.easeOut(duration: 0.2), value: isActive)
    }
}

/// 零距离按下，系统取消手势时 GestureState 也会复位。每个话筒独立跟踪一根手指。
struct MicPress: ViewModifier {
    let changed: (Bool) -> Void
    @GestureState private var pressed = false
    @State private var sentDown = false

    func body(content: Content) -> some View {
        content
            .gesture(DragGesture(minimumDistance: 0)
                .updating($pressed) { _, state, _ in state = true }
                .onChanged { _ in
                    guard !sentDown else { return }
                    sentDown = true
                    changed(true)
                }
                .onEnded { _ in release() })
            .onChange(of: pressed) { _, down in
                if !down { release() }
            }
    }

    private func release() {
        guard sentDown else { return }
        sentDown = false
        changed(false)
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

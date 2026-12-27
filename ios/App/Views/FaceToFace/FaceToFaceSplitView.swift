import SwiftUI
import LiveTransCore

/// 两半都从中线往外排，最新一句在最前。上半给对方看，整体旋转 180°。
/// 两半各有自己的滚动位置和快速定位条，互不影响。像音乐 App 的歌词：滑到哪句哪句亮，停下后放大对齐；
/// 没往回看时就是正在翻译的最新一句（2026-12-25 Ralph 定）。
struct FaceToFaceSplitView: View {
    typealias Side = SubtitleTranscript.Side
    typealias Line = SubtitleTranscript.Line

    let lines: [Line]
    let talking: Side?
    let inConversation: Bool
    let near: DialLanguage
    let far: DialLanguage
    let keys: KeyStage
    let sx: CGFloat
    let sy: CGFloat

    static let dividerY: CGFloat = 386
    /// 进了专注，中线往下多少：底部面板沉下去，两半都变高（2026-12-27 做进 App）。
    static let dividerFall: CGFloat = 40

    /// 半页里的一句。`isMine` 是看这半页的人自己说的。
    struct Sentence: Identifiable {
        let id: UUID
        let text: String
        let isMine: Bool
        /// 这一轮还没结束；`text` 空着就是在等文字，显示三个点。
        let isOpen: Bool
    }

    /// 每一方只看自己的语言，自己说的显示原文，对方说的显示译文。
    static func texts(_ lines: [Line], for side: Side) -> [Sentence] {
        lines.reversed().compactMap { line in
            let isMine = line.side == side
            let text = isMine ? line.source : line.translation
            guard !text.isEmpty || line.isOpen else { return nil }
            return Sentence(id: line.id, text: text, isMine: isMine, isOpen: line.isOpen)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            half(.far, language: far)
                .rotationEffect(.degrees(180))
                .modifier(FocusHeight(keys: keys, base: Self.dividerY * sy, grow: Self.dividerFall * sy, alignment: .bottom))
            // 中间那条线由 `GreetingScene` 画：切换时它是跑出来的。
            Color.clear
                .frame(width: 328 * sx, height: 1 * sy)
            half(.near, language: near)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func half(_ side: Side, language: DialLanguage) -> some View {
        SplitHalf(side: side, texts: Self.texts(lines, for: side), language: language,
                  isTalking: talking == side, someoneTalks: talking != nil, inConversation: inConversation,
                  keys: keys, sx: sx, sy: sy)
    }
}

/// 半页，按自己这一方的方向排：中线在上，越往下越早。坐标是 393 画板上离中线的距离。
private struct SplitHalf: View {
    let side: SubtitleTranscript.Side
    let texts: [FaceToFaceSplitView.Sentence]
    let language: DialLanguage
    let isTalking: Bool
    let someoneTalks: Bool
    let inConversation: Bool
    let keys: KeyStage
    let sx: CGFloat
    let sy: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 此刻滚到哪，带小数；刻度和文字深浅都看它。
    @State private var roll = SplitRoll()
    /// 往回翻时已经排到第几句，见 `SplitRoll.reach`。
    @State private var reach = 0
    /// 离最前面最近的那一句：正文亮的、定位条最长的都是它。
    @State private var topID: UUID?
    /// 用大字的那一句。滚动停下后才换成最前面那句，滚动途中不重排；nil 时是最新一句。
    @State private var largeID: UUID?
    /// 拖定位条时从第几句（带小数）开始拖；没在拖是 nil。
    @State private var scrubStart: Double?
    /// 开始拖时，正文比按比例算的位置多走了多少；见 `SplitRoll.scrub`。
    @State private var scrubLead: CGFloat = 0
    /// 手指在定位条上。来电、切后台会取消手势，那时没有 `onEnded`，靠它复位来收尾。
    @GestureState private var isScrubbing = false
    /// 滑到位了、停下了，各记一次。
    @State private var glideTicks = 0
    @State private var restTicks = 0
    @State private var scrubTicks = 0
    /// 最新一句又变长、句尾出了半页，记一次。
    @State private var tailTicks = 0
    /// 停在最新一句，新句子来了跟着走；往回看时是 false，这一半不动。
    @State private var followsLatest = true
    /// 看过的最新一句。往回看时又来了新的，定位条顶端亮一个小点。
    @State private var seenID: UUID?
    @State private var talkTicks = 0

    private enum L {
        static let pageWidth: CGFloat = 393
        static let textLeading: CGFloat = 32.5
        static let textWidth: CGFloat = 328
        static let textTop: CGFloat = 22
        static let lineGap: CGFloat = 12
        /// 最早一句也要能滚到最前面，底下留出这么高以外的空白。一行大字高 29；留少了就停不到位。
        static let lastLine: CGFloat = 29
        /// 高过半页的一句，一行多高。
        static let longLine: CGFloat = 25

        /// 「有新句子」小点的直径，和从中线起多高算点到它。
        static let unseenSize: CGFloat = 5
        static let unseenTap: CGFloat = 20

        static let barWidth: CGFloat = 44
    }

    /// 上半一直排到顶栏后面，越远越淡、越模糊；下半到菜单键和状态胶囊那一行上方为止。
    private var height: CGFloat { side == .far ? 300 : 236 }
    private var fade: CGFloat { side == .far ? 104 : 52 }
    /// 进了专注多高出多少、渐隐多出多少：上半不再伸到顶栏后面，下半一直到话筒上方。
    private var heightGrow: CGFloat { side == .far ? FaceToFaceSplitView.dividerFall : 100 }
    private var fadeGrow: CGFloat { side == .far ? -14 : 48 }
    private var barHeight: CGFloat { side == .far ? 262 : 256 }
    private var name: String { side == .near ? "near" : "far" }

    private var bar: PositionBar {
        PositionBar(count: texts.count, pitch: 11 * sy, travel: 260 * sy)
    }

    private var long: LongSentence {
        // 一开始进、一开始退就按到位以后的大小算，长的一句跟着界面一起挪过去。
        let share: CGFloat = keys.isFocused ? 1 : 0
        return LongSentence(page: (height + heightGrow * share) * sy, fade: (fade + fadeGrow * share) * sy)
    }

    private var topIndex: Int {
        texts.firstIndex { $0.id == topID } ?? 0
    }

    /// 滑到最前面的那句是第几句。
    private var base: Int {
        texts.firstIndex { $0.id == roll.id } ?? 0
    }

    private var hasUnseen: Bool {
        !followsLatest && topIndex > 0 && texts.first?.id != seenID
    }

    private var currentID: UUID? {
        texts.contains { $0.id == largeID } ? largeID : texts.first?.id
    }

    var body: some View {
        ScrollViewReader { proxy in
            lines
                .onAppear { roll.proxy = proxy }
        }
        .modifier(FanDim(keys: keys, isOn: side == .near, isLight: someoneTalks))
        .modifier(FocusHeight(keys: keys, width: L.pageWidth * sx, base: (L.textTop + height) * sy, grow: heightGrow * sy))
        .overlay(alignment: .topTrailing) {
            if texts.count > 1 {
                positionBar
                    .modifier(FanDim(keys: keys, isOn: side == .near, isLight: someoneTalks))
            }
        }
        .overlay(alignment: .topLeading) {
            if inConversation, texts.isEmpty {
                hint.transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: inConversation && texts.isEmpty)
        .sensoryFeedback(.selection, trigger: scrubTicks)
        .onAppear { seenID = texts.first?.id }
        #if DEBUG || PREVIEW_BYPASS
        .task {
            // 截图入口 `f2f-lines-24-at11`：往回看到第几句（0 是最新）。
            guard let part = LaunchScreen.name?.split(separator: "-").first(where: { $0.hasPrefix("at") && Int($0.dropFirst(2)) != nil }),
                  let index = Int(part.dropFirst(2)) else { return }
            try? await Task.sleep(for: .seconds(0.6))
            glide(to: index, duration: 0.3)
        }
        #endif
        .onChange(of: texts.first?.id) { _, latest in
            // 正在看最新一句就跟着走；往回看的这一半不动。
            // 自己开口多出来的一句也跟着走，不亮小点。
            guard followsLatest || isTalking || !texts.contains(where: { $0.id == topID }) else { return }
            followsLatest = true
            seenID = latest
            glide(to: 0, duration: 0.46)
        }
        .onChange(of: topID) { _, id in
            followsLatest = id == nil || id == texts.first?.id
            if followsLatest { seenID = texts.first?.id }
        }
        .task(id: isTalking) {
            // 和出现占位句同一个时间，误碰不会把人拉回来。
            guard isTalking, (try? await Task.sleep(for: .seconds(TalkTurn.minimum))) != nil else { return }
            talkTicks += 1
        }
        .onChange(of: talkTicks) { _, _ in
            // 自己开口说话就回到最新一句；另一半不受影响。
            if topIndex > 0 { glide(to: 0, duration: 0.46) }
        }
        .onChange(of: glideTicks) { _, _ in
            // 滑完再对准一次，差的那点小数去掉。
            guard scrubStart == nil, !roll.isTouched, let topID else { return }
            let overflow = roll.overflow(of: topID)
            // 滑的途中句子又长了一行，接着滑到新的句尾。
            if roll.atTail, overflow > roll.aimed + 1 { return glide(to: topIndex, duration: 0.26, tail: true) }
            roll.aimed = overflow
            roll.slid = roll.atTail ? overflow : 0
            roll.scroll(to: topID, slid: roll.slid, animated: overflow > 0 && !reduceMotion)
            if topIndex == 0 { reach = 0 }
        }
        .onChange(of: tailTicks) { _, _ in
            if topIndex == 0 { glide(to: 0, duration: 0.26) }
        }
        .onChange(of: restTicks) { _, _ in
            // 真的停下、手也抬起来了，才放大。
            guard scrubStart == nil, roll.glide == nil, !texts.isEmpty else { return }
            let index = topIndex
            let id = texts[index].id
            let overflow = roll.overflow(of: id)
            guard roll.fraction > 0 || (index == 0 ? nil : id) != largeID else {
                // 在长的句子里自己翻到了哪，就停在哪。
                roll.atTail = roll.slid >= min(overflow, roll.aimed) - 1
                return
            }
            // 长的一句停在近的那一头。
            let nearTail = roll.id == id && (roll.fraction > 0 || roll.slid > overflow / 2)
            glide(to: index, duration: 0.32, tail: overflow > 0 ? nearTail : nil)
        }
        .onChange(of: keys.isFocused) { _, _ in
            // 半页变高、变矮，长的一句重新停到句尾或者开头。
            guard scrubStart == nil, !roll.isTouched, let topID else { return }
            let before = roll.overflow(of: topID)
            roll.long = long
            if roll.overflow(of: topID) != before { glide(to: topIndex, duration: 0.46, tail: roll.atTail) }
        }
        .onChange(of: isScrubbing) { _, scrubbing in
            if !scrubbing { endScrub() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(side == .near ? "我方看的一半" : "对方看的一半（倒置）")
    }

    // MARK: - 文字

    /// 还没有句子时，用这一方的语言提示怎么开口。
    private var hint: some View {
        Text(language.talkHint)
            .modifier(SubtitleStyle(text: "", isLarge: true, language: language))
            .multilineTextAlignment(language.isRightToLeft ? .trailing : .leading)
            .foregroundStyle(LT.Color.archiveSecondary)
            .frame(width: L.textWidth * sx, alignment: language.isRightToLeft ? .trailing : .leading)
            .padding(.leading, L.textLeading * sx)
            .padding(.top, L.textTop * sy)
            .allowsHitTesting(false)
            .accessibilityIdentifier("f2f.\(name).hint")
    }

    private var lines: some View {
        let height = self.height * sy
        let fade = self.fade * sy
        // 底下留白在进出的途中一直按高的那个留，停的位置不会被挤掉。
        let room = keys.isRoomy ? height + heightGrow * sy : height
        let inset = L.textTop * sy
        let sy = self.sy
        let large = currentID
        let top = topIndex
        let base = self.base
        let long = self.long
        let stamp = SplitRoll.stamp(texts.lazy.map { ($0.id, $0.text.count) })
        return ScrollView {
            VStack(alignment: .leading, spacing: L.lineGap * sy) {
                ForEach(Array(texts.prefix(max(reach, SplitRoll.reach(for: top))).enumerated()), id: \.element.id) { index, line in
                    SplitRow(line: line, index: index, base: base, roll: roll, isLarge: line.id == large,
                             isCurrent: index == top, language: language, name: name, long: long, inset: inset, sx: sx, sy: sy)
                        // 每行都占满：一列的宽度要是正好等于最宽那句，页面一平移，取整差一点它就折行。
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // 往回看着的时候清空，也是淡出去，不是一下没了。
                        .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: reduceMotion ? 0 : 0.42))))
                        .modifier(SplitRowFade(keys: keys, foot: side == .near ? (inset + height - fade, (heightGrow - fadeGrow) * sy, fade, fadeGrow * sy) : nil, long: long,
                                               lineHeight: SubtitleStyle.lineHeight(text: line.text, isLarge: line.id == large),
                                               gap: line.id == large ? SplitRow.currentGap * sy : 0, inset: inset, sy: sy))
                }
            }
            .scrollTargetLayout()
            .coordinateSpace(.named("lines"))
            // 新的一句进来，其余往外让；正在说的一句折成两行时，下面的滑下去。往回看时不动。
            .animation(followsLatest ? LT.Motion.settle(reduceMotion, 0.46) : nil, value: texts.first?.id)
            .animation(followsLatest ? LT.Motion.settle(reduceMotion, 0.26) : nil, value: texts.first?.text)
            // 左边的空白留在滚动区里，圆圈画在那儿才不会被裁掉。
            .padding(.leading, L.textLeading * sx)
            // 只有一句、又很长时，也要能停在句尾。句尾凑成整行，最多比渐隐再多滑一行。
            .padding(.bottom, texts.count > 1 ? room - L.lastLine
                     : (texts.first.map { SubtitleSize.isLong($0.text) } == true ? fade + max(0, fadeGrow) * sy + L.longLine : 0))
            .background { ScrollViewFinder { roll.scrollView = $0 } }
        }
        // 滚动区一直到中线，正文仍从离中线 22 的地方排起，中间这段用来渐隐。
        .contentMargins(.top, inset, for: .scrollContent)
        .onPreferenceChange(SplitRowSpots.self) { rolled($0, stamp) }
        .scrollTargetBehavior(SplitSnap(roll: roll, large: large, inset: inset))
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .modifier(FocusHeight(keys: keys, width: (L.textLeading + L.textWidth) * sx, base: inset + height, grow: heightGrow * sy))
        .coordinateSpace(.named("roll"))
        .mask {
            FocusMoving(keys: keys) { focus in
                let whole = inset + height + heightGrow * sy * focus, end = fade + fadeGrow * sy * focus
                // 靠中线这头 22 高，另一头和全 App 同一条渐隐。
                let inner: [Gradient.Stop] = [.init(color: .clear, location: 0), .init(color: .black.opacity(0.4), location: inset / 2 / whole),
                                              .init(color: .black, location: inset / whole)]
                LinearGradient(stops: inner + EdgeFade.stops(from: 1 - end / whole, to: 1), startPoint: .top, endPoint: .bottom)
            }
        }
    }

    /// 每排一次版、每滚一帧都会来。
    private func rolled(_ rows: [SplitRowSpot], _ stamp: Int) {
        roll.long = long
        roll.rows = rows.sorted { $0.y < $1.y }
        if roll.isTouched { roll.cancelGlide() }
        if let topID, roll.holds(stamp), !followsLatest, roll.glide == nil, scrubStart == nil, !roll.isMoving,
           roll.scroll(to: topID, fraction: roll.fraction, slid: roll.slid) { return }
        guard let place = roll.place(inset: L.textTop * sy) else { return }
        if roll.lineHeight != place.lineHeight { roll.lineHeight = place.lineHeight }
        // 自己滑到位的途中、拖定位条的途中，位置由那边定。
        guard roll.glide == nil, scrubStart == nil, texts.contains(where: { $0.id == place.id }) else { return }
        show(place.id, place.fraction)
        roll.slid = place.slid
        roll.waitForRest { restTicks += 1 }
        // 最新一句还在出字，长到放不下了：跟着停在句尾。
        if followsLatest, roll.atTail, place.id == texts.first?.id, !roll.isMoving,
           roll.overflow(of: place.id) > roll.aimed + 1 { tailTicks += 1 }
    }

    /// 刻度和文字深浅走到这里；过了半句，正在看的就换成下一句。
    private func show(_ id: UUID, _ fraction: Double) {
        if roll.id != id { roll.id = id }
        if roll.fraction != fraction { roll.fraction = fraction }
        let index = min(Int((Double(base) + fraction).rounded()), texts.count - 1)
        if topID != texts[index].id { topID = texts[index].id }
        let needed = SplitRoll.reach(for: index)
        if reach < needed { reach = needed }
    }

    // MARK: - 快速定位条

    /// 刻度见 `SplitTicks`；拖的时候刻度和正文都连续跟手，两头淡出。
    /// 这一方按住说话时，最长那格跟着麦克风边框变蓝，松手变回橙色。
    /// 没有单独的「回到最新」键，把刻度拖回头就回去（2026-12-25 Ralph 定）。
    private var positionBar: some View {
        let bar = self.bar
        return SplitTicks(ids: texts.map(\.id), base: base, roll: roll, bar: bar, isTalking: isTalking,
                          height: barHeight * sy, textTop: L.textTop * sy, sx: sx, sy: sy)
        .frame(width: L.barWidth * sx, height: barHeight * sy)
        .mask {
            // 顶端有小点时，刻度让出位置。
            let cut: CGFloat = hasUnseen ? 14 : 3
            LinearGradient(stops: [.init(color: .clear, location: cut / barHeight),
                                   .init(color: .black, location: (cut + 13) / barHeight),
                                   .init(color: .black, location: 1 - 70 / barHeight),
                                   .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
        }
        .overlay(alignment: .topTrailing) {
            if hasUnseen {
                unseenDot.transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: hasUnseen)
        .contentShape(Rectangle())
        .gesture(scrub(bar))
        .accessibilityElement()
        .accessibilityLabel(side == .near ? "我方定位条" : "对方定位条")
        .accessibilityValue("从新到旧第 \(topIndex + 1) 句，共 \(texts.count) 句" + (hasUnseen ? "，有新的句子" : ""))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: glide(to: topIndex - 1, duration: 0.46)
            case .decrement: glide(to: topIndex + 1, duration: 0.46)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("f2f.\(name).bar")
    }

    /// 往回看时又来了新句子。点它回到最新。
    private var unseenDot: some View {
        LoopDot(color: LT.Color.title, loops: reduceMotion ? [] : [.breathing()])
            .frame(width: L.unseenSize * sx, height: L.unseenSize * sx)
        .padding(.top, 5 * sy)
        .padding(.trailing, 9.4 * sx)
        .accessibilityHidden(true)
    }

    /// 上下拖，刻度和正文跟手走；点一格直接跳。横向滑不算：上半的条在屏幕左边，那里向右滑是打开菜单。
    private func scrub(_ bar: PositionBar) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isScrubbing) { _, scrubbing, _ in scrubbing = true }
            .onChanged { value in
                let move = value.translation
                if scrubStart == nil {
                    guard abs(move.height) > 4, abs(move.height) > abs(move.width) else { return }
                    beginScrub()
                }
                guard let start = scrubStart else { return }
                let position = bar.position(from: start, draggedBy: move.height)
                let index = Int(position)
                guard texts.indices.contains(index) else { return }
                let before = topID
                show(texts[index].id, position - Double(index))
                if topID != before { scrubTicks += 1 }
                // 途中只滚动、不换字号，免得每过一句就重排一次。
                let lead = scrubLead * max(0, 1 - abs(position - start))
                if !roll.scrub(to: texts[index].id, fraction: position - Double(index), lead: lead) {
                    roll.proxy?.scrollTo(texts[index].id, anchor: .top)
                }
            }
            .onEnded { value in
                if scrubStart == nil, hypot(value.translation.width, value.translation.height) < 10 {
                    scrubTicks += 1
                    let onDot = hasUnseen && value.location.y < L.unseenTap * sy
                    let anchor = L.textTop * sy + (roll.lineHeight > 0 ? roll.lineHeight : 29) / 2
                    glide(to: onDot ? 0 : bar.index(tappedAt: value.location.y - anchor, current: topIndex), duration: 0.46)
                } else {
                    endScrub()
                }
            }
    }

    /// 还在自己滑的时候按上来，从屏幕上此刻的位置接着拖。
    private func beginScrub() {
        if roll.glide != nil {
            roll.cancelGlide()
            if let place = roll.place(inset: L.textTop * sy), texts.contains(where: { $0.id == place.id }) {
                show(place.id, place.fraction)
            }
        }
        scrubStart = Double(base) + roll.fraction
        scrubLead = texts.indices.contains(base) ? roll.lead(id: texts[base].id, fraction: roll.fraction, inset: L.textTop * sy) : 0
    }

    private func endScrub() {
        guard scrubStart != nil else { return }
        scrubStart = nil
        glide(to: topIndex, duration: 0.3)
    }

    /// 停到第 `index` 句：对齐、放大、刻度归位是同一个动作，同一条曲线。
    /// 高过半页的一句：最新的停在句尾，往回看的先停在开头；`tail` 可以指定。
    private func glide(to index: Int, duration: Double, tail: Bool? = nil) {
        guard !texts.isEmpty else { return }
        let index = min(max(0, index), texts.count - 1)
        let id = texts[index].id
        let animation = LT.Motion.settle(reduceMotion, duration)
        let tail = tail ?? (index == 0)
        roll.atTail = tail
        roll.aimed = roll.overflow(of: id)
        let toTail = tail && roll.rows.contains { $0.id == id } && (roll.aimed > 0 || SubtitleSize.isLong(texts[index].text))
        roll.beginGlide(animation, duration: duration) { glideTicks += 1 }
        withAnimation(animation) {
            largeID = index == 0 ? nil : id
            topID = id
            roll.id = id
            roll.fraction = 0
            if toTail {
                roll.proxy?.scrollTo(SplitTail(id: id), anchor: .top)
            } else {
                roll.proxy?.scrollTo(id, anchor: .top)
            }
        }
    }
}

/// 一句滑到边上时怎么淡掉。
private struct SplitRowFade: ViewModifier {
    let keys: KeyStage
    /// 下半的底边：从多低开始淡、淡多高，和进专注各多出多少。上半是 nil：越靠屏幕顶越虚。
    let foot: (top: CGFloat, topGrow: CGFloat, height: CGFloat, heightGrow: CGFloat)?
    let long: LongSentence
    let lineHeight: CGFloat
    let gap: CGFloat
    let inset: CGFloat
    let sy: CGFloat

    func body(content: Content) -> some View {
        let focus = keys.focus
        // 下半：从开始变淡的那条线往下量，淡得短，几层玻璃也跟着压短。
        let line = foot.map { $0.top + $0.topGrow * focus } ?? 0, share = foot.map { ($0.height + $0.heightGrow * focus) / EdgeFade.height } ?? 0
        let isNear = foot != nil
        content.padding(EdgeRoom.out).visualEffect { [long, lineHeight, gap, inset, sy] content, proxy in
            let frame = proxy.frame(in: .named("roll")).insetBy(dx: EdgeRoom.side, dy: EdgeRoom.height)
            // 上半整个倒着放：这一块的头在屏幕上是底边。早就滑出屏幕的不用虚。
            // 进专注时那条线往上收 14，跟着渐隐走。
            let glass = proxy.frame(in: .global), rise = 14 * focus * sy
            let isOn = isNear ? frame.maxY > line + 2 * share && frame.minY < line + (EdgeFade.height + 20) * share
                : glass.minY + EdgeRoom.height + rise < EdgeVeil.subtitles.end * sy && glass.maxY > 0
            // 往中线滑出去的一句：滑走多少就淡掉、虚掉多少，不在边上一刀切断。
            // 高过半页的一句，滑过句尾才开始淡。
            let overflow = CGFloat(long.overflow(frame.height - gap, line: lineHeight))
            let gone = min(max(0, (inset - frame.minY - overflow) / max(frame.height - overflow, 1)), 1)
            return content
                .edgeBlur(isNear ? .foot : .subtitles, start: isNear ? line - frame.minY + EdgeRoom.height : glass.maxY + rise,
                          isFlipped: true, unit: isNear ? max(share, 0.01) : sy, strength: isNear ? sy / max(share, 0.01) : 1, isOn: isOn)
                .blur(radius: gone > 0.03 ? 3 * gone : 0)
                .opacity(gone > 0.03 ? 1 - gone : 1)
        }
        .padding(EdgeRoom.back)
    }
}

/// 小键展开时我方字幕变淡，免得和键混在一起；有人在说话时淡得少一点，看得清（2026-12-27 做进 App）。
private struct FanDim: ViewModifier {
    let keys: KeyStage
    let isOn: Bool
    let isLight: Bool

    func body(content: Content) -> some View {
        let depth: CGFloat = isLight ? 0.3 : 0.74
        content
            .opacity(isOn ? Double(1 - depth * keys.fan.shade) : 1)
            .animation(.easeInOut(duration: 0.25), value: isLight)
    }
}

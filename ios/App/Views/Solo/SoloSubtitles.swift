import SwiftUI
import LiveTransCore

/// 单向翻译的字幕（画板「单向翻译 · 新界面」，2026-12-26 Ralph 定）：最新一句在最底下，越往上越早、越淡，滑到顶栏后面渐渐隐去。
/// 原文小一号在上，译文在下；正在看的一句放大变白。滚动、对齐、定位条和面对面那半页是同一套（`SplitRoll`）。
///
/// 滚动区上下倒过来，每一行再倒回去：第 0 句（最新）就排在起点，新句子进来、最新一句变长，都往上顶，正在看的不动。
struct SoloSubtitles: View {
    /// 从旧到新。
    let lines: [SubtitleTranscript.Line]
    let source: DialLanguage
    let target: DialLanguage
    /// 最新一句可能还有字要来：没有译文时画三个点。
    let isBusy: Bool
    /// 面板开着时字幕往上让。
    let isPanelOpen: Bool
    let hasRing: Bool
    /// 进了专注，字幕一直铺到话筒上面。
    let keys: KeyStage
    /// 接着翻旧记录时，上次最后一句底下的「New」。
    let marks: NewMarkStage
    /// 数字一变就滑回最新一句：开始说话的时候。
    let toLatest: Int
    let sx: CGFloat
    let sy: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 此刻滚到哪，带小数；刻度和文字深浅都看它。
    @State private var roll = SplitRoll()
    /// 往回翻时已经排到第几句，见 `SplitRoll.reach`。
    @State private var reach = 0
    @State private var topID: UUID?
    /// 用大字的那一句，滚动停下后才换；nil 是最新一句。
    @State private var largeID: UUID?
    @State private var scrubStart: SplitScrub?
    @GestureState private var isScrubbing = false
    @State private var glideTicks = 0
    @State private var restTicks = 0
    @State private var scrubTicks = 0
    /// 停在最新一句，新句子来了跟着走；往回看时是 false，画面不动。
    @State private var followsLatest = true
    /// 看过的最新一句。往回看时又来了新的，定位条底端亮一个小点。
    @State private var seenID: UUID?

    fileprivate enum L {
        static let pageWidth: CGFloat = 393
        static let textLeading: CGFloat = 32.5
        static let textWidth: CGFloat = 328
        /// 字幕从屏幕上多高开始露出来，和一共多高。
        static let top: CGFloat = 44
        static let height: CGFloat = 657
        /// 进了专注多铺多少：大约多看到一句半（2026-12-27 做进 App）。
        static let grow: CGFloat = 76
        /// 转盘整个展开时往上让多少。
        static let lift: CGFloat = 149
        /// 最新一句的底离这一块的底多远，这一段用来渐隐。
        static let inset: CGFloat = 20
        /// 顶上渐隐多高。
        static let fade: CGFloat = EdgeFade.height
        static let lineGap: CGFloat = 12
        /// 正在看的一句和上面、下面那句各多隔一点。
        static let gapAbove: CGFloat = 4
        static let gapBelow: CGFloat = 8
        /// 一句最矮多高（只有译文、一行大字）。最早一句也要能停到底下，留少了就停不到位。
        static let lastLine: CGFloat = 26
        /// 高过一屏的一句，一行多高。
        static let longLine: CGFloat = 23
        static let hintLine: CGFloat = 26

        /// 定位条固定在屏幕中部，橙格的中心在 426。
        static let barTop: CGFloat = 276
        static let barHeight: CGFloat = 300
        static let barWidth: CGFloat = 44
        static let barFade: CGFloat = 60
        static let unseenSize: CGFloat = 5
    }

    /// 从新到旧。
    private var rows: [SubtitleTranscript.Line] { lines.reversed() }

    private var long: LongSentence {
        // 一开始进、一开始退就按到位以后的大小算。
        LongSentence(page: Double((L.height + (keys.isFocused ? L.grow : 0) - L.inset) * sy), fade: Double(L.fade * sy))
    }

    var body: some View {
        let rows = self.rows
        ZStack(alignment: .topLeading) {
            ScrollViewReader { proxy in
                list(rows)
                    .onAppear { roll.proxy = proxy }
            }
            .modifier(SoloWindow(progress: MotionStill.bend(isPanelOpen), ring: hasRing ? 1 : 0, keys: keys, sx: sx, sy: sy))
            if rows.count > 1 {
                positionBar(rows)
                    .frame(width: L.pageWidth * sx, alignment: .trailing)
                    .offset(y: L.barTop * sy)
                    .transition(.opacity)
            }
        }
        .frame(width: L.pageWidth * sx, height: FaceToFaceLayout.pageHeight * sy, alignment: .topLeading)
        .animation(LT.Motion.appear, value: rows.count > 1)
        .feel(.dial, trigger: scrubTicks)
        #if DEBUG
        .overlay(alignment: .topTrailing) { GlideTraceElement() }
        #endif
        .onAppear { seenID = rows.first?.id }
        #if DEBUG || PREVIEW_BYPASS
        .task {
            // 截图入口 `solo-lines-24-at11`：往回看到第几句（0 是最新）。
            guard let part = LaunchScreen.name?.split(separator: "-").first(where: { $0.hasPrefix("at") && Int($0.dropFirst(2)) != nil }),
                  let index = Int(part.dropFirst(2)) else { return }
            try? await Task.sleep(for: .seconds(0.6))
            glide(to: index, duration: 0.3)
        }
        #endif
        .onChange(of: rows.first?.id) { _, latest in
            // 正在看最新一句就跟着走；往回看时不动，只亮小点。
            let isReading = rows.contains { $0.id == topID }
            guard followsLatest || !isReading else { return }
            // 手指正拖着定位条：位置由手定，新的一句先记成没看过。
            if scrubStart != nil, isReading {
                followsLatest = false
                return
            }
            followsLatest = true
            seenID = latest
            glide(to: 0, duration: 0.38)
        }
        .onChange(of: topID) { _, id in
            followsLatest = id == nil || id == self.rows.first?.id
            if followsLatest { seenID = self.rows.first?.id }
        }
        .onChange(of: followsLatest, initial: true) { _, follows in marks.isAtLatest = follows }
        .onChange(of: toLatest) { _, _ in
            if topIndex > 0 { glide(to: 0, duration: 0.46) }
        }
        .onChange(of: glideTicks) { _, _ in
            // 滑完再对准一次，差的那点小数去掉。
            guard scrubStart == nil, let topID else { return }
            switch roll.finish.step(touching: roll.isTouched, moving: roll.isMoving, isThere: nearestID == topID) {
            case .wait: return
            case .reread: return reread()
            case .align: break
            }
            roll.slid = 0
            roll.scroll(to: topID)
            if topIndex == 0 { reach = 0 }
        }
        .onChange(of: restTicks) { _, _ in rested() }
        .onChange(of: isScrubbing) { _, scrubbing in
            if !scrubbing { endScrub() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("字幕")
    }

    private var topIndex: Int { rows.firstIndex { $0.id == topID } ?? 0 }
    /// 滑到最底下的那句是第几句。
    private var base: Int { rows.firstIndex { $0.id == roll.id } ?? 0 }
    private var hasUnseen: Bool { !followsLatest && topIndex > 0 && rows.first?.id != seenID }

    // MARK: - 文字

    private func list(_ rows: [SubtitleTranscript.Line]) -> some View {
        let sy = self.sy, long = self.long
        let inset = L.inset * sy
        // 上面的留白在进出的途中一直按高的那个留，停的位置不会被挤掉。
        let height = (L.height + (keys.isRoomy ? L.grow : 0) - L.inset) * sy
        let large = rows.contains { $0.id == largeID } ? largeID : rows.first?.id
        let largeIndex = rows.firstIndex { $0.id == large } ?? 0
        let top = topIndex, base = self.base
        let stamp = SplitRoll.stamp(rows.lazy.map { ($0.id, $0.source.utf8.count + $0.translation.utf8.count) })
        return ScrollView {
            VStack(alignment: .leading, spacing: L.lineGap * sy) {
                ForEach(Array(rows.prefix(max(reach, SplitRoll.reach(for: top))).enumerated()), id: \.element.id) { index, line in
                    let gap = (index == largeIndex ? L.gapAbove : index == largeIndex - 1 ? L.gapBelow : 0) * sy
                    SoloRow(line: line, index: index, base: base, roll: roll, isLarge: index == largeIndex, isCurrent: index == top,
                            isWaiting: index == 0 && isBusy, source: source, target: target, long: long,
                            mark: marks.after == line.id ? marks : nil, sx: sx, sy: sy)
                        .padding(.bottom, gap)
                        // 每行都占满：一列的宽度要是正好等于最宽那句，页面一平移，取整差一点它就折行。
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity.animation(.easeOut(duration: reduceMotion ? 0 : 0.42)))
                        .padding(EdgeRoom.out)
                        .visualEffect { content, proxy in
                            // 滑到顶栏后面的字，越靠上越虚。滚动区是倒着的：这一块的头在屏幕上是底边。早就滑出屏幕的不用虚。
                            let glass = proxy.frame(in: .global), veil = EdgeVeil.subtitles
                            let isOn = glass.minY + EdgeRoom.height < veil.end * sy && glass.maxY > 0
                            return content.edgeBlur(veil, start: glass.maxY, isFlipped: true, unit: sy, isOn: isOn)
                        }
                        // 等译文的三个点。
                        .systemSpots()
                        .visualEffect { content, proxy in
                            let frame = proxy.frame(in: .named("roll")).insetBy(dx: EdgeRoom.side, dy: EdgeRoom.height)
                            // 往底下滑出去的一句：滑走多少就淡掉、虚掉多少，不在边上一刀切断。
                            let gone = min(max(0, (inset - frame.minY) / max(frame.height, 1)), 1)
                            return content
                                .blur(radius: gone > 0.03 ? 3 * gone : 0)
                                .opacity(gone > 0.03 ? 1 - gone : 1)
                        }
                        .padding(EdgeRoom.back)
                }
            }
            .scrollTargetLayout()
            .coordinateSpace(.named("lines"))
            // 新的一句进来，其余往上让；正在说的一句折成两行时，上面的滑上去。往回看时不动。
            .animation(followsLatest ? LT.Motion.settle(reduceMotion, 0.38) : nil, value: rows.first?.id)
            .animation(followsLatest ? LT.Motion.settle(reduceMotion, 0.34) : nil, value: rows.first?.translation)
            .animation(followsLatest ? LT.Motion.settle(reduceMotion, 0.34) : nil, value: rows.first?.source)
            .padding(.leading, L.textLeading * sx)
            // 只有一句、又很长时，也要能翻到开头。
            .padding(.bottom, rows.count > 1 ? height - L.lastLine * sy
                     : (rows.first.map { SubtitleSize.isLong($0.translation) } == true ? (L.fade + L.longLine) * sy : 0))
            .background { ScrollViewFinder(roll: roll) }
        }
        .contentMargins(.top, inset, for: .scrollContent)
        .onPreferenceChange(SplitRowSpots.self) { rolled($0, stamp) }
        .scrollTargetBehavior(SplitSnap(roll: roll, large: large, inset: inset))
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .modifier(FocusHeight(keys: keys, width: (L.textLeading + L.textWidth) * sx, base: L.height * sy, grow: L.grow * sy))
        .coordinateSpace(.named("roll"))
        .scaleEffect(y: -1)
    }

    /// 每排一次版、每滚一帧都会来。
    private func rolled(_ spots: [SplitRowSpot], _ stamp: Int) {
        roll.long = long
        let before = roll.rows
        roll.rows = spots.sorted { $0.y < $1.y }
        if roll.isTouched { roll.cancelGlide() }
        if roll.holds(stamp, reading: topID), let topID, scrubStart != nil || !followsLatest, roll.glide == nil {
            if scrubStart != nil || roll.isMoving {
                if roll.nudge(from: before, reading: topID) { return }
            } else if roll.scroll(to: topID, fraction: roll.fraction, slid: roll.slid) { return }
        }
        guard let place = roll.place(inset: L.inset * sy) else { return }
        // 自己滑到位的途中、拖定位条的途中，位置由那边定。
        guard roll.glide == nil, scrubStart == nil, rows.contains(where: { $0.id == place.id }) else { return }
        show(place.id, place.fraction)
        roll.slid = place.slid
        roll.waitForRest { restTicks += 1 }
    }

    /// 真的停下、手也抬起来了，才放大。
    private func rested() {
        let rows = self.rows
        guard scrubStart == nil, roll.glide == nil, !rows.isEmpty else { return }
        let index = topIndex, id = rows[index].id
        guard roll.fraction > 0 || (index == 0 ? nil : id) != largeID else { return }
        glide(to: index, duration: 0.32)
    }

    /// 屏幕上离最前面最近的是哪一句。自己滑的途中 `topID` 是要去的那句，不一定是它。
    private var nearestID: UUID? {
        let rows = self.rows
        guard let place = roll.place(inset: L.inset * sy), let base = rows.firstIndex(where: { $0.id == place.id }) else { return nil }
        return rows[min(Int((Double(base) + place.fraction).rounded()), rows.count - 1)].id
    }

    /// 自己滑的途中手来过，字已经去了别处：从现在的位置接着认，停下再对齐。
    private func reread() {
        #if DEBUG
        GlideTrace.shared.reread += 1
        #endif
        guard let place = roll.place(inset: L.inset * sy), rows.contains(where: { $0.id == place.id }) else { return }
        show(place.id, place.fraction)
        roll.slid = place.slid
        roll.waitForRest { restTicks += 1 }
    }

    /// 刻度和文字深浅走到这里；过了半句，正在看的就换成下一句。
    private func show(_ id: UUID, _ fraction: Double) {
        if roll.id != id { roll.id = id }
        if roll.fraction != fraction { roll.fraction = fraction }
        let rows = self.rows
        let index = min(Int((Double(base) + fraction).rounded()), rows.count - 1)
        if topID != rows[index].id { topID = rows[index].id }
        let needed = SplitRoll.reach(for: index)
        if reach < needed { reach = needed }
    }

    // MARK: - 快速定位条

    private var bar: PositionBar {
        PositionBar(count: lines.count, pitch: Double(11 * sy), travel: Double(260 * sy))
    }

    /// 固定在屏幕中部，越往上越早；拖的时候刻度和正文都连续跟手，两头淡出。
    private func positionBar(_ rows: [SubtitleTranscript.Line]) -> some View {
        let bar = self.bar
        return SoloTicks(ids: rows.map(\.id), base: base, roll: roll, bar: bar, height: L.barHeight * sy, sx: sx, sy: sy)
            .frame(width: L.barWidth * sx, height: L.barHeight * sy)
            .mask {
                let edge = L.barFade / L.barHeight
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: edge),
                                       .init(color: .black, location: 1 - edge), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .topTrailing) {
                if hasUnseen {
                    unseenDot(bar).transition(.opacity)
                }
            }
            .animation(LT.Motion.appear, value: hasUnseen)
            .contentShape(Rectangle())
            .gesture(scrub(bar))
            .accessibilityElement()
            .accessibilityLabel("定位条")
            .accessibilityValue("从新到旧第 \(topIndex + 1) 句，共 \(rows.count) 句" + (hasUnseen ? "，有新的句子" : ""))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: glide(to: topIndex - 1, duration: 0.46)
                case .decrement: glide(to: topIndex + 1, duration: 0.46)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("solo.bar")
    }

    /// 小点在最新那一格下面，太远了就停在条的底端。
    private func dotY(_ bar: PositionBar) -> CGFloat {
        let position = Double(base) + roll.fraction
        return L.barHeight / 2 * sy + min(110 * sy, CGFloat(position * bar.pitch) + 13 * sy)
    }

    /// 往回看时又来了新句子。点它回到最新。
    private func unseenDot(_ bar: PositionBar) -> some View {
        LoopDot(color: LT.Color.title, loops: reduceMotion ? [] : [.breathing()])
            .frame(width: L.unseenSize * sx, height: L.unseenSize * sx)
        .padding(.trailing, 9.4 * sx)
        .offset(y: dotY(bar) - L.unseenSize * sx / 2)
        .accessibilityHidden(true)
    }

    /// 上下拖，刻度和正文跟手走；点一格直接跳。往下拖看更早的，和直接拉正文的方向一样。
    private func scrub(_ bar: PositionBar) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isScrubbing) { _, scrubbing, _ in scrubbing = true }
            .onChanged { value in
                let move = value.translation
                if scrubStart == nil {
                    guard abs(move.height) > 4, abs(move.height) > abs(move.width) else { return }
                    beginScrub()
                }
                let rows = self.rows
                guard let scrub = scrubStart, let (start, position) = scrub.position(draggedBy: Double(-move.height), in: rows.map(\.id)) else { return }
                let index = Int(position)
                guard rows.indices.contains(index) else { return }
                let before = topID
                show(rows[index].id, position - Double(index))
                if topID != before { scrubTicks += 1 }
                // 途中只滚动、不换字号，免得每过一句就重排一次。
                let lead = scrub.lead * max(0, 1 - abs(position - start))
                if !roll.scrub(to: rows[index].id, fraction: position - Double(index), lead: lead) {
                    roll.proxy?.scrollTo(rows[index].id, anchor: .top)
                }
            }
            .onEnded { value in
                if scrubStart == nil, hypot(value.translation.width, value.translation.height) < 10 {
                    scrubTicks += 1
                    let y = value.location.y
                    let onDot = hasUnseen && y > dotY(bar) - 6 * sy
                    let offset = Double(L.barHeight / 2 * sy - y)
                    glide(to: onDot ? 0 : bar.index(tappedAt: offset, current: topIndex), duration: 0.46)
                } else {
                    endScrub()
                }
            }
    }

    /// 还在自己滑的时候按上来，从屏幕上此刻的位置接着拖。
    private func beginScrub() {
        let inset = L.inset * sy
        if roll.glide != nil {
            roll.cancelGlide()
            if let place = roll.place(inset: inset), rows.contains(where: { $0.id == place.id }) {
                show(place.id, place.fraction)
            }
        }
        guard rows.indices.contains(base) else { return }
        let id = rows[base].id
        scrubStart = SplitScrub(id: id, fraction: roll.fraction, lead: roll.lead(id: id, fraction: roll.fraction, inset: inset), bar: bar)
    }

    private func endScrub() {
        guard scrubStart != nil else { return }
        scrubStart = nil
        glide(to: topIndex, duration: 0.3)
    }

    /// 停到第 `index` 句：对齐、放大、刻度归位是同一个动作，同一条曲线。
    private func glide(to index: Int, duration: Double) {
        let rows = self.rows
        guard !rows.isEmpty else { return }
        let index = min(max(0, index), rows.count - 1), id = rows[index].id
        let animation = LT.Motion.settle(reduceMotion, duration)
        roll.atTail = false
        roll.beginGlide(animation, duration: duration) { glideTicks += 1 }
        withAnimation(animation) {
            largeID = index == 0 ? nil : id
            topID = id
            roll.id = id
            roll.fraction = 0
            roll.proxy?.scrollTo(id, anchor: .top)
        }
    }
}

/// 麦克风开了、还没有句子：用我方语言提示可以说了，排在最新一句的位置。
struct SoloHint: View {
    let language: DialLanguage
    let isPanelOpen: Bool
    let hasRing: Bool
    let keys: KeyStage
    let sx: CGFloat
    let sy: CGFloat

    private typealias L = SoloSubtitles.L

    var body: some View {
        Text(language.speakHint)
            .modifier(SubtitleStyle(size: 20, lineHeight: L.hintLine, han: .bold, sora: .semibold, language: language))
            .multilineTextAlignment(language.isRightToLeft ? .trailing : .leading)
            .foregroundStyle(LT.Color.archiveSecondary)
            .frame(width: L.textWidth * sx, alignment: language.isRightToLeft ? .trailing : .leading)
            .padding(.leading, L.textLeading * sx)
            .padding(.bottom, (L.inset + 2) * sy)
            .modifier(FocusHeight(keys: keys, base: L.height * sy, grow: L.grow * sy, alignment: .bottomLeading))
            .modifier(SoloWindow(progress: MotionStill.bend(isPanelOpen), ring: hasRing ? 1 : 0, keys: keys, sx: sx, sy: sy))
            .allowsHitTesting(false)
            .accessibilityIdentifier("solo.hint")
    }
}

/// 字幕露出来的那一块：底边跟着面板走，最新一句始终看得见；顶上和底边渐隐。
private struct SoloWindow: ViewModifier, Animatable {
    var progress: CGFloat
    var ring: CGFloat
    let keys: KeyStage
    let sx: CGFloat
    let sy: CGFloat

    private typealias L = SoloSubtitles.L

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, ring) }
        set { (progress, ring) = (newValue.first, newValue.second) }
    }

    func body(content: Content) -> some View {
        let height = L.height + L.grow * keys.focus - L.lift * max(0, progress) * min(1, ring)
        // 底栏和键跟着屏幕宽度缩放。屏幕矮的机型（iPhone SE）上它们伸得更高，这一块的底边跟着提上去，最新一句才不会被盖住。
        let short = max(0, sx - sy) * (FaceToFaceLayout.pageHeight - L.top - height)
        let shown = max(1, height * sy - short)
        content
            .frame(height: shown, alignment: .bottom)
            .mask {
                let foot: [Gradient.Stop] = [.init(color: .black, location: 1 - L.inset * sy / shown), .init(color: .clear, location: 1)]
                LinearGradient(stops: EdgeFade.stops(from: L.fade * sy / shown, to: 0) + foot, startPoint: .top, endPoint: .bottom)
            }
            .contentShape(Rectangle())
            .padding(.top, L.top * sy)
    }
}

/// 一句：原文 13、译文 15；正在看的一句原文 15、译文 20（很长时 17）。相邻两句按滑过去的比例交接深浅。
private struct SoloRow: View {
    let line: SubtitleTranscript.Line
    let index: Int
    /// `roll.id` 是第几句。
    let base: Int
    let roll: SplitRoll
    let isLarge: Bool
    let isCurrent: Bool
    /// 译文还没来，画三个点。
    let isWaiting: Bool
    let source: DialLanguage
    let target: DialLanguage
    let long: LongSentence
    /// 上次停在这一句：底下画「New」。
    let mark: NewMarkStage?
    let sx: CGFloat
    let sy: CGFloat

    var body: some View {
        // 只有正在看的那一句要分长短；滑动时每行每帧都会重算，不多数一遍字。
        let isLong = isLarge && SubtitleSize.isLong(line.translation)
        let lineHeight: CGFloat = isLarge ? (isLong ? 23 : 26) : 20
        let distance = abs(Double(index - base) - roll.fraction)
        let weight = max(0, 1 - distance)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if !line.source.isEmpty {
                    text(line.source, source, SubtitleStyle(size: isLarge ? 15 : 13, lineHeight: isLarge ? 21 : 18, han: .medium, sora: .regular,
                                                    language: source))
                        .foregroundStyle(LT.Color.solo(isSource: true, current: weight))
                }
                if !line.translation.isEmpty {
                    text(line.translation, target, SubtitleStyle(size: isLarge ? (isLong ? 17 : 20) : 15, lineHeight: lineHeight,
                                                         han: isLarge ? .bold : .regular, sora: isLarge ? .semibold : .regular, language: target))
                        .foregroundStyle(LT.Color.solo(isSource: false, current: weight))
                        .padding(.top, line.source.isEmpty ? 0 : isLarge ? 3 : 1)
                } else if isWaiting, line.completedAt == nil {
                    WaitingDots(unit: sx)
                        .frame(height: 26)
                        .padding(.top, line.source.isEmpty ? 0 : 3)
                        .transition(.opacity)
                }
            }
            .frame(width: SoloSubtitles.L.textWidth * sx, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(isCurrent ? "solo.current" : "solo.line")
            if let mark {
                NewMarkLine(stage: mark, unit: sx)
                    .padding(.top, 26 * sy)
                    .frame(height: (34 * sy + NewMarkLine.height * sx) * mark.room, alignment: .top)
            }
        }
        .frame(width: SoloSubtitles.L.textWidth * sx, alignment: .leading)
        // 滚动区是倒着的，这一行再倒回来。
        .scaleEffect(y: -1)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: SplitRowSpots.self,
                                       value: [SplitRowSpot(id: line.id,
                                                            y: proxy.frame(in: .named("lines")).minY,
                                                            top: proxy.frame(in: .named("roll")).minY,
                                                            height: proxy.size.height,
                                                            line: lineHeight)])
            }
        }
        // 离正在看的那句越远越淡，最淡 0.8。
        .opacity(distance <= 1 ? 1 : max(0.8, 1.05 - distance * 0.05))
    }

    private func text(_ string: String, _ language: DialLanguage, _ style: SubtitleStyle) -> some View {
        Text(string)
            .modifier(style)
            .spoken(string, in: language.id)
            // 还在出字时直接换上新文字，不整句淡入淡出；说完以后换字号仍有过渡。
            .contentTransition(line.completedAt == nil ? .identity : .interpolate)
    }
}

/// 固定在屏幕中部的刻度：橙格不动，对准正在看的那句，越往上越早。
private struct SoloTicks: View {
    let ids: [UUID]
    let base: Int
    let roll: SplitRoll
    let bar: PositionBar
    let height: CGFloat
    let sx: CGFloat
    let sy: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Tick: Identifiable {
        let id: UUID
        let index: Int
    }

    var body: some View {
        let position = Double(base) + roll.fraction, half = Double(height / 2)
        let visible = bar.visible(around: Int(position.rounded()), before: half, after: half)
        let ticks = visible.filter(ids.indices.contains).map { Tick(id: ids[$0], index: $0) }
        ZStack(alignment: .topTrailing) {
            Color.clear
            ForEach(ticks) { tick in
                TickMark(distance: abs(Double(tick.index) - position), current: LT.Color.accent, sx: sx, sy: sy)
                    .transition(reduceMotion ? .opacity
                                : .modifier(active: GrowAcross(scale: 0.01), identity: GrowAcross(scale: 1)).combined(with: .opacity))
                    .offset(y: height / 2 - CGFloat((Double(tick.index) - position) * bar.pitch) - TickMark.height * sy / 2)
            }
            .padding(.trailing, TickMark.trailing * sx)
        }
        .animation(LT.Motion.settle(reduceMotion, 0.46), value: ids.count)
    }
}

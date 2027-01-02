import SwiftUI
import LiveTransCore

/// 单向翻译的字幕（画板「单向翻译 · 新界面」，2026-12-26 Ralph 定）：最新一句在最底下，越往上越早、越淡，滑到顶栏后面渐渐隐去。
/// 原文小一号在上，译文在下；大字一直留给最新一句，往回看时别的句子字号不变，只变亮（2026-12-31 Ralph 定）。
/// 滚动、对齐、定位条和面对面那半页是同一套（`SplitRoll`），停在哪另有算法（`SoloStops`）。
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
    /// 话筒开着。
    let isListening: Bool
    /// 菜单、转盘开着，或者正在换模式：停在旧的地方也先不自己回最新。
    let isAside: Bool
    /// 底栏沉下去，字幕一直铺到话筒上面；往回翻时底栏跟着手指收（2026-12-31 做进 App）。
    let keys: KeyStage
    /// 接着翻旧记录时，上次最后一句底下的「New」。
    let marks: NewMarkStage
    /// 数字一变就滑回最新一句：开始说话的时候。
    let toLatest: Int
    let sx: CGFloat
    let sy: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    /// 此刻滚到哪，带小数；刻度和文字深浅都看它。
    @State private var roll = SplitRoll()
    /// 往回翻时已经排到第几句，见 `SplitRoll.reach`。
    @State private var reach = 0
    @State private var topID: UUID?
    @State private var scrubStart: SplitScrub?
    @GestureState private var isScrubbing = false
    @State private var glideTicks = 0
    /// 自己滑到半路被打断了几次。
    @State private var strayTicks = 0
    @State private var restTicks = 0
    @State private var scrubTicks = 0
    /// 停在最新一句，新句子来了跟着走；往回看时是 false，画面不动。
    @State private var followsLatest = true
    /// 看过的最新一句。往回看时又来了新的，回到最新的圆键变亮。
    @State private var seenID: UUID?
    /// 回到最新的圆键出来没有。
    @State private var arrow = SoloArrow()
    @State private var arrowNods = 0
    /// 一屏放不下了：右边有刻度。
    @State private var isTall = false
    @State private var home = SoloHomeWatch()
    /// 到点该自己回最新了，到过几次。
    @State private var homeTicks = 0

    enum L {
        static let pageWidth: CGFloat = 393
        static let textLeading: CGFloat = 32.5
        static let textWidth: CGFloat = 328
        /// 字幕从屏幕上多高开始露出来，和一共多高。
        static let top: CGFloat = 44
        static let height: CGFloat = 657
        /// 底栏沉下去，多铺多少：大约多看到一句半（2026-12-27 做进 App）。
        static let grow: CGFloat = 76
        /// 底栏收着时，最新一句底下再往下多少淡没。
        static let foot: CGFloat = 68
        /// 底栏沉下去的路上，它让出来的地方走得比字快。
        static let sink: CGFloat = 190
        /// 转盘整个展开时往上让多少。
        static let lift: CGFloat = 149
        /// 最新一句的底离这一块的底多远，这一段用来渐隐。
        static let inset: CGFloat = 20
        /// 顶上渐隐多高。
        static let fade: CGFloat = EdgeFade.height
        static let lineGap: CGFloat = 12
        /// 最新那句大字和上面一句多隔一点。
        static let gapAbove: CGFloat = 4
        static let hintLine: CGFloat = 26

        /// 换句：新的一句上来、上一句收小、刻度走一格，是同一个动作、同一条曲线，一起到。
        static func change(_ reduceMotion: Bool) -> Animation {
            let curve = SoloShrink.curve
            return reduceMotion ? .linear(duration: 0.01) : .timingCurve(curve.x1, curve.y1, curve.x2, curve.y2, duration: SoloShrink.duration)
        }

        /// 定位条固定在屏幕中部，橙格的中心在 426。
        static let barTop: CGFloat = 276
        static let barHeight: CGFloat = 300
        static let barWidth: CGFloat = 44
        static let barFade: CGFloat = 60

        /// 画布上高 `y` 的地方在屏幕上多高：底栏和键贴着屏幕底边、跟着宽度缩放，屏幕矮时它们伸得更高。
        static func line(_ y: CGFloat, _ sx: CGFloat, _ sy: CGFloat) -> CGFloat {
            y * sy - max(0, sx - sy) * (FaceToFaceLayout.pageHeight - y)
        }

        /// 屏幕矮的机型上，底栏和键伸得更高，字幕的底边跟着提上去多少。`height`：字幕这一块多高，画布上的。
        static func short(_ sx: CGFloat, _ sy: CGFloat, height: CGFloat) -> CGFloat {
            max(0, sx - sy) * (FaceToFaceLayout.pageHeight - top - height)
        }

        /// 底栏沉到 `sink`，字幕的底边往下多少，屏幕上的，凑成整像素。滚动位置也照这个数补，
        /// 两边各自凑整的话，快停下来时字会一像素一像素地来回抖。
        static func drop(_ sink: CGFloat, _ sx: CGFloat, _ sy: CGFloat, scale: CGFloat) -> CGFloat {
            let exact: CGFloat = grow * max(sx, sy) * max(0, min(1, sink))
            return CGFloat(SlideCarry.whole(Double(exact), scale: Double(scale)))
        }

        /// 底栏收着时，从最旧那句停的地方到最新一句的底，在屏幕上多长。
        static func span(_ sx: CGFloat, _ sy: CGFloat) -> CGFloat {
            CGFloat(SoloStops.line - SoloStops.top) * sy - short(sx, sy, height: height + grow)
        }
    }

    /// 从新到旧。
    private var rows: [SubtitleTranscript.Line] { lines.reversed() }

    private var long: LongSentence {
        // 一直按底栏收着时的大小算，底栏来回动的时候停的地方不变。
        let page: CGFloat = (L.height + L.grow - L.inset) * sy - L.short(sx, sy, height: L.height + L.grow)
        return LongSentence(page: Double(page), fade: Double(L.fade * sy))
    }

    var body: some View {
        let rows = self.rows
        ZStack(alignment: .topLeading) {
            ScrollViewReader { proxy in
                list(rows)
                    .onAppear { roll.proxy = proxy }
            }
            .modifier(SoloWindow(progress: MotionStill.bend(isPanelOpen), ring: hasRing ? 1 : 0, keys: keys, sx: sx, sy: sy))
            if hasRail {
                positionBar(rows)
                    .frame(width: L.pageWidth * sx, alignment: .trailing)
                    .offset(y: L.barTop * sy)
                    // 出来时刻度自己一格一格伸出来，不整条淡入。
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
            SoloDown(isOut: arrow.isOut && !isPanelOpen, isBright: hasUnseen, nods: arrowNods, keys: keys, sx: sx, sy: sy) {
                scrubTicks += 1
                glide(to: 0, duration: 0.56)
                settleBar(at: 0)
            }
            // 手指碰到屏幕哪里都算，从头计时。
            TouchWatch(onDown: { _ in touched(true) }, onMove: { _ in }, onUp: { touched(false) })
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: L.pageWidth * sx, height: FaceToFaceLayout.pageHeight * sy, alignment: .topLeading)
        .animation(LT.Motion.appear, value: hasRail)
        .feel(.dial, trigger: scrubTicks)
        #if DEBUG
        .overlay(alignment: .topTrailing) { GlideTraceElement() }
        .overlay(alignment: .topTrailing) { if SlideTrial.asked != nil { SlideTraceElement() } }
        .overlay(alignment: .topTrailing) { if SlideCarryCheck.isOn { SlideCarryElement() } }
        .overlay(alignment: .topTrailing) { if SoloBreakTrace.isOn { SoloBreakElement() } }
        #endif
        .onAppear {
            seenID = rows.first?.id
            followFinger()
        }
        #if DEBUG || PREVIEW_BYPASS
        .task {
            // 截图入口 `solo-lines-24-at11`：往回看到第几句（0 是最新）。
            guard let part = LaunchScreen.name?.split(separator: "-").first(where: { $0.hasPrefix("at") && Int($0.dropFirst(2)) != nil }),
                  let index = Int(part.dropFirst(2)) else { return }
            try? await Task.sleep(for: .seconds(0.6))
            glide(to: index, duration: 0.3)
            settleBar(at: index)
        }
        #endif
        .onChange(of: rows.first?.id) { _, latest in
            // 正在看最新一句就跟着走；往回看时不动，只有圆键变亮、点一下。
            let isReading = rows.contains { $0.id == topID }
            guard followsLatest || !isReading else {
                arrowNods += 1
                return
            }
            // 手指正拖着定位条：位置由手定，新的一句先记成没看过。
            if scrubStart != nil, isReading {
                followsLatest = false
                return
            }
            followsLatest = true
            seenID = latest
            arrive()
        }
        .onChange(of: topID) { _, id in
            followsLatest = roll.headsHome || id == nil || id == self.rows.first?.id
            if followsLatest { seenID = self.rows.first?.id }
        }
        .onChange(of: strayTicks) { _, _ in
            guard !roll.headsHome else { return }
            followsLatest = topID == nil || topID == self.rows.first?.id
        }
        .onChange(of: followsLatest, initial: true) { _, follows in marks.isAtLatest = follows }
        .onChange(of: toLatest) { _, _ in
            if roll.away(inset: L.inset * sy) > 1 { glide(to: 0, duration: 0.46) }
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
        .onChange(of: homeTicks) { _, _ in goHome() }
        .onChange(of: [isListening, hasUnseen, isAside]) { _, _ in waitHome() }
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
    private var hasRail: Bool { isTall && lines.count > 1 }

    // MARK: - 回到最新

    private func touched(_ isDown: Bool) {
        home.touch(isDown)
        waitHome()
    }

    /// 还在翻译，停在旧的地方 8 秒没碰屏幕，又来了新句子：自己滑回最新一句。开着旁白时不回，免得正念着的那句没了。
    private func waitHome() {
        // 只记一笔，到时候再看。等的这几秒里又来了几句，这里留着的还是开始等那一刻的句子，照它滑会滑回旧的那句。
        home.wait(isListening: isListening, hasUnseen: hasUnseen, isBusy: isAside || SoloSpoken.isOn) { homeTicks += 1 }
    }

    private func goHome() {
        guard isListening, hasUnseen, !isAside, !SoloSpoken.isOn, scrubStart == nil, !roll.isMoving else { return }
        glide(to: 0, duration: 0.62)
    }

    /// 一屏放不放得下、离最新一句多远。每滚一帧都会来，变了才改。
    private func look() {
        let tall = roll.stops.map { !$0.fits } ?? false
        if isTall != tall { isTall = tall }
        // 正往最新一句滑，圆键马上收走，不等滑到。
        let away = roll.headsHome ? 0 : Double(roll.away(inset: L.inset * sy) / sy)
        var next = arrow
        if next.move(to: away, isAllowed: tall) { arrow = next }
    }

    // MARK: - 文字

    private func list(_ rows: [SubtitleTranscript.Line]) -> some View {
        let sy = self.sy, long = self.long
        let inset = L.inset * sy
        // 最旧那句上面留的白：底栏收着时，翻到头正好停在菜单键下面。
        let head: CGFloat = (L.height + L.grow - L.inset) * sy - L.span(sx, sy)
        // 底栏收着时，往底下滑出去的字要走这么远才淡没。
        let foot: CGFloat = keys.isRoomy ? L.foot * sy : 1
        let top = topIndex, base = self.base
        let stamp = SplitRoll.stamp(rows.lazy.map { ($0.id, $0.source.utf8.count + $0.translation.utf8.count) })
        return ScrollView {
            VStack(alignment: .leading, spacing: L.lineGap * sy) {
                ForEach(Array(rows.prefix(max(reach, SplitRoll.reach(for: top))).enumerated()), id: \.element.id) { index, line in
                    SoloRow(line: line, index: index, base: base, roll: roll, isLarge: index == 0, isCurrent: index == top,
                            isWaiting: index == 0 && isBusy, source: source, target: target, long: long,
                            mark: marks.after == line.id ? marks : nil, sx: sx, sy: sy)
                        .padding(.bottom, index == 0 ? L.gapAbove * sy : 0)
                        // 每行都占满：一列的宽度要是正好等于最宽那句，页面一平移，取整差一点它就折行。
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(enter(rises: index == 0 && rows.count > 1))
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
                            let gone = min(max(0, (inset - frame.minY) / max(frame.height, foot)), 1)
                            return content
                                .blur(radius: gone > 0.03 ? 3 * gone : 0)
                                .opacity(gone > 0.03 ? 1 - gone : 1)
                        }
                        .padding(EdgeRoom.back)
                        #if DEBUG
                        .modifier(SlideDot(id: line.id, dots: roll.dots))
                        #endif
                }
            }
            .scrollTargetLayout()
            .coordinateSpace(.named("lines"))
            // 新的一句进来，其余往上让；正在说的一句折成两行时，上面的滑上去。往回看时不动。
            .animation(followsLatest ? L.change(reduceMotion) : nil, value: rows.first?.id)
            .animation(followsLatest ? LT.Motion.settle(reduceMotion, 0.34) : nil, value: rows.first?.translation)
            .animation(followsLatest ? LT.Motion.settle(reduceMotion, 0.34) : nil, value: rows.first?.source)
            .padding(.leading, L.textLeading * sx)
            .padding(.bottom, rows.isEmpty ? 0 : head)
            .background { ScrollViewFinder(roll: roll) }
        }
        .contentMargins(.top, inset, for: .scrollContent)
        .onPreferenceChange(SplitRowSpots.self) { rolled($0, stamp) }
        .scrollTargetBehavior(SplitSnap(roll: roll, large: topID, inset: inset))
        .scrollIndicators(.hidden)
        // 一屏放得下也能往下拉一点，底栏跟着收。
        .scrollBounceBehavior(rows.isEmpty ? .basedOnSize : .always)
        // 收着时字一直露到底栏原来的地方，边上由 `SoloWindow` 淡出。
        .scrollClipDisabled()
        .modifier(FocusHeight(keys: keys, width: (L.textLeading + L.textWidth) * sx, base: L.height * sy, grow: L.grow * sy))
        .coordinateSpace(.named("roll"))
        .scaleEffect(y: -1)
    }

    /// 新的一句怎么进来。跟着最新时从底下上来，和上一句往上让是同一段路、同一条曲线，两句不叠在一起；
    /// 往回看时上一句原地收小，新的等它让开了再出来。
    private func enter(rises: Bool) -> AnyTransition {
        if reduceMotion { return .opacity.animation(.easeOut(duration: 0)) }
        let fade = Animation.easeOut(duration: 0.42)
        guard followsLatest else { return .opacity.animation(fade.delay(0.3)) }
        guard rises else { return .opacity.animation(fade) }
        let gap = L.lineGap * sy
        let rise = AnyTransition.modifier(active: SoloRise(share: 1, gap: gap), identity: SoloRise(share: 0, gap: gap))
        return .opacity.animation(fade).combined(with: rise.animation(L.change(false)))
    }

    /// 每排一次版、每滚一帧都会来。
    private func rolled(_ spots: [SplitRowSpot], _ stamp: Int) {
        roll.long = long
        let before = roll.rows
        roll.rows = spots.sorted { $0.y < $1.y }
        roll.layStops(from: before, unit: L.span(sx, sy) / CGFloat(SoloStops.line - SoloStops.top), isWhole: spots.count == lines.count)
        look()
        if roll.isTouched { roll.cancelGlide() }
        if roll.isMoving || scrubStart != nil { roll.isLoose = true }
        if roll.holds(stamp, reading: topID), let topID, scrubStart != nil || !followsLatest, roll.glide == nil {
            // 前面多出来多少，位置就补多少，只补一次：正在看的那句在屏幕上不动。
            if roll.nudge(from: before, reading: topID) { return }
        }
        // 新的一句刚进来、`arrive` 还没跑：先不认位置，不然刚说完的那句会不带动画地先灰一下。
        if followsLatest, let seenID, seenID != rows.first?.id { return }
        guard let place = roll.place(inset: L.inset * sy) else { return }
        // 自己滑到位的途中、拖定位条的途中，位置由那边定。
        guard roll.glide == nil, scrubStart == nil, rows.contains(where: { $0.id == place.id }) else { return }
        show(place.id, place.fraction)
        roll.slid = place.slid
        roll.waitForRest { restTicks += 1 }
    }

    /// 真的停下、手也抬起来了，还差一点没对准的，对准。
    private func rested() {
        guard scrubStart == nil, roll.glide == nil, !roll.isRunning, roll.isLoose, !lines.isEmpty else { return }
        roll.isLoose = false
        guard roll.fraction > 0 else { return }
        glide(to: topIndex, duration: 0.32)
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
        // 手动过了：停下以后要对准一句，见 `rested`。
        roll.isLoose = true
        roll.waitForRest { restTicks += 1 }
    }

    /// 刻度和文字深浅走到这里；过了半句，正在看的就换成下一句。
    private func show(_ id: UUID, _ fraction: Double) {
        if roll.id != id { roll.id = id }
        if roll.fraction != fraction { roll.fraction = fraction }
        let rows = self.rows
        let index = min(Int((Double(base) + fraction).rounded()), rows.count - 1)
        if topID != rows[index].id { topID = rows[index].id }
        roll.large = rows[index].id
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
            .contentShape(Rectangle())
            .gesture(scrub(bar))
            .accessibilityElement()
            .accessibilityLabel("定位条")
            .accessibilityValue("从新到旧第 \(topIndex + 1) 句，共 \(rows.count) 句" + (hasUnseen ? "，有新的句子" : ""))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: pick(topIndex - 1)
                case .decrement: pick(topIndex + 1)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("solo.bar")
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
                if position > 0.5 { lowerToRead() }
                let lead = scrub.lead * max(0, 1 - abs(position - start))
                if !roll.scrub(to: rows[index].id, fraction: position - Double(index), lead: lead) {
                    roll.proxy?.scrollTo(rows[index].id, anchor: .top)
                }
            }
            .onEnded { value in
                if scrubStart == nil, hypot(value.translation.width, value.translation.height) < 10 {
                    scrubTicks += 1
                    let y = value.location.y
                    let offset = Double(L.barHeight / 2 * sy - y)
                    pick(bar.index(tappedAt: offset, current: topIndex))
                } else {
                    endScrub()
                }
            }
    }

    /// 还在自己滑的时候按上来，从屏幕上此刻的位置接着拖。
    private func beginScrub() {
        let inset = L.inset * sy
        roll.cancelCarry()
        roll.cancelRun()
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
        settleBar(at: topIndex)
    }

    /// 点一格刻度，去第 `index` 句。
    private func pick(_ index: Int) {
        glide(to: index, duration: 0.46)
        settleBar(at: index)
    }

    /// 拖刻度、点刻度停在第 `index` 句：看旧的底栏收着，回到最新一句它就回来。
    private func settleBar(at index: Int) {
        if index <= 0 { keys.cameToLatest() } else { lowerToRead() }
    }

    private func lowerToRead() {
        // 一屏放得下，没有旧的要翻。
        guard roll.stops?.fits == false else { return }
        keys.lowerToRead()
    }

    // MARK: - 手指

    /// 往旧的翻，底栏跟着手指收；往新的翻，跟着回来。底栏让出来的地方变大变小，字都留在手指底下。
    private func followFinger() {
        let sx = self.sx, sy = self.sy, inset = L.inset * sy, scale = displayScale
        keys.onSink = { [weak roll = self.roll] from, to in
            guard let roll, roll.stops?.fits == false else { return }
            roll.hold(against: L.drop(from, sx, sy, scale: scale) - L.drop(to, sx, sy, scale: scale))
        }
        roll.onPan = { [weak roll = self.roll, keys] pan in
            guard let roll, let scrollView = roll.scrollView else { return }
            // App 忙时系统漏算的那段，字补了，底栏也照着补。
            let place = Double((pan.translation(in: nil).y + roll.missed) / sy)
            let fits = roll.stops?.fits ?? true
            switch pan.state {
            case .began:
                guard !roll.rows.isEmpty else { return }
                #if DEBUG
                if SlideTrial.asked != nil { SlideTrace.shared.start(scrollView, roll: roll) { (keys.sink, keys.focus) } }
                #endif
                roll.beginHold()
                keys.slideBegan()
                keys.slide(to: place)
                if fits { roll.stretch(to: place, unit: sy) }
            case .changed:
                keys.slide(to: place)
                if fits { roll.stretch(to: place, unit: sy) }
            case .ended, .cancelled, .failed:
                // 停住再抬手，系统有时还会交来停之前的速度，见 `SplitSnap`。
                let speed: CGFloat = pan.state == .ended && !roll.touch.wasStill ? pan.velocity(in: nil).y : 0
                let rate = scrollView.decelerationRate.rawValue
                let ahead = speed / 1000 * rate / (1 - rate)
                keys.slideEnded(speed: Double(speed / sy), canTurn: !fits && !keys.isListening, onLatest: roll.isLatest(ahead: ahead, inset: inset),
                                isCut: pan.state != .ended)
                // 底栏还要带着字走一段：两段合成一段，字一路往一边走，停在上面定底栏收不收时算的那一句。
                if !fits, !UIAccessibility.isReduceMotionEnabled {
                    let goal: CGFloat = keys.isFocused ? 1 : 0
                    let fall: CGFloat = L.drop(keys.sink, sx, sy, scale: scale) - L.drop(goal, sx, sy, scale: scale)
                    roll.beginCarry(speed: speed, ahead: ahead, inset: inset, fall: fall)
                }
                #if DEBUG
                SlideTrace.shared.lift()
                #endif
            default:
                break
            }
        }
    }

    /// 来了新的一句：排上去、刻度归位是同一个动作，同一条曲线。
    private func arrive() {
        let rows = self.rows
        guard let id = rows.first?.id else { return }
        let duration = reduceMotion ? 0.01 : SoloShrink.duration, animation = L.change(reduceMotion)
        roll.beginGlide(animation, duration: duration) { glideTicks += 1 }
        withAnimation(animation) {
            topID = id
            roll.id = id
            roll.fraction = 0
            roll.proxy?.scrollTo(id, anchor: .top)
        }
    }

    /// 滑到第 `index` 句停下。途中刻度和深浅都看字滑到了哪。
    private func glide(to index: Int, duration: Double) {
        let rows = self.rows
        guard !rows.isEmpty else { return }
        let index = min(max(0, index), rows.count - 1), id = rows[index].id, isHome = index == 0
        let needed = SplitRoll.reach(for: index)
        if reach < needed { reach = needed }
        #if DEBUG
        // 点圆键、点刻度这几下没有手指拖，从这里开始记。
        if SlideTrial.asked != nil, let scrollView = roll.scrollView {
            SlideTrace.shared.follow(scrollView, roll: roll) { [keys] in (keys.sink, keys.focus) }
            SlideTrace.shared.mark(to: index, duration: duration)
        }
        #endif
        roll.run(duration: reduceMotion ? 0 : duration, isHome: isHome,
                 to: { [weak roll = self.roll] in isHome ? roll?.rows.first?.y : roll?.stop(of: id) },
                 lost: { strayTicks += 1 }, ended: { glideTicks += 1 })
        if isHome {
            followsLatest = true
            seenID = id
        }
        look()
    }
}

/// 新的一句从自己那么高的地方底下上来。只在画面上挪，量位置时当它已经到了。
private struct SoloRise: ViewModifier {
    let share: CGFloat
    let gap: CGFloat

    func body(content: Content) -> some View {
        content.modifier(Shift(share: share, gap: gap).ignoredByLayout())
    }

    private struct Shift: GeometryEffect {
        var share: CGFloat
        let gap: CGFloat

        var animatableData: CGFloat {
            get { share }
            set { share = newValue }
        }

        /// 滚动区是倒着的：往上减，在屏幕上是往下。
        func effectValue(size: CGSize) -> ProjectionTransform {
            ProjectionTransform(CGAffineTransform(translationX: 0, y: -share * (size.height + gap)))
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

    @Environment(\.displayScale) private var displayScale

    private typealias L = SoloSubtitles.L

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, ring) }
        set { (progress, ring) = (newValue.first, newValue.second) }
    }

    func body(content: Content) -> some View {
        let sink = max(0, min(1, keys.sink))
        let height: CGFloat = L.height - L.lift * max(0, progress) * min(1, ring)
        // 底栏和键跟着屏幕宽度缩放。屏幕矮的机型（iPhone SE）上它们伸得更高，这一块的底边跟着提上去，最新一句才不会被盖住。
        // 底栏沉下去让出来的那一段单算，见 `L.drop`。
        let shown: CGFloat = max(1, height * sy - L.short(sx, sy, height: height) + L.drop(sink, sx, sy, scale: displayScale))
        // 底栏沉下去，底边淡得更长；沉的路上，它刚让出来的地方也先露出字。
        let foot: CGFloat = (L.inset + (L.foot - L.inset) * sink * sink) * sy
        let bared: CGFloat = max(0, min(L.grow, L.sink * sink) - L.grow * sink) * sy
        let whole: CGFloat = shown + bared + foot - L.inset * sy
        content
            .frame(height: shown, alignment: .bottom)
            .mask(alignment: .top) {
                let low: [Gradient.Stop] = [.init(color: .black, location: 1 - foot / whole), .init(color: .clear, location: 1)]
                LinearGradient(stops: EdgeFade.stops(from: L.fade * sy / whole, to: 0) + low, startPoint: .top, endPoint: .bottom)
                    .frame(height: whole)
            }
            .contentShape(Rectangle())
            .padding(.top, L.top * sy)
    }
}

/// 一句：原文 13、译文 15；最新一句原文 15、译文 20（很长时 17）。相邻两句按滑过去的比例交接深浅。字怎么画见 `SoloSentence`。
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // 只有最新那一句要分长短；滑动时每行每帧都会重算，不多数一遍字。
        let isLong = isLarge && SubtitleSize.isLong(line.translation)
        let lineHeight: CGFloat = isLarge ? (isLong ? 23 : 26) : 20
        let distance = abs(Double(index - base) - roll.fraction)
        let waits = isWaiting && line.completedAt == nil
        // 整句一次到的也算刚出来，照样由暗到亮。
        let isOpen = isLarge && line.completedAt.map { -$0.timeIntervalSinceNow < 0.6 } ?? true
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SoloSentence(sourceText: line.source, translationText: line.translation, source: source, target: target, isLarge: isLarge,
                             isWaiting: waits, isOpen: isOpen, width: SoloSubtitles.L.textWidth * sx,
                             big: isLarge ? 1 : 0, weight: SoloTone.weight(distance))
                    .animation(reduceMotion ? nil : SoloSubtitles.L.change(false), value: isLarge)
                if line.translation.isEmpty, waits {
                    WaitingDots(unit: sx)
                        .frame(height: 26)
                        // 原文还没来，三个点停在留好的那一块正中；来了往下让到译文的位置。
                        .offset(y: line.source.isEmpty ? -12 : 0)
                        .animation(LT.Motion.settle(reduceMotion, 0.32), value: line.source.isEmpty)
                        .padding(.top, 3)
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
        // 离正在看的那句越远越淡，最淡 0.52。
        .opacity(SoloTone.opacity(distance))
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
    @State private var isOut = false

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
                let distance = abs(Double(tick.index) - position)
                TickMark(distance: distance, current: LT.Color.accent, sx: sx, sy: sy)
                    .modifier(RailTick(isOut: isOut, distance: distance, isCalm: reduceMotion))
                    .transition(reduceMotion ? .opacity
                                : .modifier(active: GrowAcross(scale: 0.01), identity: GrowAcross(scale: 1)).combined(with: .opacity))
                    .offset(y: height / 2 - CGFloat((Double(tick.index) - position) * bar.pitch) - TickMark.height * sy / 2)
            }
            .padding(.trailing, TickMark.trailing * sx)
        }
        .animation(LT.Motion.settle(reduceMotion, 0.46), value: ids.count)
        .onAppear { isOut = true }
    }
}

/// 刻度第一次出来：字停稳了，从橙色那格往两头，一格一格从右边伸出来。
private struct RailTick: ViewModifier {
    let isOut: Bool
    let distance: Double
    let isCalm: Bool

    private var motion: Animation {
        if isCalm { return .easeOut(duration: 0.3).delay(SoloRail.wait) }
        return .timingCurve(0.22, 1, 0.36, 1, duration: SoloRail.length).delay(SoloRail.wait + SoloRail.delay(distance))
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: isOut || isCalm ? 1 : 0.01, y: 1, anchor: .trailing)
            .opacity(isOut ? 1 : 0)
            .animation(motion, value: isOut)
    }
}

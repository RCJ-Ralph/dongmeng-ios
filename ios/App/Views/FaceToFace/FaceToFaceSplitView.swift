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
    let sx: CGFloat
    let sy: CGFloat

    private static let dividerY: CGFloat = 386.2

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
                .frame(height: Self.dividerY * sy, alignment: .bottom)
            LT.Color.hairline
                .frame(width: 328 * sx, height: max(1, 0.74 * sy))
            half(.near, language: near)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func half(_ side: Side, language: DialLanguage) -> some View {
        SplitHalf(side: side, texts: Self.texts(lines, for: side), language: language,
                  isTalking: talking == side, inConversation: inConversation, sx: sx, sy: sy)
    }
}

/// 半页，按自己这一方的方向排：中线在上，越往下越早。坐标是 393 画板上离中线的距离。
private struct SplitHalf: View {
    let side: SubtitleTranscript.Side
    let texts: [FaceToFaceSplitView.Sentence]
    let language: DialLanguage
    let isTalking: Bool
    let inConversation: Bool
    let sx: CGFloat
    let sy: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 滚到最前面的那一句：正文亮的、定位条最长的都是它。
    @State private var topID: UUID?
    /// 用大字的那一句。滚动停下后才换成最前面那句，滚动途中不重排；nil 时是最新一句。
    @State private var largeID: UUID?
    /// 拖定位条时从第几句开始拖；没在拖是 nil。
    @State private var scrubStart: Int?
    /// 拖定位条时刻度停在第几句，带小数，连续跟手；没在拖是 nil。
    @State private var scrubPosition: Double?
    /// 正在看的那句有多高，橙格对准它的正中。
    @State private var currentHeight: CGFloat = 0
    @State private var scrubTicks = 0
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
        /// 大字和下面一句多隔一点。
        static let currentGap: CGFloat = 2
        /// 最早一句也要能滚到最前面，底下留出这么高以外的空白。
        static let lastLine: CGFloat = 34

        /// 「自己说的」圆圈：直径，和离正文左边多远。
        static let markSize: CGFloat = 8
        static let markOffset: CGFloat = -17

        /// 「有新句子」小点的直径，和从中线起多高算点到它。
        static let unseenSize: CGFloat = 5
        static let unseenTap: CGFloat = 20

        static let barWidth: CGFloat = 44
        static let tickTrailing: CGFloat = 8.9
        static let tickHeight: CGFloat = 2
    }

    /// 上半一直排到顶栏后面，越远越淡、越模糊；下半到底栏上方为止。
    private var height: CGFloat { side == .far ? 300 : 268 }
    private var fade: CGFloat { side == .far ? 104 : 52 }
    private var barHeight: CGFloat { side == .far ? 262 : 288 }
    private var name: String { side == .near ? "near" : "far" }

    private var bar: PositionBar {
        PositionBar(count: texts.count, pitch: 11 * sy, travel: 260 * sy)
    }

    private var topIndex: Int {
        texts.firstIndex { $0.id == topID } ?? 0
    }

    private var hasUnseen: Bool {
        !followsLatest && topIndex > 0 && texts.first?.id != seenID
    }

    private var currentID: UUID? {
        texts.contains { $0.id == largeID } ? largeID : texts.first?.id
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            roll
        }
        .frame(width: L.pageWidth * sx, height: (L.textTop + height) * sy, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            if texts.count > 1 {
                positionBar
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
        .onChange(of: texts.first?.id) { _, latest in
            // 正在看最新一句就跟着走；往回看的这一半不动。
            guard followsLatest || !texts.contains(where: { $0.id == topID }) else { return }
            followsLatest = true
            seenID = latest
            withAnimation(LT.Motion.expand(reduceMotion)) {
                largeID = nil
                topID = latest
            }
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
            if topIndex > 0 { jump(to: 0) }
        }
        .task(id: topID) {
            // 又滚到别的句子时上一次等待会取消，所以只有停下来才放大。
            guard let topID, (try? await Task.sleep(for: .milliseconds(180))) != nil else { return }
            // 手还按在定位条上就先不放大，松手时再和对齐一起做。
            guard scrubStart == nil else { return }
            let next = topID == texts.first?.id ? nil : topID
            guard next != largeID else { return }
            withAnimation(LT.Motion.letter(reduceMotion)) { largeID = next }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(side == .near ? "我方看的一半" : "对方看的一半（倒置）")
    }

    // MARK: - 文字

    /// 还没有句子时，用这一方的语言提示怎么开口。
    private var hint: some View {
        Text(language.talkHint)
            .font(LTFont.subtitle(22, for: language))
            .foregroundStyle(LT.Color.archiveSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: L.textWidth * sx, alignment: .leading)
            .padding(.leading, L.textLeading * sx)
            .padding(.top, L.textTop * sy)
            .allowsHitTesting(false)
            .accessibilityIdentifier("f2f.\(name).hint")
    }

    private var roll: some View {
        let height = self.height * sy
        let fade = self.fade * sy
        let inset = L.textTop * sy
        let blurs = side == .far
        let current = currentID
        let topIndex = self.topIndex
        let top = texts.isEmpty ? nil : texts[topIndex].id
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: L.lineGap * sy) {
                ForEach(Array(texts.enumerated()), id: \.element.id) { index, line in
                    row(line, isCurrent: line.id == top, isLarge: line.id == current)
                        .transition(.opacity)
                        .animation(.easeOut(duration: 0.2)) { content in
                            content.opacity(Self.opacity(distance: abs(index - topIndex)))
                        }
                        .visualEffect { content, proxy in
                            let frame = proxy.frame(in: .named("roll"))
                            let depth = min(max(0, (frame.midY - inset - (height - fade)) / fade), 1)
                            // 往中线滑出去的一句：滑走多少就淡掉、虚掉多少，不在边上一刀切断。
                            let gone = min(max(0, (inset - frame.minY) / max(frame.height, 1)), 1)
                            return content
                                .blur(radius: max(blurs ? 4 * depth : 0, gone > 0.03 ? 3 * gone : 0))
                                .opacity(gone > 0.03 ? 1 - gone : 1)
                        }
                }
            }
            .scrollTargetLayout()
            // 新的一句进来，其余往外让；正在说的一句折成两行时，下面的滑下去。往回看时不动。
            .animation(followsLatest ? LT.Motion.expand(reduceMotion) : nil, value: texts.first?.id)
            .animation(followsLatest && !reduceMotion ? .easeOut(duration: 0.26) : nil, value: texts.first?.text)
            // 左边的空白留在滚动区里，圆圈画在那儿才不会被裁掉。
            .padding(.leading, L.textLeading * sx)
            .padding(.bottom, texts.count > 1 ? height - L.lastLine * sy : 0)
        }
        // 滚动区一直到中线，正文仍从离中线 22 的地方排起，中间这段用来渐隐。
        .contentMargins(.top, inset, for: .scrollContent)
        .onPreferenceChange(CurrentHeightKey.self) { currentHeight = $0 }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $topID, anchor: .top)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: (L.textLeading + L.textWidth) * sx, height: inset + height)
        .coordinateSpace(.named("roll"))
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0),
                                   .init(color: .black.opacity(0.4), location: inset / 2 / (inset + height)),
                                   .init(color: .black, location: inset / (inset + height)),
                                   .init(color: .black, location: 1 - fade / (inset + height)),
                                   .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }

    /// 离正在看的那句越远越淡，每句淡一点；最淡 0.72。
    private static func opacity(distance: Int) -> Double {
        distance == 0 ? 1 : max(0.72, 1.07 - Double(distance) * 0.07)
    }

    /// 大字 22（很长时 18），其余 15；正在看的一句是白色。思源黑体自带的行高够松，Sora 补一点行距。
    /// 自己说的一句前面有个圆圈，对方说的没有（2026-12-25 Ralph 定）。
    private func row(_ line: FaceToFaceSplitView.Sentence, isCurrent: Bool, isLarge: Bool) -> some View {
        let text = line.text
        let isHan = language == .chinese
        let size: CGFloat = isLarge ? (SubtitleSize.isLong(text) ? 18 : 22) : 15
        let small = isHan ? LTFont.han(size, line.isMine ? .regular : .medium) : LTFont.sora(size)
        let spacing: CGFloat = size == 22 ? 1.3 : (size == 18 ? 2.3 : 2.1)
        let lineHeight: CGFloat = size == 22 ? 29 : (size == 18 ? 25 : 21)
        return Group {
            if text.isEmpty {
                WaitingDots(unit: sx).frame(height: lineHeight * sy)
            } else {
                Text(text)
                    .font(isLarge ? LTFont.subtitle(size, for: language) : small)
                    .lineSpacing(isHan ? 0 : spacing)
                    .foregroundStyle(isCurrent ? LT.Color.title : (line.isMine ? LT.Color.subtitleMine : LT.Color.subtitleTheirs))
                    .fixedSize(horizontal: false, vertical: true)
                    // 还在出字时直接换上新文字，不整句淡入淡出；说完以后换字号仍有过渡。
                    .contentTransition(line.isOpen ? .identity : .interpolate)
            }
        }
            .background {
                if isCurrent {
                    GeometryReader { proxy in
                        Color.clear.preference(key: CurrentHeightKey.self, value: proxy.size.height)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if line.isMine {
                    mineMark(isCurrent: isCurrent)
                        .offset(x: L.markOffset * sx, y: (lineHeight * sy - L.markSize * sx) / 2)
                }
            }
            .padding(.bottom, isLarge ? L.currentGap * sy : 0)
            .animation(.easeOut(duration: 0.2), value: isCurrent)
            .accessibilityValue(line.isMine ? "自己说的" : "对方说的")
            .accessibilityIdentifier(isCurrent ? "f2f.\(name).current" : "f2f.\(name).line")
    }

    /// 用 Apple 蓝，灰白的空心圆会像句号（2026-12-25 Ralph 定）。平时是小空心圆；正在看的那句变大、变实心，和右边最长那格呼应。
    private func mineMark(isCurrent: Bool) -> some View {
        Circle()
            .strokeBorder(LT.Color.talk, lineWidth: 1.5 * sx)
            .background(Circle().fill(LT.Color.talk).opacity(isCurrent ? 1 : 0))
            .frame(width: L.markSize * sx, height: L.markSize * sx)
            .scaleEffect(isCurrent ? 1 : 0.8)
            .accessibilityHidden(true)
    }

    // MARK: - 快速定位条

    /// 一格一句，像拨轮：橙色那格最长，始终对准正在看的那句的正中，换句子时是刻度在动。
    /// 左右各四格逐格变短，其余一样短；拖的时候刻度连续跟手，长短和颜色一起过渡；两头淡出。
    /// 句子少就短，多一句在远端长出一格；格距、粗细、颜色从头到尾不变（2026-12-25 Ralph 定）。
    /// 这一方按住说话时，最长那格跟着麦克风边框变蓝，松手变回橙色。
    /// 没有单独的「回到最新」键，把刻度拖回头就回去（2026-12-25 Ralph 定）。
    private var positionBar: some View {
        let bar = self.bar
        let position = scrubPosition ?? Double(topIndex)
        let anchor = self.anchor
        let height = barHeight * sy
        let ticks = Array(bar.visible(around: Int(position.rounded()), before: anchor, after: height - anchor))
        return ZStack(alignment: .topTrailing) {
            Color.clear
            ForEach(ticks, id: \.self) { tick in
                mark(distance: abs(Double(tick) - position))
                    .offset(y: anchor + CGFloat((Double(tick) - position) * bar.pitch) - L.tickHeight * sy / 2)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.01, anchor: .topTrailing).combined(with: .opacity))
            }
            .padding(.trailing, L.tickTrailing * sx)
        }
        .animation(scrubPosition == nil ? .easeOut(duration: 0.25) : nil, value: position)
        .animation(.easeOut(duration: 0.25), value: anchor)
        .animation(.easeOut(duration: 0.3), value: texts.count)
        .frame(width: L.barWidth * sx, height: height)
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
            case .increment: jump(to: topIndex - 1)
            case .decrement: jump(to: topIndex + 1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("f2f.\(name).bar")
    }

    /// 往回看时又来了新句子。点它回到最新。
    private var unseenDot: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            Circle().fill(LT.Color.title)
                .frame(width: L.unseenSize * sx, height: L.unseenSize * sx)
                .opacity(reduceMotion ? 1 : Breathing.opacity(at: context.date.timeIntervalSinceReferenceDate))
        }
        .padding(.top, 5 * sy)
        .padding(.trailing, 9.4 * sx)
        .accessibilityHidden(true)
    }

    /// 正在看的那句的正中，从中线量。还没量到高度时按一行大字算。
    private var anchor: CGFloat {
        L.textTop * sy + (currentHeight > 0 ? currentHeight : 29) / 2
    }

    private func mark(distance: Double) -> some View {
        let width = PositionBar.value([14, 11.5, 9.5, 8, 7, 6], at: distance)
        let opacity = PositionBar.value([1, 0.85, 0.7, 0.57, 0.46, 0.38], at: distance)
        let current = max(0, 1 - distance)
        return ZStack {
            Capsule().fill(LT.Color.icon).opacity(opacity * (1 - current))
            Capsule().fill(isTalking ? LT.Color.talk : LT.Color.accent).opacity(current)
                .animation(.easeOut(duration: 0.2), value: isTalking)
        }
        .frame(width: CGFloat(width) * sx, height: L.tickHeight * sy)
    }

    /// 上下拖，刻度跟手走；点一格直接跳。横向滑不算：上半的条在屏幕左边，那里向右滑是打开菜单。
    private func scrub(_ bar: PositionBar) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let move = value.translation
                if scrubStart == nil {
                    guard abs(move.height) > 4, abs(move.height) > abs(move.width) else { return }
                    scrubStart = topIndex
                }
                let start = scrubStart ?? topIndex
                scrubPosition = bar.position(from: start, draggedBy: move.height)
                let index = bar.index(from: start, draggedBy: move.height)
                if index != topIndex, texts.indices.contains(index) {
                    scrubTicks += 1
                    // 途中只滚动、不换字号，免得每过一句就重排一次。
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { topID = texts[index].id }
                }
            }
            .onEnded { value in
                if scrubStart == nil, hypot(value.translation.width, value.translation.height) < 10 {
                    scrubTicks += 1
                    let onDot = hasUnseen && value.location.y < L.unseenTap * sy
                    jump(to: onDot ? 0 : bar.index(tappedAt: value.location.y - anchor, current: topIndex))
                } else if scrubStart != nil {
                    jump(to: topIndex)
                }
                scrubStart = nil
                scrubPosition = nil
            }
    }

    /// 对齐和放大是同一个动作。
    private func jump(to index: Int) {
        guard !texts.isEmpty else { return }
        let index = min(max(0, index), texts.count - 1)
        let id = texts[index].id
        withAnimation(reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: 0.4)) {
            largeID = index == 0 ? nil : id
            topID = id
        }
    }
}

private struct CurrentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

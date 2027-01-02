import CoreText
import LiveTransCore
import SwiftUI

/// 单向的一句，原文在上、译文在下。大字只给最新一句；来了新的一句，它从大字收成小字，断行不变。
///
/// 排版一次到位：`isLarge` 一变，这里占的地方马上就是小字的，收小只在画面上画，滚动位置不用跟着每帧改。
/// `big` 是画到哪了，1 是大字、0 是小字。`weight` 是有多亮，翻动时跟手指，来新句子时跟时间。
struct SoloSentence: View, Animatable {
    let sourceText: String
    let translationText: String
    let source: DialLanguage
    let target: DialLanguage
    let isLarge: Bool
    /// 还在等这一句：原文没来也先把它的高度留好，来了不再把整页往上推一次。
    let isWaiting: Bool
    /// 这一句还没说完。
    let isOpen: Bool
    let width: CGFloat
    var big: Double
    var weight: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(big, weight) }
        set { (big, weight) = (newValue.first, newValue.second) }
    }

    /// 原文留多高。
    static let sourceRoom: CGFloat = 21

    var body: some View {
        let isLong = SubtitleSize.isLong(translationText)
        let above = SoloWords(text: sourceText, language: source, large: .source, small: .smallSource, isSource: true, width: width)
        let below = SoloWords(text: translationText, language: target, large: isLong ? .long : .translation, small: .smallTranslation,
                              isSource: false, width: width)
        // 换字号的那一刻 `big` 还在另一头，从那一帧起就由收小的那份来画，小字不会先闪一下。
        let isMoving = isLarge ? big < 0.999 : big > 0.001
        VStack(alignment: .leading, spacing: 0) {
            if !sourceText.isEmpty {
                SoloPart(words: above, isLarge: isLarge, isOpen: isOpen, color: LT.Color.solo(isSource: true, current: weight), isHidden: isMoving)
            } else if isWaiting {
                Color.clear.frame(width: 1, height: Self.sourceRoom)
            }
            if !translationText.isEmpty {
                SoloPart(words: below, isLarge: isLarge, isOpen: isOpen, color: LT.Color.solo(isSource: false, current: weight), isHidden: isMoving)
                    .padding(.top, sourceText.isEmpty && !isWaiting ? 0 : CGFloat(below.face(isLarge).gap))
            }
        }
        .overlay(alignment: .topLeading) {
            if isMoving {
                ZStack(alignment: .topLeading) {
                    if !sourceText.isEmpty {
                        SoloShrinking(words: above, above: nil, big: big, color: LT.Color.solo(isSource: true, current: weight))
                    }
                    if !translationText.isEmpty {
                        SoloShrinking(words: below, above: sourceText.isEmpty ? nil : above, big: big,
                                      color: LT.Color.solo(isSource: false, current: weight))
                    }
                }
                .frame(width: width, alignment: .topLeading)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        // 里面的位置都由 `big` 算，不再另外带动画；往上让的那一下在外面整行走。
        .transaction { $0.animation = nil }
    }
}

/// 一段字：怎么断行、两种大小各用什么字体。
@MainActor
private struct SoloWords {
    let text: String
    let language: DialLanguage
    let large: SoloFace
    let small: SoloFace
    let isSource: Bool
    let width: CGFloat

    func face(_ isLarge: Bool) -> SoloFace { isLarge ? large : small }

    private func han(_ isLarge: Bool) -> LTFont.HanWeight { isSource ? .medium : isLarge ? .bold : .regular }
    private func sora(_ isLarge: Bool) -> LTFont.SoraWeight { isSource ? .regular : isLarge ? .semibold : .regular }

    func style(_ isLarge: Bool) -> SubtitleStyle {
        let face = self.face(isLarge)
        return SubtitleStyle(size: CGFloat(face.size), lineHeight: CGFloat(face.line), han: han(isLarge), sora: sora(isLarge), language: language)
    }

    func font(_ isLarge: Bool) -> CTFont {
        let name = language == .chinese ? han(isLarge).name : sora(isLarge).name
        return CTFontCreateWithName(name as CFString, CGFloat(face(isLarge).size), nil)
    }

    var broken: SoloBroken { SoloBroken.of(self) }
}

/// 断好的一段。滑动时每行每帧都要，记下来不重复断。
@MainActor
private final class SoloBroken {
    let lines: [SoloLine]
    /// 画出来的整段。
    let shown: String
    private let words: SoloWords
    /// 每一行用大字、小字排各有多宽，收小的时候才量。
    private(set) lazy var wide: [Double] = lines.map { SoloBreaks.width(of: $0.text, font: words.font(true)) }
    private(set) lazy var narrow: [Double] = lines.map { SoloBreaks.width(of: $0.text, font: words.font(false)) }

    private init(_ words: SoloWords) {
        self.words = words
        // 字块留 1 点，见 `SoloBreaks.width`。
        lines = SoloBreaks.lines(words.text, font: words.font(true), width: Double(words.width) - 1)
        shown = SoloBreaks.joined(lines)
    }

    private static let known: NSCache<NSString, SoloBroken> = {
        let cache = NSCache<NSString, SoloBroken>()
        cache.countLimit = 400
        return cache
    }()

    static func of(_ words: SoloWords) -> SoloBroken {
        let kind = words.isSource ? "s" : "t"
        let key = "\(kind) \(words.language.id) \(words.width) \(words.text)" as NSString
        if let broken = known.object(forKey: key) { return broken }
        let broken = SoloBroken(words)
        known.setObject(broken, forKey: key)
        return broken
    }
}

/// 停着的一段。最新一句新出来的字由暗到亮。
private struct SoloPart: View {
    let words: SoloWords
    let isLarge: Bool
    let isOpen: Bool
    let color: Color
    /// 正在收小，由 `SoloShrinking` 画；这一份只占地方，旁白照样读得到。
    let isHidden: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pad = SoloInkPad()

    var body: some View {
        let broken = words.broken
        Group {
            if isLarge, !reduceMotion {
                let ink = pad.read(words.text.count, isOpen: isOpen)
                TimelineView(SoloInkTimes(until: ink.until)) { context in
                    lit(broken, ink, at: context.date.timeIntervalSinceReferenceDate)
                        .modifier(words.style(true))
                }
            } else {
                Text(broken.shown)
                    .foregroundStyle(isHidden ? Color.clear : color)
                    .modifier(words.style(isLarge))
            }
        }
        #if DEBUG
        .background { if SoloBreakTrace.isOn { SoloBreakRuler(words: words, isLarge: isLarge) } }
        #endif
        // 旁白念的是没断过的原句。
        .spoken(words.text, in: words.language.id)
        .contentTransition(.identity)
    }

    private func lit(_ broken: SoloBroken, _ ink: SoloInk, at time: TimeInterval) -> Text {
        guard !isHidden, let until = ink.until, time < until else {
            return Text(broken.shown).foregroundColor(isHidden ? .clear : color)
        }
        var whole = AttributedString()
        for piece in ink.pieces(broken.lines, at: time) {
            var part = AttributedString(piece.text)
            part.foregroundColor = color.opacity(piece.light)
            whole.append(part)
        }
        return Text(whole)
    }
}

/// 记着最新一句哪些字是什么时候出来的。画的时候顺手记，不触发重画。
@MainActor
private final class SoloInkPad {
    private var ink = SoloInk()

    func read(_ count: Int, isOpen: Bool) -> SoloInk {
        ink.feed(count, at: Date.now.timeIntervalSinceReferenceDate, isOpen: isOpen)
        return ink
    }
}

/// 字还在变亮时一秒画 30 次，全亮了就停，不一直转。
private struct SoloInkTimes: TimelineSchedule {
    let until: TimeInterval?

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> [Date] {
        guard let until else { return [startDate] }
        let start = startDate.timeIntervalSinceReferenceDate
        guard until > start else { return [startDate] }
        let count = Int(((until - start) * SoloInk.rate).rounded(.up))
        let steps = (0..<count).map { startDate.addingTimeInterval(Double($0) / SoloInk.rate) }
        return steps + [Date(timeIntervalSinceReferenceDate: until)]
    }
}

/// 正在收小的一段：一行一行整行收，粗的叠在细的正上面淡掉。
private struct SoloShrinking: View {
    let words: SoloWords
    /// 它上面那一段。
    let above: SoloWords?
    let big: Double
    let color: Color

    var body: some View {
        let broken = words.broken
        let top = SoloShrink.top(big: big, large: words.large, small: words.small,
                                 above: above.map { (lines: $0.broken.lines.count, large: $0.large, small: $0.small) })
        // 从右往左写的，单独拿出一行来排也要照整段的方向。
        let mark = words.language.isRightToLeft ? "\u{200F}" : ""
        ZStack(alignment: .topLeading) {
            ForEach(broken.lines.indices, id: \.self) { index in
                let text = mark + broken.lines[index].text
                let line = SoloShrink.line(index, big: big, top: top, large: words.large, small: words.small,
                                           wide: broken.wide[index], narrow: broken.narrow[index])
                copy(text, isLarge: false, line.light)
                copy(text, isLarge: true, line.bold)
                    .opacity(big)
            }
        }
        .foregroundStyle(color)
    }

    private func copy(_ text: String, isLarge: Bool, _ place: SoloShrink.Copy) -> some View {
        Text(text)
            .modifier(words.style(isLarge))
            .scaleEffect(x: CGFloat(place.x), y: CGFloat(place.y), anchor: .topLeading)
            .offset(y: CGFloat(place.top))
    }
}

#if DEBUG
/// 测试用（`-LTBreaks YES`）：一段字真的画成几行。拿整句的高度倒推会撞数：
/// 2 行原文 4 行译文和 3 行原文 3 行译文只差 2 点（53199416058）；泰文、阿拉伯文用的是系统补的字体，行高也不一样。
/// 所以把断好的字再排一份、宽度不限，只会照断好的行排；画出来的比它高，就是又多折了几行。
@MainActor @Observable final class SoloBreakTrace {
    static let shared = SoloBreakTrace()
    static let isOn = UserDefaults.standard.bool(forKey: "LTBreaks")

    /// 一段一行：「原文或译文,大或小,断成几行,画成几行,这段字」，中间用「｜」隔开。
    private(set) var text = ""
    @ObservationIgnored private var notes: [String: String] = [:]

    func note(_ words: String, isSource: Bool, isLarge: Bool, asked: Int, drawn: Int) {
        let kind: String = isSource ? "原文" : "译文", size: String = isLarge ? "大" : "小"
        notes["\(kind) \(size) \(words)"] = [kind, size, "\(asked)", "\(drawn)", words].joined(separator: "｜")
        text = notes.values.sorted().joined(separator: "\n")
    }
}

private struct SoloBreakRuler: View {
    let words: SoloWords
    let isLarge: Bool

    private struct Mark: Equatable {
        let text: String
        let isLarge: Bool
        let drawn: CGFloat
        let free: CGFloat
    }

    var body: some View {
        let broken = words.broken
        GeometryReader { drawn in
            Text(broken.shown)
                .modifier(words.style(isLarge))
                .fixedSize()
                .hidden()
                .background {
                    GeometryReader { free in
                        Color.clear.onChange(of: Mark(text: words.text, isLarge: isLarge, drawn: drawn.size.height, free: free.size.height),
                                             initial: true) { _, mark in
                            // 宽度不限时排成几行，只看画的字里有几处断开。
                            let laid: Int = broken.shown.components(separatedBy: SoloBreaks.separator).count
                            guard mark.free > 0 else { return }
                            let extra = Int(((mark.drawn - mark.free) / mark.free * CGFloat(laid)).rounded())
                            SoloBreakTrace.shared.note(mark.text, isSource: words.isSource, isLarge: mark.isLarge, asked: broken.lines.count,
                                                       drawn: laid + extra)
                        }
                    }
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 眼睛看不到的 1×1 元素 debug.breaks。
struct SoloBreakElement: View {
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("断成几行")
            .accessibilityValue(SoloBreakTrace.shared.text)
            .accessibilityIdentifier("debug.breaks")
    }
}
#endif

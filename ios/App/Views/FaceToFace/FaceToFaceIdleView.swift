import SwiftUI
import UIKit
import LiveTransCore

/// 面对面还没开始时（方案一，2026-12-25 Ralph 定稿）：中间一条线，两边各用自己的语言问好，
/// 底下是语言名，点它换这一边的语言。上半给对方看，整体旋转 180°。开始说话就缩小淡出，字幕接上。
struct FaceToFaceIdleView: View {
    let near: DialLanguage
    let far: DialLanguage
    let nearGreeting: String
    let farGreeting: String
    /// 正在改哪一边的语言。
    let editing: DialSide?
    let isShown: Bool
    let sx: CGFloat
    let sy: CGFloat
    let onSide: (DialSide) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum L {
        static let dividerY: CGFloat = 386
        static let dividerHeight: CGFloat = 1
        static let leading: CGFloat = 32.5
        static let width: CGFloat = 328
        static let top: CGFloat = 30
        static let size: CGFloat = 34
        static let lineHeight: CGFloat = 42
        static let nameHeight: CGFloat = 44
        static let nameSize: CGFloat = 15
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            LT.Color.hairline
                .frame(width: L.width * sx, height: L.dividerHeight * sy)
                .offset(x: L.leading * sx, y: L.dividerY * sy)
                .opacity(isShown ? 1 : 0)
                .animation(.easeOut(duration: 0.28), value: isShown)
                .allowsHitTesting(false)
            half(.far, language: far, greeting: farGreeting)
                .frame(width: FaceToFaceLayout.pageWidth * sx, height: L.dividerY * sy, alignment: .topLeading)
                .rotationEffect(.degrees(180))
            half(.near, language: near, greeting: nearGreeting)
                .offset(y: (L.dividerY + L.dividerHeight) * sy)
        }
        .frame(width: FaceToFaceLayout.pageWidth * sx, height: FaceToFaceLayout.pageHeight * sy, alignment: .topLeading)
        .allowsHitTesting(isShown)
        .accessibilityHidden(!isShown)
    }

    private func half(_ side: SubtitleTranscript.Side, language: DialLanguage, greeting: String) -> some View {
        let name = side == .near ? "near" : "far"
        let dial: DialSide = side == .near ? .source : .target
        let isEditing = editing == dial
        let font = language.greetingFont(L.size * sx)
        let lines = GreetingBreak.lines(greeting, font: font, width: L.width * sx)
        let isRightToLeft = language.isRightToLeft
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: isRightToLeft ? .trailing : .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(Font(font))
                        .foregroundStyle(LT.Color.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        // 字体自带的行高比 42 大，不放开高度会被压小一圈。
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(height: L.lineHeight * sy)
                }
            }
            .frame(width: L.width * sx, alignment: isRightToLeft ? .trailing : .leading)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(greeting)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier("f2f.\(name).greeting")
            Button { onSide(dial) } label: {
                HStack(spacing: 6 * sx) {
                    Text(language.nativeName)
                        .font(language.nativeNameFont(L.nameSize * sx))
                        .lineLimit(1)
                        .fixedSize()
                        // 思源黑体的字在自己的行框里偏下，提一点，和箭头、画板上下对齐。
                        .offset(y: language.id == "zh" ? -0.085 * L.nameSize * sx : 0)
                    Chevron()
                        .stroke(style: StrokeStyle(lineWidth: 1.6 * sx, lineCap: .round, lineJoin: .round))
                        .frame(width: 10 * sx, height: 6 * sx)
                        .rotationEffect(.degrees(isEditing ? 180 : 0))
                        .animation(LT.Motion.settle(reduceMotion, 0.45), value: isEditing)
                }
                .foregroundStyle(isEditing ? LT.Color.text : LT.Color.secondary)
                .animation(.easeOut(duration: 0.25), value: isEditing)
                .padding(.horizontal, 10 * sx)
                .frame(height: L.nameHeight * sy)
                .contentShape(Rectangle())
            }
            .buttonStyle(LTPressStyle())
            .padding(.leading, -10 * sx)
            .padding(.top, -4 * sy)
            .accessibilityLabel((side == .near ? "我方语言，" : "对方语言，") + language.displayName)
            .accessibilityHint("更换语言")
            .accessibilityIdentifier("f2f.\(name).language")
        }
        .scaleEffect(isShown || reduceMotion ? 1 : 0.647, anchor: .topLeading)
        .offset(y: isShown || reduceMotion ? 0 : -8 * sy)
        .animation(LT.Motion.settle(reduceMotion, 0.46), value: isShown)
        .opacity(isShown ? 1 : 0)
        .animation(.easeOut(duration: 0.28), value: isShown)
        .padding(.leading, L.leading * sx)
        .padding(.top, L.top * sy)
    }

    private struct Chevron: Shape {
        func path(in rect: CGRect) -> Path {
            let x = rect.width / 10, y = rect.height / 6
            var path = Path()
            path.move(to: CGPoint(x: 1 * x, y: 1 * y))
            path.addLine(to: CGPoint(x: 5 * x, y: 5 * y))
            path.addLine(to: CGPoint(x: 9 * x, y: 1 * y))
            return path
        }
    }
}

/// 一行放不下的问候语断成两行：只断在词之间，两行尽量一样长，有标点就优先断在标点后面。
enum GreetingBreak {
    static func lines(_ text: String, font: UIFont, width: CGFloat) -> [String] {
        func measure(_ line: String) -> CGFloat { (line as NSString).size(withAttributes: [.font: font]).width }
        guard measure(text) > width else { return [text] }
        var best: (lines: [String], cost: CGFloat)?
        for cut in cuts(text) {
            let first = text[..<cut].trimmingCharacters(in: .whitespaces)
            let second = text[cut...].trimmingCharacters(in: .whitespaces)
            guard !first.isEmpty, !second.isEmpty else { continue }
            let widest = max(measure(first), measure(second))
            var cost = widest
            if widest > width { cost += width }
            if let last = first.unicodeScalars.last, CharacterSet.punctuationCharacters.contains(last) { cost -= width * 0.2 }
            if best == nil || cost < best!.cost { best = ([first, second], cost) }
        }
        return best?.lines ?? [text]
    }

    /// 有空格的语言断在空格后；中、日、泰、老、高棉、缅语没有空格，用系统的分词。
    private static func cuts(_ text: String) -> [String.Index] {
        let spaces = text.indices.filter { text[$0] == " " }.map { text.index(after: $0) }
        if !spaces.isEmpty { return spaces }
        var starts: [String.Index] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            if range.lowerBound > text.startIndex { starts.append(range.lowerBound) }
        }
        return starts
    }
}

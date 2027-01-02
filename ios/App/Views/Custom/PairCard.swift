import SwiftUI
import LiveTransCore

/// 翻译卡（画板「自定义」）：按「译成什么」配的一张问候语海报，左上角是这一对语言，右上角切掉一个角。
/// 底色、图案、字是烤好的一张图；语言名、国旗、「默认」由界面写。尺寸是 393 画板的，乘 `settingsUnit`。
struct PairCard: View {
    let pair: CardPair
    var isDefault = false
    var depth = Depth.rest
    /// 一出现就把字写一遍：转盘上刚换成它。
    var writesIn = false
    @Environment(\.settingsUnit) private var u

    /// 影子：叠着的往上投，盖出下一张的边；拿起来的和窗口里预览的往下投。
    enum Depth {
        case rest, lifted, preview

        var near: (Double, CGFloat, CGFloat) { [(0.28, 0.75, -1), (0.28, 2, 3), (0.25, 1.5, 2)][index] }
        var far: (Double, CGFloat, CGFloat) { [(0.26, 4.5, -3), (0.42, 12, 14), (0.32, 9, 9)][index] }
        private var index: Int { self == .rest ? 0 : self == .lifted ? 1 : 2 }
    }

    static let size = CGSize(width: 361, height: 168)
    /// 叠着的时候露出来多高。
    static let peek: CGFloat = 52

    var body: some View {
        let language = CardArt.language(of: pair), palette = CardArt.palette(language)
        ZStack(alignment: .topLeading) {
            CardShape()
                .fill(Color(hex: palette.paper))
                .shadow(color: .black.opacity(depth.near.0), radius: depth.near.1 * u, y: depth.near.2 * u)
                .shadow(color: .black.opacity(depth.far.0), radius: depth.far.1 * u, y: depth.far.2 * u)
            // 卡片的厚度：底边一线，这张卡自己的颜色压暗一半。
            CardShape().fill(Color(hex: (palette.paper >> 1) & 0x7F7F7F)).offset(y: 1.3 * u)
            CardShape().fill(Color(hex: palette.paper))
            CardPicture(language: language, isDefault: isDefault, writesIn: writesIn)
            CardNames(pair: pair, isDefault: isDefault)
        }
        .frame(width: Self.size.width * u, height: Self.size.height * u, alignment: .topLeading)
    }
}

struct CardShape: Shape {
    private static let path = SVGPath.parse("M18 0L331 0C333.66 0 336.21 1.06 338.1 2.9L358.1 22.9C359.95 24.79 361 27.34 361 30L361 150C361 159.94 352.94 168 343 168L18 168C8.06 168 0 159.94 0 150L0 18C0 8.06 8.06 0 18 0Z")

    func path(in rect: CGRect) -> Path {
        Self.path.applying(CGAffineTransform(scaleX: rect.width / PairCard.size.width, y: rect.height / PairCard.size.height))
    }
}

/// 海报图。没解好码之前先是一张纯色的卡，解好了淡进来；刚成为默认、或者转盘上刚换成它，字从头写一遍。
private struct CardPicture: View {
    let language: String
    let isDefault: Bool
    let writesIn: Bool
    @State private var picture: UIImage?
    @State private var blank: UIImage?
    @State private var written: CGFloat = 1
    @State private var writes = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let blank { Image(uiImage: blank).resizable() }
            if let picture = picture ?? CardArt.ready(language) {
                Image(uiImage: picture).resizable()
                    .clipShape(Written(part: written, isFromRight: language == "ar"))
                    .transition(.opacity)
            }
        }
        .onChange(of: isDefault) { _, isDefault in if isDefault { write(0.46, after: 0.09) } }
        .onAppear { if writesIn { write(0.42, after: 0.07) } }
        .task(id: language) {
            // 自己留一份：缓存随时会被系统清掉，留着的也可能还是上一种语言的。
            if let ready = CardArt.ready(language) { return picture = ready }
            let language = language
            let image = await Task.detached(priority: .userInitiated) { CardArt.full(language) }.value
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) { picture = image }
        }
        .accessibilityHidden(true)
    }

    private func write(_ duration: Double, after delay: Double) {
        guard !reduceMotion else { return }
        writes += 1
        let turn = writes, language = language
        Task {
            guard let image = await Task.detached(priority: .userInitiated, operation: { CardArt.blank(language) }).value, turn == writes else { return }
            blank = image
            written = 0
            // 先停在没写的样子上，下一帧再写，才有得动。
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(.timingCurve(0.3, 0.6, 0.2, 1, duration: duration).delay(max(0, delay - 0.016))) { written = 1 }
            try? await Task.sleep(for: .seconds(delay + duration + 0.05))
            if turn == writes { blank = nil }
        }
    }
}

/// 写到哪儿露到哪儿；阿拉伯语从右边写起。
private struct Written: Shape {
    var part: CGFloat
    let isFromRight: Bool

    var animatableData: CGFloat {
        get { part }
        set { part = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let width = rect.width * part
        return Path(CGRect(x: isFromRight ? rect.width - width : 0, y: 0, width: width, height: rect.height))
    }
}

/// 国旗、语言名、互换的箭头。放不下时先收紧间距，再在空格处折成两行，最后缩小；两边的字一样大。
private struct CardNames: View {
    let pair: CardPair
    let isDefault: Bool
    @Environment(\.settingsUnit) private var u

    var body: some View {
        let palette = CardArt.palette(CardArt.language(of: pair)), ink = Color(hex: palette.ink)
        ZStack(alignment: .topLeading) {
            if let (source, target) = pair.languages {
                let fit = Fit(source.displayName, target.displayName)
                HStack(spacing: 0) {
                    flag(source, palette)
                    name(fit.source, fit, ink).padding(.leading, fit.gap * u)
                    FigmaIcon.swap(color: ink, stroke: 1.98)
                        .frame(width: 17 * u, height: 17 * u)
                        .opacity(0.85)
                        .padding(.horizontal, (fit.gap == 9 ? 13 : 7) * u)
                    flag(target, palette)
                    name(fit.target, fit, ink).padding(.leading, fit.gap * u)
                }
                .frame(height: PairCard.peek * u)
                .padding(.leading, 16 * u)
            }
            if isDefault {
                Text("默认")
                    .font(LTFont.hanFixed(12 * u, .bold))
                    .foregroundStyle(Color(hex: palette.paper))
                    .padding(.horizontal, 8 * u)
                    .frame(height: 22 * u)
                    .background(RoundedRectangle(cornerRadius: 7 * u, style: .continuous).fill(ink))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 32 * u)
                    .padding(.top, 15 * u)
                    .transition(.opacity)
            }
        }
    }

    private func flag(_ language: DialLanguage, _ palette: CardArt.Palette) -> some View {
        StatsFlag(code: language.id, size: 24 * u)
            .background(Circle().fill(Color(hex: palette.paper)).padding(-1.5 * u))
            .background(Circle().fill(Color(hex: palette.ink, opacity: 0.3)).padding(-2.25 * u))
    }

    private func name(_ text: String, _ fit: Fit, _ ink: Color) -> some View {
        Text(text)
            .font(LTFont.hanFixed(fit.size * u, .bold))
            .kerning(0.01 * fit.size * u)
            .foregroundStyle(ink)
            .lineSpacing(-3 * u)
            .lineLimit(2)
            .fixedSize()
    }

    /// 名字怎么放，按 393 画板量。
    struct Fit {
        var source: String
        var target: String
        var size: CGFloat = 17
        var gap: CGFloat = 9

        /// 右边总留着「默认」的位置：换成默认时名字不跳。
        init(_ source: String, _ target: String) {
            self.source = source
            self.target = target
            let room: CGFloat = 361 - 32 - 40 - 26 - 109
            guard PairCard.width(source, 17) + PairCard.width(target, 17) > room else { return }
            gap = 7
            let wide = room + 16
            guard PairCard.width(source, 17) + PairCard.width(target, 17) > wide else { return }
            self.source = PairCard.split(source)
            self.target = PairCard.split(target)
            let isSplit = self.source != source || self.target != target
            let most: CGFloat = isSplit ? 14 : 17
            size = max(12.5, min(most, most * wide / (PairCard.width(self.source, most) + PairCard.width(self.target, most))))
        }
    }
}

extension PairCard {
    static func width(_ text: String, _ size: CGFloat) -> CGFloat {
        let font = UIFont(name: LTFont.HanWeight.bold.name, size: size) ?? .systemFont(ofSize: size, weight: .bold)
        return text.split(separator: "\n").map { (String($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
    }

    /// 在离正中最近的空格折行。
    static func split(_ text: String) -> String {
        let spaces = text.indices.filter { text[$0] == " " }, middle = text.count / 2
        guard let at = spaces.min(by: { abs(text.distance(from: text.startIndex, to: $0) - middle) < abs(text.distance(from: text.startIndex, to: $1) - middle) })
        else { return text }
        return text[..<at] + "\n" + text[text.index(after: at)...]
    }
}

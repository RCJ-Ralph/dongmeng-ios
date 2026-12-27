import SwiftUI
import LiveTransCore

/// 翻译卡（画板「自定义」）：按「译成什么」配的一张问候语海报，左上角是这一对语言，右上角切掉一个角。
/// 底色、图案、字是烤好的一张图；语言名、国旗、「默认」由界面写。尺寸是 393 画板的，乘 `settingsUnit`。
struct PairCard: View {
    let pair: CardPair
    var isDefault = false
    var isLifted = false
    @Environment(\.settingsUnit) private var u

    static let size = CGSize(width: 361, height: 168)
    /// 叠着的时候露出来多高。
    static let peek: CGFloat = 52

    var body: some View {
        let language = CardArt.language(of: pair), palette = CardArt.palette(language)
        ZStack(alignment: .topLeading) {
            CardShape()
                .fill(Color(hex: palette.paper))
                .shadow(color: Color(hex: 0x9D988C), radius: 0, y: 1.3 * u)
                .shadow(color: .black.opacity(isLifted ? 0.42 : 0.26), radius: (isLifted ? 12 : 4.5) * u, y: (isLifted ? 14 : -3) * u)
            CardPicture(language: language)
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

/// 海报图。没解好码之前先是一张纯色的卡，解好了淡进来；换语言时字从头写一遍。
private struct CardPicture: View {
    let language: String
    @State private var picture: UIImage?

    var body: some View {
        ZStack {
            if let picture = picture ?? CardArt.ready(language) {
                Image(uiImage: picture).resizable().transition(.opacity)
            }
        }
        .task(id: language) {
            guard CardArt.ready(language) == nil else { return }
            let language = language
            let image = await Task.detached(priority: .userInitiated) { CardArt.full(language) }.value
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) { picture = image }
        }
        .accessibilityHidden(true)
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
                let fit = Fit(source.displayName, target.displayName, badge: isDefault)
                HStack(spacing: 0) {
                    flag(source, palette)
                    name(fit.source, fit, ink).padding(.leading, fit.gap * u)
                    FigmaIcon.swap(color: ink)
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

        init(_ source: String, _ target: String, badge: Bool) {
            self.source = source
            self.target = target
            let room: CGFloat = 361 - 32 - (badge ? 40 : 0) - 26 - 109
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

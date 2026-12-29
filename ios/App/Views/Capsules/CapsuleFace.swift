import UIKit
import LiveTransCore

/// 主页上的一枚胶囊：这对语言的小卡，加两边的名字。
struct CardCapsule: Hashable {
    enum Style: Hashable {
        /// 存过的卡。
        case card
        /// 刚在转盘上选的、还没有卡：虚线边。`canSave`：带一个加号，点它存成卡。
        case loose(canSave: Bool)
        /// 刚点了加号，绿色的勾停一下。
        case justSaved
    }

    let pair: CardPair
    var style: Style = .card
    /// 后端没开通的语言：变淡，点不了。
    var isUsable = true

    var isLoose: Bool { style != .card }
    var hasButton: Bool { style == .loose(canSave: true) || style == .justSaved }
    var canSave: Bool { style == .loose(canSave: true) }

    var title: String {
        guard let languages = pair.languages else { return "" }
        return "\(languages.source.displayName)和\(languages.target.displayName)"
    }
}

/// 把一枚胶囊画成一张图。滑动时只挪图，不重画字；画的活放在后台，哪个线程都能调。
enum CapsuleFace {
    static let height = CapsuleFlow.height
    private static let leading: CGFloat = 13, trailing: CGFloat = 16
    /// 两张手牌：后面是起始语言，前面是目标语言（2026-12-28 Ralph 定）。
    /// 胶囊还是一张小卡时那么大：两张都挤在原来那 56 宽里。
    private static let art = CGSize(width: 56, height: 26.06)
    /// 后面那张往上探出胶囊约 4。图四边都多画这么多，正中和胶囊对齐，摆的时候不缩放。
    static let spill: CGFloat = 6
    private static let gap: CGFloat = 9
    private static let arrow: CGFloat = 13, arrowGap: CGFloat = 4
    static let button: CGFloat = 28
    private static let buttonTrailing: CGFloat = 9

    private static let font = UIFont(name: LTFont.HanWeight.medium.name, size: 14) ?? .systemFont(ofSize: 14, weight: .medium)

    /// 字的顶从哪画起。这款字体上面留的空比下面多，按整行居中会偏低；汉字和大写字母的正中都在基线往上 0.376 个字高。
    private static let textTop = height / 2 + 0.376 * font.pointSize - font.ascender

    private struct Key: Hashable {
        let capsule: CardCapsule
        let isOn: Bool
        let scale: CGFloat
        /// 只画里面的，不画底和边：飞去指针、收起加号时，底由外面画。
        var isBare = false
    }

    private final class Box: NSObject {
        let key: Key
        init(_ key: Key) { self.key = key }
        override var hash: Int { key.hashValue }
        override func isEqual(_ other: Any?) -> Bool { (other as? Box)?.key == key }
    }

    private static let cache: NSCache<Box, UIImage> = {
        let cache = NSCache<Box, UIImage>()
        cache.countLimit = 48
        return cache
    }()

    private static func text(_ name: String, _ color: UIColor) -> NSAttributedString {
        NSAttributedString(string: name, attributes: [.font: font, .foregroundColor: color])
    }

    private static func names(_ capsule: CardCapsule) -> (String, String) {
        guard let languages = capsule.pair.languages else { return ("", "") }
        return (languages.source.displayName, languages.target.displayName)
    }

    static func width(_ capsule: CardCapsule) -> CGFloat {
        let (from, to) = names(capsule)
        let words = ceil(text(from, .white).size().width) + ceil(text(to, .white).size().width) + arrow + 2 * arrowGap
        return leading + art.width + gap + words + (capsule.hasButton ? gap - 1 + button + buttonTrailing : trailing)
    }

    /// 加号在胶囊里的位置。
    static func buttonFrame(width: CGFloat) -> CGRect {
        CGRect(x: width - buttonTrailing - button, y: (height - button) / 2, width: button, height: button)
    }

    /// 已经画好的才给。
    static func ready(_ capsule: CardCapsule, isOn: Bool, scale: CGFloat) -> UIImage? {
        cache.object(forKey: Box(Key(capsule: capsule, isOn: isOn, scale: scale)))
    }

    static func image(_ capsule: CardCapsule, isOn: Bool, scale: CGFloat, isBare: Bool = false) -> UIImage {
        let box = Box(Key(capsule: capsule, isOn: isOn, scale: scale, isBare: isBare))
        if let kept = cache.object(forKey: box) { return kept }
        let image = draw(capsule, isOn: isOn, scale: scale, isBare: isBare)
        cache.setObject(image, forKey: box)
        return image
    }

    /// 刚存好的那枚绿勾，收起来时单独动。
    static func doneMark(scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: button, height: button), format: format).image { _ in
            drawButton(CGRect(x: 0, y: 0, width: button, height: button), isDone: true)
        }
    }

    static func plate(isOn: Bool) -> UIColor { UIColor(rgb: isOn ? 0x4A4A47 : 0x232322) }
    static func edge(isOn: Bool) -> (width: CGFloat, color: UIColor) { isOn ? (1, .white.withAlphaComponent(0.42)) : (0.75, .white.withAlphaComponent(0.14)) }
    /// 没存成卡的虚线边。
    static let dash: [CGFloat] = [3, 2]

    private static func draw(_ capsule: CardCapsule, isOn: Bool, scale: CGFloat, isBare: Bool) -> UIImage {
        let size = CGSize(width: width(capsule), height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: size.width + 2 * spill, height: size.height + 2 * spill), format: format).image { context in
            context.cgContext.translateBy(x: spill, y: spill)
            if !isBare {
                plate(isOn: isOn).setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: height / 2).fill()
                // 虚线边：还没存成卡。
                let solid = edge(isOn: isOn)
                let line = capsule.isLoose ? 1 : solid.width, color = capsule.isLoose ? UIColor.white.withAlphaComponent(0.62) : solid.color
                let rim = UIBezierPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: line / 2, dy: line / 2), cornerRadius: (height - line) / 2)
                rim.lineWidth = line
                if capsule.isLoose { rim.setLineDash(dash, count: 2, phase: 0) }
                color.setStroke()
                rim.stroke()
            }

            if !capsule.isUsable { context.cgContext.setAlpha(0.38) }
            let picture = CGRect(x: leading, y: (height - art.height) / 2, width: art.width, height: art.height)
            // 两张合成一层再变淡，前面那张不会透出后面的。
            context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            drawCard(CardArt.back(capsule.pair.sourceLanguage), CGRect(x: picture.minX - 3, y: picture.minY - 10.9, width: 46, height: 23), turn: -6,
                     shadow: CGSize(width: 0, height: 0.6), context.cgContext)
            drawCard(CardArt.mini(CardArt.language(of: capsule.pair)), CGRect(x: picture.minX + 6.5, y: picture.minY + 4.1, width: 50, height: 23.27), turn: 3,
                     shadow: CGSize(width: -0.6, height: -0.4), context.cgContext)
            context.cgContext.endTransparencyLayer()
            let color = isOn ? UIColor.white : UIColor(rgb: 0xCFCDC6)
            let (from, to) = names(capsule)
            var x = picture.maxX + gap
            let first = text(from, color), second = text(to, color)
            first.draw(at: CGPoint(x: x, y: textTop))
            x += ceil(first.size().width) + arrowGap
            drawArrows(at: CGRect(x: x, y: (height - arrow) / 2, width: arrow, height: arrow), color.withAlphaComponent(0.6), context.cgContext)
            x += arrow + arrowGap
            second.draw(at: CGPoint(x: x, y: textTop))
            if capsule.hasButton { drawButton(buttonFrame(width: size.width), isDone: capsule.style == .justSaved) }
        }
    }

    /// 歪着放的一张小卡，底下一圈淡影子，把两张分开。
    private static func drawCard(_ image: UIImage?, _ frame: CGRect, turn degrees: CGFloat, shadow: CGSize, _ context: CGContext) {
        context.saveGState()
        context.translateBy(x: frame.midX, y: frame.midY)
        context.rotate(by: degrees * .pi / 180)
        context.setShadow(offset: shadow, blur: 2.4, color: UIColor.black.withAlphaComponent(0.6).cgColor)
        let box = CGRect(x: -frame.width / 2, y: -frame.height / 2, width: frame.width, height: frame.height)
        if let image {
            image.draw(in: box)
        } else {
            UIColor(rgb: 0x3A3A3A).setFill()
            UIBezierPath(roundedRect: box, cornerRadius: 5.4).fill()
        }
        context.restoreGState()
    }

    /// 和面板里的互换图标同一个。
    private static func drawArrows(at frame: CGRect, _ color: UIColor, _ context: CGContext) {
        let whole: CGFloat = 17.7293, scale = frame.width / whole
        context.saveGState()
        context.translateBy(x: frame.minX, y: frame.minY)
        context.scaleBy(x: scale, y: scale)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(1.7 / scale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for points in [[(5.91, 2.216), (2.955, 5.171), (5.91, 8.126)], [(2.955, 5.171), (14.774, 5.171)],
                       [(11.82, 15.513), (14.774, 12.558), (11.82, 9.603)], [(14.774, 12.558), (2.955, 12.558)]] {
            context.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        }
        context.strokePath()
        context.restoreGState()
    }

    private static func drawButton(_ frame: CGRect, isDone: Bool) {
        (isDone ? UIColor(rgb: 0x30D158) : UIColor(red: 1, green: 1, blue: 250.0 / 255, alpha: 0.17)).setFill()
        UIBezierPath(ovalIn: frame).fill()
        let mark = UIBezierPath(), c = CGPoint(x: frame.midX, y: frame.midY)
        if isDone {
            mark.move(to: CGPoint(x: c.x + 5, y: c.y - 3.75))
            mark.addLine(to: CGPoint(x: c.x - 1.875, y: c.y + 3.125))
            mark.addLine(to: CGPoint(x: c.x - 5, y: c.y))
        } else {
            mark.move(to: CGPoint(x: c.x - 4.375, y: c.y))
            mark.addLine(to: CGPoint(x: c.x + 4.375, y: c.y))
            mark.move(to: CGPoint(x: c.x, y: c.y - 4.375))
            mark.addLine(to: CGPoint(x: c.x, y: c.y + 4.375))
        }
        mark.lineWidth = isDone ? 2.4 : 2.2
        mark.lineCapStyle = .round
        mark.lineJoinStyle = .round
        UIColor(rgb: isDone ? 0x0B0B0A : 0xF9F9F7).setStroke()
        mark.stroke()
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

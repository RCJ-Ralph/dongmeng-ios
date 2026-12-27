import SwiftUI
import LiveTransCore

/// 字标、正中的标志、飞向话筒的橙点，盖在最上面，点不到。三样分开画，哪样动了才重画哪样。
struct LaunchArt: View {
    let stage: LaunchStage

    var body: some View {
        ZStack(alignment: .topLeading) {
            MarkArt(stage: stage)
            WordArt(stage: stage)
            FlightArt(stage: stage)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transaction { $0.animation = nil }
    }
}

private struct MarkArt: View {
    let stage: LaunchStage

    var body: some View {
        let mark = stage.mark, unit = stage.unit
        Canvas { context, _ in
            var context = context
            context.translateBy(x: -mark.zone.minX, y: -mark.zone.minY)
            context.scaleBy(x: unit, y: unit)
            for piece in mark.pieces where piece.opacity > 0.001 && piece.width > 0.01 && piece.height > 0.01 {
                let rect = CGRect(x: piece.x - piece.width / 2, y: piece.y - piece.height / 2, width: piece.width, height: piece.height)
                context.fill(Path(roundedRect: rect, cornerRadius: min(piece.width, piece.height) / 2, style: .circular),
                             with: .color(Color(.sRGB, red: piece.red / 255, green: piece.green / 255, blue: piece.blue / 255, opacity: piece.opacity)))
            }
        }
        .frame(width: mark.zone.width, height: mark.zone.height)
        .offset(x: mark.zone.minX, y: mark.zone.minY)
    }
}

private struct FlightArt: View {
    let stage: LaunchStage

    var body: some View {
        let flight = stage.flight, unit = stage.unit, layout = stage.layout
        if flight != LaunchStage.Flight() {
            Canvas { context, _ in
                var context = context
                context.scaleBy(x: unit, y: unit)
                if let hop = flight.hop { context.fill(hop) }
                guard let ring = flight.ring else { return }
                let circle = Path(ellipseIn: CGRect(x: layout.micX - ring.radius, y: layout.micY - ring.radius,
                                                    width: ring.radius * 2, height: ring.radius * 2))
                context.stroke(circle, with: .color(LT.Color.text.opacity(ring.opacity)), lineWidth: ring.width)
            }
        }
    }
}

private struct WordArt: View {
    let stage: LaunchStage

    var body: some View {
        let unit = stage.unit, middle = stage.size.height / 2 / unit
        if let word = stage.word {
            Canvas { context, _ in
                var context = context
                context.scaleBy(x: unit, y: unit)
                draw(word, middle: middle, in: context)
            }
        }
    }

    private func draw(_ word: LoginShow.Word, middle: Double, in context: GraphicsContext) {
        guard word.opacity > 0.001 else { return }
        var layer = context
        layer.opacity = word.opacity
        layer.translateBy(x: LoginShow.Word.center, y: word.y)
        layer.scaleBy(x: word.scale, y: word.scale)
        layer.translateBy(x: -LoginShow.Word.center, y: -middle)
        if let reveal = word.reveal, reveal.to > reveal.from {
            let span = reveal.to - reveal.from, ink = LT.Color.text
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [.init(color: ink.opacity(0), location: 0),
                                 .init(color: ink.opacity(reveal.opacity), location: (reveal.solidFrom - reveal.from) / span),
                                 .init(color: ink.opacity(reveal.opacity), location: (reveal.solidTo - reveal.from) / span),
                                 .init(color: ink.opacity(0), location: 1)]),
                startPoint: CGPoint(x: reveal.from, y: 0), endPoint: CGPoint(x: reveal.to, y: 0))
            let scale = LoginShow.Word.scale
            for (index, letter) in Wordmark.letters.enumerated() {
                let drop = index == 1 ? word.stemDrop : 0
                let place = CGAffineTransform(scaleX: scale, y: scale)
                    .concatenating(.init(translationX: LoginShow.Word.left, y: LoginShow.Word.top(middle: middle) + drop))
                layer.fill(letter.applying(place), with: shading)
            }
        }
        for ball in word.balls { layer.fill(ball) }
    }
}

private extension GraphicsContext {
    func fill(_ ball: LoginShow.Ball) {
        guard ball.radiusX > 0.01, ball.radiusY > 0.01 else { return }
        var layer = self
        layer.translateBy(x: ball.x, y: ball.y)
        layer.rotate(by: .degrees(ball.angle))
        layer.fill(Path(ellipseIn: CGRect(x: -ball.radiusX, y: -ball.radiusY, width: ball.radiusX * 2, height: ball.radiusY * 2)),
                   with: .color(LT.Color.accent))
    }
}

// MARK: - 主页跟着出来

/// 登录成功、或者登录着打开 App 时，主页的几样东西怎么接上。没有开场时都在原位。
extension LaunchStage {
    /// 主页这一刻的样子；nil 是还不该出现。
    static func home(_ stage: LaunchStage?) -> LoginShow.Home? { stage.map(\.home) ?? .settled }
}

/// 底栏从屏幕下面升上来。
struct LaunchRise: ViewModifier {
    @Environment(LaunchStage.self) private var launch: LaunchStage?
    let unit: CGFloat

    func body(content: Content) -> some View {
        content.offset(y: CGFloat(LaunchStage.home(launch)?.rise ?? 151) * unit)
    }
}

/// 顶上的键淡进来。
struct LaunchKeys: ViewModifier {
    @Environment(LaunchStage.self) private var launch: LaunchStage?

    func body(content: Content) -> some View { content.opacity(LaunchStage.home(launch)?.keys ?? 0) }
}

/// 橙点落下，话筒图标从那里弹出来。
struct LaunchIcon: ViewModifier {
    @Environment(LaunchStage.self) private var launch: LaunchStage?

    func body(content: Content) -> some View {
        let home = LaunchStage.home(launch)
        content.scaleEffect(home?.iconScale ?? 0.4).opacity(home?.icon ?? 0)
    }
}

/// 问候语从正中往两边露出来：用页面底色盖住两边，盖着的地方往外退。
struct LaunchCover: View {
    @Environment(LaunchStage.self) private var launch: LaunchStage?
    let unit: CGFloat

    var body: some View {
        let open = LaunchStage.home(launch)?.greeting ?? 0
        if open < 1 {
            let reach = 236 * open, clear = max(0, reach - 40), page = LT.Color.page
            Canvas { context, size in
                let middle = size.width / 2
                for side in [-1.0, 1] {
                    let edge = middle + side * reach * unit, from = middle + side * clear * unit
                    let rect = side < 0 ? CGRect(x: 0, y: 0, width: max(0, from), height: size.height)
                        : CGRect(x: from, y: 0, width: max(0, size.width - from), height: size.height)
                    let shading: GraphicsContext.Shading = reach > 0
                        ? .linearGradient(Gradient(colors: [page.opacity(0), page]), startPoint: CGPoint(x: from, y: 0), endPoint: CGPoint(x: edge, y: 0))
                        : .color(page)
                    context.fill(Path(rect), with: shading)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

import SwiftUI
import UIKit
import LiveTransCore

/// 左上角那一枚：讨论时的长胶囊（对方的话筒）收成圆键「翻正」，图标的线条连着变过去，反过来也一样（2026-12-29 Ralph 定）。
/// 点一下，对方那半转过来朝我；再点转回去。按住超过 0.4 秒不算。
struct FlipKey: View {
    let duo: DuoStage
    /// 换模式的途中由 `MenuMicKey` 画，这里先不画。
    let isHidden: Bool
    let onFlip: () -> Void
    @GestureState private var isDown = false
    @State private var began: Date?

    var body: some View {
        DuoMoving(duo: duo) { motion in
            let art = FlipMic(round: motion.round, flip: motion.flip), shape = Capsule(style: .circular)
            PuffInk { FlipArt(art: art, color: $0) }
                .frame(width: art.width, height: ArchiveTopBarMetrics.key)
                .background {
                    ZStack {
                        shape.fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
                        shape.fill(LT.Color.glassTint)
                        shape.strokeBorder(LT.glassEdge, lineWidth: 0.75)
                        PuffGlow()
                    }
                }
                .transaction { $0.animation = nil }
        }
        .modifier(Puff(isPressed: isDown && duo.canFlip, length: ArchiveTopBarMetrics.key))
        .opacity(isHidden ? 0 : 1)
        // 点偏到圆角外面一点也算，和菜单键一样四周放宽 8。
        .contentShape(Capsule(style: .circular).inset(by: -8))
        .contentShape(.accessibility, Capsule(style: .circular))
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isDown) { _, down, _ in down = true }
            .onChanged { value in
                guard began == nil else { return }
                began = value.time
                if duo.canFlip { Hand.press() }
            }
            .onEnded { value in
                // 用触摸自己的时刻：手机正忙、处理晚了，轻点也还是轻点。
                let length = began.map { value.time.timeIntervalSince($0) } ?? .infinity
                began = nil
                guard duo.canFlip, length <= DuoTalk.tapLimit, hypot(value.translation.width, value.translation.height) < 16 else { return }
                onFlip()
            })
        .onChange(of: isDown) { _, down in
            if !down { DispatchQueue.main.async { began = nil } }
        }
        .allowsHitTesting(duo.canFlip && !isHidden)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(duo.isFlipped ? "转回去，朝对方" : "翻正，两半都朝我")
        .accessibilityIdentifier("f2f.flip")
        .accessibilityAction {
            Hand.press()
            onFlip()
        }
    }
}

/// `FlipMic` 算出来的线条。
struct FlipArt: View {
    let art: FlipMic
    var color: SwiftUI.Color = LT.Color.icon

    var body: some View {
        Canvas { context, size in
            var board = context
            board.translateBy(x: size.width / 2, y: size.height / 2)
            board.rotate(by: .degrees(art.turn))
            board.translateBy(x: -12, y: -12)
            var path = Path()
            path.addLines(art.arc)
            path.addLines(art.stem)
            if art.isFlat {
                path.move(to: CGPoint(x: art.body.minX, y: art.body.midY))
                path.addLine(to: CGPoint(x: art.body.maxX, y: art.body.midY))
            } else {
                path.addRoundedRect(in: art.body, cornerSize: CGSize(width: art.corner, height: art.corner))
            }
            board.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: art.lineWidth, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 30, height: 30)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 标志键里换用法的那一枚：一台手机，中间一道线，点在说话那一边。画的是点了会去的那一种。
struct DuoSwitchArt: View {
    /// 点了去短频快；否则去讨论。
    let toDuo: Bool

    var body: some View {
        Canvas { context, size in
            var board = context
            board.scaleBy(x: size.width / 24, y: size.height / 24)
            var path = Path(roundedRect: CGRect(x: 5.5, y: 1.5, width: 13, height: 21), cornerRadius: 3.4)
            path.move(to: CGPoint(x: 5.5, y: 12))
            path.addLine(to: CGPoint(x: 18.5, y: 12))
            let dots = toDuo ? [CGPoint(x: 9.6, y: 17.2), CGPoint(x: 14.4, y: 17.2)] : [CGPoint(x: 12, y: 6.7), CGPoint(x: 12, y: 17.3)]
            for dot in dots { path.addEllipse(in: CGRect(x: dot.x - 0.6, y: dot.y - 0.6, width: 1.2, height: 1.2)) }
            board.stroke(path, with: .color(LT.Color.icon), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 20, height: 20)
    }
}

/// 对方那半换朝向：平时倒着给对面的人看，翻正以后朝我。淡出、换向、淡入都在 `DuoStage`。
struct DuoTurn: ViewModifier {
    let duo: DuoStage

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(duo.isTurned ? 0 : 180))
            .modifier(DuoVeil(duo: duo))
    }
}

private struct DuoVeil: ViewModifier {
    let duo: DuoStage

    func body(content: Content) -> some View {
        content.rotationEffect(.degrees(duo.tilt)).opacity(duo.veil)
    }
}

extension DuoTurn {
    /// 翻正以后从多高排起：让开顶上那排键。画布上的点。
    static let top: CGFloat = 100
    /// 上下倒过来以后，底边离中线留多少；滚动区矮多少。
    static let foot: CGFloat = 18
    static let less: CGFloat = 74
}

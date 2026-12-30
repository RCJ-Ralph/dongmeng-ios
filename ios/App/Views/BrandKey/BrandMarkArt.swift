import SwiftUI
import Observation
import LiveTransCore

/// 商标键上的图标。灰白色，橙色只留给录音和左上角的商标（2026-12-27 Ralph 定）。
struct BrandMarkArt: View {
    var mark = KeyMark()
    var color: Color = LT.Color.icon

    var body: some View {
        Canvas { context, size in
            var board = context
            board.translateBy(x: size.width / 2, y: size.height / 2)
            var dots = Path()
            for dot in mark.dots {
                dots.addEllipse(in: CGRect(x: dot.center.x - dot.radius, y: dot.center.y - dot.radius,
                                           width: dot.radius * 2, height: dot.radius * 2))
            }
            board.fill(dots, with: .color(color))
            for points in mark.strokes {
                var stroke = Path()
                stroke.addLines(points)
                board.stroke(stroke, with: .color(color),
                             style: StrokeStyle(lineWidth: KeyMark.strokeWidth, lineCap: .round, lineJoin: .round))
            }
        }
        // 比图标大一点，转到斜角时最外面的点不会被裁掉。
        .frame(width: 24, height: 24)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 语言转盘停在哪。转盘自己和商标键都看它，所以拨转盘时两边一起转。
@Observable final class DialSpin {
    /// 停在、或者正转向哪种语言（可以是小数、可以超出一圈）。
    var position: CGFloat
    /// 手指正拖着多走的那一段。
    var drag: CGFloat = 0
    /// 屏幕上这一刻转到哪、字母环在哪。还在转的时候 `position` 已经是终点，手按上来要从这里接着算。
    @ObservationIgnored var drawn: CGFloat
    @ObservationIgnored var drawnLetter: CGFloat = 0

    init(position: CGFloat) {
        self.position = position
        drawn = position
    }

    var index: CGFloat { position + drag }
}

/// 跟着转盘咬合着转的东西：转盘转到哪，一帧一帧传给里面。
struct DialGear<Content: View>: View {
    let spin: DialSpin
    @ViewBuilder let content: (CGFloat) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Springing(value: spin.index) { content(reduceMotion ? 0 : KeyMark.gear(at: $0)) }
    }
}

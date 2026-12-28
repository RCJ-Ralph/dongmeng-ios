import SwiftUI
import LiveTransCore

/// 「打开 App 时进入」：单向翻译、面对面各画一张小图，点哪张就用哪张。白框滑过去，选中那张里的字重新长出来。
struct ModePictures: View {
    let mode: TranslationPreferences.StartMode
    let onPick: (TranslationPreferences.StartMode) -> Void
    @Environment(\.settingsUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 只有自己点的才震；别的手机上改了、同步过来的不震。
    @State private var picks = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            choice(.solo, title: "单向翻译").offset(x: 16 * u, y: 16 * u)
            choice(.faceToFace, title: "面对面").offset(x: 187 * u, y: 16 * u)
            RoundedRectangle(cornerRadius: 21.5 * u, style: .continuous)
                .strokeBorder(LT.Color.text, lineWidth: 1.5 * u)
                .frame(width: 165 * u, height: 147 * u)
                .offset(x: (12.5 + (mode == .faceToFace ? 171 : 0)) * u, y: 12.5 * u)
                .animation(reduceMotion ? nil : .timingCurve(0.3, 1.2, 0.4, 1, duration: 0.46), value: mode)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: SettingsMetrics.cardWidth * u, height: 206 * u, alignment: .topLeading)
        .sensoryFeedback(.selection, trigger: picks)
    }

    private func choice(_ choice: TranslationPreferences.StartMode, title: String) -> some View {
        let isOn = choice == mode
        return Button {
            guard !isOn else { return }
            picks += 1
            onPick(choice)
        } label: {
            VStack(spacing: 0) {
                Color.clear.frame(width: 158 * u, height: 140 * u)
                HStack(spacing: 7 * u) {
                    ZStack {
                        Circle().fill(LT.Color.text).opacity(isOn ? 1 : 0)
                        Circle().strokeBorder(Color(hex: 0x55554F), lineWidth: 1.25 * u).opacity(isOn ? 0 : 1)
                        FigmaIcon.Stroke(draws: ["M20 6L9 17L4 12"], viewBox: CGSize(width: 24, height: 24), stroke: 4.8, color: LT.Color.onLight)
                            .frame(width: 11 * u, height: 11 * u)
                            .opacity(isOn ? 1 : 0)
                    }
                    .frame(width: 18 * u, height: 18 * u)
                    Text(title)
                        .font(LTFont.hanFixed(15 * u))
                        .foregroundStyle(isOn ? LT.Color.text : LT.Color.secondary)
                }
                .frame(height: 22 * u)
                .padding(.top, 14 * u)
            }
            .animation(.easeOut(duration: 0.28), value: isOn)
            .contentShape(Rectangle())
        }
        .buttonStyle(ModePressStyle(isFace: choice == .faceToFace, isOn: isOn, unit: u))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(choice == .solo ? "custom.mode.solo" : "custom.mode.facetoface")
    }
}

/// 按下时只有小图缩一点，底下的字不动。
private struct ModePressStyle: ButtonStyle {
    let isFace: Bool
    let isOn: Bool
    let unit: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18 * unit, style: .continuous)
        configuration.label.overlay(alignment: .top) {
            ModePicture(isFace: isFace, isOn: isOn)
                .opacity(isOn ? 1 : 0.62)
                .animation(.easeOut(duration: 0.28), value: isOn)
                .frame(width: 158 * unit, height: 140 * unit)
                .background(shape.fill(LT.Color.modePicture))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color(hex: 0x2C2C2A), lineWidth: 1))
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .opacity(configuration.isPressed && reduceMotion ? 0.8 : 1)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : .timingCurve(0.2, 0.8, 0.3, 1, duration: 0.28), value: configuration.isPressed)
        }
    }
}

extension LT.Color {
    static let modePicture = Color(hex: 0x131313)
}

/// 158×140 的小图：几行字，底下一条面板。橙色是对方说的。
private struct ModePicture: View {
    let isFace: Bool
    let isOn: Bool
    @State private var grown: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Bar {
        let y: CGFloat, width: CGFloat, height: CGFloat, opacity: Double
        var isTheirs = false
        /// 选中时会重新长出来，晚多久。
        var delay: CGFloat
    }

    private static let solo: [Bar] = [
        .init(y: 17, width: 44, height: 3.5, opacity: 0.2, delay: 0), .init(y: 26, width: 102, height: 5, opacity: 0.42, delay: 0.04),
        .init(y: 36, width: 64, height: 5, opacity: 0.42, delay: 0.08), .init(y: 58, width: 50, height: 4, opacity: 1, isTheirs: true, delay: 0.17),
        .init(y: 69, width: 122, height: 7, opacity: 1, delay: 0.3), .init(y: 82, width: 82, height: 7, opacity: 1, delay: 0.4),
    ]
    private static let near: [Bar] = [
        .init(y: 65, width: 104, height: 7, opacity: 1, delay: 0.33), .init(y: 78, width: 62, height: 7, opacity: 1, delay: 0.42),
        .init(y: 93, width: 84, height: 4.5, opacity: 0.42, delay: 0.27),
    ]
    /// 对方那半边倒过来，按 (79, 54) 转半圈。
    private static let far: [Bar] = [
        .init(y: 65, width: 116, height: 7, opacity: 1, isTheirs: true, delay: 0.06), .init(y: 78, width: 74, height: 7, opacity: 1, isTheirs: true, delay: 0.15),
        .init(y: 93, width: 92, height: 4.5, opacity: 0.42, isTheirs: true, delay: 0),
    ]
    /// 每条自己走 0.5 秒，最后一条 0.42 秒才开始。
    private static let whole: CGFloat = 0.92
    private static let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.8), endControlPoint: UnitPoint(x: 0.3, y: 1))

    var body: some View {
        Springing(value: grown) { time in
            Canvas { context, size in
                let k = size.width / 158
                context.scaleBy(x: k, y: k)
                if isFace {
                    context.fill(Path(CGRect(x: 18, y: 53.5, width: 122, height: 1)), with: .color(LT.Color.text.opacity(0.13)))
                    draw(Self.near, time, context)
                    var flipped = context
                    flipped.translateBy(x: 158, y: 108)
                    flipped.scaleBy(x: -1, y: -1)
                    draw(Self.far, time, flipped)
                } else {
                    draw(Self.solo, time, context)
                }
                context.fill(Path(CGRect(x: 0, y: 108, width: 158, height: 32)), with: .color(Color(hex: 0x1F1F1E)))
                context.fill(Path(CGRect(x: 1, y: 107.5, width: 156, height: 1)), with: .color(LT.Color.text.opacity(0.05)))
                for x in [27.0, 131.0] {
                    context.fill(Path(ellipseIn: CGRect(x: x - 9, y: 114.5, width: 18, height: 18)), with: .color(Color(hex: 0x2A2A29)))
                }
                let icon = isFace ? ModeIcon.pair.applying(CGAffineTransform(a: 0.55, b: 0, c: 0, d: 0.55, tx: 27 - 5.28, ty: 123.5 - 5.28)) : Self.person
                context.stroke(icon, with: .color(LT.Color.text), style: StrokeStyle(lineWidth: isFace ? 0.88 : 0.853, lineCap: .round, lineJoin: .round))
                context.stroke(Self.mic, with: .color(LT.Color.icon), style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round))
            }
        }
        .onChange(of: isOn) { _, isOn in
            guard isOn, !reduceMotion else { return }
            grown = 0
            withAnimation(.linear(duration: Double(Self.whole))) { grown = 1 }
        }
        .accessibilityHidden(true)
    }

    private func draw(_ bars: [Bar], _ time: CGFloat, _ context: GraphicsContext) {
        for bar in bars {
            let x = min(1, max(0, (time * Self.whole - bar.delay) / 0.5))
            let width = bar.width * (x >= 1 ? 1 : CGFloat(Self.curve.value(at: Double(x))))
            guard width > 0.1 else { continue }
            let path = Path(roundedRect: CGRect(x: 18, y: bar.y, width: width, height: bar.height), cornerRadius: min(width, bar.height) / 2)
            context.fill(path, with: .color((bar.isTheirs ? Color(hex: 0xFF8150) : LT.Color.text).opacity(bar.opacity)))
        }
    }

    private static let person: Path = {
        let k: CGFloat = 0.7385 * 0.55
        var path = Path()
        for d in FigmaIcon.BroadcastButton.icon { path.addPath(SVGPath.parse(d)) }
        return path.applying(CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: 27 - 5.28 - 16.15 * 0.55, ty: 123.5 - 5.28 - 16.7 * 0.55))
    }()

    private static let mic: Path = {
        var path = Path()
        path.addRoundedRect(in: CGRect(x: 129.5, y: 119.3, width: 3, height: 5.6), cornerSize: CGSize(width: 1.5, height: 1.5), style: .circular)
        path.move(to: CGPoint(x: 134.2, y: 123.3))
        path.addArc(center: CGPoint(x: 131, y: 123.3), radius: 3.2, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        path.move(to: CGPoint(x: 131, y: 126.5))
        path.addLine(to: CGPoint(x: 131, y: 127.9))
        return path
    }()
}

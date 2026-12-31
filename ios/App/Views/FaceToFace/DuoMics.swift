import SwiftUI
import UIKit
import LiveTransCore

/// 短频快的右边那条底槽：对方的话筒、我的话筒并排，和左边 单向、面对面 那条同一个样子；圈在谁那边就是谁在说。
/// 切过来时从我的话筒里铺开，转盘展开时收回去。只有画面，手势在 `FaceToFaceBar` 的我方话筒上。
struct DuoMicsArt: View, Animatable {
    let duo: DuoStage
    /// 底栏鼓成转盘多少。
    var dial: CGFloat
    let unit: CGFloat
    /// 话筒用不了：一起变暗。
    let isOff: Bool

    var animatableData: CGFloat {
        get { dial }
        set { dial = newValue }
    }

    private typealias L = FaceToFaceLayout

    /// 转盘展开时按键跟着角上的圆挪一点。
    static func shift(_ motion: DuoMotion, dial: CGFloat) -> CGSize {
        let side = 1 - 2 * CGFloat(min(1, max(0, motion.hand)))
        return CGSize(width: (DialLayout.archive.x - L.archive.x) * side * dial, height: (DialLayout.archive.y - L.archive.y) * dial)
    }

    var body: some View {
        DuoMoving(duo: duo) { motion in
            let pose = DuoBarPose(motion, dial: dial), move = Self.shift(motion, dial: dial)
            Canvas { context, _ in
                var board = context
                board.scaleBy(x: unit, y: unit)
                board.translateBy(x: move.width, y: L.archive.y - Self.top + move.height)
                paint(board, pose)
            }
            .frame(width: L.pageWidth * unit, height: Self.height * unit)
            .offset(y: Self.top * unit)
            .modifier(DimmedMic(isActive: isOff))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 只画话筒那一行，每帧少画一大半。
    private static let top: CGFloat = 750
    private static let height: CGFloat = 102

    /// 原点在话筒那一行的中线上。
    private func paint(_ context: GraphicsContext, _ pose: DuoBarPose) {
        var slot = Path()
        slot.move(to: CGPoint(x: pose.far, y: 0))
        slot.addLine(to: CGPoint(x: pose.near + 0.01, y: 0))
        var faded = context
        faded.opacity = pose.slotOpacity
        faded.stroke(slot, with: .color(LT.Color.well), style: StrokeStyle(lineWidth: L.slotHeight, lineCap: .round))

        mic(context, x: pose.far, radius: pose.radius, lit: pose.farLit, isFar: true, opacity: pose.farOpacity)
        mic(context, x: pose.near, radius: pose.radius, lit: pose.nearLit, isFar: false, opacity: 1)

        guard pose.ringOpacity > 0.003 else { return }
        let ring = Path(ellipseIn: Self.circle(pose.ring, DialLayout.modeRingRadius))
        let color = Self.mix((249, 249, 247), (10, 132, 255), pose.heat)
        var lit = context
        lit.opacity = pose.ringOpacity
        if pose.heat > 0.003 {
            var glow = lit
            glow.opacity = pose.ringOpacity * 0.7 * pose.heat
            glow.addFilter(.blur(radius: 3.4))
            glow.stroke(ring, with: .color(color), lineWidth: DialLayout.modeRingWidth)
        }
        lit.stroke(ring, with: .color(color), lineWidth: DialLayout.modeRingWidth)
    }

    private func mic(_ context: GraphicsContext, x: CGFloat, radius: CGFloat, lit: Double, isFar: Bool, opacity: Double) {
        guard opacity > 0.003 else { return }
        var key = context
        key.opacity = opacity
        key.fill(Path(ellipseIn: Self.circle(x, radius)), with: .color(LT.Color.pressed))
        // 和我方话筒平时的图标一样大：24 画板缩到 19.207；对方那枚倒过来，朝着对面的人。
        let k: CGFloat = 19.207 / 24
        key.translateBy(x: x, y: 0)
        if isFar { key.rotate(by: .degrees(180)) }
        key.scaleBy(x: k, y: k)
        key.translateBy(x: -12, y: -12)
        key.stroke(Self.glyph, with: .color(Self.mix((195, 194, 183), (249, 249, 247), lit)),
                   style: StrokeStyle(lineWidth: 1.846, lineCap: .round, lineJoin: .round))
    }

    private static let glyph: Path = {
        var path = Path(roundedRect: CGRect(x: 9, y: 2, width: 6, height: 13), cornerRadius: 3)
        path.move(to: CGPoint(x: 19, y: 10))
        path.addLine(to: CGPoint(x: 19, y: 12))
        path.addArc(center: CGPoint(x: 12, y: 12), radius: 7, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: 5, y: 10))
        path.move(to: CGPoint(x: 12, y: 19))
        path.addLine(to: CGPoint(x: 12, y: 22))
        return path
    }()

    private static func circle(_ x: CGFloat, _ radius: CGFloat) -> CGRect {
        CGRect(x: x - radius, y: -radius, width: radius * 2, height: radius * 2)
    }

    private static func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> SwiftUI.Color {
        .init(red: (a.0 + (b.0 - a.0) * t) / 255, green: (a.1 + (b.1 - a.1) * t) / 255, blue: (a.2 + (b.2 - a.2) * t) / 255)
    }
}

/// 短频快时底栏左边那一组让开：模式键往外挪，录音键收进标志键。
struct DuoShift: ViewModifier, Animatable {
    enum Part { case modes, record }

    let duo: DuoStage
    let part: Part
    var dial: CGFloat
    let unit: CGFloat

    var animatableData: CGFloat {
        get { dial }
        set { dial = newValue }
    }

    func body(content: Content) -> some View {
        let pose = DuoBarPose(duo.motion, dial: dial)
        content
            .offset(x: (part == .modes ? pose.slotOffset : pose.recordOffset) * unit)
            .opacity(part == .modes ? 1 : pose.recordOpacity)
    }
}

/// 手指在短频快的话筒上做了什么。时刻都是触摸自己的，手机忙的时候也不会算错。
enum DuoTouch {
    case down(Date)
    /// 往对方那枚走了多远，两枚圆心离多远，都是屏幕上的点。
    case move(CGFloat, reach: CGFloat, Date)
    /// 抬起来的时刻；来电、切后台取消的是 nil。
    case up(Date?)
    /// 直接按了对方那枚。
    case peek
    /// 旁白轻点两下：开始，再点两下停。
    case toggle(SubtitleTranscript.Side)
}

/// 按住我的话筒：不松手往对方那枚滑，换对方说；滑回来又是我。
struct DuoPress: ViewModifier {
    let isLeft: Bool
    let unit: CGFloat
    let touch: (DuoTouch) -> Void
    @GestureState private var isDown = false
    @State private var hasBegun = false
    /// 上一次看到手指是什么时候。
    @State private var seen = Date.distantPast

    func body(content: Content) -> some View {
        content
            // 面板缩回时话筒自己也在动，按整个屏幕量才准。
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($isDown) { _, down, _ in down = true }
                .onChanged { value in
                    if !hasBegun {
                        hasBegun = true
                        touch(.down(value.time))
                        MicStall.wait()
                    }
                    follow(value)
                    MicStall.note("动", value)
                }
                .onEnded { value in
                    // 手机忙的时候，最后一段滑动只在松手里才有：先走到那儿再松开。
                    if hasBegun { follow(value) }
                    MicStall.note("松", value)
                    finish(value.time)
                })
            .onChange(of: isDown) { _, down in
                // 正常松手时等 `onEnded` 先走，只有取消才轮到这里。
                if !down { DispatchQueue.main.async { finish(nil) } }
            }
    }

    /// 手机忙的时候，滑过去和松手会并成一次报来，时刻都是松手那一刻：从上次看到手指算起，才不会当成误碰。平时两次只差十几毫秒。
    private func follow(_ value: DragGesture.Value) {
        let since = seen == .distantPast ? value.time : seen
        seen = value.time
        touch(.move(value.translation.width * (isLeft ? 1 : -1), reach: DuoBarPose.gap * unit, since))
    }

    private func finish(_ time: Date?) {
        guard hasBegun else { return }
        seen = .distantPast
        hasBegun = false
        touch(.up(time))
    }
}

/// 短频快的两枚话筒给旁白读的说明。
struct DuoTalkKey: ViewModifier {
    let side: SubtitleTranscript.Side
    let isTalking: Bool
    let isOff: Bool
    let isLeft: Bool
    let touch: (DuoTouch) -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(side == .near ? "f2f.mic.near" : "f2f.duo.far")
            .accessibilityLabel(side == .near ? "我方话筒" : "对方话筒")
            .accessibilityValue(value)
            .accessibilityHint(isOff ? "到设置里打开麦克风权限后才能用" : isTalking ? "轻点两下停止收音" : "轻点两下开始收音")
            .accessibilityAction { touch(.toggle(side)) }
            .accessibilityAddTraits(isTalking ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    private var value: String {
        if isOff { return TranslationController.microphoneDenied }
        if isTalking { return "正在说" }
        if side == .far { return "" }
        return isLeft ? "按住我说，往右滑换对方说，松手翻译" : "按住我说，往左滑换对方说，松手翻译"
    }
}

/// 正在念的那句译文慢慢泛蓝，一亮一暗各 1.1 秒。减弱动态效果时不做。
struct VoiceGlow: ViewModifier {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if isOn, !reduceMotion {
                Tint().mask { content }.allowsHitTesting(false).accessibilityHidden(true)
                    .transition(.opacity.animation(.easeOut(duration: 0.3)))
            }
        }
    }

    private struct Tint: View {
        /// 从亮起来那一刻算起。
        @State private var since = Date.now

        /// 不用 `SystemLoop`：这一行字滑到顶上会过虚化的着色器，系统画的东西在里面只剩一块占位图；
        /// 挪到外面画，字虚了蓝光却不虚，对不上。所以留在原处，每秒只画 30 次。
        var body: some View {
            TimelineView(.animation(minimumInterval: VoicePulse.step)) { time in
                Rectangle().fill(SwiftUI.Color(hex: 0x7AB8FF))
                    // 句子挪动、换字号时有动画，明暗不跟着它走。
                    .animation(nil) { $0.opacity(VoicePulse.opacity(at: time.date.timeIntervalSince(since))) }
            }
        }
    }
}

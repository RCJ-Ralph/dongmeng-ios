import SwiftUI
import Observation
import LiveTransCore

/// 邮箱登录页的跳鼠：动作由 `JerboaScene` 一帧一帧算，这里跟着屏幕刷新走（2026-12-30 Jason 看过小样同意）。
/// 单独一块，别的页面以后要用，给它位置和发生了什么就行。它不知道打了什么字，只知道光标在哪、两格空不空。
@MainActor @Observable final class JerboaStage {
    private(set) var frame = JerboaScene.Frame()
    /// 第一格被踩得往下沉多少。
    private(set) var dent = 0.0
    /// 往右挪了多少：填验证码时站到第 5 格上。
    private(set) var shift = 0.0
    /// 站在哪；nil 是还不知道，或者这部手机放不下。
    private(set) var layout: JerboaScene.Layout?

    @ObservationIgnored private var scene: JerboaScene?
    @ObservationIgnored private var width = 0.0
    @ObservationIgnored private var ticker: FrameTicker?
    /// 第几次走起来：停了马上又走时，上一次的刷新不再算数。
    @ObservationIgnored private var round = 0
    /// 登录页：橙点从它的字标上来，也回那里去。
    @ObservationIgnored private weak var welcome: LaunchStage?
    private let isCalm: Bool
    /// 截图用：停在这一刻。
    private let still: ((inout JerboaScene) -> Void)?
    /// 走了又来：等位置定下来。
    @ObservationIgnored private var isLeaving = false
    @ObservationIgnored private var onTakeOff: ((LoginShow.Ball) -> Void)?
    /// 走完了，可以拿掉。
    @ObservationIgnored var onGone: () -> Void = {}

    /// 切到后台、问要不要换账户的时候停住，回来接着走。
    @ObservationIgnored var isAwake = true { didSet { if isAwake != oldValue { run() } } }
    @ObservationIgnored var isFrozen = false {
        didSet {
            guard isFrozen != oldValue else { return }
            settling = isFrozen ? Self.settle : 0
            run()
        }
    }
    /// 停住以前先把样子换完：服务器回得快时，弹窗出来它还没从捂眼换到等登录，马上停就一直捂着。
    @ObservationIgnored private var settling = 0.0
    private static let settle = 0.8

    init(from welcome: LaunchStage?, still: ((inout JerboaScene) -> Void)? = nil) {
        self.welcome = welcome
        self.still = still
        isCalm = LaunchStage.prefersCalm
    }

    // MARK: 位置

    /// 页面排好了、键盘起落以后都会来一次。`top` 是安全区的上沿，`box` 是第一格。
    func place(width: CGFloat, top: CGFloat, titleEnd: CGFloat, box: CGPoint, error: CGPoint, key: CGPoint) {
        guard !isLeaving, scene?.isGone != true else { return }
        self.width = Double(width)
        guard let spot = JerboaScene.Layout.fit(width: width, titleEnd: titleEnd, top: top, box: box.y) else {
            // 键盘起来以后放不下了：先藏起来，橙点放回字标。
            if scene != nil { drop() }
            return
        }
        let logo = welcome?.logoBall ?? LoginShow.Ball(x: Double(width) * 0.38, y: Double(box.y) - 151, radius: 2.75)
        let next = JerboaScene.Layout(x: spot.x, y: box.y, scale: spot.scale, logo: logo,
                                      error: SIMD2(Double(error.x), Double(error.y)), key: SIMD2(Double(key.x), Double(key.y)))
        guard next != layout else { return }
        layout = next
        if scene != nil {
            change { $0.layout = next }
            return
        }
        var fresh = JerboaScene(next, isCalm: isCalm, seed: still == nil ? Int.random(in: 1..<2147483646) : 11)
        fresh.enter()
        still?(&fresh)
        scene = fresh
        publish()
        run()
    }

    private func drop() {
        scene = nil
        layout = nil
        ticker = nil
        frame = JerboaScene.Frame()
        dent = 0
        shift = 0
        welcome?.isBallAway = false
        PetTrace.note("放不下")
    }

    // MARK: 发生了什么

    private func change(_ body: (inout JerboaScene) -> Void) {
        guard still == nil, scene != nil else { return }
        body(&scene!)
        publish()
        run()
    }

    func focus(_ field: JerboaScene.Field) { change { $0.focus(field) } }
    func moveCaret(_ point: CGPoint) { change { $0.moveCaret(x: point.x, y: point.y) } }
    func typed(isNameEmpty: Bool, isPasswordEmpty: Bool) { change { $0.typed(isNameEmpty: isNameEmpty, isPasswordEmpty: isPasswordEmpty) } }
    func show(_ isShown: Bool) { change { $0.show(isShown) } }
    func cover() { change { $0.cover() } }
    func wait() { change { $0.wait() } }
    func resume() { change { $0.resume() } }
    func fail(isWrong: Bool, looking time: Double = 1.4) { change { $0.fail(isWrong: isWrong, looking: time) } }
    /// 注册页换了一屏。`x`：站到屏幕的哪里，nil 是原来的地方；窄的手机上不让尾巴出屏。
    func turn(to field: JerboaScene.Field, standingAt x: CGFloat? = nil, isNameEmpty: Bool, isWrong: Bool = false) {
        let width = width
        change { scene in
            let far = width - 6 - 108 * scene.layout.scale
            scene.turn(to: field, standingAt: x.map { min(Double($0), far) }, isNameEmpty: isNameEmpty, isWrong: isWrong)
        }
    }
    func typedEmail(isEmpty: Bool) { change { $0.typedEmail(isEmpty: isEmpty) } }
    func corrected() { change { $0.corrected() } }
    func typedCode() { change { $0.typedCode() } }
    func check() { change { $0.check() } }
    func poke() { change { $0.poke() } }
    func glance(_ point: CGPoint) { change { $0.glance(x: point.x, y: point.y) } }

    /// 点了「通过邮箱继续」：刚走又回来的，从半路接着来；新来的等位置定下来。
    func enter() {
        guard isLeaving else { return }
        isLeaving = false
        change { $0.enter() }
    }

    func leave() {
        isLeaving = true
        guard scene != nil else { return onGone() }
        change { $0.leave() }
    }

    /// 登录成功：蹦一下，橙点离开尾巴那一刻叫 `onTakeOff`。没有跳鼠、橙点还没到尾巴上时回 false，照原来的放。
    func win(_ onTakeOff: @escaping (LoginShow.Ball) -> Void) -> Bool {
        guard still == nil, scene?.win() == true else { return false }
        self.onTakeOff = onTakeOff
        isFrozen = false
        run()
        return true
    }

    /// 不等动画，直接没了。
    func vanish() {
        onTakeOff = nil
        ticker = nil
        scene?.vanish()
        publish()
        onGone()
    }

    // MARK: 走起来

    private func run() {
        guard still == nil, let scene, isAwake, !isFrozen || settling > 0, !scene.isStill, !scene.isGone else {
            ticker = nil
            PetTrace.show(self.scene, isRunning: false)
            return
        }
        guard ticker == nil else { return }
        round += 1
        let turn = round
        ticker = FrameTicker { [weak self] dt in MainActor.assumeIsolated { self?.tick(dt, turn) ?? false } }
    }

    private func tick(_ dt: Double, _ turn: Int) -> Bool {
        guard ticker != nil, turn == round, var scene else { return false }
        var rest = dt
        while rest > 1e-6 {
            let step = min(rest, 1.0 / 60)
            scene.step(step)
            rest -= step
        }
        let flown = scene.takeFlight()
        self.scene = scene
        publish()
        if let flown {
            let next = onTakeOff
            onTakeOff = nil
            next?(flown)
        }
        // 橙点在飞、登录成功走满；看着打字 60 帧；没人碰慢慢晃 30 帧。
        ticker?.pace = scene.isBallAway && scene.frame.ball != nil ? .quick : scene.isLively ? .relaxed : .slow
        if scene.isGone {
            ticker = nil
            PetTrace.show(scene, isRunning: false)
            onGone()
            return false
        }
        if isFrozen { settling -= dt }
        if scene.isStill || isFrozen && settling <= 0 {
            ticker = nil
            PetTrace.show(scene, isRunning: false)
            return false
        }
        return true
    }

    private func publish() {
        guard let scene else { return }
        if frame != scene.frame { frame = scene.frame }
        if dent != scene.frame.dent { dent = scene.frame.dent }
        if shift != scene.frame.shift { shift = scene.frame.shift }
        if let welcome, welcome.isBallAway != scene.isBallAway { welcome.isBallAway = scene.isBallAway }
        PetTrace.show(scene, isRunning: ticker != nil)
    }
}

/// 画跳鼠、气泡和飞着的橙点，盖在页面上面，点不到，旁白也不读。
struct JerboaLayer: View {
    let stage: JerboaStage

    var body: some View {
        if let layout = stage.layout {
            JerboaArt(stage: stage, layout: layout)
                .frame(height: layout.y + 24)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transaction { $0.animation = nil }
        }
    }
}

private struct JerboaArt: View {
    let stage: JerboaStage
    let layout: JerboaScene.Layout

    var body: some View {
        let frame = stage.frame
        Canvas { context, size in
            if let pet = frame.pet { draw(pet, frame, width: size.width, in: context) }
            if let bubble = frame.bubble { draw(bubble, x: layout.x + frame.shift, in: context) }
            if let ball = frame.ball {
                let box = CGRect(x: ball.x - ball.radiusX, y: ball.y - ball.radiusY, width: ball.radiusX * 2, height: ball.radiusY * 2)
                context.fill(Path(ellipseIn: box), with: .color(LT.Color.accent))
            }
        }
    }

    private static let fur = Color(hex: 0xF3DCC0), shade = Color(hex: 0xD2B592), ink = Color(hex: 0x151515)

    private func color(_ ink: Jerboa.Ink) -> Color {
        switch ink {
        case .fur: Self.fur
        case .shade: Self.shade
        case .orange: LT.Color.accent
        case .ink: Self.ink
        case .white: .white
        }
    }

    private func line(_ points: [SIMD2<Double>]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.x, y: $0.y) })
        return path
    }

    private func draw(_ pet: Jerboa.Frame, _ frame: JerboaScene.Frame, width: CGFloat, in context: GraphicsContext) {
        var layer = context
        // 从框后面冒出来：框的上沿以下不画。
        if frame.isBehind { layer.clip(to: Path(CGRect(x: 0, y: 0, width: width, height: layout.y))) }
        layer.translateBy(x: layout.x + frame.shift, y: layout.y + frame.drop + pet.hop)
        layer.concatenate(CGAffineTransform(a: pet.scaleX, b: 0, c: pet.scaleX * pet.slant, d: pet.scaleY, tx: 0, ty: 0))
        for part in pet.parts {
            switch part {
            case let .outline(points, ink):
                var path = line(points)
                path.closeSubpath()
                layer.fill(path, with: .color(color(ink)))
            case let .oval(x, y, radiusX, radiusY, ink, opacity):
                let box = CGRect(x: x - radiusX, y: y - radiusY, width: radiusX * 2, height: radiusY * 2)
                layer.fill(Path(ellipseIn: box), with: .color(color(ink).opacity(opacity)))
            case let .line(points, width, ink):
                layer.stroke(line(points), with: .color(color(ink)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private func draw(_ bubble: JerboaScene.Bubble, x: Double, in context: GraphicsContext) {
        let opacity = max(0, min(1, bubble.open * 1.6 - 0.3))
        guard opacity > 0 else { return }
        let unit = layout.scale / 0.9
        let words = context.resolve(Text(verbatim: bubble.text).font(.system(size: 16, weight: .medium)).foregroundStyle(LT.Color.primaryButton))
        let wide = words.measure(in: CGSize(width: 300, height: 40)).width + 26
        // 右下角的小尾巴冲着它。
        let right = CGFloat(x - 66 * unit), y = CGFloat(layout.y - 130 * unit), size = CGFloat(0.6 + 0.4 * bubble.open)
        let left = right - wide
        var layer = context
        layer.opacity = opacity
        layer.translateBy(x: right + 6, y: y + 10)
        layer.scaleBy(x: size, y: size)
        layer.translateBy(x: -right - 6, y: -y - 10)
        func at(_ x: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: x, y: y + dy) }
        var path = Path()
        path.move(to: at(left + 16, -17))
        path.addLine(to: at(right - 16, -17))
        path.addQuadCurve(to: at(right, -1), control: at(right, -17))
        path.addQuadCurve(to: at(right + 8, 13), control: at(right + 1, 7))
        path.addQuadCurve(to: at(right - 6, 12), control: at(right, 14))
        path.addQuadCurve(to: at(right - 16, 15), control: at(right - 10, 15))
        path.addLine(to: at(left + 16, 15))
        path.addQuadCurve(to: at(left, -1), control: at(left, 15))
        path.addQuadCurve(to: at(left + 16, -17), control: at(left, -17))
        path.closeSubpath()
        layer.fill(path, with: .color(Color(hex: 0x2A2A29)))
        layer.draw(words, at: at((left + right) / 2, -1), anchor: .center)
    }
}

/// 点跳鼠、点页面空白处。放在页面最底下，不挡输入框和键；旁白不读。
struct JerboaTouch: View {
    let stage: JerboaStage

    var body: some View {
        GeometryReader { proxy in
            let page = proxy.frame(in: .global)
            Color.clear.contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .global) { stage.glance($0) }
            if let layout = stage.layout {
                let unit = layout.scale / 0.9
                Color.clear.contentShape(Rectangle())
                    .frame(width: 150 * unit, height: 140 * unit)
                    .onTapGesture { stage.poke() }
                    .offset(x: layout.x + stage.shift - 62 * unit - page.minX, y: layout.y - 140 * unit - page.minY)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 第一格跟着跳鼠落脚往下沉一点。单独一层，页面不用每帧重算。`share`：沉几成。
struct JerboaDent: ViewModifier {
    let stage: JerboaStage
    var share = 1.0

    func body(content: Content) -> some View { content.offset(y: stage.dent * share) }
}

#if DEBUG
/// 只给界面测试看（`-LTPetLog YES`）：跳鼠现在什么心情、橙点在不在字标上、还在不在一帧一帧算、说的什么。读屏元素 debug.pet。
@MainActor final class PetTrace {
    static let isOn = UserDefaults.standard.bool(forKey: "LTPetLog")
    private static let spot = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    private static var last = ""

    static func note(_ text: String) {
        guard isOn, text != last else { return }
        last = text
        if spot.window == nil, let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first {
            spot.isAccessibilityElement = true
            spot.accessibilityIdentifier = "debug.pet"
            spot.isUserInteractionEnabled = false
            window.addSubview(spot)
        }
        spot.accessibilityValue = text
    }

    static func show(_ scene: JerboaScene?, isRunning: Bool) {
        guard isOn else { return }
        guard let scene else { return note("没有") }
        let ball = scene.frame.ball != nil ? "飞" : scene.isBallAway ? "尾巴" : "字标"
        let words = scene.frame.bubble?.text ?? "不说话"
        note("\(scene.frame.pet == nil ? "藏着" : scene.pet.mood.rawValue) \(ball) \(isRunning ? "走" : "停") \(words)")
    }
}
#else
@MainActor enum PetTrace {
    static func note(_ text: String) {}
    static func show(_ scene: JerboaScene?, isRunning: Bool) {}
}
#endif

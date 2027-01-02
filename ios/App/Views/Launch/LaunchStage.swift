import SwiftUI
import UIKit
import CoreText
import CoreMotion
import Observation
import LiveTransCore

/// 打开 App 的开场、登录页、登录成功到主页（画板「打开 App 的三种情况」，2026-12-27 Ralph 定）。
/// 动作由 `LoginShow` 一帧一帧算，这里跟着屏幕刷新走，把每一帧拆成几小块，哪块变了才重画哪块。
@MainActor @Observable final class LaunchStage {
    /// 飞向话筒的橙点和落下时荡开的圈。
    struct Flight: Equatable {
        var hop: LoginShow.Ball?
        var ring: LoginShow.Ring?
    }

    private(set) var word: LoginShow.Word?
    /// 正中的标志。
    @ObservationIgnored private(set) var mark: [MarkPiece] = []
    /// 画标志的那一层。每帧直接挪它的点，不让整个界面跟着重算，省处理器。
    @ObservationIgnored weak var dots: MarkDots? {
        didSet { dots?.show(mark, unit: unit) }
    }
    private(set) var flight = Flight()
    private(set) var line = LoginShow.Line.empty
    private(set) var linePull = 0.0
    private(set) var buttons = LoginShow.Frame.empty.buttons
    /// nil 是主页还不该出现。
    private(set) var home: LoginShow.Home?
    /// 主页该出现了。`home` 每帧都变，只想知道有没有的看这个。
    private(set) var isHomeShown = false
    /// 登录页能点了。
    private(set) var isOpen = false
    private(set) var isSigningIn = false
    /// 登录成功了，正往主页去：点一下快进。
    private(set) var isLeaving = false
    /// 用邮箱登录成功后接上来的，见 `arrive()`。
    @ObservationIgnored private(set) var isArriving = false
    /// 字标「i」上的橙点在邮箱页的跳鼠那里，先不画；它回来了再画。
    var isBallAway = false
    private(set) var isOver = false
    /// 橙点落到话筒上了：问候语、顶上的键、翻译卡胶囊从这一刻一起出来，一起停。
    private(set) var isLanded = false
    /// 每一句怎么排。第一句马上量，别的在开场里一帧量一句，打开时不用等。
    @ObservationIgnored private var texts: [LoginText?] = []
    private(set) var layout = LoginShow.Layout()

    let scene: LoginShow.Scene
    let phrases: [LoginPhrase]
    private(set) var size: CGSize
    /// 截图用：停在这一帧。
    @ObservationIgnored let isStill: Bool
    @ObservationIgnored private var show: LoginShow
    @ObservationIgnored private var ticker: FrameTicker?
    @ObservationIgnored private var lean: LeanSensor?
    /// 多久没人碰了。
    @ObservationIgnored private var resting = 0.0
    /// 手机一直很慢时，动画别比真的时间落后太多。
    @ObservationIgnored private var clock = OpeningClock()
    @ObservationIgnored private let feel = LaunchFeel()
    /// 主页的话筒正在收音：落下以前就已经按得到了。
    @ObservationIgnored var isHearing = false
    /// 落到话筒之前又预备过一次。
    @ObservationIgnored private var isPrimed = false
    #if DEBUG
    /// 界面测试用 `-LTSignInHold 秒`：按下登录以后这么久不走下一帧，装成手机很忙。
    @ObservationIgnored private var heldUntil = 0.0
    #endif

    /// 1 是 393 宽的画板上的 1。
    var unit: CGFloat { size.width / LoginShow.Layout.width }

    /// 减弱动态效果。界面测试改不了系统的开关，用 `-LTCalm YES`，只管登录这一路。
    static var prefersCalm: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "LTCalm") { return true }
        #endif
        return UIAccessibility.isReduceMotionEnabled
    }

    init(_ scene: LoginShow.Scene, isCalm: Bool? = nil, size: CGSize = UIScreen.main.bounds.size,
         still: ((inout LoginShow) -> Void)? = nil) {
        self.scene = scene
        self.size = size
        phrases = scene == .home ? LoginPhrase.unused : LoginPhrase.order(phone: DialLanguage.uiLanguage)
        isStill = still != nil
        let layout = LoginShow.Layout(width: size.width, height: size.height)
        show = LoginShow(scene, phrases: phrases, layout: layout, isCalm: isCalm ?? Self.prefersCalm)
        measure(layout)
        if isStill { for index in texts.indices { measure(index) } }
        still?(&show)
        publish()
    }

    /// 橙点还在从跳鼠的尾巴尖飞过来。
    var isApproaching: Bool { show.isApproaching }

    var hasGathered: Bool { show.hasGathered }

    /// 字标「i」上的橙点在屏幕哪里、多大，单位是屏幕上的点。
    var logoBall: LoginShow.Ball? {
        guard let word, let ball = word.balls.first else { return nil }
        let unit = Double(self.unit), middle = Double(size.height) / 2 / unit, center = LoginShow.Word.center
        let x = center + (ball.x - center) * word.scale, y = word.y + (ball.y - middle) * word.scale
        return LoginShow.Ball(x: x * unit, y: y * unit, radius: ball.radiusX * word.scale * unit)
    }

    /// 这一句在屏幕上怎么排。
    var text: LoginText { texts[line.phrase] ?? LoginText(phrases[line.phrase], unit: unit) }

    func resize(_ size: CGSize) {
        guard size.width > 0, size != self.size, !isStill else { return }
        self.size = size
        let layout = LoginShow.Layout(width: size.width, height: size.height)
        show.resize(layout)
        measure(layout)
        publish()
    }

    private func measure(_ layout: LoginShow.Layout) {
        self.layout = layout
        texts = scene == .home ? [] : phrases.map { _ in nil }
        show.widths = texts.map { _ in [] }
        if !texts.isEmpty { measure(show.frame.line.phrase) }
    }

    private func measure(_ index: Int) {
        guard texts[index] == nil else { return }
        let text = LoginText(phrases[index], unit: unit)
        texts[index] = text
        show.widths[index] = text.widths.map { Double($0 / unit) }
    }

    // MARK: 走起来

    /// 屏幕上有几层在用它：从邮箱页很快返回时，新的一层先出来，旧的一层随后才消失，不能跟着旧的停。
    @ObservationIgnored private var layers = 0

    func start() {
        #if DEBUG
        PageProbe.shared.follow(self)
        #endif
        layers += 1
        run()
    }

    private func run() {
        guard !isStill, layers > 0, ticker == nil, !isOver else { return }
        feel.prepare()
        ticker = FrameTicker { [weak self] dt in MainActor.assumeIsolated { self?.tick(dt) ?? false } }
        if scene != .home, !show.isCalm, !isArriving, lean == nil { lean = LeanSensor() }
    }

    /// 被别的页面盖住时停下，回来接着走。
    func stop() {
        layers = max(0, layers - 1)
        if layers == 0 { pause() }
    }

    private func pause() {
        ticker = nil
        lean = nil
        clock = OpeningClock()
    }

    private func tick(_ dt: Double) -> Bool {
        guard ticker != nil else { return false }
        #if DEBUG
        if CACurrentMediaTime() < heldUntil { return true }
        PageProbe.shared.ticks += 1
        #endif
        if let lean { show.lean(x: lean.x, y: lean.y) }
        // 掉帧时拆成小步走，和画板一样每步最多 1/60 秒。
        var rest = clock.step(dt, at: CACurrentMediaTime()) / LaunchTrace.slow(isArriving)
        while rest > 1e-6 {
            let step = min(rest, 1.0 / 60)
            show.step(step)
            rest -= step
        }
        // 预备一次只管一两秒，落到话筒在 2 秒，快到时再预备一次。
        if scene == .home, !isPrimed, show.time > 1.5 {
            isPrimed = true
            feel.prepare()
        }
        // 正在收音就不震，会被收进去；也不留到后面补。
        for touch in show.takeTouches() where !isHearing { feel.play(touch) }
        // 邮箱登录接上来的不打字，后面那些句子不用量。
        if !texts.isEmpty, !isArriving {
            measure(show.frame.line.phrase)
            if let next = texts.firstIndex(where: { $0 == nil }) { measure(next) }
        }
        publish()
        resting = show.isResting ? resting + dt : 0
        if show.isResting { clock = OpeningClock() }
        let pace: FrameTicker.Pace = !show.isResting ? .quick : resting > 20 || Self.isSaving ? .slow : .relaxed
        ticker?.pace = pace
        lean?.isSlow = pace == .slow
        // 减弱动态效果时停着不动的登录页不用一直算，碰它、登录时再走。
        if isOver || show.isCalm && show.isResting && !texts.contains(where: { $0 == nil }) {
            pause()
            return false
        }
        return true
    }

    /// 手机正在省电，或者已经热了。
    private static var isSaving: Bool {
        let phone = ProcessInfo.processInfo
        return phone.isLowPowerModeEnabled || phone.thermalState == .serious || phone.thermalState == .critical
    }

    /// 只写变了的，没变的那几块不重画。
    private func publish() {
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<LaunchStage, T>, _ value: T) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        let frame = show.frame
        set(\.word, frame.word)
        if mark != frame.pieces || dots?.unit != unit {
            mark = frame.pieces
            dots?.show(mark, unit: unit)
        }
        set(\.flight, Flight(hop: frame.hop, ring: frame.ring))
        set(\.line, frame.line)
        set(\.linePull, show.textPull)
        set(\.buttons, frame.buttons)
        set(\.isOpen, show.isOpen)
        set(\.isSigningIn, show.isSigningIn)
        set(\.isLeaving, show.isLeaving)
        set(\.home, show.isOver ? .settled : frame.home)
        set(\.isHomeShown, home != nil)
        set(\.isOver, show.isOver)
        set(\.isLanded, show.isOver || (frame.home?.greeting ?? 0) > 0)
        LaunchTrace.note(self)
        #if DEBUG
        PageProbe.shared.note(self)
        #endif
    }

    // MARK: 手指、登录

    private func change(_ body: (inout LoginShow) -> Void) {
        guard !isStill else { return }
        body(&show)
        // 减弱动态效果时没有逐帧的动画，马上换。
        if show.isCalm {
            publish()
            run()
        }
    }

    var isCalm: Bool { show.isCalm }
    func skip() {
        if isArriving { LaunchTrace.mark("快进") }
        change { $0.skip() }
    }
    func rub(_ point: CGPoint) { change { $0.rub(x: point.x / unit, y: point.y / unit) } }
    func lift() { change { $0.lift() } }
    func tap(_ point: CGPoint) { change { $0.tap(x: point.x / unit, y: point.y / unit) } }
    func drag(_ distance: CGFloat) { change { $0.drag(distance / unit) } }
    func swipe(_ distance: CGFloat) { change { $0.swipe(distance / unit) } }
    func beginSignIn() {
        feel.prepare()
        change { $0.beginSignIn() }
        // 别等下一帧：手机很忙时服务器可能比下一帧还快，`LaunchFlow` 会当成没人在登录，动画和震动就全跳过了（53105946076）。
        let isSigning = show.isSigningIn
        if isSigningIn != isSigning { isSigningIn = isSigning }
        #if DEBUG
        heldUntil = CACurrentMediaTime() + UserDefaults.standard.double(forKey: "LTSignInHold")
        #endif
    }
    func succeed() {
        feel.prepare()
        change { $0.succeed() }
    }
    func fail() { change { $0.fail() } }
    /// 邮箱登录成功：这一层刚换上来，从橙点弹出来开始放。`ball` 是跳鼠尾巴尖上的橙点（屏幕上的点），从那里飞过来再弹开。
    func arrive(from ball: LoginShow.Ball? = nil) {
        feel.prepare()
        isArriving = true
        LaunchTrace.start()
        let unit = Double(self.unit)
        let origin = ball.map { LoginShow.Ball(x: $0.x / unit, y: $0.y / unit, radius: $0.radiusX / unit) }
        change { $0.arrive(from: origin) }
        publish()
    }
    /// 登录成功的动画还没放完，App 就到后台了：直接停在主页。
    func settle() {
        guard isLeaving || isArriving, !isOver else { return }
        LaunchTrace.mark("停下")
        change { $0.settle() }
        publish()
        pause()
    }
}

/// 一句「听懂每个人」排好以后的样子：每行整句先排好，再一个字一个字露出来，打到一半时前面的字不会换位置。
struct LoginText {
    struct Row {
        let text: String
        /// 第一个字是整句里的第几个。
        let start: Int
        let count: Int
        /// 打出 n 个字时，光标该在哪；从左往右量。
        let stops: [CGFloat]
        let width: CGFloat
    }

    let rows: [Row]
    let font: UIFont
    let isRightToLeft: Bool
    /// 整句每个字多宽。
    let widths: [CGFloat]
    /// 一行多高。
    let lineHeight: CGFloat

    init(_ phrase: LoginPhrase, unit: CGFloat) {
        let language = DialLanguage.all.first { $0.id == phrase.language } ?? .english
        let size: CGFloat = switch phrase.language {
        case "ja", "ko": 33
        case "my", "km": 31
        default: 36
        }
        func natural(_ font: UIFont) -> CGFloat {
            phrase.rows.map { CGFloat(CTLineGetTypographicBounds(Self.line($0, font), nil, nil, nil)) }.max() ?? 0
        }
        // 最宽的一行也不碰到两边。
        var font = language.greetingFont(size * unit)
        let limit = 361 * unit, wide = natural(font)
        if wide > limit { font = font.withSize(font.pointSize * limit / wide) }
        let isRightToLeft = language.isRightToLeft
        var widths = [CGFloat](repeating: 0, count: phrase.text.count)
        rows = phrase.rows.enumerated().map { index, text in
            let line = Self.line(text, font), start = index == 0 ? 0 : phrase.secondRow
            var stops: [CGFloat] = [], at = 0
            for character in text {
                stops.append(CGFloat(CTLineGetOffsetForStringIndex(line, at, nil)))
                at += character.utf16.count
            }
            stops.append(CGFloat(CTLineGetOffsetForStringIndex(line, at, nil)))
            for letter in 0..<text.count where start + letter < widths.count { widths[start + letter] = abs(stops[letter + 1] - stops[letter]) }
            return Row(text: text, start: start, count: text.count, stops: stops,
                       width: CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
        }
        self.font = font
        self.isRightToLeft = isRightToLeft
        self.widths = widths
        lineHeight = 46 * unit
    }

    private static func line(_ text: String, _ font: UIFont) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    }

    func shown(_ row: Int, letters: Int) -> Int { min(max(0, letters - rows[row].start), rows[row].count) }

    /// 露出来的那几个字在 `width` 里居中，这一行该从哪开始排。
    func leading(_ row: Int, letters: Int, width: CGFloat) -> CGFloat {
        let line = rows[row], stop = line.stops[shown(row, letters: letters)]
        return isRightToLeft ? width / 2 - (stop + line.width) / 2 : (width - stop) / 2
    }

    /// 光标在哪一行：打到第二行才下去。
    func caretRow(letters: Int) -> Int { rows.count > 1 && letters >= rows[1].start && letters > rows[0].count ? 1 : 0 }
}

/// 手机歪了多少。以刚才拿着的姿势为准，一直斜着拿时慢慢回到正中。
private final class LeanSensor {
    private let manager = CMMotionManager()
    private var rest: (x: Double, y: Double)?
    /// 画面放慢时，感应也跟着放慢。
    var isSlow = false {
        didSet { if isSlow != oldValue { manager.deviceMotionUpdateInterval = isSlow ? 1.0 / 30 : 1.0 / 60 } }
    }

    init() {
        guard manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 60
        manager.startDeviceMotionUpdates()
    }

    deinit { manager.stopDeviceMotionUpdates() }

    var x: Double { read().x }
    var y: Double { read().y }

    private func read() -> (x: Double, y: Double) {
        guard let gravity = manager.deviceMotion?.gravity else { return (0, 0) }
        var rest = rest ?? (gravity.x, gravity.y)
        rest.x += (gravity.x - rest.x) * 0.004
        rest.y += (gravity.y - rest.y) * 0.004
        self.rest = rest
        func share(_ value: Double) -> Double { max(-1, min(1, value / 0.35)) }
        return (share(gravity.x - rest.x), share(rest.y - gravity.y))
    }
}

/// 手里的感觉：摸到点时轻轻的，撞上、打完时重一点；登录成功、落到话筒各有自己的一种（见 `HandFeel`）。
@MainActor private final class LaunchFeel {
    func prepare() { Hand.ready() }

    func play(_ touch: LoginShow.Touch) {
        switch touch.kind {
        case .success: Hand.play(.signedIn, share: touch.strength)
        case .land: Hand.play(.land, share: touch.strength)
        case .letter, .dot:
            Hand.strike(.medium(FeelLevel.launch(touch.strength)), as: "launch.\(touch.kind)")
        case .hit, .typed, .mark, .phrase, .press:
            Hand.strike(.heavy(FeelLevel.launch(touch.strength)), as: "launch.\(touch.kind)")
        }
    }
}

#if DEBUG || PREVIEW_BYPASS
/// 只给界面测试看：邮箱登录成功以后这一段放到哪了、各在第几秒。读屏元素 debug.arrive，值像「弹出0.00 成一点0.93 主页1.03 落下1.74 完3.13」。
@MainActor
final class LaunchTrace {
    static let shared = LaunchTrace()
    private(set) var text = "" { didSet { spot.accessibilityValue = text } }
    /// 直接放在窗口上：主页没露出来时整个 App 都读不到，这一个还要读得到。
    private let spot = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))

    func show(in window: UIWindow) {
        spot.isAccessibilityElement = true
        spot.accessibilityIdentifier = "debug.arrive"
        spot.isUserInteractionEnabled = false
        window.addSubview(spot)
    }

    private var began = 0.0
    private var seen: Set<String> = []

    /// `-LTArriveSlow 8` 放慢，好在放到一半时点一下、切到后台。
    static func slow(_ isArriving: Bool) -> Double {
        isArriving ? max(1, UserDefaults.standard.double(forKey: "LTArriveSlow")) : 1
    }

    static func start() {
        shared.began = CACurrentMediaTime()
        shared.seen = []
    }

    static func mark(_ name: String) {
        guard shared.seen.insert(name).inserted else { return }
        let time = String(format: "%.2f", CACurrentMediaTime() - shared.began)
        shared.text += (shared.text.isEmpty ? "" : " ") + name + time
    }

    static func note(_ stage: LaunchStage) {
        guard stage.isArriving else { return }
        // 从跳鼠的尾巴尖飞过来的，先离开、再弹出；没有跳鼠的直接弹出。
        if stage.isApproaching { return mark("离开") }
        mark("弹出")
        if stage.hasGathered { mark("成一点") }
        if stage.home != nil { mark("主页") }
        if stage.isLanded { mark("落下") }
        if stage.isOver { mark("完") }
    }
}
#else
@MainActor
enum LaunchTrace {
    static func slow(_ isArriving: Bool) -> Double { 1 }
    static func start() {}
    static func mark(_ name: String) {}
    static func note(_ stage: LaunchStage) {}
}
#endif

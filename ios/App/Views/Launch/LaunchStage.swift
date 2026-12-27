import SwiftUI
import UIKit
import CoreText
import CoreMotion
import Observation
import LiveTransCore

/// 打开 App 的开场、登录页、登录成功到主页（画板「打开 App 的三种情况」，2026-12-27 Ralph 定）。
/// 动作由 `LoginShow` 一帧一帧算，这里跟着屏幕刷新走，把每一帧拆成几小块，哪块变了才重画哪块。
@MainActor @Observable final class LaunchStage {
    /// 正中的标志，和它要画在哪一块（屏幕上的点）。
    struct Mark: Equatable {
        var pieces: [MarkPiece] = []
        var zone = CGRect.zero
    }

    /// 飞向话筒的橙点和落下时荡开的圈。
    struct Flight: Equatable {
        var hop: LoginShow.Ball?
        var ring: LoginShow.Ring?
    }

    private(set) var word: LoginShow.Word?
    private(set) var mark = Mark()
    private(set) var flight = Flight()
    private(set) var line = LoginShow.Line.empty
    private(set) var linePull = 0.0
    private(set) var buttons = LoginShow.Frame.empty.buttons
    /// nil 是主页还不该出现。
    private(set) var home: LoginShow.Home?
    /// 登录页能点了。
    private(set) var isOpen = false
    private(set) var isSigningIn = false
    private(set) var isOver = false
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
    @ObservationIgnored private let feel = LaunchFeel()

    /// 1 是 393 宽的画板上的 1。
    var unit: CGFloat { size.width / LoginShow.Layout.width }

    init(_ scene: LoginShow.Scene, isCalm: Bool = UIAccessibility.isReduceMotionEnabled, size: CGSize = UIScreen.main.bounds.size,
         still: ((inout LoginShow) -> Void)? = nil) {
        self.scene = scene
        self.size = size
        phrases = LoginPhrase.order(phone: DialLanguage.uiLanguage)
        isStill = still != nil
        let layout = LoginShow.Layout(width: size.width, height: size.height)
        show = LoginShow(scene, phrases: phrases, layout: layout, isCalm: isCalm)
        measure(layout)
        if isStill { for index in texts.indices { measure(index) } }
        still?(&show)
        publish()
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

    func start() {
        guard !isStill, ticker == nil, !isOver else { return }
        feel.prepare()
        ticker = FrameTicker { [weak self] dt in MainActor.assumeIsolated { self?.tick(dt) ?? false } }
        if scene != .home, !show.isCalm, lean == nil { lean = LeanSensor() }
    }

    /// 被别的页面盖住时停下，回来接着走。
    func stop() {
        ticker = nil
        lean = nil
    }

    private func tick(_ dt: Double) -> Bool {
        guard ticker != nil else { return false }
        if let lean { show.lean(x: lean.x, y: lean.y) }
        // 掉帧时拆成小步走，和画板一样每步最多 1/60 秒。
        var rest = dt
        while rest > 1e-6 {
            let step = min(rest, 1.0 / 60)
            show.step(step)
            rest -= step
        }
        for touch in show.takeTouches() { feel.play(touch) }
        if !texts.isEmpty {
            measure(show.frame.line.phrase)
            if let next = texts.firstIndex(where: { $0 == nil }) { measure(next) }
        }
        publish()
        resting = show.isResting ? resting + dt : 0
        ticker?.pace = !show.isResting ? .quick : resting > 20 || Self.isSaving ? .slow : .relaxed
        if isOver { stop() }
        return !isOver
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
        set(\.mark, Mark(pieces: frame.pieces, zone: zone(frame.pieces)))
        set(\.flight, Flight(hop: frame.hop, ring: frame.ring))
        set(\.line, frame.line)
        set(\.linePull, show.textPull)
        set(\.buttons, frame.buttons)
        set(\.isOpen, show.isOpen)
        set(\.isSigningIn, show.isSigningIn)
        set(\.home, show.isOver ? .settled : frame.home)
        set(\.isOver, show.isOver)
    }

    /// 标志平时只在正中一小块里动，只画那一块；散开、收拢时跑出去了才画整屏。边取整，圆点才不会糊。
    private func zone(_ pieces: [MarkPiece]) -> CGRect {
        guard !pieces.isEmpty else { return .zero }
        let half = 160.0, x = LoginShow.Layout.width / 2, y = layout.mark
        let isNear = pieces.allSatisfy {
            abs($0.x - x) + $0.width / 2 < half - 2 && abs($0.y - y) + $0.height / 2 < half - 2
        }
        guard isNear else { return CGRect(origin: .zero, size: size) }
        return CGRect(x: (x - half) * unit, y: (y - half) * unit, width: half * 2 * unit, height: half * 2 * unit).integral
    }

    // MARK: 手指、登录

    private func change(_ body: (inout LoginShow) -> Void) {
        guard !isStill else { return }
        body(&show)
        // 减弱动态效果时没有逐帧的动画，马上换。
        if show.isCalm { publish() }
    }

    func skip() { change { $0.skip() } }
    func rub(_ point: CGPoint) { change { $0.rub(x: point.x / unit, y: point.y / unit) } }
    func lift() { change { $0.lift() } }
    func tap(_ point: CGPoint) { change { $0.tap(x: point.x / unit, y: point.y / unit) } }
    func drag(_ distance: CGFloat) { change { $0.drag(distance / unit) } }
    func swipe(_ distance: CGFloat) { change { $0.swipe(distance / unit) } }
    func beginSignIn() { change { $0.beginSignIn() } }
    func succeed() { change { $0.succeed() } }
    func fail() { change { $0.fail() } }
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

/// 手里的感觉：打字、摸到点时轻轻的，撞上、落下时重一点，登录成功用系统的「成功」。
@MainActor private final class LaunchFeel {
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let notice = UINotificationFeedbackGenerator()

    func prepare() {
        light.prepare()
        medium.prepare()
    }

    func play(_ touch: LoginShow.Touch) {
        switch touch.kind {
        case .success:
            // 系统的「成功」自己就是两下。
            if touch.strength < 1 { notice.notificationOccurred(.success) }
        case .letter, .dot, .gather:
            light.impactOccurred(intensity: touch.strength)
            light.prepare()
        case .hit, .typed, .mark, .phrase, .press, .collapse, .land:
            medium.impactOccurred(intensity: touch.strength)
            medium.prepare()
        }
    }
}

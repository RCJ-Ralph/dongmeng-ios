import SwiftUI
import UIKit
import CoreHaptics
import Observation
import LiveTransCore

/// 全 App 的震动都从这里走（2026-12-29 Ralph：「这块全听你的」）。每种叫什么、多重见 `HandFeel`。
///
/// 手机能放一小段的用 Core Haptics；放不了、引擎还没醒的时候用系统震动顶上，不会一下都没有。
/// 只在主线程叫。
enum Hand {
    /// 震一下。`share`：乘在原来的力度上。
    static func play(_ feel: HandFeel, share: Double = 1) { MainActor.assumeIsolated { HandPlayer.shared.play(feel, share: share) } }

    /// 过了一格：转得越快越轻，每秒最多 25 下。
    static func tick(_ feel: HandFeel = .dial) { MainActor.assumeIsolated { HandPlayer.shared.tick(feel) } }

    /// 手指按在一个键上。一次触摸只震一下：滑出去又滑回来、松手时再叫一次，都不会多震。
    static func press() { MainActor.assumeIsolated { HandPlayer.shared.press() } }

    /// 拖着的时候一直震。`share`：走到哪了，0 刚开始，1 到头。
    static func pull(_ pull: HandPull, to share: Double) { MainActor.assumeIsolated { HandPlayer.shared.pull(pull, to: share) } }

    /// 不拖了：停下那段一直震着的。
    static func release(_ pull: HandPull) { MainActor.assumeIsolated { HandPlayer.shared.release(pull) } }

    /// 跟着时间表走的系统震动：开场、登录、问候语打字。`name` 只写进测试记录。
    static func strike(_ plain: HandFeel.Plain, as name: String) { MainActor.assumeIsolated { HandPlayer.shared.strike(plain, as: name) } }

    /// 马上要震了，先叫醒。
    static func ready() { MainActor.assumeIsolated { HandPlayer.shared.ready() } }

    /// 手指碰到屏幕。`stamp` 是这次触摸自己的时刻（不能是处理到它的时刻），几处都报也只算一次。`wakes`：顺便叫醒震动引擎。
    static func touched(at stamp: TimeInterval, wakes: Bool = true) {
        MainActor.assumeIsolated { HandPlayer.shared.touched(at: stamp, wakes: wakes) }
    }
}

extension View {
    /// `trigger` 一变就震一下。
    func feel(_ feel: HandFeel, trigger: some Equatable) -> some View {
        onChange(of: trigger) { _, _ in
            if feel == .dial || feel == .letter { Hand.tick(feel) } else { Hand.play(feel) }
        }
    }
}

/// 手指一碰到键就震的按键样式，样子还是里面那一种。键的动作里也要叫一次 `Hand.press()`：旁白激活时没有「按下」。
struct FeltStyle<Base: ButtonStyle>: ButtonStyle {
    let base: Base
    /// 现在点了有用。
    var isOn = true

    init(_ base: Base, isOn: Bool = true) {
        self.base = base
        self.isOn = isOn
    }

    func makeBody(configuration: Configuration) -> some View {
        base.makeBody(configuration: configuration)
            .onChange(of: configuration.isPressed) { _, isPressed in if isPressed, isOn { Hand.press() } }
    }
}

@MainActor private final class HandPlayer {
    static let shared = HandPlayer()

    private enum State { case off, waking, on }
    /// 做好的一份：哪一种、轻了几成。
    private struct Made: Hashable {
        let feel: HandFeel
        let share: Int
    }
    private struct Held {
        let pull: HandPull
        let player: CHHapticAdvancedPatternPlayer
        let since: TimeInterval
        var at: TimeInterval
        var strength: Double
    }

    /// 这么久没碰屏幕就让引擎歇着，省电。
    private static let idle = 30.0
    /// 一直震着的一段最长 30 秒，快到时换一段接着。
    private static let longest = 28.0

    private let canPlay: Bool
    private var engine: CHHapticEngine?
    private var state = State.off
    /// 第几次叫醒：上一次的回话晚到时不算数。
    private var round = 0
    private var made: [Made: [CHHapticPatternPlayer]] = [:]
    private var held: Held?
    private var pace = HandPace()
    private var resting: Task<Void, Never>?
    private var lastUse = CACurrentMediaTime()
    private var stamp: TimeInterval = -1
    /// 这次触摸已经为按下震过了。
    private var hasPressed = false

    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let notice = UINotificationFeedbackGenerator()

    private init() {
        var canPlay = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        #if DEBUG
        // 真机上也能试「放不了一小段」的那条路：`-LTHandPlain YES`。
        if UserDefaults.standard.bool(forKey: "LTHandPlain") { canPlay = false }
        #endif
        self.canPlay = canPlay
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { HandPlayer.shared.sleep() }
        }
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { HandPlayer.shared.wake() }
        }
    }

    // MARK: - 引擎

    private func wake() {
        lastUse = CACurrentMediaTime()
        guard canPlay, state == .off, UIApplication.shared.applicationState != .background else { return }
        do {
            let engine = try self.engine ?? make()
            self.engine = engine
            state = .waking
            round += 1
            let round = round
            engine.start { @Sendable [weak self] error in
                let isFine = error == nil
                DispatchQueue.main.async { self?.woke(round, isFine: isFine) }
            }
        } catch {
            forget()
            engine = nil
        }
    }

    private func woke(_ round: Int, isFine: Bool) {
        guard round == self.round, state == .waking else { return }
        guard isFine else {
            forget()
            engine = nil
            return
        }
        state = .on
        for feel in HandFeel.allCases { _ = players(feel) }
        // 要和画面对上的，轻的那份也先做好。
        _ = players(.land, share: HandFeel.softLanding)
        rest()
    }

    private func make() throws -> CHHapticEngine {
        let engine = try CHHapticEngine()
        // 只放震动、不碰声音：不影响收音，也快一点。
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = false
        engine.stoppedHandler = { @Sendable [weak self] _ in
            DispatchQueue.main.async { self?.forget() }
        }
        engine.resetHandler = { @Sendable [weak self] in
            DispatchQueue.main.async {
                self?.forget()
                self?.wake()
            }
        }
        return engine
    }

    private func forget() {
        state = .off
        made = [:]
        held = nil
    }

    private func sleep() {
        resting?.cancel()
        resting = nil
        if let held { release(held.pull) }
        guard state != .off else { return }
        engine?.stop()
        forget()
    }

    /// 停稳一阵子就歇。
    private func rest() {
        guard resting == nil else { return }
        resting = Task { @MainActor [weak self] in
            while let left = self.map({ $0.pulling == nil ? $0.lastUse + Self.idle - CACurrentMediaTime() : 1 }), left > 0 {
                guard (try? await Task.sleep(for: .seconds(left + 0.05))) != nil else { return }
            }
            guard !Task.isCancelled else { return }
            self?.resting = nil
            self?.sleep()
        }
    }

    private func fail() {
        engine?.stop()
        engine = nil
        forget()
    }

    // MARK: - 手指

    func touched(at stamp: TimeInterval, wakes: Bool) {
        if stamp != self.stamp {
            self.stamp = stamp
            hasPressed = false
        }
        if wakes { wake() }
    }

    func press() {
        // 用旁白时手指不直接碰到键，每次都算。
        guard !hasPressed || UIAccessibility.isVoiceOverRunning else { return }
        hasPressed = true
        play(.key)
    }

    func ready() {
        wake()
        if !canPlay { medium.prepare() }
    }

    // MARK: - 震

    func tick(_ feel: HandFeel) {
        guard let share = pace.pass(at: CACurrentMediaTime()) else { return note("\(feel.rawValue).skip", "-") }
        play(feel, share: share, isTick: true)
    }

    func play(_ feel: HandFeel, share: Double = 1, isTick: Bool = false) {
        wake()
        // 记录里只写定好的轻重，转盘那种越转越轻的不写。
        let weight = isTick || share == 1 ? "" : "×\(share)"
        if start(feel, share) { return note(feel.rawValue, "引擎" + weight) }
        strike(feel.plain, share: share)
        note(feel.rawValue, "系统" + weight)
    }

    func strike(_ plain: HandFeel.Plain, as name: String) {
        strike(plain, share: 1)
        note(name, "系统")
    }

    /// 放出去了返回 true；没醒、放不了返回 false，由系统震动顶上。
    private func start(_ feel: HandFeel, _ share: Double) -> Bool {
        guard state == .on, !feel.pieces.isEmpty else { return false }
        let players = players(feel, share: share)
        guard !players.isEmpty else { return false }
        var isStarted = false
        do {
            for player in players {
                try player.start(atTime: CHHapticTimeImmediate)
                isStarted = true
            }
        } catch {
            fail()
        }
        return isStarted
    }

    private func strike(_ plain: HandFeel.Plain, share: Double) {
        func hit(_ generator: UIImpactFeedbackGenerator, _ strength: Double) {
            generator.impactOccurred(intensity: CGFloat(strength * share))
            generator.prepare()
        }
        switch plain {
        case .soft(let strength): hit(soft, strength)
        case .medium(let strength): hit(medium, strength)
        case .heavy(let strength): hit(heavy, strength)
        case .rigid(let strength): hit(rigid, strength)
        case .success: notice.notificationOccurred(.success)
        case .warning: notice.notificationOccurred(.warning)
        }
    }

    private func players(_ feel: HandFeel, share: Double = 1) -> [CHHapticPatternPlayer] {
        let key = Made(feel: feel, share: Int((share * 20).rounded()))
        if let players = made[key] { return players }
        guard let engine, state == .on else { return [] }
        let scale = Double(key.share) / 20
        let players = feel.parts.compactMap { part in
            (try? Self.pattern(part, scale: scale)).flatMap { try? engine.makePlayer(with: $0) }
        }
        made[key] = players
        return players
    }

    private static func pattern(_ part: [HandFeel.Piece], scale: Double) throws -> CHHapticPattern {
        var events: [CHHapticEvent] = [], curves: [CHHapticParameterCurve] = []
        for piece in part {
            switch piece {
            case let .tap(at, strength, sharp):
                events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(strength * scale)),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(sharp)),
                ], relativeTime: at / 1000))
            case let .hum(at, length, from, to, sharp):
                events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(sharp)),
                ], relativeTime: at / 1000, duration: length / 1000))
                curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                    CHHapticParameterCurve.ControlPoint(relativeTime: 0, value: Float(from * scale)),
                    CHHapticParameterCurve.ControlPoint(relativeTime: length / 1000, value: Float(to * scale)),
                ], relativeTime: at / 1000))
            }
        }
        return try CHHapticPattern(events: events, parameterCurves: curves)
    }

    // MARK: - 拖

    func pull(_ pull: HandPull, to share: Double) {
        let strength = pull.strength(share), now = CACurrentMediaTime()
        if pulling != pull {
            guard strength > 0.004 else { return }
            pulling = pull
            note("\(pull.rawValue).pull", state == .on ? "引擎" : "没有")
        }
        // 系统震动没有连续的，没醒就没有阻力，等醒了再接上。
        wake()
        guard let engine, state == .on else { return }
        let value = CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: Float(strength), relativeTime: 0)
        do {
            if var held, held.pull == pull, now - held.since < Self.longest {
                guard now - held.at >= HandPull.gap, held.strength != strength else { return }
                try held.player.sendParameters([value], atTime: CHHapticTimeImmediate)
                held.at = now
                held.strength = strength
                self.held = held
                return
            }
            try? held?.player.stop(atTime: CHHapticTimeImmediate)
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(pull.sharpness)),
            ], relativeTime: 0, duration: 30)
            let player = try engine.makeAdvancedPlayer(with: CHHapticPattern(events: [event], parameters: [value]))
            try player.start(atTime: CHHapticTimeImmediate)
            held = Held(pull: pull, player: player, since: now, at: now, strength: strength)
        } catch {
            fail()
        }
    }

    /// 正拖着哪一种。
    private var pulling: HandPull?

    func release(_ pull: HandPull) {
        guard pulling == pull else { return }
        pulling = nil
        note("\(pull.rawValue).stop", "-")
        guard let held else { return }
        try? held.player.stop(atTime: CHHapticTimeImmediate)
        self.held = nil
    }

    private func note(_ name: String, _ how: String) {
        #if DEBUG
        HandLog.shared.note(name, how)
        #endif
    }
}

#if DEBUG
/// 界面测试数震了几下：`-LTHandLog YES` 时记下每一下叫什么、什么时候、走的哪条路。模拟器没有震动，只有这份记录。
@MainActor @Observable final class HandLog {
    static let shared = HandLog()
    static let isOn = UserDefaults.standard.bool(forKey: "LTHandLog")
    private(set) var text = ""
    /// 登录那枚大键两处报「按下」的先后，见 `PressOrder`。
    fileprivate(set) var order = ""
    @ObservationIgnored private var beats: [String] = []

    func note(_ name: String, _ how: String) {
        guard Self.isOn else { return }
        beats.append("\(name)@\(Int(CACurrentMediaTime() * 1000))@\(how)")
        if beats.count > 600 { beats.removeFirst(beats.count - 600) }
        text = beats.joined(separator: " ")
    }
}
#endif

/// 「登录」那枚大键有两处叫 `Hand.press()`：手指碰到时，和键的动作里。平时碰到先到；手机卡的时候动作可能先到。
/// 这里只给界面测试看先后、故意换先后；正式包里就是直接做。
@MainActor enum PressOrder {
    /// 手指碰到键了。
    static func down(_ report: @escaping @MainActor () -> Void) {
        #if DEBUG
        guard isLate else {
            note("碰到")
            return report()
        }
        // 等动作做完再到，最多 10 秒。
        let before = acted
        Task { @MainActor in
            for _ in 0..<200 where acted == before { try? await Task.sleep(for: .milliseconds(50)) }
            note("碰到")
            report()
        }
        #else
        report()
        #endif
    }

    /// 键的动作。
    static func action() {
        #if DEBUG
        acted += 1
        note("动作")
        #endif
    }

    #if DEBUG
    static let isLate = UserDefaults.standard.bool(forKey: "LTPressLate")
    static let isOn = UserDefaults.standard.bool(forKey: "LTPressLog")
    private static var acted = 0

    private static func note(_ what: String) {
        guard isOn else { return }
        let step = "\(what)@\(Int(CACurrentMediaTime() * 1000))"
        HandLog.shared.order += HandLog.shared.order.isEmpty ? step : " " + step
    }
    #endif
}

/// 眼睛看不到的 1×1 元素 debug.hand，值是震动记录。
struct HandTrace: ViewModifier {
    func body(content: Content) -> some View {
        #if DEBUG
        content.overlay(alignment: .topLeading) {
            if HandLog.isOn {
                Color.clear.frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel("震动记录")
                    .accessibilityValue(HandLog.shared.text)
                    .accessibilityIdentifier("debug.hand")
            }
            if PressOrder.isOn {
                Color.clear.frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel("按下的先后，只给测试看")
                    .accessibilityValue(HandLog.shared.order)
                    .accessibilityIdentifier("debug.press")
            }
        }
        #else
        content
        #endif
    }
}

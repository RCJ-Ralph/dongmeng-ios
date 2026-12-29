import CoreHaptics
import UIKit

/// 播震动。引擎一直备着；被打断、从后台回来都自己重开。只用震动，不碰声音，不影响别的 App 录音。
@MainActor final class Player: ObservableObject {
    let isSupported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    @Published private(set) var problem: String?

    private var engine: CHHapticEngine?
    private var isRunning = false
    /// 提前做好的，按下去直接放。引擎重开以后要重做。
    private var ready: [String: [CHHapticPatternPlayer]] = [:]
    private var held: CHHapticAdvancedPatternPlayer?

    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let selection = UISelectionFeedbackGenerator()
    private let notice = UINotificationFeedbackGenerator()

    // MARK: - 引擎

    func wake() {
        guard isSupported, !isRunning else { return }
        do {
            let engine = try self.engine ?? make()
            self.engine = engine
            try engine.start()
            isRunning = true
            problem = nil
            for feel in Feel.all { for level in Level.allCases { _ = players(feel, level) } }
        } catch {
            fail(error)
        }
    }

    func sleep() {
        release()
        engine?.stop()
        forget()
    }

    private func make() throws -> CHHapticEngine {
        let engine = try CHHapticEngine()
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
        isRunning = false
        ready = [:]
        held = nil
    }

    private func fail(_ error: Error) {
        forget()
        engine = nil
        problem = "震动没开起来：\(error.localizedDescription)"
    }

    // MARK: - 按一下

    func play(_ feel: Feel, _ level: Level) {
        wake()
        start(players(feel, level))
    }

    private func start(_ players: [CHHapticPatternPlayer]) {
        guard isRunning else { return }
        do {
            for player in players { try player.start(atTime: CHHapticTimeImmediate) }
        } catch {
            fail(error)
        }
    }

    private func players(_ feel: Feel, _ level: Level) -> [CHHapticPatternPlayer] {
        let key = feel.id + level.rawValue
        if let made = ready[key] { return made }
        guard let engine, isRunning else { return [] }
        let made = Self.patterns(feel.pieces, scale: level.scale).compactMap { try? engine.makePlayer(with: $0) }
        ready[key] = made
        return made
    }

    /// 强度曲线会压到同一份里所有的震动上，所以每段连续震各做一份，短促的放在另一份。
    private static func patterns(_ pieces: [Piece], scale: Double) -> [CHHapticPattern] {
        var taps: [CHHapticEvent] = [], all: [CHHapticPattern] = []
        for piece in pieces {
            switch piece {
            case let .tap(at, strength, sharp):
                taps.append(tapEvent(at: at / 1000, clamp(strength * scale), sharp))
            case let .hum(at, length, from, to, sharp):
                let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(sharp)),
                ], relativeTime: at / 1000, duration: length / 1000)
                let curve = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                    .init(relativeTime: 0, value: Float(clamp(from * scale))),
                    .init(relativeTime: length / 1000, value: Float(clamp(to * scale))),
                ], relativeTime: at / 1000)
                if let pattern = try? CHHapticPattern(events: [event], parameterCurves: [curve]) { all.append(pattern) }
            }
        }
        if !taps.isEmpty, let pattern = try? CHHapticPattern(events: taps, parameters: []) { all.append(pattern) }
        return all
    }

    private static func tapEvent(at time: Double, _ strength: Double, _ sharp: Double) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(strength)),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(sharp)),
        ], relativeTime: time)
    }

    private static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }

    // MARK: - 拖

    /// 拖着的时候短促地震：什么时候（毫秒）、强度、锐度。
    func tap(_ pieces: [(Double, Double, Double)], _ level: Level) {
        wake()
        guard let engine, isRunning else { return }
        let events = pieces.map { Self.tapEvent(at: $0.0 / 1000, Self.clamp($0.1 * level.scale), $0.2) }
        guard let pattern = try? CHHapticPattern(events: events, parameters: []),
              let player = try? engine.makePlayer(with: pattern) else { return }
        start([player])
    }

    /// 一直震着，强度跟着手指变。锐度一次拖动里不变。
    func hold(_ strength: Double, sharp: Double, _ level: Level) {
        wake()
        guard let engine, isRunning else { return }
        let value = CHHapticDynamicParameter(parameterID: .hapticIntensityControl,
                                             value: Float(Self.clamp(strength * level.scale)), relativeTime: 0)
        do {
            if let held {
                try held.sendParameters([value], atTime: CHHapticTimeImmediate)
                return
            }
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(sharp)),
            ], relativeTime: 0, duration: 30)
            let player = try engine.makeAdvancedPlayer(with: CHHapticPattern(events: [event], parameters: [value]))
            try player.start(atTime: CHHapticTimeImmediate)
            held = player
        } catch {
            fail(error)
        }
    }

    /// 停下那段一直震着的。
    func release() {
        try? held?.stop(atTime: CHHapticTimeImmediate)
        held = nil
    }

    // MARK: - 手机里现在用的

    func readyToday() {
        soft.prepare()
        light.prepare()
        medium.prepare()
        heavy.prepare()
        rigid.prepare()
        selection.prepare()
        notice.prepare()
    }

    func playToday(_ today: Today) {
        switch today {
        case .none: break
        case .soft: soft.impactOccurred(intensity: 0.7)
        case .light: light.impactOccurred()
        case .medium: medium.impactOccurred()
        case .rigid: rigid.impactOccurred()
        case .warning: notice.notificationOccurred(.warning)
        case .ticks: again(5, every: 0.08) { $0.selection.selectionChanged() }
        case .twoLights: again(2, every: 0.25) { $0.light.impactOccurred() }
        case .softNext: soft.impactOccurred(intensity: 1)
        case .lightNext: medium.impactOccurred(intensity: 0.9)
        case .heavyNext: heavy.impactOccurred()
        case .ticksNext: again(5, every: 0.08) { $0.rigid.impactOccurred(intensity: 0.6) }
        case .twoLightsNext: again(2, every: 0.25) { $0.medium.impactOccurred(intensity: 0.9) }
        }
    }

    private func again(_ count: Int, every gap: Double, _ beat: @escaping @MainActor (Player) -> Void) {
        beat(self)
        for index in 1 ..< count {
            DispatchQueue.main.asyncAfter(deadline: .now() + gap * Double(index)) { [weak self] in
                guard let self else { return }
                MainActor.assumeIsolated { beat(self) }
            }
        }
    }
}

/// 拖动时怎么震。`x` 从 0 到 100，算法照方案页脚本里的 `move`。
@MainActor final class DragFeel {
    static let mark = 72.0
    private let kind: DragKind
    private var last = 0.0, lastTime = 0.0, cell = 0, isDone = false

    init(_ kind: DragKind) { self.kind = kind }

    func begin(_ x: Double, at time: Double) {
        last = x
        lastTime = time
        cell = Int(x / 4)
        isDone = false
    }

    func move(_ x: Double, at time: Double, _ player: Player, _ level: Level) {
        // 每毫秒走了百分之几。
        let speed = abs(x - last) / max(8, (time - lastTime) * 1000)
        last = x
        lastTime = time
        switch kind {
        case .dial:
            let next = Int(x / 4)
            guard next != cell else { return }
            let isLetter = next / 5 != cell / 5, share = min(max(1 - speed * 1.6, 0.35), 1)
            cell = next
            player.tap([(0, (isLetter ? 0.65 : 0.35) * share, isLetter ? 0.5 : 0.7)], level)
        case .lock:
            if x >= 99 {
                guard !isDone else { return }
                isDone = true
                player.release()
                player.tap([(0, 0.5, 0.5), (45, 0.9, 0.75)], level)
            } else {
                if x <= 85 { isDone = false }
                if !isDone { player.hold(0.35 * pow(x / 100, 2), sharp: 0.2, level) }
            }
        case .push:
            if x >= Self.mark {
                guard !isDone else { return }
                isDone = true
                player.release()
                player.tap([(0, 0.9, 0.3)], level)
            } else if !isDone || x < Self.mark - 10 {
                isDone = false
                player.hold(0.08 + 0.37 * x / Self.mark, sharp: 0.15, level)
            }
        case .taut:
            if x >= Self.mark {
                if !isDone {
                    isDone = true
                    player.tap([(0, 0.5, 0.4)], level)
                }
                player.hold(0.08 + 0.42 * (x - Self.mark) / (100 - Self.mark), sharp: 0.05, level)
            } else {
                player.release()
                if x < Self.mark - 8 { isDone = false }
            }
        }
    }
}

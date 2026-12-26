import CoreGraphics
import Foundation

/// 单向翻译和面对面互相切换时，每样东西走到哪了（画板「单向 ⇄ 面对面」，2026-12-26 Ralph 定）。
///
/// 切到面对面：正中那句问候语一个字一个字删掉，剩下的光标弯下去躺平、分成两截往两边跑，身后留下分隔线，
/// 跑到头各拐一个弯，变成两边那两句的光标，再打出两句问候语。切回来倒着走。
/// 半路再点一次，从眼前写到的那个字接着删、接着打，不跳。
public struct ModeSwitch: Equatable, Sendable {
    /// 三句问候语：单向正中那句，面对面我方、对方那句。
    public enum Place: Int, CaseIterable, Sendable {
        case solo, near, far
    }

    /// 两边现在各是什么样子。
    public struct Scene: Equatable, Sendable {
        /// 单向那边显示的是问候语，不是字幕。
        public var greetsSolo: Bool
        /// 面对面那边显示的是问候语，不是字幕。
        public var greetsFace: Bool
        /// 减弱动态效果：只淡入淡出。
        public var isCalm: Bool

        public init(greetsSolo: Bool = true, greetsFace: Bool = true, isCalm: Bool = false) {
            self.greetsSolo = greetsSolo
            self.greetsFace = greetsFace
            self.isCalm = isCalm
        }
    }

    private struct Sentence: Equatable, Sendable {
        var rhythm = TypingRhythm("")
        /// 单独重打这一句时打到哪了：刚打开、换了语言、换了一句问候语。
        var own = 1.0
        /// 半路折回时已经露出来几个字。
        var held: Int?
        var isTyping = false
        /// 打完以后光标再闪一下才走，闪到第几秒了。
        var blink: Double?
    }

    public private(set) var isFace: Bool
    /// 正在切换，还没停稳。
    public private(set) var isTurning = false
    /// 整体走到哪了：0 单向，1 面对面。
    public private(set) var progress: Double
    /// 白圈走到哪了，比整体快一点，到头轻轻过一点再回来。
    public private(set) var ring: Double
    public private(set) var ringSpeed = 0.0
    /// 面对面的商标键走到哪了：出来比整体慢一点，收回去快一点。
    public private(set) var key: Double
    private var keySpeed = 0.0
    /// 正中那句打出了多少。
    public private(set) var solo: Double
    /// 那根线走到哪了：0 是正中的光标，1 是两边的光标和分隔线。
    public private(set) var line: Double
    /// 上下两句打出了多少。
    public private(set) var face: Double
    private var speed = 0.0
    /// 删完以后光标先站一拍再弯。
    private var beat = 0.0
    private var sentences = [Sentence](repeating: Sentence(), count: 3)

    public init(isFace: Bool = false) {
        self.isFace = isFace
        progress = isFace ? 1 : 0
        ring = progress
        key = progress
        line = progress
        face = progress
        solo = 1 - progress
    }

    private static let blinkTime = 1.5
    private static let tick = 0.004

    private var goal: Double { isFace ? 1 : 0 }

    /// 问候语和线都到位了。
    private var isStill: Bool { line == goal && face == goal && solo == 1 - goal }

    private subscript(_ place: Place) -> Sentence {
        get { sentences[place.rawValue] }
        set { sentences[place.rawValue] = newValue }
    }

    /// 对方那句比我方晚 0.1 秒开始。
    private var bothTime: Double { max(self[.near].rhythm.duration, self[.far].rhythm.duration + 0.1) }

    // MARK: - 动作

    /// 换了一句问候语。`types`：从头打出来，只在这一句正显示着、没在切换时有用。
    public mutating func say(_ rhythm: TypingRhythm, at place: Place, types: Bool) {
        self[place].rhythm = rhythm
        self[place].held = nil
        if types { type(place) }
    }

    /// 把这一句从头打一遍。
    public mutating func type(_ place: Place) {
        guard isStill, isFace == (place != .solo) else { return }
        self[place].own = 0
        self[place].blink = nil
    }

    public mutating func turn(toFace next: Bool, in scene: Scene) {
        guard next != isFace else { return }
        let seen = Place.allCases.map { letters($0, in: scene) }
        isFace = next
        isTurning = true
        for place in Place.allCases {
            self[place].own = 1
            self[place].held = seen[place.rawValue]
            self[place].blink = nil
        }
        let near = self[.near], far = self[.far], center = self[.solo]
        let nearSeen = seen[Place.near.rawValue], farSeen = seen[Place.far.rawValue], centerSeen = seen[Place.solo.rawValue]
        if next {
            solo = center.rhythm.progress(left: centerSeen)
            face = min(near.rhythm.progress(written: nearSeen) * near.rhythm.duration,
                       farSeen > 0 ? 0.1 + far.rhythm.progress(written: farSeen) * far.rhythm.duration : 0) / bothTime
        } else {
            solo = center.rhythm.progress(written: centerSeen)
            face = max(near.rhythm.progress(left: nearSeen), far.rhythm.progress(left: farSeen))
        }
    }

    /// 直接停在这一边，不走动画。
    public mutating func settle(isFace: Bool? = nil) {
        if let isFace { self.isFace = isFace }
        progress = goal
        ring = goal
        key = goal
        keySpeed = 0
        line = goal
        face = goal
        solo = 1 - goal
        speed = 0
        ringSpeed = 0
        beat = 0
        isTurning = false
        for place in Place.allCases { self[place].held = nil }
    }

    /// 走 `dt` 秒。还在动返回 true。
    public mutating func step(_ dt: Double, in scene: Scene) -> Bool {
        if scene.isCalm {
            progress = Self.approach(progress, goal, dt / 0.24)
            ring = goal
            key = goal
            speed = 0
            ringSpeed = 0
            keySpeed = 0
        } else {
            var rest = dt
            while rest > 0 {
                let h = min(rest, Self.tick)
                Self.pull(&progress, &speed, to: goal, response: 0.5, damping: 1, h)
                Self.pull(&ring, &ringSpeed, to: goal, response: 0.44, damping: 0.8, h)
                Self.pull(&key, &keySpeed, to: goal, response: isFace ? 0.9 : 0.55, damping: 1, h)
                rest -= Self.tick
            }
        }
        write(dt, in: scene)
        if isStill, abs(progress - goal) < 0.0015, abs(ring - goal) < 0.001, abs(key - goal) < 0.0015, abs(speed) < 0.02, abs(ringSpeed) < 0.02 {
            settle()
        }
        for place in Place.allCases { blink(place, dt, in: scene) }
        return isTurning || sentences.contains { $0.own < 1 || $0.blink != nil }
    }

    private mutating func write(_ dt: Double, in scene: Scene) {
        if scene.isCalm {
            line = goal
            face = goal
            solo = 1 - goal
            for place in Place.allCases { self[place].own = 1 }
            return
        }
        let soloCount = Double(self[.solo].rhythm.count)
        let faceCount = Double(max(self[.near].rhythm.count, self[.far].rhythm.count))
        var rest = dt
        while rest > 0 {
            let h = min(rest, Self.tick)
            rest -= Self.tick
            // 一边是字幕时没有字可删、可打。
            if !scene.greetsSolo { solo = 1 - goal }
            if !scene.greetsFace { face = goal }
            if isFace {
                solo = Self.approach(solo, 0, h / min(0.28, 0.13 + 0.011 * soloCount))
                if solo > 0 || line > 0 { beat = 0 }
                if solo == 0 {
                    var goes = progress > 0.55
                    if scene.greetsSolo {
                        goes = line > 0
                        if !goes {
                            beat += h
                            goes = beat > 0.045
                        }
                    }
                    if goes { line = Self.approach(line, 1, h / 0.52) }
                }
                if line == 1 { face = Self.approach(face, 1, h / bothTime) }
            } else {
                face = Self.approach(face, 0, h / min(0.26, 0.13 + 0.009 * faceCount))
                if face == 0, scene.greetsFace || progress < 0.45 { line = Self.approach(line, 0, h / 0.48) }
                if line == 0 { solo = Self.approach(solo, 1, h / self[.solo].rhythm.duration) }
            }
        }
        guard isStill else { return }
        // 字和线都到位了，切换那一刻留着的字数就不用了；商标键还要再走一会儿才停稳，等它的话另一边那句会闪回来。
        for place in Place.allCases { self[place].held = nil }
        for place in Place.allCases where self[place].own < 1 {
            self[place].own = min(1, self[place].own + dt / self[place].rhythm.duration)
        }
    }

    private mutating func blink(_ place: Place, _ dt: Double, in scene: Scene) {
        let types = isTyping(place, in: scene)
        if types || !isStill || scene.isCalm || letters(place, in: scene) == 0 {
            self[place].blink = nil
        } else if self[place].isTyping {
            self[place].blink = 0
        } else if let time = self[place].blink {
            self[place].blink = time + dt < Self.blinkTime ? time + dt : nil
        }
        self[place].isTyping = types
    }

    private static func approach(_ value: Double, _ target: Double, _ step: Double) -> Double {
        value < target ? min(target, value + step) : max(target, value - step)
    }

    private static func pull(_ value: inout Double, _ speed: inout Double, to target: Double, response: Double, damping: Double, _ h: Double) {
        let w = 2 * Double.pi / response
        speed += (-w * w * (value - target) - 2 * damping * w * speed) * h
        value += speed * h
    }

    // MARK: - 这一刻的样子

    /// 这一句露出来几个字。
    public func letters(_ place: Place, in scene: Scene) -> Int {
        let sentence = self[place], rhythm = sentence.rhythm
        let share = min(scene.isCalm ? 1 : self.share(place), sentence.own)
        let goesBack = !isStill && isFace == (place == .solo)
        let count = goesBack ? rhythm.left(at: share) : rhythm.written(at: share)
        guard let held = sentence.held, !scene.isCalm else { return count }
        return goesBack ? min(count, held) : max(count, held)
    }

    private func share(_ place: Place) -> Double {
        if place == .solo { return solo }
        if !isFace { return face }
        let time = face * bothTime, duration = self[place].rhythm.duration
        return max(0, min(1, (place == .near ? time : time - 0.1) / duration))
    }

    /// 光标正跟着这一句走。
    private func isTyping(_ place: Place, in scene: Scene) -> Bool {
        if scene.isCalm { return false }
        if isStill { return self[place].own < 1 && isFace == (place != .solo) }
        if place == .solo { return scene.greetsSolo && line == 0 && solo < 1 }
        guard scene.greetsFace, line == 1, face < 1 else { return false }
        return place == .far || !isFace || face * bothTime < self[.near].rhythm.duration + 0.05
    }

    /// 这一句的光标有多亮。同一时刻只会有线或者光标，不会一起出现。
    public func caret(_ place: Place, in scene: Scene) -> Double {
        if isTyping(place, in: scene) { return 1 }
        guard isStill, let blink = self[place].blink else { return 0 }
        let x = blink / Self.blinkTime
        switch x {
        case ..<0.26: return 1
        case ..<0.32: return 1 - (x - 0.26) / 0.06
        case ..<0.54: return 0
        case ..<0.60: return (x - 0.54) / 0.06
        case ..<0.86: return 1
        default: return max(0, 1 - (x - 0.86) / 0.14)
        }
    }

    /// 线正在走，要画出来。
    public func showsLine(in scene: Scene) -> Bool { isTurning && !scene.isCalm && line > 0 && line < 1 }

    /// 分隔线自己有多亮；线正走着的时候由线来画。
    public func divider(in scene: Scene) -> Double {
        if scene.isCalm { return faceOpacity }
        return line == 1 ? 1 : 0
    }

    /// 单向的字幕有多亮：先淡完，新的才浮出来。
    public var soloOpacity: Double { 1 - Self.soft(progress, 0, 0.42) }
    /// 面对面的字幕有多亮。
    public var faceOpacity: Double { Self.soft(progress, 0.4, 0.95) }
    /// 两边语言名有多亮。
    public func names(in scene: Scene) -> Double {
        if scene.isCalm { return faceOpacity }
        return scene.greetsFace ? Self.soft(face, 0.3, 0.9) : 0
    }

    /// 面对面的商标键：键先在原地长出来，十九个点再从正中旋着散开（`KeyMark`），切回来倒着走。
    public func keyOpacity(isCalm: Bool) -> Double { Self.soft(isCalm ? progress : key, 0.04, 0.32) }
    public func keyScale(isCalm: Bool) -> Double { isCalm ? 1 : 0.6 + 0.4 * Self.soft(key, 0.04, 0.5) }
    /// 点散开到哪了，直接给 `KeyMark`。
    public func keyBloom(isCalm: Bool) -> Double { isCalm ? 1 : max(0, min(1, key)) }

    /// 单向右上角的缩放键。
    public var zoomOpacity: Double { 1 - Self.soft(progress, 0, 0.45) }
    public func zoomScale(isCalm: Bool) -> Double { isCalm ? 1 : 0.6 + 0.4 * zoomOpacity }

    static func soft(_ value: Double, _ from: Double, _ to: Double) -> Double {
        let x = max(0, min(1, (value - from) / (to - from)))
        return x * x * (3 - 2 * x)
    }
}

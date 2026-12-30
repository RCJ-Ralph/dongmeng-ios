import Foundation

/// 邮箱登录页的跳鼠：形状、弹簧和每一种心情（2026-12-30 Jason 看过小样同意；数值照小样的 pet.js，逐项核对）。
///
/// 只算这一刻长什么样，不画。坐标以脚下正中为原点，往下是正；`Frame` 里再给出整只的缩放、倾斜。
public struct Jerboa: Sendable {
    public enum Mood: String, Sendable {
        /// 打账户、闲着。
        case type = "看着"
        case cover = "捂眼"
        case peek = "偷看"
        case wait = "等登录"
        case wrong = "耳朵掉了"
        case happy = "高兴"
        case sleep = "睡着"
    }

    /// 往目标走的弹簧：每秒来回几次、多快停下。
    struct Spring: Sendable {
        var x: Double
        var goal: Double
        var speed = 0.0
        var beat: Double
        var damping: Double

        init(_ x: Double, _ beat: Double = 4.5, _ damping: Double = 0.5) {
            self.x = x
            goal = x
            self.beat = beat
            self.damping = damping
        }

        mutating func step(_ dt: Double, isCalm: Bool) {
            if isCalm {
                x = goal
                speed = 0
                return
            }
            let w = beat * 6.283, h = dt / 3
            for _ in 0..<3 {
                let push = (goal - x) * w * w - 2 * damping * w * speed
                speed += push * h
                x += speed * h
            }
        }
    }

    public enum Ink: Sendable { case fur, shade, orange, ink, white }

    public enum Part: Equatable, Sendable {
        case outline([SIMD2<Double>], Ink)
        case oval(x: Double, y: Double, radiusX: Double, radiusY: Double, Ink, opacity: Double)
        /// 圆头的线。
        case line([SIMD2<Double>], width: Double, Ink)
    }

    /// 从下往上画。整只先斜 `slant`、再缩放，最后往下挪 `hop`。
    public struct Frame: Equatable, Sendable {
        public var parts: [Part] = []
        public var scaleX = 1.0, scaleY = 1.0
        /// 横坐标加上纵坐标乘这个数。
        public var slant = 0.0
        /// 跳起来时是负的。
        public var hop = 0.0
    }

    /// 每次都一样的随机数，好和小样对照。
    struct Dice: Sendable {
        var seed: Int
        mutating func roll() -> Double {
            seed = seed * 48271 % 2147483647
            return Double(seed) / 2147483647
        }
    }

    /// 耳朵掉下来：角度、快慢、掉了多久、到底了没有。
    private struct Fall: Sendable { var angle = 2.0, speed = 0.0, time = 0.0, hasHit = false }

    private struct Ear: Sendable {
        var points = Shape.rest.map { Spring($0, 4.4, 0.42) }
        var rootX = Spring(17, 2.5, 0.75), rootY = Spring(-66, 2.5, 0.75)
        var bends = [Spring(2, 1.7, 0.8), Spring(20, 1.35, 0.72), Spring(0, 1.1, 0.62)]
        var fall = Fall()
        var pose = Pose.rest
    }

    enum Pose: Sendable { case rest, perk, cover, peek, droop }

    enum Shape {
        static let rest: [Double] = [18, -98, 30, -124, 40, -146]
        static let perk: [Double] = [14, -100, 20, -130, 24, -158]
        static let cover: [Double] = [19, -80, 24, -62, 20, -45]
        static let peek: [Double] = [20, -100, 34, -122, 50, -138]
        static let droop: [Double] = [44, -108, 72, -92, 78, -44]
        static let side: [Double] = [25, -98, 50, -120, 68, -134]
        static let tail: [Double] = [82, 2, 98, -44, 78, -80]
        static let tailDown: [Double] = [70, -1, 84, -3, 94, -9]
        static let ball = 10.0

        static func ear(_ pose: Pose) -> [Double] {
            switch pose {
            case .rest: rest
            case .perk: perk
            case .cover: cover
            case .peek: peek
            case .droop: droop
            }
        }

        static func earWidth(_ t: Double) -> Double { 25 * pow(sin(.pi * (0.2 + 0.68 * t)), 0.7) }
        static func innerWidth(_ t: Double) -> Double { earWidth(t) * 0.42 }
        static func tailWidth(_ t: Double) -> Double { 5.5 }

        /// 身子，一条完整的轮廓线。
        static let body: [SIMD2<Double>] = {
            func at(_ x: Double, _ y: Double) -> SIMD2<Double> { SIMD2(x, y) }
            var all = [at(-36, 1)]
            all += Jerboa.quad(at(-36, 1), at(-44, 1), at(-47, -6), 8)
            all += Jerboa.cubic(at(-47, -6), at(-60, -28), at(-54, -80), at(0, -81), 28)
            all += Jerboa.cubic(at(0, -81), at(54, -80), at(60, -28), at(47, -6), 28)
            all += Jerboa.quad(at(47, -6), at(44, 1), at(36, 1), 8)
            return all
        }()
    }

    // MARK: 状态

    public let isCalm: Bool
    /// 小样里是 0.9；地方不够就小一点。
    public var scale = 0.9
    /// 橙点在不在尾巴尖上。
    public var hasBall = false
    /// 刚打完字，先别自己动耳朵。
    var isQuiet = false
    /// 困到几分，0 到 1。
    var drowsy = 0.0
    public private(set) var mood = Mood.type
    /// 落地那一下多快；取走就清掉。
    private var landing = 0.0

    private var dice: Dice
    private var now = 0.0
    private(set) var hop = 0.0
    private var fallSpeed = 0.0
    private var isUp = false
    private var wag = 1.0
    private var crouch = 0.0, leap = 0.0
    private var moodTime = 9.0
    private var lastMood = Mood.type
    private var blinkedAt = -9.0, nextBlink = 1.0, nextTwitch = 2.0
    private var squash = Spring(0, 3.6, 0.42), lean = Spring(0, 2.2, 0.6)
    private var headX = Spring(0, 1.5, 1), headY = Spring(0, 1.6, 1)
    private var eyeX = Spring(0, 3.4, 1), eyeY = Spring(0, 3.4, 1)
    private var lid = Spring(1, 3.8, 0.8), cross = Spring(0, 4, 0.9), smile = Spring(1, 3, 0.85)
    private var tail = Shape.tail.map { Spring($0, 2.1, 0.55) }
    private var ears = [Ear(), Ear()]

    public init(isCalm: Bool = false, seed: Int = Int.random(in: 1..<2147483646)) {
        self.isCalm = isCalm
        dice = Dice(seed: max(1, seed % 2147483647))
    }

    // MARK: 动一下

    mutating func jump(_ speed: Double) {
        guard !isUp, crouch == 0, !isCalm else { return }
        crouch = speed > 200 ? 0.17 : 0.13
        leap = speed * 0.76
    }

    mutating func wink() { if now - blinkedAt > 0.3 { blinkedAt = now } }

    mutating func kick(_ speed: Double) {
        let v = speed * 0.6
        tail[5].speed -= v
        tail[4].speed += v * 0.25
    }

    mutating func flick(_ ear: Int, _ share: Double = 1) {
        ears[ear].points[5].speed += 85 * share
        ears[ear].points[4].speed += 105 * share
        ears[ear].points[2].speed += 34 * share
    }

    mutating func squeeze(_ speed: Double) { squash.speed += speed }
    mutating func sway(_ speed: Double) { lean.speed += speed }

    mutating func takeLanding() -> Double {
        defer { landing = 0 }
        return landing
    }

    // MARK: 往前走

    private static func unit(_ value: Double) -> Double { max(0, min(1, value)) }

    /// `look` 是它在看哪，从脚下量。
    mutating func step(_ dt: Double, _ mood: Mood, look: SIMD2<Double>?) {
        now += dt
        if mood != self.mood {
            lastMood = self.mood
            moodTime = 0
            if lastMood == .sleep { wink() }
        } else {
            moodTime += dt
        }
        self.mood = mood
        if now > nextBlink {
            wink()
            nextBlink = now + (dice.roll() < 0.15 ? 0.5 : 2.3 + dice.roll() * 3)
        }
        if now > nextTwitch {
            nextTwitch = now + 2.6 + dice.roll() * 3.8
            if (mood == .type && !isQuiet) || mood == .sleep {
                if dice.roll() < 0.7 { flick(dice.roll() < 0.5 ? 0 : 1, mood == .sleep ? 0.5 : 0.8) } else { kick(110) }
            }
        }
        stepFace(dt, look: mood == .wrong ? nil : look)
        choosePoses()
        for side in 0...1 { stepEar(side, dt) }
        stepTail(dt)
        stepBody(dt)
    }

    private mutating func stepFace(_ dt: Double, look: SIMD2<Double>?) {
        let t = moodTime, isCovered = mood == .cover
        let aim = gaze(look), x = aim.x, y = aim.y
        if abs(x - eyeX.x) + abs(y - eyeY.x) > 0.75, !isCovered, now - blinkedAt > 1.1 { wink() }
        if let look {
            let down = look.y + 46
            cross.goal = down > 20 && down < 120 ? max(0, 1 - abs(look.x) / 110) : 0
        } else {
            cross.goal = 0
        }
        cross.step(dt, isCalm: isCalm)
        let nod = sin(now * 1.5)
        headX.goal = isCovered ? 0 : x
        headY.goal = isCovered ? 0 : y + drowsy * (0.35 + 0.35 * nod)
        eyeX.goal = isCovered ? 0 : x
        eyeY.goal = isCovered ? 0 : y
        if isCovered { lid.goal = 0.15 }
        else if drowsy > 0 { lid.goal = 1 - drowsy * (0.55 + 0.3 * nod) }
        else { lid.goal = mood == .wrong && t < 0.32 ? 1.15 : 1 }
        switch mood {
        case .cover, .wrong: lean.goal = 0
        case .wait: lean.goal = 2.5 * sin(now * 2.2)
        case .happy: lean.goal = 2 * sin(t * 3.4) * exp(-t * 1.2)
        case .sleep: lean.goal = -4
        case .type, .peek: lean.goal = x * 5
        }
        switch mood {
        case .wrong: smile.goal = -1
        case .cover: smile.goal = 0.35
        case .sleep: smile.goal = 0.5
        default: smile.goal = 1
        }
    }

    /// 眼睛往哪转，-1 到 1 上下。
    private func gaze(_ look: SIMD2<Double>?) -> SIMD2<Double> {
        let t = moodTime
        // 偷看时每 4 秒左右心虚地看开一下。
        if mood == .peek, t.truncatingRemainder(dividingBy: 4.2) > 3.1 { return SIMD2(0.55, -0.6) }
        if mood == .wrong {
            let shake = t < 1.35 ? sin(t * 9.3) * 0.5 * (1 - t / 1.35) : t < 2.7 ? -0.32 : 0
            return SIMD2(shake, t < 2.7 ? 0.75 : -0.12)
        }
        guard let look else { return SIMD2(0, mood == .sleep ? 0.7 : 0) }
        let across = atan2(look.x, 105) / 1.2 * (mood == .peek ? 0.4 : 1)
        return SIMD2(across, atan2(look.y + 46, 42 + abs(look.x) * 0.5) / 1.05)
    }

    private mutating func choosePoses() {
        let t = moodTime
        let both: (Pose, Pose)
        switch mood {
        case .cover: both = (t < 0.1 ? .perk : .cover, t < 0.27 ? .perk : .cover)
        case .peek: both = (.cover, .peek)
        case _ where lastMood == .cover && t < 0.24: both = (.cover, .perk)
        case .wrong: both = t < 0.3 ? (.perk, .perk) : (.droop, .droop)
        case .sleep: both = (.droop, .droop)
        case .happy, .wait: both = (.perk, .perk)
        case .type: both = (.rest, .rest)
        }
        ears[0].pose = both.0
        ears[1].pose = both.1
    }

    private mutating func stepEar(_ side: Int, _ dt: Double) {
        var ear = ears[side]
        let isAsleep = mood == .sleep, isDropping = mood == .wrong && moodTime > 0.3
        for k in ear.points.indices {
            ear.points[k].beat = isDropping ? 1.35 : isAsleep ? 1.1 : 2.4
            ear.points[k].damping = isAsleep || isDropping ? 0.85 : 0.58
        }
        let isDown = ear.pose == .droop, isCovering = ear.pose == .cover
        // 右耳晚 0.1 秒。
        let wait = side == 1 ? 0.1 : 0, end = isAsleep ? 97.0 : 93.0
        stepFall(&ear.fall, side: side, isDown: isDown, wait: wait, end: end, dt)
        let fall = ear.fall, share = Self.unit(fall.angle / end)
        let isFalling = (isDown && fall.time > wait) || fall.angle > 12
        let lag = max(-46, min(46, fall.speed * (isAsleep ? 0.2 : 0.105)))
        ear.bends[0].x = fall.angle
        ear.bends[0].goal = fall.angle
        for k in 1...2 {
            let rest = isFalling && isDown ? (k == 1 ? 19 : isAsleep ? 12 : 11) * share : k == 1 ? 20 : 0
            ear.bends[k].goal = rest - lag * (k == 1 ? 0.8 : 1)
            ear.bends[k].beat = k == 1 ? 4.2 : 3.1
            ear.bends[k].damping = 0.42
            ear.bends[k].step(dt, isCalm: isCalm)
        }
        ear.rootX.goal = 17 + (isCovering ? -4 : isFalling ? 10 * share : 0)
        ear.rootY.goal = -66 - (isCovering ? 9 : 0) + (isFalling ? 4 * share : 0)
        ear.rootX.beat = isFalling ? 7 : 2.5
        ear.rootY.beat = isFalling ? 7 : 2.5
        ear.rootX.step(dt, isCalm: isCalm)
        ear.rootY.step(dt, isCalm: isCalm)
        if isFalling {
            // 一节一节接着往下搭。
            let q = Self.unit(fall.angle / 93), lengths = [27 - 3 * q, 26 - 3 * q, 27 - 2.5 * q]
            var x = ear.rootX.x, y = ear.rootY.x, heading = 0.0
            for k in 0...2 {
                heading += ear.bends[k].x * .pi / 180
                x += lengths[k] * sin(heading)
                y -= lengths[k] * cos(heading)
                ear.points[2 * k].goal = x
                ear.points[2 * k + 1].goal = y
            }
            for k in ear.points.indices {
                ear.points[k].beat = 11
                ear.points[k].damping = 1
            }
        } else {
            // 头往哪边转，那边的耳朵跟着歪出去。
            let turned = Self.unit(((side == 0 ? -headX.x : headX.x) - 0.08) / 0.5)
            let z = ear.pose == .rest ? turned * turned * (3 - 2 * turned) : 0, pose = Shape.ear(ear.pose)
            for k in ear.points.indices { ear.points[k].goal = pose[k] + (Shape.side[k] - pose[k]) * z }
        }
        ears[side] = ear
    }

    /// 越落越快，到底弹一下；抬起来时慢慢收回。
    private mutating func stepFall(_ fall: inout Fall, side: Int, isDown: Bool, wait: Double, end: Double, _ dt: Double) {
        let isAsleep = mood == .sleep, h = dt / 4
        guard isDown else {
            fall.time = 0
            fall.hasHit = false
            if fall.angle > 4 || abs(fall.speed) > 8 {
                for _ in 0..<4 {
                    fall.speed += ((2 - fall.angle) * 230 - fall.speed * 17) * h
                    fall.angle += fall.speed * h
                }
            } else {
                fall.angle = 2
                fall.speed = 0
            }
            return
        }
        fall.time += dt
        if isCalm {
            fall.angle = end
            fall.speed = 0
            return
        }
        guard fall.time > wait else { return }
        for _ in 0..<4 {
            var push = -fall.speed * (isAsleep ? 3.4 : 0.9)
            if fall.angle < end, !fall.hasHit {
                push += (isAsleep ? 620 : 2300) * sin(max(fall.angle, isAsleep ? 8 : 13) * .pi / 180)
            } else {
                if !fall.hasHit {
                    fall.hasHit = true
                    fall.speed *= isAsleep ? 0.6 : 0.55
                    if !isAsleep {
                        squash.speed += 1.7
                        headY.speed += 1.1
                        if side == 0 { wink() }
                    }
                }
                push += (end - fall.angle) * 300 - fall.speed * 9.5
            }
            fall.speed += push * h
            fall.angle += fall.speed * h
        }
    }

    private mutating func stepTail(_ dt: Double) {
        let pose = mood == .wrong || mood == .sleep ? Shape.tailDown : Shape.tail
        for k in tail.indices { tail[k].goal = pose[k] }
        if mood == .wait, !isCalm {
            // 尾巴带着橙点转圈。
            let a = now * 4.4
            tail[2].goal = 92 + cos(a) * 10
            tail[3].goal = -46 + sin(a) * 8
            tail[4].goal = 78 + cos(a) * 17
            tail[5].goal = -84 + sin(a) * 17
        }
        for k in tail.indices { tail[k].step(dt, isCalm: isCalm) }
    }

    private mutating func stepBody(_ dt: Double) {
        // 头转、身子跳的时候，耳朵和尾巴晚一步跟上。
        let turn = headX.speed, rise = isUp ? fallSpeed : 0
        if !isCalm {
            for side in 0...1 {
                let way = side == 1 ? turn : -turn
                ears[side].points[4].speed -= way * 430 * dt
                ears[side].points[2].speed -= way * 150 * dt
                ears[side].points[5].speed -= rise * 14 * dt
                ears[side].points[3].speed -= rise * 6 * dt
            }
            tail[5].speed -= rise * 11 * dt
            tail[4].speed -= turn * 260 * dt
        }
        squash.step(dt, isCalm: isCalm)
        lean.step(dt, isCalm: isCalm)
        headX.step(dt, isCalm: isCalm)
        headY.step(dt, isCalm: isCalm)
        eyeX.step(dt, isCalm: isCalm)
        eyeY.step(dt, isCalm: isCalm)
        lid.step(dt, isCalm: isCalm)
        smile.step(dt, isCalm: isCalm)
        for side in 0...1 {
            for k in ears[side].points.indices { ears[side].points[k].step(dt, isCalm: isCalm) }
        }
        if crouch > 0 {
            crouch -= dt
            squash.goal = 1.25
            if crouch <= 0 {
                crouch = 0
                isUp = true
                fallSpeed = -leap
                squash.speed -= 5
            }
        }
        if isUp {
            fallSpeed += 870 * dt
            hop += fallSpeed * dt
            squash.goal = -min(1.15, 0.25 + abs(fallSpeed) / 250)
            if hop >= 0 {
                hop = 0
                isUp = false
                squash.goal = 0
                squash.speed += min(9, fallSpeed * 0.022)
                landing = fallSpeed
                fallSpeed = 0
            }
        }
        switch mood {
        case .happy: wag += dt * 5
        case .wrong, .sleep: wag += dt * 0.8
        default: wag += dt * (2.1 + 0.9 * sin(now * 0.6))
        }
    }

    // MARK: 长什么样

    /// 尾巴：从身后到尾巴尖的四个点。
    private var tailCurve: [SIMD2<Double>] {
        let width: Double
        switch mood {
        case .happy: width = 7
        case .wrong, .sleep: width = 1
        case .cover, .peek: width = 2
        case .type, .wait: width = 4.5 + 2.5 * sin(now * 0.53)
        }
        let w = isCalm ? 0 : sin(wag) * width
        return [SIMD2(38, -8), SIMD2(tail[0].x, tail[1].x), SIMD2(tail[2].x + w * 0.4, tail[3].x), SIMD2(tail[4].x + w, tail[5].x)]
    }

    private var shape: Frame {
        let isAsleep = mood == .sleep
        let breath = isCalm ? 0 : sin(now * (isAsleep ? 1.5 : 2.4)) * (isAsleep ? 0.22 : 0.12), b = squash.x + breath
        return Frame(scaleX: scale * (1 + b * 0.055), scaleY: scale * (1 - b * 0.07), slant: tan(-lean.x * .pi / 180), hop: hop)
    }

    /// 尾巴尖在哪、橙点多大，从脚下量，单位是屏幕上的点。
    public var tip: (x: Double, y: Double, radius: Double) {
        let whole = shape, end = tailCurve[3]
        return ((end.x + whole.slant * end.y) * whole.scaleX, end.y * whole.scaleY + hop, Shape.ball * scale)
    }

    public var frame: Frame {
        var next: Frame = shape
        next.parts.reserveCapacity(18)
        for side in 0...1 where ears[side].pose != .cover { drawEar(side, &next.parts) }
        let curve = tailCurve
        next.parts.append(.outline(Self.leaf(curve, Shape.tailWidth), .fur))
        if hasBall { next.parts.append(.oval(x: curve[3].x, y: curve[3].y, radiusX: Shape.ball, radiusY: Shape.ball, .orange, opacity: 1)) }
        next.parts.append(.outline(Shape.body, .fur))
        drawFace(&next.parts)
        // 捂着眼的耳朵在脸前面。
        for side in 0...1 where ears[side].pose == .cover { drawEar(side, &next.parts) }
        return next
    }

    private func drawEar(_ side: Int, _ parts: inout [Part]) {
        let ear = ears[side], s = side == 1 ? 1.0 : -1.0, isFront = ear.pose == .cover
        var curve = [SIMD2(s * ear.rootX.x, ear.rootY.x)]
        for k in 0...2 { curve.append(SIMD2(s * ear.points[2 * k].x, ear.points[2 * k + 1].x)) }
        if isFront { parts.append(.outline(Self.leaf(curve, Shape.earWidth, grow: 1.4), .shade)) }
        parts.append(.outline(Self.leaf(curve, Shape.earWidth), .fur))
        if !isFront { parts.append(.outline(Self.leaf(curve, Shape.innerWidth, from: 0.25, to: 0.82), .orange)) }
    }

    /// 眨眼：0.08 秒闭上，再睁开。
    private var openness: Double {
        let since = now - blinkedAt, base = max(0.08, min(1.15, lid.x))
        if since < 0.08 { return base * (1 - 0.92 * since / 0.08) }
        if since < 0.12 { return base * 0.08 }
        guard since < 0.32 else { return base }
        let left = 1 - (since - 0.12) / 0.2
        return base * (0.08 + 0.92 * (1 - left * left))
    }

    private func drawFace(_ parts: inout [Part]) {
        let turn = headX.x * 0.62, nod = headY.x, y = nod * (nod > 0 ? 12 : 6), x = 50 * sin(turn)
        let isShut = mood == .sleep || mood == .happy, open = openness, big = mood == .wrong ? 1.1 : 1
        let shiftX = max(-4.5, min(4.5, (eyeX.x - headX.x) * 7)), shiftY = max(-3, min(3, (eyeY.x - headY.x) * 5))
        func around(_ angle: Double) -> (x: Double, face: Double) { (50 * sin(angle + turn), max(0.25, cos(angle + turn))) }
        for s in [-1.0, 1] {
            let cheek = around(s * 0.72)
            parts.append(.oval(x: cheek.x, y: -33 + y * 0.9, radiusX: 7 * min(1.08, cheek.face / 0.75), radiusY: 4.4, .orange, opacity: 0.32))
        }
        let across = max(-1, min(1, eyeX.x)), down = Self.unit(eyeY.x * 1.3)
        for side in 0...1 {
            // 偷看时被耳朵盖着的那只不画。
            if mood == .peek, ears[side].pose == .cover { continue }
            let s = side == 1 ? 1.0 : -1.0, place = around(s * 0.37), z = place.face
            let eyeCenter = place.x + shiftX - s * cross.x * 1.8, eyeLine = -47 + y + shiftY
            if isShut {
                let from = SIMD2(eyeCenter - 5 * z - 0.3, eyeLine), to = SIMD2(eyeCenter + 5 * z + 0.3, eyeLine)
                let bend = SIMD2(eyeCenter, eyeLine + (mood == .sleep ? 5 : -6))
                parts.append(.line([from] + Self.quad(from, bend, to, 12), width: 2.6, .ink))
                continue
            }
            parts.append(.oval(x: eyeCenter, y: eyeLine, radiusX: 4.6 * big * (0.35 + 0.65 * z), radiusY: 6.6 * open * big, .ink, opacity: 1))
            let glint = 1.6 * Self.unit((open - 0.45) * 2.6)
            if glint > 0 {
                parts.append(.oval(x: eyeCenter + 1.5 * (1 - down) + across * 2.1 * z, y: eyeLine - 2.6 + down * 4.4,
                                   radiusX: glint, radiusY: glint, .white, opacity: 1))
            }
        }
        let q = smile.x, a = x * 1.04, b = -33 + y * 1.1
        func at(_ dx: Double, _ dy: Double) -> SIMD2<Double> { SIMD2(a + dx, b + dy) }
        if q > 0 {
            let left = Self.quad(at(-6, 0), at(-3, 4 * q), at(0, 0), 8), right = Self.quad(at(0, 0), at(3, 4 * q), at(6, 0), 8)
            parts.append(.line([at(-6, 0)] + left + right, width: 2.6, .ink))
        } else {
            parts.append(.line([at(-5.5, 4)] + Self.quad(at(-5.5, 4), at(0, 4 + 5.5 * q), at(5.5, 4), 12), width: 2.6, .ink))
        }
    }

    // MARK: 曲线

    static func quad(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, _ count: Int) -> [SIMD2<Double>] {
        (1...count).map { step in
            let t = Double(step) / Double(count), u = 1 - t
            let first = a * (u * u), second = b * (2 * u * t), third = c * (t * t)
            return first + second + third
        }
    }

    static func cubic(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, _ d: SIMD2<Double>, _ count: Int) -> [SIMD2<Double>] {
        (1...count).map { cubic(a, b, c, d, at: Double($0) / Double(count)) }
    }

    private static func cubic(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, _ d: SIMD2<Double>, at t: Double) -> SIMD2<Double> {
        let u = 1 - t
        let first = a * (u * u * u), second = b * (3 * u * u * t), third = c * (3 * u * t * t), fourth = d * (t * t * t)
        return first + second + third + fourth
    }

    /// 一段的中线分成几份、圆头分成几份。
    static let leafSteps = 34, capSteps = 12

    /// 沿着一条曲线、粗细会变的一片，两头是圆的，一条完整的轮廓：左边一路过去、圆头、右边回来、圆头。
    static func leaf(_ curve: [SIMD2<Double>], _ width: (Double) -> Double, from: Double = 0, to: Double = 1, grow: Double = 0) -> [SIMD2<Double>] {
        struct Spot { var center, along: SIMD2<Double>; var radius, angle: Double }
        func spot(_ step: Int) -> Spot {
            let t = from + (to - from) * Double(step) / Double(leafSteps), u = 1 - t, tiny = 1e-3
            let first = curve[0] * (-3 * u * u), second = curve[1] * (3 * u * u - 6 * u * t)
            let third = curve[2] * (6 * u * t - 3 * t * t), fourth = curve[3] * (3 * t * t)
            let slope = first + second + third + fourth
            let long = (slope.x * slope.x + slope.y * slope.y).squareRoot(), length = long > 0 ? long : 1
            let next = min(1, t + tiny), before = max(0, t - tiny)
            // 越来越粗、越来越细的地方，边不是正对着中线的。
            let widening = (width(next) - width(before)) / 2 / ((next - before) * length)
            return Spot(center: cubic(curve[0], curve[1], curve[2], curve[3], at: t), along: slope / length,
                        radius: max(0.1, width(t) / 2 + grow), angle: acos(-max(-0.9, min(0.9, widening))))
        }
        func edge(_ spot: Spot, _ angle: Double) -> SIMD2<Double> {
            let side = SIMD2(-spot.along.y, spot.along.x)
            let ahead = spot.along * (spot.radius * cos(angle)), out = side * (spot.radius * sin(angle))
            return spot.center + ahead + out
        }
        let spots = (0...leafSteps).map(spot), first = spots[0], last = spots[leafSteps]
        var all = spots.map { edge($0, $0.angle) }
        for k in 1..<capSteps { all.append(edge(last, last.angle * (1 - 2 * Double(k) / Double(capSteps)))) }
        all += spots.reversed().map { edge($0, -$0.angle) }
        let back = 2 * Double.pi - 2 * first.angle
        for k in 1..<capSteps { all.append(edge(first, -first.angle - back * Double(k) / Double(capSteps))) }
        return all
    }
}

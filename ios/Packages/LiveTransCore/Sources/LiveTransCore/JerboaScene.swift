import Foundation

/// 跳鼠在邮箱登录页上做什么：橙点从字标跳下来落到它尾巴上，它看你打字、捂眼、偷看、等结果（小样的 app.js，2026-12-30）。
///
/// 坐标是屏幕上的点。它只知道光标在哪、两格空不空，不知道打了什么。
public struct JerboaScene: Sendable {
    /// 各样东西在屏幕哪里。
    public struct Layout: Equatable, Sendable {
        /// 脚下正中：第一格的上沿。
        public var x, y: Double
        /// 整只多大，小样里 0.9。
        public var scale: Double
        /// 字标「i」上的橙点。
        public var logo: LoginShow.Ball
        /// 报错那行字、「登录」键的正中。
        public var error, key: SIMD2<Double>

        public init(x: Double, y: Double, scale: Double, logo: LoginShow.Ball, error: SIMD2<Double>, key: SIMD2<Double>) {
            self.x = x
            self.y = y
            self.scale = scale
            self.logo = logo
            self.error = error
            self.key = key
        }

        /// 小样里的一点是这里的多少。
        var unit: Double { scale / 0.9 }

        /// 站得下多大，放在哪；放不下是 nil，这时不出来（2026-12-30 Jason：先让输入框和登录键完整）。
        /// 往右尾巴离屏幕边 15，往左搭下来的耳朵离标题 8，往上耳朵不出安全区。
        public static func fit(width: Double, titleEnd: Double, top: Double, box: Double) -> (x: Double, scale: Double)? {
            let across = (width - 15 - titleEnd - 8) / 214, up = (box - top) / 175, scale = min(0.9, across, up)
            return scale >= 0.5 ? (width - 15 - 108 * scale, scale) : nil
        }
    }

    public enum Field: Sendable { case name, code, password }

    public struct Bubble: Equatable, Sendable {
        public var text: String
        /// 弹出来多少，会稍微过头。
        public var open: Double
    }

    public struct Frame: Equatable, Sendable {
        /// nil 是藏在框后面，不画。
        public var pet: Jerboa.Frame?
        /// 脚下往下挪多少：从框后面冒出来时是正的。
        public var drop = 0.0
        /// 还没站稳：框的上沿以下不画。
        public var isBehind = false
        /// 正在飞的橙点。
        public var ball: LoginShow.Ball?
        public var bubble: Bubble?
        /// 脚下那一格被踩得往下沉多少。
        public var dent = 0.0
        /// 往右挪了多少：填验证码时站到第 5 格上。
        public var shift = 0.0

        public init() {}
    }

    private enum Dot: Sendable, Equatable { case logo, flying, tail, gone }
    private enum Stop: Sendable { case edge, tail, logo }
    private struct Flight: Sendable {
        var from: LoginShow.Ball, time, arc: Double, to: Stop, p = 0.0
    }
    private enum Cue: Sendable { case hop, hello, takeOff }

    public var layout: Layout {
        didSet { pet.scale = layout.scale }
    }
    public private(set) var pet: Jerboa
    public private(set) var frame = Frame()
    public let isCalm: Bool

    private var now = 0.0
    private var dot = Dot.logo
    private var ball: LoginShow.Ball
    private var flight: Flight?
    private var cues: [(at: Double, cue: Cue)] = []
    private var rise = Jerboa.Spring(0, 1.9, 0.62), dent = Jerboa.Spring(0, 6, 0.3), bubble = Jerboa.Spring(0, 5, 0.6)
    private var slide = Jerboa.Spring(0, 3, 1)
    /// 要站到哪；nil 是原来的地方。
    private var perch: Double?
    private var isOut = false
    private var words = "", bubbleEnd = 0.0, hello = 0
    private var actedAt = 0.0
    private var hasSaid = false, wasLooking = false, wasReady = false
    private var glanceSpot = SIMD2<Double>.zero, glanceEnd = 0.0
    /// 捂着眼时拿开耳朵看一眼报错，看到什么时候。
    private var checkEnd = 0.0
    private var isPresent = false
    private var hasTakenOff = false

    // 页面上的事。
    private var field = Field.name
    private var caret: SIMD2<Double>?
    private var isNameEmpty = true, isPasswordEmpty = true
    private var isShown = false, isBusy = false, isWrong = false, isWon = false

    /// 各语言轮着说（小样里的七句）。
    static let hellos = ["你好", "Hello", "Xin chào", "こんにちは", "Bonjour", "Hola", "안녕하세요"]

    public init(_ layout: Layout, isCalm: Bool = false, seed: Int = Int.random(in: 1..<2147483646)) {
        self.layout = layout
        self.isCalm = isCalm
        ball = layout.logo
        pet = Jerboa(isCalm: isCalm, seed: seed)
        pet.scale = layout.scale
        publish()
    }

    // MARK: 来、走

    /// 橙点从字标跳下来，在框沿上弹一下，落到尾巴尖。
    public mutating func enter() {
        cues.removeAll()
        isPresent = true
        isShown = false
        isBusy = false
        isWrong = false
        isWon = false
        hasSaid = false
        wasReady = false
        hasTakenOff = false
        field = .name
        perch = nil
        slide = Jerboa.Spring(0, 3, 1)
        actedAt = now
        if dot == .logo { ball = layout.logo }
        fly(.edge, 0.52, arc: 40)
        publish()
    }

    /// 点了返回：缩回框后面，橙点飞回字标。
    public mutating func leave() {
        cues.removeAll()
        isPresent = false
        bubble.goal = 0
        if dot == .tail { ball = tail }
        pet.hasBall = false
        rise.goal = 0
        fly(.logo, 0.5, arc: 60)
        publish()
    }

    /// 都收好了：橙点回到字标，跳鼠也看不见了。
    public var isGone: Bool { !isPresent && !isOut && dot != .flying }
    /// 橙点离开字标了，字标上的那一颗先不画。
    public var isBallAway: Bool { dot != .logo }

    /// 登录成功：轻轻蹦一下，然后橙点从尾巴尖飞出去，见 `takeFlight()`。橙点还没到尾巴上时接不了，回 false。
    public mutating func win() -> Bool {
        guard isPresent, dot == .tail, !isWon else { return false }
        isWon = true
        pet.jump(200)
        pet.kick(130)
        cue(.takeOff, after: isCalm ? 0 : 0.32)
        return true
    }

    /// 橙点离开尾巴的那一刻取一次，后面由开场那一层接着画。
    public mutating func takeFlight() -> LoginShow.Ball? {
        defer { hasTakenOff = false }
        return hasTakenOff ? ball : nil
    }

    /// 不等动画，直接没了。
    public mutating func vanish() {
        cues.removeAll()
        isPresent = false
        isOut = false
        dot = .gone
        flight = nil
        rise = Jerboa.Spring(0, 1.9, 0.62)
        publish()
    }

    // MARK: 页面上的事

    /// 换了一屏（注册页）：原地轻轻一跳，两只耳朵弹一下。`x`：站到哪，nil 是原来的地方。`isWrong`：带着报错过来的。
    public mutating func turn(to field: Field, standingAt x: Double? = nil, isNameEmpty: Bool, isWrong: Bool = false) {
        isBusy = false
        isShown = false
        self.isWrong = isWrong
        self.isNameEmpty = isNameEmpty
        isPasswordEmpty = true
        wasReady = false
        self.field = field
        perch = x
        glanceEnd = 0
        checkEnd = 0
        bubble.goal = 0
        actedAt = now
        pet.jump(250)
        pet.flick(0, 0.5)
        pet.flick(1, 0.5)
    }

    /// 只有邮箱一格的那一屏打了字。第一个字：看一眼「发送验证码」。
    public mutating func typedEmail(isEmpty: Bool) {
        let isFresh = now - actedAt > 1.4
        stir()
        isWrong = false
        bubble.goal = 0
        if isFresh { pet.flick(1, 0.5) }
        if isNameEmpty, !isEmpty { look(at: layout.key, 0.5) }
        isNameEmpty = isEmpty
    }

    /// 点了「是不是…？」，域名改好了。
    public mutating func corrected() {
        actedAt = now
        pet.flick(1, 0.6)
    }

    /// 填了一位、删了一位验证码。
    public mutating func typedCode() {
        stir()
        isWrong = false
        bubble.goal = 0
    }

    /// 邮箱没写全：看一眼那行字，不掉耳朵。
    public mutating func check() {
        actedAt = now
        look(at: layout.error, 1.2)
    }

    /// 点进一格。
    public mutating func focus(_ field: Field) {
        actedAt = now
        self.field = field
        isWrong = false
        glanceEnd = 0
        bubble.goal = 0
    }

    /// 光标在哪。
    public mutating func moveCaret(x: Double, y: Double) { caret = SIMD2(x, y) }

    /// 打了字、删了字。
    public mutating func typed(isNameEmpty: Bool, isPasswordEmpty: Bool) {
        let isFresh = now - actedAt > 1.4
        stir()
        isWrong = false
        bubble.goal = 0
        self.isNameEmpty = isNameEmpty
        self.isPasswordEmpty = isPasswordEmpty
        if isFresh, field == .name { pet.flick(1, 0.5) }
        let isReady = !isNameEmpty && !isPasswordEmpty
        // 两格刚好都填上：看一眼「登录」。
        if isReady, !wasReady, field == .name { look(at: layout.key, 0.7) }
        wasReady = isReady
    }

    /// 按了看密码的小眼睛键。
    public mutating func show(_ isShown: Bool) {
        guard isShown != self.isShown else { return }
        actedAt = now
        self.isShown = isShown
        field = .password
        isWrong = false
        if isShown { pet.squeeze(-3) } else { say("我没看", 1.5) }
    }

    /// 切走 App 时自动盖回去，不说话。
    public mutating func cover() { isShown = false }

    public mutating func wait() {
        isBusy = true
        bubble.goal = 0
    }

    /// 换账户的提示上点了「取消」：回到捂着眼。
    public mutating func resume() {
        isBusy = false
        field = .password
        actedAt = now
    }

    /// 没登录成。账户或密码不对才掉耳朵；没网、服务忙这些只看一眼报错（2026-12-30 Jason 定）。
    public mutating func fail(isWrong: Bool, looking time: Double = 1.4) {
        isBusy = false
        actedAt = now
        if isWrong {
            self.isWrong = true
            isShown = false
            pet.squeeze(9)
        } else {
            look(at: layout.error, time)
            checkEnd = now + time
        }
    }

    /// 点它一下。
    public mutating func poke() {
        guard isPresent, dot == .tail, !isBusy, !isWon else { return }
        stir()
        if isWrong || field == .password {
            pet.squeeze(6)
            pet.sway(30)
            return
        }
        pet.jump(290)
        pet.flick(0)
        pet.flick(1)
        greet()
    }

    /// 点了页面空白处：看那里一眼。
    public mutating func glance(x: Double, y: Double) {
        stir()
        look(at: SIMD2(x, y), 0.4)
    }

    private mutating func look(at spot: SIMD2<Double>, _ time: Double) {
        glanceSpot = spot
        glanceEnd = now + time
    }

    /// 有人碰了：睡着的醒过来。
    private mutating func stir() {
        if pet.mood == .sleep {
            pet.jump(190)
            bubble.goal = 0
            bubbleEnd = 0
        }
        actedAt = now
        hasSaid = false
    }

    private mutating func say(_ text: String, _ time: Double = 1.7) {
        words = text
        bubble.goal = 1
        bubbleEnd = now + time
    }

    private mutating func greet() {
        say(Self.hellos[hello % Self.hellos.count])
        hello += 1
    }

    // MARK: 橙点

    /// 脚下正中现在在哪。
    private var x: Double { layout.x + slide.x }

    private var tail: LoginShow.Ball {
        let tip = pet.tip
        return LoginShow.Ball(x: x + tip.x, y: layout.y + tip.y, radiusX: tip.radius, radiusY: tip.radius)
    }

    private func place(_ stop: Stop) -> LoginShow.Ball {
        switch stop {
        case .edge:
            let unit = layout.unit
            return LoginShow.Ball(x: x - 46 * unit, y: layout.y - 6 * unit, radiusX: 5.4 * unit, radiusY: 5.4 * unit)
        case .tail: return tail
        case .logo: return layout.logo
        }
    }

    private mutating func fly(_ stop: Stop, _ time: Double, arc: Double) {
        dot = .flying
        flight = Flight(from: ball, time: isCalm ? 0.01 : time, arc: arc, to: stop)
    }

    private mutating func stepFlight(_ dt: Double) {
        guard var trip = flight else { return }
        trip.p = min(1, trip.p + dt / trip.time)
        let p = trip.p, to = place(trip.to), from = trip.from, size = p * p * (3 - 2 * p)
        let radius = from.radiusX + (to.radiusX - from.radiusX) * size
        ball = LoginShow.Ball(x: from.x + (to.x - from.x) * p, y: from.y + (to.y - from.y) * p - trip.arc * 4 * p * (1 - p),
                              radiusX: radius, radiusY: radius)
        flight = trip
        if p >= 1 { land(trip.to) }
    }

    private mutating func land(_ stop: Stop) {
        flight = nil
        switch stop {
        case .edge:
            dent.speed += 24
            isOut = true
            rise.goal = 1
            cue(.hop, after: isCalm ? 0 : 0.26)
            fly(.tail, 0.62, arc: 70)
        case .tail:
            dot = .tail
            pet.hasBall = true
            pet.kick(-190)
            pet.wink()
            pet.flick(0)
            pet.flick(1)
            actedAt = now
            cue(.hello, after: 0.45)
        case .logo:
            dot = .logo
            ball = layout.logo
        }
    }

    private mutating func cue(_ cue: Cue, after time: Double) { cues.append((now + time, cue)) }

    private mutating func act(_ cue: Cue) {
        switch cue {
        case .hop: pet.jump(130)
        case .hello: if isNameEmpty, isPresent { greet() }
        case .takeOff:
            ball = tail
            pet.hasBall = false
            dot = .gone
            isPresent = false
            hasTakenOff = true
            bubble.goal = 0
            rise.goal = 0
        }
    }

    // MARK: 往前走

    /// 多久没人碰了。
    public var idle: Double { now - actedAt }
    /// 正在动，画面要走满；不然走慢一点就够。
    public var isLively: Bool { dot == .flying || isBusy || isWon || idle < 3 || abs(rise.goal - rise.x) > 0.001 }
    /// 好一会儿没人碰，停在这一刻，不再一帧一帧算；碰一下再走。小样没有写停多久，这是 App 会话定的。
    public var isStill: Bool { isPresent && dot == .tail && !isBusy && !isWon && idle > 45 }

    private var currentMood: Jerboa.Mood {
        if isWon { return .happy }
        if isBusy { return .wait }
        if isWrong { return .wrong }
        if checkEnd > now { return .type }
        if field == .password { return isShown ? .peek : .cover }
        return idle > 13 && isPresent ? .sleep : .type
    }

    public mutating func step(_ dt: Double) {
        now += dt
        let due = cues.filter { $0.at <= now }
        cues.removeAll { $0.at <= now }
        for each in due { act(each.cue) }
        rise.step(dt, isCalm: isCalm)
        dent.step(dt, isCalm: isCalm)
        bubble.step(dt, isCalm: isCalm)
        slide.goal = (perch ?? layout.x) - layout.x
        slide.step(dt, isCalm: isCalm)

        let mood = currentMood, idle = now - actedAt
        pet.isQuiet = idle < 1.5
        pet.drowsy = mood == .type && idle > 9.5 && isPresent ? min(1, (idle - 9.5) / 2) : 0
        // 停下来一会儿，抬头看人一眼，再看回去。
        let looksUp = mood == .type && dot == .tail && ((idle > 1.6 && idle < 3) || (idle > 5.4 && idle < 6.9))
        if looksUp, !wasLooking { pet.flick(1, 0.9) }
        wasLooking = looksUp
        let spot = target(mood, looksUp: looksUp)
        if mood == .sleep, now > bubbleEnd + 1 { say("z z z", 2.2) }
        if mood == .type, dot == .tail, idle > 7, !hasSaid, isNameEmpty, isPresent {
            hasSaid = true
            greet()
        }
        pet.step(dt, mood, look: spot.map { SIMD2($0.x - x, $0.y - layout.y) })
        dent.speed += pet.takeLanding() * 0.1
        if isOut, rise.goal == 0, rise.x < 0.02, dot != .tail { isOut = false }
        stepFlight(dt)
        if bubbleEnd < now { bubble.goal = 0 }
        publish()
    }

    private func target(_ mood: Jerboa.Mood, looksUp: Bool) -> SIMD2<Double>? {
        if mood == .sleep { return nil }
        if dot == .flying { return SIMD2(ball.x, ball.y) }
        if glanceEnd > now { return glanceSpot }
        if mood == .wait {
            let end = tail
            return SIMD2(end.x, end.y)
        }
        let isEmpty = field == .password ? isPasswordEmpty : isNameEmpty
        return !looksUp && (!isEmpty || now > bubbleEnd) ? caret : nil
    }

    private mutating func publish() {
        var next = Frame()
        if isOut {
            next.pet = pet.frame
            next.isBehind = !(rise.x > 0.97 && rise.goal == 1)
            next.drop = (1 - min(rise.x, 1.02)) * 172 * layout.unit + (next.isBehind ? 0 : dent.x)
        }
        if dot == .flying { next.ball = ball }
        if bubble.x > 0.01 || bubble.goal > 0 { next.bubble = Bubble(text: words, open: bubble.x) }
        next.dent = abs(dent.x) < 0.01 ? 0 : dent.x
        next.shift = slide.x
        frame = next
    }
}

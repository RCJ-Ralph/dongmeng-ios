import Foundation

/// 从点开 App 到登录页、到主页的整套动作（画板「打开 App 的三种情况」「登录页 · 小交互」，2026-12-27 Ralph 定）。
///
/// 全部用 393 宽的画板坐标算；高度按手机来。每一步只往前走 `dt` 秒，算出这一刻要画的东西；数值和画板逐帧一样。
public struct LoginShow: Sendable {
    public enum Scene: Equatable, Sendable {
        /// 没登录：开场，然后停在登录页。
        case welcome
        /// 登录着：开场，橙点直接落到主页的话筒上。
        case home
        /// 不放开场，直接是登录页（退出登录以后）。
        case page
    }

    /// 屏幕有多高、各样东西放在哪。
    public struct Layout: Equatable, Sendable {
        public static let width = 393.0
        static let center = 196.5
        public let height: Double
        /// 系统启动图不跟着屏幕放大：它的一个点在这套坐标里有多大。
        let launch: Double

        public init(width: Double = 393, height: Double = 852) {
            let unit = width > 0 ? width / Self.width : 1
            self.height = height / unit
            launch = 1 / unit
        }

        private var extra: Double { height - 852 }
        var middle: Double { height / 2 }
        /// 字标停在顶上时的中线。
        var word: Double { 92 + min(0, extra) * 0.18 }
        public var mark: Double { 302 + extra * 0.44 }
        /// 那句话第一行的顶。
        public var text: Double { 450 + extra * 0.46 }
        /// 主页的话筒。
        public var micX: Double { 343.5 }
        public var micY: Double { height - 53.1 }
    }

    /// 橙点。`angle` 是度数。
    public struct Ball: Equatable, Sendable {
        public var x, y, radiusX, radiusY: Double
        public var angle = 0.0
    }

    /// 字标从橙点往两边露出来：两头各有一段渐变，数是横坐标。
    public struct Reveal: Equatable, Sendable {
        public var from, solidFrom, solidTo, to: Double
        public var opacity: Double
    }

    /// 字标：以屏幕正中为原点画好，再缩小、挪上去。
    public struct Word: Equatable, Sendable {
        public var y, scale, opacity: Double
        /// nil 就是还没露出来。
        public var reveal: Reveal?
        /// 「i」被橙点撞得往下沉多少。
        public var stemDrop = 0.0
        public var balls: [Ball] = []

        /// 字标绕着这条竖线缩小。
        public static let center = 196.5
        /// 字形坐标缩多少，左上角排在哪。
        public static let scale = 0.046
        public static let left = center - 4616 * scale / 2
        public static func top(middle: Double) -> Double { middle - 0.365 * 46 }
    }

    /// 落到话筒时荡开的一圈。
    public struct Ring: Equatable, Sendable {
        public var radius, width, opacity: Double
    }

    /// 正在打的那句话。
    public struct Line: Equatable, Sendable {
        /// `phrases` 里的第几句。
        public var phrase = 0
        public var letters = 0
        public var caret = 0.0
        /// 最后一个字亮到多少，刚打出来时是淡的。
        public var newest = 1.0
        /// 两行各往旁边挪多少，新字出来时整行滑着重新居中。
        public var shifts: [Double] = [0, 0]
        public var opacity = 1.0

        /// 一个字都还没打。
        public static let empty = Line()
    }

    /// 主页跟着出来：底栏还差多少到位、话筒图标、问候语露出多少、顶上的键。
    public struct Home: Equatable, Sendable {
        public var rise, icon, iconScale, greeting, keys: Double

        public static let settled = Home(rise: 0, icon: 1, iconScale: 1, greeting: 1, keys: 1)
    }

    /// 按钮、条款：亮到多少，往下错开多少。
    public struct Button: Equatable, Sendable {
        public var opacity, drop: Double
    }

    public struct Frame: Equatable, Sendable {
        public var word: Word?
        /// 画在最上面，不跟着字标缩小。
        public var hop: Ball?
        public var ring: Ring?
        public var pieces: [MarkPiece] = []
        public var line = Line()
        /// 从上到下：Apple、邮箱、条款。
        public var buttons = [Button](repeating: Button(opacity: 0, drop: 0), count: 3)
        /// nil 是主页还不该出现。
        public var home: Home?

        /// 什么都还没出来。
        public static let empty = Frame()
    }

    /// 手机震一下。
    public struct Touch: Equatable, Sendable {
        public enum Kind: String, Sendable {
            case hit = "撞成一点", letter = "打字", typed = "打完"
            case dot = "摸到一个孔", mark = "点标志", phrase = "换语言"
            case press = "按下登录", success = "登录成功", land = "落到话筒"
        }
        public let kind: Kind
        /// 0 到 1，越大越重。登录成功、落到话筒的乘在 `HandFeel` 的力度上。
        public let strength: Double
        let time: Double
    }

    private struct Ripple: Sendable { let x, y, time: Double }

    private struct SignIn: Sendable {
        let start: Double
        /// 按下以后多久算登录成功。
        var done: Double?
        var hasSucceeded = false
        /// 邮箱登录：成功了才来到这一层，不转圈，37 个点直接弹成橙色的六边形。
        var isDirect = false
        /// 橙点从跳鼠的尾巴尖飞过来：从哪里起飞。飞到了才算 `start`，后面的时刻都不变。
        var origin: Ball?
        var collapse: Double?
        var failed: Double?
    }

    // MARK: 时刻

    /// 一种样子停多久。
    static let period = 3.2
    /// 开场放完、开始打字。
    static let start = 2.0
    /// 换了样子以后多久开始打下一句。
    private static let typeDelay = 0.2
    private static let beatLength = 0.4
    /// 标志放大多少。
    private static let zoom = 1.7
    /// 从收拢算起，橙点起跳、落地。
    private static let jump = 0.8, landing = 1.2
    /// 登录成功后，变橙的六边形停多久再收拢。
    private static let celebrate = 0.8
    /// 邮箱登录的没有「对齐、变橙」那一下，停得短一点。
    private static let directCelebrate = 0.5
    /// 橙点从跳鼠的尾巴尖飞到正中要多久（小样，2026-12-30）。
    static let approach = 0.42

    // MARK: 字标

    private static let wordScale = Word.scale
    private static let wordWidth = 4616.0
    private static let wordLeft = Word.left
    private static let dotX = wordLeft + 682.475 * wordScale
    private static let dotRadius = 92.22 * wordScale
    private var wordTop: Double { Word.top(middle: layout.middle) }
    private var dotY: Double { wordTop + 38.6 * Self.wordScale }

    // MARK: 状态

    public let scene: Scene
    public let phrases: [LoginPhrase]
    public let isCalm: Bool
    public private(set) var layout: Layout
    public private(set) var frame = Frame()
    /// 每一句每个字有多宽（画板坐标），打字时整行往旁边让用。
    public var widths: [[Double]] = []

    /// 一直往前走的钟；`time` 是演到哪，登录、摸着标志时停下。
    private(set) var clock = 0.0
    public private(set) var time: Double
    private var fastUntil = 0.0
    /// 橙点什么时候留在正中，不跟着字标上去。
    private var parting = 1.2
    private var offset = 0
    private var nextOffset: (beat: Int, offset: Int)?
    private(set) var push = 0.0
    private(set) var level = 0.0
    private var wasOrange = false
    private var lastDot = -1.0
    private var finger = (isOn: false, x: 0.0, y: 0.0, strength: 0.0)
    private var pulled: Double?
    private var pull = 0.0
    private var tiltGoal = SIMD2<Double>.zero
    private var tilt = SIMD2<Double>.zero
    private var heat = [Double](repeating: 0, count: 37)
    private var ripples: [Ripple] = []
    private var signIn: SignIn?
    /// 登录成功以后点了一下：快进到落下。
    private var isRushing = false
    private(set) var busy = 0.0
    private(set) var presence = 1.0
    private var touches: [Touch] = []

    public init(_ scene: Scene, phrases: [LoginPhrase], layout: Layout = Layout(), isCalm: Bool = false) {
        self.scene = scene
        self.phrases = phrases
        self.layout = layout
        self.isCalm = isCalm
        time = isCalm ? 3 : scene == .page ? 1.98 : 0
        findParting()
        draw()
    }

    public mutating func resize(_ layout: Layout) {
        guard layout != self.layout else { return }
        self.layout = layout
        findParting()
        draw()
    }

    /// 开场放完了，页面上的东西可以点了。
    public var isOpen: Bool { scene != .home && time >= 1.9 }
    /// 登录页自己慢慢动着，没人碰、也没在登录。
    public var isResting: Bool {
        scene != .home && time >= 2.6 && signIn == nil && !finger.isOn && finger.strength < 0.01 && pulled == nil && abs(pull) < 0.1
    }
    public var isSigningIn: Bool { signIn != nil && signIn?.failed == nil }
    /// 登录成功了，正往主页去。
    public var isLeaving: Bool { signIn?.hasSucceeded == true }
    /// 是邮箱登录成功后接上来的。
    public var isArriving: Bool { signIn?.isDirect == true }
    /// 登录成功后，标志已经收成一点。
    public var hasGathered: Bool { signIn != nil && frame.hop != nil && sinceCollapse >= 0 }
    /// 橙点从跳鼠的尾巴尖飞过来，还没弹开。
    public var isApproaching: Bool { signIn.map { $0.origin != nil && clock < $0.start } ?? false }
    /// 主页已经完全接上，这一层可以拿掉。
    public var isOver: Bool {
        if isCalm { return scene == .home || signIn?.hasSucceeded == true }
        return sinceCollapse > 2.6
    }
    public var phrase: LoginPhrase { phrases[frame.line.phrase] }
    /// 手指拖着那句话时，它跟过去多少。
    public var textPull: Double { pull }

    /// 取走这一步要震的。
    public mutating func takeTouches() -> [Touch] {
        defer { touches.removeAll() }
        return touches
    }

    // MARK: 手指

    /// 开场中点一下：跳过去。登录成功以后点一下：快进到落下。
    public mutating func skip() {
        guard !isCalm else { return }
        if signIn != nil {
            if isLeaving { isRushing = true }
            return
        }
        if scene == .home { fastUntil = 2 } else if time < 1.9 { time = 1.98 }
    }

    /// 手指在标志上滑过。
    public mutating func rub(x: Double, y: Double) {
        guard isOpen, !isCalm else { return }
        finger.isOn = true
        finger.x = x
        finger.y = y
    }

    public mutating func lift() { finger.isOn = false }

    /// 点一下标志：波纹荡开，换下一句。
    public mutating func tap(x: Double, y: Double) {
        guard isOpen, signIn == nil else { return }
        ripples.append(Ripple(x: x, y: y, time: clock))
        touch(.mark, 0.7)
        turn(1)
    }

    /// 拖着那句话。
    public mutating func drag(_ distance: Double) {
        guard isOpen, signIn == nil else { return }
        pulled = distance * 0.4
    }

    /// 松手：滑够远就换一句，往左是下一句。
    public mutating func swipe(_ distance: Double) {
        pulled = nil
        guard isOpen, signIn == nil, abs(distance) > 40 else { return }
        touch(.phrase, 0.45)
        turn(distance < 0 ? 1 : -1)
    }

    public mutating func turn(_ direction: Int) {
        guard isOpen, signIn == nil else { return }
        if isCalm {
            offset += direction
            draw()
            return
        }
        let q = max(0, time - Self.start), n = Int(q / Self.period)
        if direction < 0 { nextOffset = (n + 1, offset - 2) }
        fastUntil = max(time, Self.start + Double(n + 1) * Self.period - 0.54)
    }

    /// 手机歪了多少，-1 到 1。
    public mutating func lean(x: Double, y: Double) { tiltGoal = isCalm ? .zero : SIMD2(x, y) }

    // MARK: 登录

    /// 按下登录：标志变成转圈，等结果。
    public mutating func beginSignIn() {
        guard scene != .home, signIn == nil || signIn?.failed != nil else { return }
        time = max(time, 1.9)
        finger.isOn = false
        pulled = nil
        signIn = SignIn(start: clock)
        touch(.press, 0.5)
    }

    /// 登录成功。转圈至少转 `least` 秒，不会一闪而过。
    public mutating func succeed(least: Double = 0.8) {
        if signIn == nil || signIn?.failed != nil { beginSignIn() }
        guard let now = signIn, now.done == nil else { return }
        signIn?.done = max(least, clock - now.start)
    }

    /// 用邮箱登录成功了：不转圈，橙点直接弹出来，收拢以后和用 Apple 登录是同一段（画板 EmailNew，2026-12-29）。
    /// `origin` 是跳鼠的尾巴尖（画板坐标）：橙点先从那里飞到正中，再弹开（2026-12-30 小样）。
    public mutating func arrive(from origin: Ball? = nil) {
        guard scene != .home, signIn == nil else { return }
        time = max(time, 1.98)
        signIn = SignIn(start: clock + (origin == nil ? 0 : Self.approach), done: 0, isDirect: true, origin: origin)
        draw()
    }

    /// 登录成功以后 App 被切到后台：回来直接停在主页，不接着放，也不补震动。
    public mutating func settle() {
        guard signIn?.done != nil else { return }
        signIn?.hasSucceeded = true
        signIn?.collapse = clock - 3
        presence = 0
        touches.removeAll()
        draw()
    }

    /// 没登录成：退回原来的样子。
    public mutating func fail() {
        guard let started = signIn, started.done == nil, started.failed == nil else { return }
        signIn?.failed = clock
    }

    // MARK: 往前走

    public mutating func step(_ dt: Double) {
        if isCalm {
            stepCalm(dt)
            return
        }
        let gone = rushed(dt), hadRing = frame.ring != nil
        clock += gone
        let q = max(0, time - Self.start), z = q.truncatingRemainder(dividingBy: Self.period)
        stepSignIn()
        let isHeld = signIn != nil || (finger.isOn && z > 1.2 && z < Self.period - 0.6)
        var ahead = dt
        if isHeld {
            ahead = 0
        } else if time < fastUntil {
            ahead = min(dt * 7, fastUntil - time) + (fastUntil - time < dt * 7 ? dt : 0)
        }
        if signIn == nil { openingTouches(from: time, to: time + ahead) }
        time += ahead
        finger.strength += ((finger.isOn ? 1 : 0) - finger.strength) * (1 - exp(-dt / 0.06))
        let cooling = exp(-dt / 0.28)
        for k in heat.indices { heat[k] *= cooling }
        ripples.removeAll { clock - $0.time >= 1.2 }
        tilt += (tiltGoal - tilt) * (1 - exp(-dt / 0.13))
        if let pulled { pull = pulled } else { pull *= exp(-dt / 0.09) }
        draw()
        // 登录成功以后橙点碰到话筒：就在画面上开始荡开那一圈的那一帧。快进也会走过这一帧；
        // `settle()` 把时间直接拨到后面，圈不出来，也就不补。登录着打开的在 `openingTouches`。
        if signIn != nil, !hadRing, frame.ring != nil { touch(.land, 1) }
    }

    /// 快进是走快一点，不是跳过去；到落下那一刻恢复平常的速度。
    private func rushed(_ dt: Double) -> Double {
        guard isRushing else { return dt }
        let g = sinceCollapse
        return g < 0 ? dt * 7 : max(dt, min(dt * 7, Self.landing - g))
    }

    private mutating func stepCalm(_ dt: Double) {
        if signIn != nil {
            clock += dt
            stepSignIn()
        }
        pull = 0
        draw()
    }

    private mutating func stepSignIn() {
        guard let now = signIn else { return }
        let u = clock - now.start
        busy = now.isDirect ? 1 : MarkShapes.smooth(u / 0.35)
        if let failed = now.failed {
            busy *= 1 - MarkShapes.smooth((clock - failed) / 0.35)
            if clock - failed > 0.35 {
                signIn = nil
                busy = 0
            }
            return
        }
        guard let done = now.done else { return }
        // 从尾巴尖飞过来的，离开尾巴那一帧就是成功的那一下。
        if !now.hasSucceeded, u > done || now.origin != nil {
            signIn?.hasSucceeded = true
            if !now.isDirect { ripples.append(Ripple(x: Layout.center, y: layout.mark, time: clock)) }
            // 橙点放出来的那一帧，只一下（2026-12-30 Jason 定，原来是系统的「成功」两下）。
            touch(.success, 1)
        }
        if isCalm { return }
        if now.collapse == nil, u - (now.isDirect ? Self.directCelebrate : Self.celebrate) > done { signIn?.collapse = clock }
        let g = sinceCollapse
        presence = now.isDirect ? 0 : g < 0 ? 1 : 1 - MarkShapes.unit(g / 0.22)
    }

    /// 开场的震动只有一下：没登录是撞成一点，登录着是落到话筒（2026-12-28 Ralph 定）。
    private mutating func openingTouches(from: Double, to: Double) {
        func crosses(_ moment: Double) -> Bool { from < moment && to >= moment }
        if scene == .home {
            if crosses(2) { touch(.land, HandFeel.softLanding) }
        } else if crosses(0.4) {
            touch(.hit, 0.8)
        }
    }

    private mutating func touch(_ kind: Touch.Kind, _ strength: Double) {
        touches.append(Touch(kind: kind, strength: strength, time: clock))
    }

    /// 从收成一点算起过了多久；还没开始是 -1。
    private var sinceCollapse: Double {
        if scene == .home { return time > 1.5 ? time - 0.8 : -1 }
        guard let collapse = signIn?.collapse else { return -1 }
        return clock - collapse
    }

    // MARK: 画

    /// 起步快、收得慢。
    private static func ease(_ value: Double) -> Double { 1 - pow(1 - MarkShapes.unit(value), 3.4) }

    /// 字标升上去：起步快，收得慢。
    private static func lift(_ value: Double) -> Double {
        let u = MarkShapes.unit(value)
        return u < 0.3 ? 2.6 * u * u : 1 - (1 - 0.234) * pow((1 - u) / 0.7, 2.9)
    }

    private func wordPlace(_ t: Double) -> (scale: Double, y: Double, dotX: Double, dotY: Double) {
        let v = Self.lift((t - 1.2) / 0.64), scale = 1 - 0.39 * v, y = layout.middle + (layout.word - layout.middle) * v
        return (scale, y, Layout.center + (Self.dotX - Layout.center) * scale, y + (dotY - layout.middle) * scale)
    }

    private mutating func findParting() {
        parting = 1.2
        while parting < 1.84 {
            let v = Self.lift((parting - 1.2) / 0.64), scale = 1 - 0.39 * v
            if layout.middle - (layout.middle - layout.word) * v + (dotY - layout.middle) * scale <= layout.mark + 6 { break }
            parting += 0.004
        }
    }

    private mutating func draw() {
        var next = Frame()
        if scene == .home {
            if time < 1.6 { next.word = opening(time) }
        } else {
            drawPage(&next)
            drawApproach(&next)
        }
        let g = sinceCollapse
        if g > 0 { drawHop(g, &next) }
        if g > 0.5 { next.home = home(g) }
        frame = next
    }

    /// 系统启动图收成一个点，字标从点上往两边露出来；登录着的再收回去、起跳。
    private func opening(_ t: Double) -> Word {
        func u(_ a: Double, _ b: Double) -> Double { MarkShapes.unit((t - a) / (b - a)) }
        let middle = layout.middle, dx = Self.dotX, dy = dotY, r = Self.dotRadius
        let after = t - 0.4, hit = after > 0 ? exp(-after * 11) * sin(after * 24) : 0
        var word = Word(y: middle, scale: 1, opacity: 1)
        let open = (1 - pow(1 - u(0.4, 0.86), 3.4)) * (1 - pow(u(1.34, 1.6), 2.4))
        if open > 0.001 {
            let reach = open * (Self.wordWidth * Self.wordScale + 46), soft = 40.0, lo = dx - reach, hi = dx + reach
            word.reveal = Reveal(from: lo, solidFrom: min(dx, lo + soft), solidTo: max(dx, hi - soft), to: hi, opacity: min(1, reach / soft))
            word.stemDrop = 1.8 * max(0, hit)
        }
        if t < 0.4 {
            let spacing = 34 * layout.launch * (1 + 0.06 * MarkShapes.smooth(u(0, 0.15))), first = 10.2 * layout.launch
            let gather = pow(u(0.1, 0.4), 2.6)
            word.balls = Self.launchDots.map { dot in
                let e = pow(u(0.17 - dot.n * 0.035, 0.4), 2.6), angle = e * (0.7 + 0.3 * dot.n), far = (1 - e) * spacing
                let x = Layout.center + (dx - Layout.center) * gather + (dot.x * cos(angle) - dot.y * sin(angle)) * far
                let y = middle + (dy - middle) * gather + (dot.x * sin(angle) + dot.y * cos(angle)) * far
                let radius = first + (r - first) * e
                return Ball(x: x, y: y, radiusX: radius, radiusY: radius)
            }
        } else if t < 1.6 {
            let sink = MarkShapes.smooth(u(1.48, 1.6)), radius = r * (1 + 0.42 * hit)
            word.balls = [Ball(x: dx, y: dy + 1.4 * max(0, hit) + 2.4 * sink, radiusX: radius * (1 + 0.16 * sink), radiusY: radius * (1 - 0.2 * sink))]
        }
        return word
    }

    /// 启动图的 37 个点，单位是点距。
    static let launchDots: [(x: Double, y: Double, n: Double)] = {
        var dots: [(x: Double, y: Double, n: Double)] = []
        for k in -3...3 {
            for q in -3...3 where abs(q + k) <= 3 {
                dots.append((Double(q) + Double(k) / 2, Double(k) * 3.0.squareRoot() / 2, Double(max(abs(q), abs(k), abs(q + k)))))
            }
        }
        return dots
    }()

    private mutating func drawPage(_ next: inout Frame) {
        let t = time, place = wordPlace(t)
        var word = opening(min(t, 1.2))
        word.y = place.y
        word.scale = place.scale
        word.opacity = signIn?.isDirect == true ? 0 : presence
        if t > parting {
            // 标志继续往上，点留在正中，散开成六边形；「i」上再长出一个新的点。
            let grown = MarkShapes.spring(t - parting - 0.34, 0.34, 0.55) * Self.dotRadius
            word.balls = grown > 0 ? [Ball(x: Self.dotX, y: dotY, radiusX: grown, radiusY: grown)] : []
            next.pieces = mark(t)
        }
        next.word = word

        let q = max(0, t - Self.start), n = Int(q / Self.period), z = q - Double(n) * Self.period
        if isCalm {
            write(&next.line, phrase: position(offset), age: 9, rest: 9)
        } else {
            let index = phrase(at: n), age = n == 0 ? t - Self.start : z - Self.typeDelay
            write(&next.line, phrase: index, age: age, rest: Self.period - z)
        }
        if let now = signIn {
            next.line.opacity = 1 - MarkShapes.unit((clock - now.start) / 0.25)
            if now.isDirect { next.line.opacity = 0 }
            if let failed = now.failed { next.line.opacity = max(next.line.opacity, MarkShapes.unit((clock - failed) / 0.35)) }
        }
        // 空出来的 1 是还没开通的 Google。
        let sink = signIn?.collapse != nil ? 14 * (1 - presence) : 0
        for (row, slot) in [0.0, 2, 3].enumerated() {
            let u = Self.ease((t - 1.6 - slot * 0.05) / 0.4)
            next.buttons[row] = Button(opacity: signIn?.isDirect == true ? 0 : u * presence * (1 - 0.65 * busy), drop: 18 * (1 - u) + sink)
        }
    }

    private func position(_ n: Int) -> Int { ((n % phrases.count) + phrases.count) % phrases.count }

    private mutating func phrase(at n: Int) -> Int {
        if let nextOffset, n >= nextOffset.beat {
            offset = nextOffset.offset
            self.nextOffset = nil
        }
        return position(n + offset)
    }

    // MARK: 正中的标志

    private mutating func mark(_ t: Double) -> [MarkPiece] {
        typealias M = MarkShapes
        let period = Self.period, zoom = Self.zoom, markX = Layout.center, markY = layout.mark
        let left = wordPlace(parting), e = Self.ease((t - parting) / 0.34)
        let centerX = left.dotX + (markX - left.dotX) * e
        let centerY = left.dotY + (markY - left.dotY) * e - 9 * sin(.pi * min(1, (t - parting) / 0.34))
        let q = isCalm ? 0 : max(0, t - Self.start), n = Int(q / period), z = q - Double(n) * period
        let kindIndex = n % 5, isFirst = n == 0, bloom = t - parting - 0.16
        let kind = M.Kind(rawValue: kindIndex) ?? .wait, last = M.Kind(rawValue: (kindIndex + 4) % 5) ?? .bars

        // 打出来的每个字推标志一下：先起后落，几个字连着就叠上去。
        let index = isCalm ? position(offset) : phrase(at: n), rhythm = phrases[index].rhythm
        let typed = isCalm ? -1 : isFirst ? t - Self.start : z - Self.typeDelay
        var sum = 0.0
        if typed > 0 { for moment in rhythm.moments { sum += M.pulse(typed - moment * rhythm.duration, 0.07) } }
        push = 1 - exp(-0.55 * sum)
        let idle = 0.3 + 0.3 * abs(sin(clock * 5.2) * sin(clock * 2.1 + 1))
        level = isCalm ? 0.3 : idle + (1 - idle) * push

        // 句子打完、踩在拍子上变橙。
        let orangeAt = ((isFirst ? rhythm.duration : Self.typeDelay + rhythm.duration) / Self.beatLength).rounded(.up) * Self.beatLength
        // 每句打完都震一下（2026-12-29 Ralph：「每句都震」）；换句时快进带过去的不算。
        if !isCalm, z > orangeAt, !wasOrange, isFirst || time >= fastUntil { touch(.typed, 0.6) }
        wasOrange = z > orangeAt

        var pieces: [MarkPiece] = []
        pieces.reserveCapacity(37)
        for (k, dot) in M.dots.enumerated() {
            let seed = dot.ring > 0 ? 0 : Self.dotRadius * 1.22 / zoom
            let from = isFirst ? M.piece(0, 0, seed, seed, M.orange, 1)
                : M.look(last, index: k, age: period + z, clock: clock, level: level, push: push, period: period)
            let to = M.look(kind, index: k, age: z, clock: clock, level: level, push: push, period: period)
            let moves = blend(kind: kind, isFirst: isFirst, dot: dot, from: from, to: to, age: z, bloom: bloom)
            var v = from
            let share = SIMD8(moves.across, moves.down, moves.across, moves.down, moves.color, moves.color, moves.color, moves.color)
            v += (to - from) * share

            // 变橙从中间往外，开始删字时从外往里退回灰；开场那一轮从头就是橙的。
            let far = kind.isBars ? abs(v[1]) / 22 : dot.n
            let wave = z - orangeAt - far * 0.06
            let bump = isCalm ? 0 : M.pulse(wave, 0.09)
            let warmed = isFirst ? 1 : M.smooth(wave / 0.2 + 0.25)
            let cooled = M.smooth((z - period + 0.52 - (3 - far) * 0.05) / 0.2)
            let orange = isCalm ? 1 : warmed * (1 - cooled)
            let isSpin = kind == .spin
            let flash = isSpin ? max(0, 1 - abs(z - M.spinTime - 0.12) / 0.26) : 0
            let warm = M.orange + (SIMD3(repeating: 255) - M.orange) * (0.55 * flash)
            for j in 0..<3 { v[4 + j] += (warm[j] - v[4 + j]) * orange }
            let aligned = isSpin ? M.smooth((z - M.spinTime + 0.24) / 0.24) : 1
            v[7] += (1 - v[7]) * orange * aligned

            // 换样子之前先吸一口气，换的那一下再弹开；里圈先动，外圈跟上。
            let breath = breathing(age: z, far: far, isFirst: isFirst)
            let size = zoom * breath, thick = kind.isBars ? 0.4 : 0.17, long = kind.isBars ? 0.02 : 0.17
            v[0] = centerX + v[0] * size * (1 + 0.025 * bump)
            v[1] = centerY + v[1] * size * (1 + 0.025 * bump)
            v[2] = max(0, v[2] * size * (1 + long * bump))
            v[3] = max(0, v[3] * size * (1 + thick * bump))
            v[7] = M.unit(v[7])
            signingIn(&v, dot)
            v[0] += tilt.x * (15 - 3.6 * far)
            v[1] += tilt.y * (15 - 3.6 * far)
            fingered(&v, index: k, isBar: kind.isBars && busy < 0.5, orange: busy > 0 ? 1 : orange)
            for j in 4..<7 { v[j] = max(0, min(255, v[j])) }
            v[7] = M.unit(v[7])
            pieces.append(MarkPiece(values: v))
        }
        return pieces
    }

    /// 从上一种样子到这一种，横着、竖着、颜色各走到哪。
    /// 圆点变横条：先各自走到那一行压扁，再往两边拉长；变回来倒过来，先收短再散开。
    private func blend(kind: MarkShapes.Kind, isFirst: Bool, dot: MarkShapes.Dot, from: SIMD8<Double>, to: SIMD8<Double>,
                       age z: Double, bloom: Double) -> (across: Double, down: Double, color: Double) {
        typealias M = MarkShapes
        if isCalm { return (1, 1, 1) }
        let n = dot.n
        if isFirst {
            let move = M.spring(bloom - n * 0.035, 0.52, 0.72)
            return (move, move, M.smooth((bloom - 0.12) / 0.3))
        }
        let color = M.smooth((z - 0.02 - n * 0.045) / 0.2)
        switch kind {
        case .speaker:
            return (M.spring(z - 0.11 - abs(to[1]) * 0.0009, 0.46, 0.82), M.spring(z - n * 0.012, 0.36, 0.92), color)
        case .bars:
            let move = M.spring(z - abs(from[1]) * 0.0024, 0.56, 0.72)
            return (move, move, color)
        case .wait:
            return (M.spring(z - abs(from[1]) * 0.0006, 0.34, 0.95), M.spring(z - 0.1 - n * 0.012, 0.42, 0.84), color)
        case .spin, .sound:
            let move = M.spring(z - n * 0.038, 0.56, 0.78)
            return (move, move, color)
        }
    }

    private func breathing(age z: Double, far: Double, isFirst: Bool) -> Double {
        if isCalm { return 1 }
        let e = z - far * 0.022
        if z > Self.period - 0.5 { return 1 - 0.1 * MarkShapes.smooth((e - Self.period + 0.5) / 0.42) }
        return isFirst ? 1 : 1 - 0.1 * (1 - MarkShapes.spring(e, 0.54, 0.56))
    }

    /// 登录中：标志变成转圈，成功了对齐、变橙，再一圈圈收成一点。
    private func signingIn(_ v: inout SIMD8<Double>, _ dot: MarkShapes.Dot) {
        typealias M = MarkShapes
        guard let now = signIn else { return }
        let x0 = Layout.center, y0 = layout.mark, u = clock - now.start, n = dot.n
        if now.isDirect {
            // 里圈先弹、外圈跟上，边长大边往外推。
            let i = M.spring(u - 0.06 - n * 0.035, 0.42, 0.74), out = (0.55 + 0.45 * i) * Self.zoom, size = 21.4 * max(0, i)
            v = M.piece(x0 + dot.x * out, y0 + dot.y * out, size, size, M.orange, M.unit(i * 1.4))
        } else if busy > 0 {
            let done = now.done ?? .infinity
            let ok = now.done == nil ? 0 : M.spring(u - done - n * 0.03, 0.5, 0.7), shown = M.unit(ok)
            let angle = dot.angle + (dot.ring % 2 == 1 ? 1 : -1) * min(u, done + 0.2) * 2.7
            let r = n * M.pitch * 0.95 * Self.zoom, circleX = cos(angle) * r, circleY = sin(angle) * r
            let size = (11.2 + 1.4 * ok) * Self.zoom, comet = M.trail(dot)
            let faint = dot.ring > 0 ? 0.16 + 0.84 * comet * comet : 0.3
            let color = M.gray + (M.orange - M.gray) * shown
            let goal = M.piece(x0 + circleX + (dot.x * Self.zoom - circleX) * ok, y0 + circleY + (dot.y * Self.zoom - circleY) * ok,
                               size, size, color, faint * (1 - shown) + shown)
            v += (goal - v) * busy
        }
        if let collapse = now.collapse {
            let g = clock - collapse, late = 0.16 - n * 0.035
            let e = pow(M.unit((g - late) / (0.4 - late)), 2.6), swell = 1 + 0.05 * M.smooth(g / 0.14) * (1 - e)
            let angle = e * (0.7 + 0.3 * n), x = v[0] - x0, y = v[1] - y0
            v[0] = x0 + (x * cos(angle) - y * sin(angle)) * (1 - e) * swell
            v[1] = y0 + (x * sin(angle) + y * cos(angle)) * (1 - e) * swell
            v[2] += (24 - v[2]) * e
            v[3] += (24 - v[3]) * e
            if g > 0.4 { v[7] = 0 }
        }
    }

    /// 摸到的点亮起来、往旁边让；点一下，波纹从那里荡开。
    private mutating func fingered(_ v: inout SIMD8<Double>, index k: Int, isBar: Bool, orange: Double) {
        typealias M = MarkShapes
        func distance(_ x: Double, _ y: Double) -> Double {
            let dx = x - max(v[0] - v[2] / 2, min(v[0] + v[2] / 2, x)), dy = y - max(v[1] - v[3] / 2, min(v[1] + v[3] / 2, y))
            return (dx * dx + dy * dy).squareRoot()
        }
        if finger.strength > 0.01 {
            let r = distance(finger.x, finger.y), near = exp(-(r / 30) * (r / 30)) * finger.strength
            if finger.isOn, r < (isBar ? 5 : 13) {
                if heat[k] < 0.3, clock - lastDot > 0.03 {
                    lastDot = clock
                    touch(.dot, 0.4)
                }
                heat[k] = 1
            }
            if !isBar {
                let dx = v[0] - finger.x, dy = v[1] - finger.y, away = (dx * dx + dy * dy).squareRoot() + 14
                v[0] += dx / away * 8 * near
                v[1] += dy / away * 8 * near
            }
        }
        var hot = heat[k]
        for ripple in ripples {
            let far = distance(ripple.x, ripple.y)
            hot += M.pulse(clock - ripple.time - far / 560, 0.075) * max(0, 1 - far / 300)
        }
        hot = min(1.2, hot)
        v[2] *= 1 + (isBar ? 0.03 : 0.3) * hot
        v[3] *= 1 + (isBar ? 0.8 : 0.3) * hot
        let share = min(1, hot)
        for j in 0..<3 {
            let goal = M.orange[j] + (255 - M.orange[j]) * 0.5 * orange
            v[4 + j] += (goal - v[4 + j]) * share
        }
        v[7] += (1 - v[7]) * share
    }

    // MARK: 打字

    private mutating func write(_ line: inout Line, phrase index: Int, age z: Double, rest: Double) {
        let phrase = phrases[index], rhythm = phrase.rhythm, n = rhythm.count, duration = rhythm.duration
        let erasing = min(0.28, 0.13 + 0.011 * Double(n)), p = z / duration
        var letters = rhythm.written(at: p)
        var caret = p < 1 && (p >= 0 || index != 0) ? 1.0 : 0
        if p >= 1, rest < 5 { caret = Self.blink((z - duration) / 1.5) }
        let isErasing = rest < erasing + 0.16
        if isErasing {
            letters = rhythm.left(at: max(0, (rest - 0.16) / erasing))
            caret = 1
        }
        let characters = Array(phrase.text)
        // 每一句都一样：冒出一个字轻震一下，空格和最后一个字不震（最后一下留给「打完」）。
        if index != frame.line.phrase || letters != frame.line.letters, z < 5, z > 0, letters > 0, letters < n, !isErasing,
           time >= fastUntil, letters <= characters.count, characters[letters - 1] != " " {
            touch(.letter, 0.3)
        }
        line.phrase = index
        line.letters = letters
        line.caret = caret
        if letters > 0, !isErasing, z <= 5 { line.newest = MarkShapes.unit((z - rhythm.moments[letters - 1] * duration) / 0.09 + 0.25) }

        let wide = index < widths.count ? widths[index] : []
        guard wide.count == n, z < 5 || isErasing else { return }
        let side = phrase.language == "ar" ? -1.0 : 1, gone = erasing - (rest - 0.16)
        let isDouble = phrase.rows.count > 1
        let rows = isDouble ? [0..<phrase.rows[0].count, phrase.secondRow..<n] : [0..<n]
        for (row, range) in rows.enumerated() {
            var x = 0.0
            for j in range {
                if isErasing {
                    let u = gone - rhythm.erased(n - j) * erasing
                    if u >= 0 { x -= wide[j] / 2 * exp(-u / 0.04) }
                } else {
                    let u = z - rhythm.moments[j] * duration
                    if u >= 0 { x += wide[j] / 2 * exp(-u / 0.055) }
                }
            }
            line.shifts[row] = abs(x) > 0.05 ? x * side : 0
        }
    }

    /// 打完以后光标闪一下，再淡掉。
    private static func blink(_ x: Double) -> Double {
        switch x {
        case ..<0.26: return 1
        case ..<0.32: return 1 - (x - 0.26) / 0.06
        case ..<0.54: return 0
        case ..<0.6: return (x - 0.54) / 0.06
        case ..<0.86: return 1
        default: return max(0, 1 - (x - 0.86) / 0.14)
        }
    }

    /// 橙点从跳鼠的尾巴尖拱着飞到正中，边飞边长大；弹开以后，里圈那一颗长到一样大了才换成它。
    private func drawApproach(_ next: inout Frame) {
        guard let now = signIn, let from = now.origin, now.collapse == nil else { return }
        let u = clock - now.start, full = 13.0
        if u < 0 {
            let p = MarkShapes.unit(1 + u / Self.approach), radius = from.radiusX + (full - from.radiusX) * p
            next.hop = Ball(x: from.x + (Layout.center - from.x) * p, y: from.y + (layout.mark - from.y) * p - 60 * 4 * p * (1 - p),
                            radiusX: radius, radiusY: radius)
            return
        }
        // 和 `signingIn` 里正中那一颗是同一条弹簧，第一次到 1 之前由它盖着。
        let i = MarkShapes.spring(u - 0.06, 0.42, 0.74), radius = full + (10.7 - full) * MarkShapes.unit(i)
        guard u < 0.32, i < 1 else { return }
        next.hop = Ball(x: Layout.center, y: layout.mark, radiusX: radius, radiusY: radius)
    }

    // MARK: 去主页

    /// 点先沉一下，抛出去，越落越快；落到话筒上，荡开一圈。
    private func drawHop(_ g: Double, _ next: inout Frame) {
        let isHome = scene == .home
        let x0 = isHome ? Self.dotX : Layout.center, y0 = isHome ? dotY : layout.mark, r = isHome ? Self.dotRadius : 12
        guard g >= (isHome ? 0.8 : 0.4), g <= 1.6 else { return }
        if g < Self.jump {
            let hit = exp(-(g - 0.4) * 14) * sin((g - 0.4) * 26), sink = MarkShapes.smooth((g - Self.jump + 0.12) / 0.12)
            let radius = r * (1 + 0.34 * max(0, hit))
            next.hop = Ball(x: x0, y: y0 + 3 * sink, radiusX: radius * (1 + 0.16 * sink), radiusY: radius * (1 - 0.2 * sink))
            return
        }
        let f = MarkShapes.unit((g - Self.jump) / (Self.landing - Self.jump))
        if f < 1 {
            func at(_ v: Double) -> SIMD2<Double> {
                SIMD2(x0 + (layout.micX - x0) * v, y0 + 3 + (layout.micY - y0 - 3) * (v * v * 1.28 - 0.28 * v))
            }
            // 顺着走的方向拉长一点，越快越长。
            let p = at(max(0, f - 0.02)), q = at(min(1, f + 0.02)), way = q - p, speed = (way * way).sum().squareRoot() / 0.04
            let stretch = min(0.55, speed / 900) * min(1, f * 8, (1 - f) * 14), radius = r + (9 - r) * f, spot = at(f)
            next.hop = Ball(x: spot.x, y: spot.y, radiusX: radius * (1 + stretch), radiusY: radius * (1 - stretch * 0.32),
                            angle: atan2(way.y, way.x) * 180 / .pi)
            return
        }
        let k = MarkShapes.unit((g - Self.landing) / 0.34), grown = 1 - pow(1 - k, 3)
        next.ring = Ring(radius: 9 + 23 * grown, width: 3 * (1 - k), opacity: 0.8 * (1 - k))
        if k < 0.3 {
            let radius = 9 * (1 - k / 0.3)
            next.hop = Ball(x: layout.micX, y: layout.micY, radiusX: radius, radiusY: radius)
        }
    }

    private func home(_ g: Double) -> Home {
        let z = g - Self.landing
        return Home(rise: 151 * (1 - MarkShapes.spring(g - Self.jump + 0.04, 0.46, 0.86)),
                    icon: MarkShapes.unit(z / 0.08),
                    iconScale: 0.4 + 0.6 * MarkShapes.spring(z - 0.02, 0.3, 0.6),
                    greeting: 1 - pow(1 - MarkShapes.unit(z / 0.46), 3.2),
                    keys: MarkShapes.unit((z - 0.12) / 0.3))
    }
}

public extension LoginShow.Ball {
    /// 一颗圆的。
    init(x: Double, y: Double, radius: Double) { self.init(x: x, y: y, radiusX: radius, radiusY: radius) }
}

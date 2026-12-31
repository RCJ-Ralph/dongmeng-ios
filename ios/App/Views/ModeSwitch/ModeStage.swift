import SwiftUI
import Observation
import LiveTransCore

/// 单向翻译和面对面互相切换时，这一刻走到哪了；动作由 `ModeSwitch` 一帧一帧走过去（画板「单向 ⇄ 面对面」，2026-12-26 Ralph 定）。
@Observable final class ModeStage {
    /// 每帧都变，只让真正要重画的小块去读（`ModeMoving`）。
    private(set) var turn: ModeSwitch
    /// 打完以后光标闪到有多亮，按 `ModeSwitch.Place` 排。只有光标自己读它，闪的时候别处不重画。
    private(set) var blinks = [Double](repeating: 0, count: ModeSwitch.Place.allCases.count)
    /// 真正往前走的那一份，光标闪到哪也在里面。改它，不改 `turn`。
    @ObservationIgnored private var whole: ModeSwitch
    private(set) var scene = ModeSwitch.Scene()
    /// 停在哪一边，或者正往哪一边切。和 `turn` 不同，切换时只变一次。
    private(set) var isFace: Bool
    /// 正在切换，还没停稳。
    private(set) var isTurning = false
    /// 菜单键、对方话筒还没变到位。
    private(set) var isMoving = false
    /// 状态胶囊该在面对面那一行了：旧的先淡完，新的才浮出来。
    private(set) var showsFaceCapsule: Bool
    /// 现在画着的那一句。换了语言，新的一句在后台排好才换上来，之前一直是旧的。
    private(set) var shown: [ModeSwitch.Place: Phrase] = [:]
    /// 最后要的那一句，可能还在排。
    @ObservationIgnored private var asked: [ModeSwitch.Place: Phrase] = [:]
    @ObservationIgnored private var waits: [ModeSwitch.Place: Task<Void, Never>] = [:]
    /// 这几处垫在开屏底下时没等分词，节奏先凑合着，分好了再换上。
    @ObservationIgnored private var rough: Set<ModeSwitch.Place> = []
    @ObservationIgnored private var layouts: [ModeSwitch.Place: (key: GreetingLayout.Key, layout: GreetingLayout)] = [:]
    @ObservationIgnored private var ticker: FrameTicker?
    /// 主屏露着：打字时每个字轻轻震一下（2026-12-28 Ralph 定，和登录页第一句一样）。
    @ObservationIgnored var feelsTyping = false
    @ObservationIgnored private var sinceTap = 1.0
    /// 截图用：停在切换的第几帧。
    @ObservationIgnored private let stillFrames: Int?
    var stillTime: Double? { stillFrames.map { Double($0) / 60 } }

    /// `stillFrames`：正切到 `isFace` 这一边，停在第几帧。
    init(isFace: Bool = false, stillFrames: Int? = nil) {
        turn = ModeSwitch(isFace: isFace)
        whole = ModeSwitch(isFace: isFace)
        self.isFace = isFace
        showsFaceCapsule = isFace
        self.stillFrames = stillFrames
    }

    /// 两边现在是问候语还是字幕。收起来的问候语又回来时，从头打一遍；垫在开屏底下（`isCovered`）时直接是整句。
    func look(_ next: ModeSwitch.Scene, isCovered: Bool = false) {
        guard next != scene else { return }
        let before = scene
        scene = next
        guard stillFrames == nil else { return freeze() }
        change { stage in
            if isCovered { return }
            if !before.greetsSolo, next.greetsSolo { stage.type(.solo) }
            if !before.greetsFace, next.greetsFace {
                stage.type(.near)
                stage.type(.far)
            }
        }
        run()
    }

    /// 一句问候语，和它是哪种语言。
    struct Phrase: Equatable, Sendable {
        var text: String
        var language: String
    }

    /// 这一处的问候语。换了一句就从头打一遍；截图时、接着开场进来时，第一句直接是整句（`typesFirst`）。
    /// 垫在开屏底下时（`isCovered`）不管第几句都直接是整句：看不见的字不打，也就不震。
    /// 第一句马上要用，当场排；后面换的都在后台排：换一种文字，第一次要读字体文件和分词数据，当场读画面会停住。
    /// 垫在开屏底下的第一句不打字，不等分词：词典读得慢时，开屏会停在那里（52840656791，主线程在这里读了 5 秒以上）。
    func say(_ next: Phrase, at place: ModeSwitch.Place, typesFirst: Bool = true, isCovered: Bool = false) {
        guard asked[place] != next else { return }
        let isFirst = asked[place] == nil, isSameText = asked[place]?.text == next.text
        asked[place] = next
        waits[place]?.cancel()
        waits[place] = nil
        // 换过去又换回来，新的还没上过屏，原来那句就不动。
        if shown[place] == next { return refine(place) }
        if isSameText, shown[place]?.text == next.text {
            // 字没变，只换了字体，不用重打。
            shown[place] = next
            return refine(place)
        }
        guard !isFirst, stillFrames == nil else {
            shown[place] = next
            let types = !isCovered && (!isFirst || (typesFirst && LaunchScreen.name == nil))
            guard isCovered, stillFrames == nil else {
                change { $0.say(GreetingWarm.rhythm(next.text), at: place, types: types) }
                if stillFrames == nil { run() } else { freeze() }
                return
            }
            change { $0.say(TypingRhythm(unsplit: next.text), at: place, types: false) }
            run()
            rough.insert(place)
            refine(place)
            return
        }
        var key = layouts[place]?.key
        key?.text = next.text
        key?.language = next.language
        waits[place] = Task { @MainActor [weak self] in
            let ready = await Self.prepare(next, key)
            #if DEBUG
            // 界面测试用：新的一句在后台几时开始排、几时排好。没打字时，分得清是来晚了还是没来。
            if let ready, UserDefaults.standard.string(forKey: "LTNewWords") != nil {
                HandLog.shared.note("test.ready", "\(place)-began-\(Int(ready.began * 1000))")
            }
            #endif
            // 正在切换模式：旧的那句删到一半，等停稳了再换。
            while self?.isTurning == true, !Task.isCancelled { try? await Task.sleep(for: .seconds(0.05)) }
            guard let self, let ready, !Task.isCancelled, asked[place] == next else { return }
            if let key, let layout = ready.layout { layouts[place] = (key, layout) }
            shown[place] = next
            rough.remove(place)
            change { $0.say(ready.rhythm, at: place, types: !isCovered) }
            run()
        }
    }

    /// 在后台分好词，等都停稳了换上真正的节奏。整句已经露着，换的时候看不出来；以后切换模式、重打时照它走。
    private func refine(_ place: ModeSwitch.Place) {
        guard rough.contains(place), let text = shown[place]?.text else { return }
        waits[place] = Task { @MainActor [weak self] in
            let rhythm = await Self.split(text)
            while let self, isTurning || ticker != nil, !Task.isCancelled { try? await Task.sleep(for: .seconds(0.05)) }
            guard let self, !Task.isCancelled, shown[place]?.text == text else { return }
            rough.remove(place)
            change { $0.say(rhythm, at: place, types: false) }
        }
    }

    private nonisolated static func split(_ text: String) async -> TypingRhythm { TypingRhythm(text) }

    /// 不在主线程上做。排到之前又换了别的，就不排了。
    private nonisolated static func prepare(_ greeting: Phrase, _ key: GreetingLayout.Key?) async -> (rhythm: TypingRhythm, layout: GreetingLayout?, began: Double)? {
        guard !Task.isCancelled else { return nil }
        let began = CACurrentMediaTime()
        if let language = DialLanguage.all.first(where: { $0.id == greeting.language }) { GreetingWarm.readName(of: language) }
        return (TypingRhythm(greeting.text), key.map { GreetingLayout($0) }, began)
    }

    func turn(toFace isFace: Bool) {
        change { $0.turn(toFace: isFace, in: scene) }
        self.isFace = isFace
        isTurning = turn.isTurning
        isMoving = true
        run()
    }

    /// 直接停在这一边。
    func settle(isFace: Bool) {
        var next = whole
        next.settle(isFace: isFace)
        apply(next)
    }

    /// 排好的一句。同一句、同一个宽度只排一次。
    func layout(_ key: GreetingLayout.Key, at place: ModeSwitch.Place) -> GreetingLayout {
        if let kept = layouts[place], kept.key == key { return kept.layout }
        let layout = GreetingLayout(key)
        layouts[place] = (key, layout)
        return layout
    }

    /// 只动数据，别的状态等下一帧再算。
    private func change(_ body: (inout ModeSwitch) -> Void) {
        body(&whole)
        publish()
    }

    private func publish() {
        let still = whole.withoutBlink, lit = ModeSwitch.Place.allCases.map { whole.blink($0) }
        if turn != still { turn = still }
        if blinks != lit { blinks = lit }
    }

    private func apply(_ next: ModeSwitch) {
        whole = next
        publish()
        if isFace != next.isFace { isFace = next.isFace }
        if isTurning != next.isTurning { isTurning = next.isTurning }
        let moves = next.isTurning && abs(next.progress - (next.isFace ? 1 : 0)) > 0.004
        if isMoving != moves { isMoving = moves }
        let isFar = next.progress > 0.42
        if showsFaceCapsule != isFar { showsFaceCapsule = isFar }
    }

    /// 只在有东西要动的时候跟着屏幕刷新，停稳就歇。
    private func run() {
        guard ticker == nil else { return }
        ticker = FrameTicker { [weak self] dt in
            guard let self else { return false }
            var next = whole
            let moves = next.step(dt, in: scene)
            tap(next, dt)
            apply(next)
            if !moves { ticker = nil }
            return moves
        }
    }

    /// 打得快的时候两下之间至少隔 0.05 秒，不糊成一片。
    private func tap(_ next: ModeSwitch, _ dt: Double) {
        sinceTap += dt
        guard feelsTyping, sinceTap >= 0.05, next.hasTyped(since: whole, in: scene) else { return }
        sinceTap = 0
        Hand.strike(.medium(FeelLevel.typing), as: "typing")
        TypingTaps.count += 1
    }

    private func freeze() {
        var next = ModeSwitch(isFace: !turn.isFace)
        for (place, greeting) in shown { next.say(TypingRhythm(greeting.text), at: place, types: false) }
        next.turn(toFace: turn.isFace, in: scene)
        for _ in 0..<(stillFrames ?? 0) { _ = next.step(1.0 / 60, in: scene) }
        apply(next)
    }
}

/// 界面测试看不到震动，只数震了几下。
enum TypingTaps { static var count = 0 }

/// 切换每动一帧，只重画里面这一小块。
struct ModeMoving<Content: View>: View {
    let stage: ModeStage
    @ViewBuilder let content: (ModeSwitch, ModeSwitch.Scene) -> Content

    var body: some View { content(stage.turn, stage.scene) }
}

/// 跟着切换淡入淡出。
struct ModeFade: ViewModifier {
    let stage: ModeStage
    let opacity: (ModeSwitch) -> Double

    func body(content: Content) -> some View { content.opacity(opacity(stage.turn)) }
}

/// 单向的缩放键：换到面对面时缩小、淡掉，切回来倒着走。
struct ModeZoom: ViewModifier {
    let stage: ModeStage

    func body(content: Content) -> some View {
        content.scaleEffect(stage.turn.zoomScale(isCalm: stage.scene.isCalm)).opacity(stage.turn.zoomOpacity)
    }
}

extension EnvironmentValues {
    /// 底部面板里的互换箭头靠它给白圈让路。
    var modeStage: ModeStage? {
        get { self[ModeStageKey.self] }
        set { self[ModeStageKey.self] = newValue }
    }
}

private struct ModeStageKey: EnvironmentKey {
    static let defaultValue: ModeStage? = nil
}

// MARK: - 白圈

extension ModeRing {
    /// `panel`：底栏鼓成转盘多少。两枚键的位置和 `FaceToFaceBar` 里的一样，单位是 393 画板。
    init(_ turn: ModeSwitch, panel: CGFloat) {
        func place(_ bar: CGPoint, _ dial: CGPoint) -> CGPoint {
            CGPoint(x: bar.x + (dial.x - bar.x) * panel, y: bar.y + (dial.y - bar.y) * panel)
        }
        self.init(progress: turn.ring, speed: turn.ringSpeed, isFace: turn.isFace,
                  solo: place(FaceToFaceLayout.broadcast, DialLayout.broadcast),
                  face: place(FaceToFaceLayout.faceToFace, DialLayout.faceToFace),
                  sag: 30.55 * panel, arrowX: DialLayout.swap.x)
    }
}

/// 选中的模式键外面那个白圈，切换时沿着按键槽滑过去。
struct ModeRingArt: View, Animatable {
    let stage: ModeStage
    var panel: CGFloat
    let unit: CGFloat

    var animatableData: CGFloat {
        get { panel }
        set { panel = newValue }
    }

    var body: some View {
        let ring = ModeRing(stage.turn, panel: panel)
        Circle()
            .stroke(LT.Color.text, lineWidth: DialLayout.modeRingWidth * unit)
            .frame(width: DialLayout.modeRingRadius * 2 * unit, height: DialLayout.modeRingRadius * 2 * unit)
            .scaleEffect(ring.stretch)
            .rotationEffect(.degrees(ring.degrees))
            .position(x: ring.center.x * unit, y: ring.center.y * unit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 白圈从互换箭头上经过时，箭头淡掉让一让。
struct ArrowGivesWay: ViewModifier {
    let stage: ModeStage?
    let panel: CGFloat

    func body(content: Content) -> some View {
        content.opacity(stage.map { ModeRing($0.turn, panel: panel).arrow } ?? 1)
    }
}

// MARK: - 菜单键

/// 菜单键的三条线，和它弯成的话筒。`drawn`：从上往下第几条线画开了多少。
struct MenuMicArt: View {
    var progress: CGFloat = 0
    var drawn: [Double] = [1, 1, 1]

    var body: some View {
        Canvas { context, size in
            let art = MenuMic(progress)
            let style = StrokeStyle(lineWidth: art.lineWidth, lineCap: .round, lineJoin: .round)
            var board = context
            board.translateBy(x: size.width / 2, y: size.height / 2)
            for (points, share) in zip(art.lines, drawn) where share > 0.02 {
                var path = Path()
                path.addLines(points)
                board.stroke(share < 1 ? path.trimmedPath(from: 0, to: share) : path, with: .color(LT.Color.icon), style: style)
            }
            if let stem = art.stem {
                var path = Path()
                path.move(to: stem.from)
                path.addLine(to: stem.to)
                board.stroke(path, with: .color(LT.Color.icon), style: style)
            }
        }
        .frame(width: 24, height: 24)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 切换途中的左上角：菜单键原地拉长成对方的话筒，三条线弯过去；切回来倒着走。停稳以后换成真的那一枚。
struct MenuMicKey: View {
    let stage: ModeStage
    /// 两头的左边缘：单向的菜单键、面对面的对方话筒。
    let menuX: CGFloat
    let micX: CGFloat
    /// 短频快时面对面这头是圆键「翻正」：两头一样大，只换图标。
    let flip: FlipMic?

    var body: some View {
        ModeMoving(stage: stage) { turn, scene in
            let progress = CGFloat(turn.progress)
            let grown: CGFloat = flip != nil ? 0 : scene.isCalm ? (turn.isFace ? 1 : 0) : progress
            let shape = Capsule(style: .circular)
            ZStack {
                shape.fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
                shape.fill(LT.Color.glassTint)
                shape.strokeBorder(LT.glassEdge, lineWidth: 0.75)
                if let flip {
                    MenuMicArt().opacity(fade(1 - progress, 0.5, 0.95))
                    FlipArt(art: flip).opacity(fade(progress, 0.5, 0.95))
                } else if scene.isCalm {
                    MenuMicArt().opacity(fade(1 - progress, 0.55, 0.95))
                    MenuMicArt(progress: 1).opacity(fade(progress, 0.4, 0.85))
                } else {
                    MenuMicArt(progress: progress)
                }
            }
            .frame(width: ArchiveTopBarMetrics.key + (FaceToFaceLayout.farMicWidth - ArchiveTopBarMetrics.key) * grown,
                   height: ArchiveTopBarMetrics.key)
            .padding(.leading, menuX + (micX - menuX) * grown)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func fade(_ value: CGFloat, _ from: CGFloat, _ to: CGFloat) -> Double {
        let x = max(0, min(1, (value - from) / (to - from)))
        return Double(x * x * (3 - 2 * x))
    }
}

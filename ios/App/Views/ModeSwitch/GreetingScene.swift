import SwiftUI
import LiveTransCore

/// 两种模式还没开始时的问候语，和切换时把它们连起来的那根线（画板「单向 ⇄ 面对面」，2026-12-26 Ralph 定）。
///
/// 单向翻译只有正中一句，用我方的语言；面对面中间一条线，两边各用自己的语言问好，底下是语言名，点它换这一边的语言，
/// 上半给对方看，整体旋转 180°。切换时正中那句一个字一个字删掉，剩下的光标弯下去、分成两截跑向两边，再打出两句。
/// 开始说话就缩小淡出，字幕接上。
struct GreetingScene: View {
    let stage: ModeStage
    let isFace: Bool
    let near: DialLanguage
    let far: DialLanguage
    let soloText: String
    let nearText: String
    let farText: String
    /// 正在改哪一边的语言。
    let editing: DialSide?
    /// 底栏鼓成转盘多少、语言环长出来多少：正中那句始终在剩下的地方居中。
    let progress: CGFloat
    let ring: CGFloat
    /// 翻译卡胶囊连同底下的空一共占多高，几行就多高；没有是 0。单位是点。
    let capsules: CGFloat
    /// 进了专注，中线和我方那半边一起往下。
    let keys: KeyStage
    /// 中线拉到哪了。
    let pull: MidlineStage
    /// 短频快里对方那半可以翻过来朝我。
    let duo: DuoStage
    /// 接着翻旧记录时，中线那里先画「New」；没有字幕时是 nil。
    let marks: NewMarkStage?
    let sx: CGFloat
    let sy: CGFloat
    /// 现在能换语言。
    let canEdit: Bool
    let onSide: (DialSide) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum L {
        static let dividerY = FaceToFaceSplitView.dividerY
        static let dividerHeight: CGFloat = 1
        static let leading: CGFloat = 32.5
        static let width: CGFloat = 328
        static let top: CGFloat = 30
        static let lineHeight: CGFloat = 42
        static let nameHeight: CGFloat = 44
        static let nameSize: CGFloat = 15
        /// 单向那句上面从状态栏底下算起；进了专注，下面到那两枚键的顶上。
        static let soloTop: CGFloat = 59
        static let focusBottom: CGFloat = 777
    }

    /// 这一处画着的那一句。换了语言，新的在后台排好才换过来；旁白读的一直是新的。
    private func drawn(_ place: ModeSwitch.Place) -> ModeStage.Phrase {
        if let shown = stage.shown[place] { return shown }
        return switch place {
        case .solo: .init(text: soloText, language: near.id)
        case .near: .init(text: nearText, language: near.id)
        case .far: .init(text: farText, language: far.id)
        }
    }

    private func key(_ greeting: ModeStage.Phrase) -> GreetingLayout.Key {
        .init(text: greeting.text, language: greeting.language, width: L.width * sx, unit: sx, lineHeight: L.lineHeight * sy)
    }

    /// 单向那句的中心：始终在空白的正中（2026-12-28 Ralph 定）。上面从状态栏算起，下面到胶囊、面板、专注时那两枚键，
    /// 谁在上面算谁：胶囊多一行、转盘鼓起来，它就让上去。字的中心比行框的中心低 1.5，扣掉。
    private var soloY: CGFloat {
        let up = max(0, progress)
        let resting = FaceToFaceLayout.barTop - capsules / sy
        let dial = 593 - 41 * min(1, ring)
        let bottom = resting + (dial - resting) * up
        return (L.soloTop + bottom + (L.focusBottom - bottom) * keys.focus) / 2 - 1.5
    }

    var body: some View {
        let solo = stage.layout(key(drawn(.solo)), at: .solo)
        let near = stage.layout(key(drawn(.near)), at: .near)
        let far = stage.layout(key(drawn(.far)), at: .far)
        let isTurned = duo.isTurned
        ModeMoving(stage: stage) { turn, scene in
            let dividerY = pull.middle(keys.focus)
            ZStack(alignment: .topLeading) {
                MidlineLine(pull: pull, sx: sx, sy: sy)
                    .offset(x: L.leading * sx, y: dividerY * sy)
                    .opacity(marks?.isOn == true ? 0 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: marks?.isOn)
                    .opacity(turn.divider(in: scene))
                    .allowsHitTesting(false)
                if isFace, let marks, marks.isOn {
                    NewMarkLine(stage: marks, unit: sx)
                        .frame(width: L.width * sx)
                        .offset(x: L.leading * sx, y: (dividerY + L.dividerHeight / 2) * sy - NewMarkLine.height / 2 * sx)
                        .opacity(turn.divider(in: scene))
                        .allowsHitTesting(false)
                }
                half(.far, layout: far, turn: turn, scene: scene)
                    .padding(.top, isTurned ? DuoTurn.top * sy : 0)
                    .frame(width: FaceToFaceLayout.pageWidth * sx, height: dividerY * sy, alignment: .topLeading)
                    .modifier(DuoTurn(duo: duo))
                half(.near, layout: near, turn: turn, scene: scene)
                    .offset(y: (dividerY + L.dividerHeight) * sy)
                center(solo, turn: turn, scene: scene)
                if turn.showsLine(in: scene) {
                    SwitchLineArt(line: line(solo: solo, near: near, far: far, turn: turn, scene: scene))
                }
            }
            .frame(width: FaceToFaceLayout.pageWidth * sx, height: FaceToFaceLayout.pageHeight * sy, alignment: .topLeading)
        }
        .preference(key: GreetingRoom.self, value: MidlinePage.Greeting(near: Double(near.height / sy), far: Double(far.height / sy)))
    }

    /// 换了语言：旧的一句淡掉，新的接着从头打。
    private static let leaves = AnyTransition.asymmetric(insertion: .identity,
                                                         removal: .opacity.animation(.easeOut(duration: ModeSwitch.changeTime)))

    // MARK: - 正中那句

    private func center(_ layout: GreetingLayout, turn: ModeSwitch, scene: ModeSwitch.Scene) -> some View {
        let isShown = scene.greetsSolo
        return ZStack(alignment: .topLeading) {
            GreetingLines(layout: layout, letters: turn.letters(.solo, in: scene), isTyping: turn.caret(.solo, in: scene) > 0,
                          stage: stage, place: .solo)
                .id(drawn(.solo).text)
                .transition(Self.leaves)
        }
            .frame(width: L.width * sx, height: layout.height, alignment: .topLeading)
            .modifier(Spoken(text: soloText, language: near.id, id: "greeting", isOn: !isFace && isShown))
            .scaleEffect(isShown || reduceMotion ? 1 : 0.9)
            .offset(y: isShown || reduceMotion ? 0 : -8 * sy)
            .animation(LT.Motion.settle(reduceMotion, 0.46), value: isShown)
            .opacity(isShown ? 1 : 0)
            .animation(.easeOut(duration: 0.28), value: isShown)
            .opacity(scene.isCalm ? turn.soloOpacity : 1)
            .offset(x: L.leading * sx, y: soloY * sy - layout.height / 2)
            // 加了卡、删了卡，胶囊多一行少一行：慢慢挪过去。
            .animation(LT.Motion.settle(reduceMotion, 0.46), value: capsules)
            .allowsHitTesting(false)
    }

    // MARK: - 两边

    private func half(_ side: SubtitleTranscript.Side, layout: GreetingLayout, turn: ModeSwitch, scene: ModeSwitch.Scene) -> some View {
        let language = side == .near ? near : far
        let place: ModeSwitch.Place = side == .near ? .near : .far
        let name = side == .near ? "near" : "far"
        let isShown = scene.greetsFace
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                GreetingLines(layout: layout, letters: turn.letters(place, in: scene), isTyping: turn.caret(place, in: scene) > 0,
                              stage: stage, place: place)
                    .id(drawn(place).text)
                    .transition(Self.leaves)
            }
                .frame(width: L.width * sx, height: layout.height, alignment: .topLeading)
                .allowsHitTesting(false)
                .modifier(Spoken(text: side == .near ? nearText : farText, language: language.id, id: "f2f.\(name).greeting", isOn: isFace && isShown))
            languageName(side, language, isOn: isFace && isShown)
                .opacity(scene.isCalm ? 1 : turn.names(in: scene))
        }
        .scaleEffect(isShown || reduceMotion ? 1 : 0.647, anchor: .topLeading)
        .offset(y: isShown || reduceMotion ? 0 : -8 * sy)
        .animation(LT.Motion.settle(reduceMotion, 0.46), value: isShown)
        .opacity(isShown ? 1 : 0)
        .animation(.easeOut(duration: 0.28), value: isShown)
        .opacity(scene.isCalm ? turn.faceOpacity : 1)
        .padding(.leading, L.leading * sx)
        .padding(.top, L.top * sy)
        .allowsHitTesting(isFace && isShown)
    }

    /// `isOn`：点得到、旁白读得到。不在的时候只剩画面，不能光靠 `accessibilityHidden`，按键照样会被读到。
    private func languageName(_ side: SubtitleTranscript.Side, _ language: DialLanguage, isOn: Bool) -> some View {
        let dial: DialSide = side == .near ? .source : .target
        let isEditing = editing == dial
        // 画出来的名字和问候语一起换：这种文字的字体读好了才画。
        let drawn = DialLanguage.all.first { $0.id == self.drawn(side == .near ? .near : .far).language } ?? language
        let label = HStack(spacing: 6 * sx) {
            Text(drawn.nativeName)
                .font(drawn.nativeNameFont(L.nameSize * sx))
                .lineLimit(1)
                .fixedSize()
                .id(drawn.id)
                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25)),
                                        removal: .opacity.animation(.easeOut(duration: 0.15))))
                // 思源黑体的字在自己的行框里偏下，提一点，和箭头、画板上下对齐。
                .offset(y: drawn.id == "zh" ? -0.085 * L.nameSize * sx : 0)
            Chevron()
                .stroke(style: StrokeStyle(lineWidth: 1.6 * sx, lineCap: .round, lineJoin: .round))
                .frame(width: 10 * sx, height: 6 * sx)
                .rotationEffect(.degrees(isEditing ? 180 : 0))
                .animation(LT.Motion.settle(reduceMotion, 0.45), value: isEditing)
        }
        .foregroundStyle(isEditing ? LT.Color.text : LT.Color.secondary)
        .animation(.easeOut(duration: 0.25), value: isEditing)
        // 名字长短不一样，箭头挪过去。
        .animation(LT.Motion.settle(reduceMotion, 0.3), value: drawn.id)
        .padding(.horizontal, 10 * sx)
        .frame(height: L.nameHeight * sy)
        // 屏幕矮的手机上这一行跟着变矮，点按区照样够 44。
        .contentShape(Rectangle().inset(by: min(0, (L.nameHeight * sy - 44) / 2)))
        return ZStack {
            if isOn {
                Button { onSide(dial) } label: { label }
                    // 转盘开着时是换一边，点成了才震，见 `editLanguage`。
                    .buttonStyle(FeltStyle(LTPressStyle(), isOn: editing == nil && canEdit && !keys.isFocused))
                    .accessibilityLabel((side == .near ? "我方语言，" : "对方语言，") + language.displayName)
                    .accessibilityHint("更换语言")
                    .accessibilityIdentifier(side == .near ? "f2f.near.language" : "f2f.far.language")
                    .transition(.identity)
            } else {
                label.accessibilityHidden(true).transition(.identity)
            }
        }
        .padding(.leading, -10 * sx)
        .padding(.top, -4 * sy)
    }

    private struct Chevron: Shape {
        func path(in rect: CGRect) -> Path {
            let x = rect.width / 10, y = rect.height / 6
            var path = Path()
            path.move(to: CGPoint(x: 1 * x, y: 1 * y))
            path.addLine(to: CGPoint(x: 5 * x, y: 5 * y))
            path.addLine(to: CGPoint(x: 9 * x, y: 1 * y))
            return path
        }
    }

    // MARK: - 线

    /// 三处光标换成屏幕上的位置，线从一处接到另一处，严丝合缝。
    private func line(solo: GreetingLayout, near: GreetingLayout, far: GreetingLayout, turn: ModeSwitch, scene: ModeSwitch.Scene) -> SwitchLine {
        let left = L.leading * sx, dividerY = pull.middle(0)
        func moved(_ caret: SwitchLine.Caret, _ x: CGFloat, _ y: CGFloat) -> SwitchLine.Caret {
            .init(center: CGPoint(x: x + caret.center.x, y: y + caret.center.y), height: caret.height)
        }
        let center = moved(solo.caret(letters: turn.letters(.solo, in: scene), isCentered: true), left, soloY * sy - solo.height / 2)
        let below = moved(near.caret(letters: turn.letters(.near, in: scene), isCentered: false), left,
                          (dividerY + L.dividerHeight + L.top) * sy)
        var above = moved(far.caret(letters: turn.letters(.far, in: scene), isCentered: false), left, L.top * sy)
        // 上半整个转了 180°。
        above.center = duo.isTurned ? CGPoint(x: above.center.x, y: above.center.y + DuoTurn.top * sy)
            : CGPoint(x: FaceToFaceLayout.pageWidth * sx - above.center.x, y: dividerY * sy - above.center.y)
        return SwitchLine(progress: turn.line, solo: center, greetsSolo: scene.greetsSolo,
                          near: scene.greetsFace ? below : nil, far: scene.greetsFace ? above : nil,
                          track: .init(center: CGPoint(x: FaceToFaceLayout.pageWidth / 2 * sx, y: (dividerY + 0.5) * sy),
                                       reach: L.width / 2 * sx))
    }
}

/// 画的字拆成了一行一行、还会删删打打，旁白只读整句；`isOn` 为假时整个不在，旁白读不到。
private struct Spoken: ViewModifier {
    let text: String
    let language: String
    let id: String
    let isOn: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(true)
            .overlay {
                if isOn {
                    Color.clear
                        .accessibilityElement()
                        .spoken(text, in: GreetingLibrary.language(for: language))
                        .accessibilityAddTraits(.isStaticText)
                        .accessibilityIdentifier(id)
                        .allowsHitTesting(false)
                        .transition(.identity)
                }
            }
    }
}

/// 排好的一句，只露出前 `letters` 个字；没露出来的照样占着位置。最后面跟着光标。
private struct GreetingLines: View {
    let layout: GreetingLayout
    let letters: Int
    /// 光标跟着字走；打完以后闪多亮由 `GreetingCaret` 自己看。
    let isTyping: Bool
    let stage: ModeStage
    let place: ModeSwitch.Place
    private var isCentered: Bool { place == .solo }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(layout.rows.enumerated()), id: \.offset) { index, row in
                let shown = layout.shown(index, letters: letters)
                if shown > 0 {
                    text(row, shown: shown)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(height: layout.lineHeight)
                        .offset(x: layout.leading(index, letters: letters, isCentered: isCentered), y: CGFloat(index) * layout.lineHeight)
                }
            }
            GreetingCaret(mark: layout.caret(letters: letters, isCentered: isCentered), isTyping: isTyping, stage: stage, place: place)
        }
        // 每一帧露出几个字、排在哪都已经算好，不再叠别处的动画。
        .transaction { $0.animation = nil }
    }

    private func text(_ row: GreetingLayout.Row, shown: Int) -> Text {
        let head = Text(verbatim: String(row.text.prefix(shown))).foregroundColor(LT.Color.text)
        guard shown < row.count else { return head.font(Font(row.font)) }
        let tail = Text(verbatim: String(row.text.dropFirst(shown))).foregroundColor(.clear)
        return (head + tail).font(Font(row.font))
    }
}

/// 问候语后面的光标。打完以后要闪 1.5 秒，每帧重画的只有这一小块。
private struct GreetingCaret: View {
    let mark: SwitchLine.Caret
    let isTyping: Bool
    let stage: ModeStage
    let place: ModeSwitch.Place

    var body: some View {
        let light = isTyping ? 1 : stage.blinks[place.rawValue]
        if light > 0 {
            RoundedRectangle(cornerRadius: SwitchLine.width / 2)
                .fill(LT.Color.text)
                .frame(width: SwitchLine.width, height: mark.height)
                .offset(x: mark.center.x - SwitchLine.width / 2, y: mark.center.y - mark.height / 2)
                .opacity(light)
        }
    }
}

/// 照着 `SwitchLine` 画：每截两层，里面 1 粗、颜色从头到尾渐暗，外面 2 粗、从头到尾渐透明，像彗星。
private struct SwitchLineArt: View {
    let line: SwitchLine

    var body: some View {
        Canvas { context, _ in
            if let trail = line.trail {
                let y = trail.center.y, x = trail.center.x
                var path = Path()
                path.move(to: CGPoint(x: x - trail.reach, y: y))
                path.addLine(to: CGPoint(x: x + trail.reach, y: y))
                let shading = GraphicsContext.Shading.linearGradient(
                    Gradient(stops: trail.stops.map { color($0, isGlow: false) }),
                    startPoint: CGPoint(x: x - trail.gradientReach, y: y), endPoint: CGPoint(x: x + trail.gradientReach, y: y))
                context.stroke(path, with: shading, style: StrokeStyle(lineWidth: SwitchLine.thin, lineCap: .round))
            }
            for strand in line.strands {
                draw(strand, in: context)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ strand: SwitchLine.Strand, in context: GraphicsContext) {
        var layer = context
        layer.opacity = strand.opacity
        var path = Path()
        path.addLines(strand.points)
        func style(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        guard !strand.stops.isEmpty else {
            layer.stroke(path, with: .color(LT.Color.text), style: style(SwitchLine.width))
            return
        }
        func shading(isGlow: Bool) -> GraphicsContext.Shading {
            .linearGradient(Gradient(stops: strand.stops.map { color($0, isGlow: isGlow) }),
                            startPoint: strand.start, endPoint: strand.end, options: [])
        }
        layer.stroke(path, with: shading(isGlow: false), style: style(SwitchLine.thin))
        layer.stroke(path, with: shading(isGlow: true), style: style(SwitchLine.width))
    }

    private func color(_ stop: SwitchLine.Stop, isGlow: Bool) -> Gradient.Stop {
        .init(color: Color(.sRGB, red: stop.gray / 255, green: stop.gray / 255, blue: stop.blue / 255, opacity: isGlow ? stop.glow : 1),
              location: stop.location)
    }
}

/// 两句问候语各多高（画布上的），中线能拉到哪要看它。
struct GreetingRoom: PreferenceKey {
    static let defaultValue: MidlinePage.Greeting? = nil
    static func reduce(value: inout MidlinePage.Greeting?, nextValue: () -> MidlinePage.Greeting?) { value = nextValue() ?? value }
}

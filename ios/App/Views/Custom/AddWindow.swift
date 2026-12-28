import SwiftUI
import LiveTransCore

/// 添加翻译卡的窗口（画板「自定义」第三台手机）：平时是接在卡叠下面的一小块，点它或者点 ＋ 就长成一整页。
/// 两边各一个轮子，左边我方、右边对方；转到哪一对，上面就换成哪张卡。两边不会一样：撞上了，另一边换成它让出来的那种。
@MainActor @Observable final class AddWheels {
    private(set) var mine: Int
    private(set) var theirs: Int
    /// 轮子画在哪（可以是小数、可以超出一圈）。
    var turn: [CGFloat]
    /// 屏幕上这一刻转到哪。还在转的时候 `turn` 已经是终点，手按上来要从这里接着算。
    @ObservationIgnored var drawn: [CGFloat]
    /// 常用的在前，和画板一样；没列到的排在后面。
    @ObservationIgnored let languages: [DialLanguage] = {
        let common = ["zh", "en", "hi", "es", "ar", "fr", "pt", "ru", "id", "de", "ja", "vi", "tr", "ko", "it", "th", "fil", "ms", "pl", "uk",
                      "my", "nl", "km", "el", "cs", "sv", "lo"]
        let first = common.compactMap { id in DialLanguage.all.first { $0.id == id || $0.id.hasPrefix(id + "-") } }
        return first + DialLanguage.all.filter { !first.contains($0) }
    }()
    @ObservationIgnored let isOpen: (DialLanguage) -> Bool
    /// 名字太长、折成两行的那几种。
    @ObservationIgnored private lazy var folded = languages.map { PairNameFit($0.displayName).text.contains("\n") }

    /// 停在正中的名字折成两行是 1，转开半格就回到 0。
    func twoLines(at position: CGFloat) -> CGFloat {
        let slot = position.rounded(), count = folded.count
        guard count > 0, folded[((Int(slot) % count) + count) % count] else { return 0 }
        return AddWindow.clamp(1 - 2 * abs(position - slot))
    }

    init(pairs: [CardPair], isOpen: @escaping (DialLanguage) -> Bool) {
        self.isOpen = isOpen
        let mine = languages.firstIndex(of: .chinese) ?? 0
        self.mine = mine
        theirs = mine
        turn = [CGFloat(mine), CGFloat(mine)]
        drawn = [CGFloat(mine), CGFloat(mine)]
        theirs = unused(pairs) ?? (languages.firstIndex(of: .english) ?? 1)
        turn[1] = CGFloat(theirs)
        drawn = turn
    }

    var pair: CardPair { CardPair(languages[mine], languages[theirs]) }
    var canUse: Bool { isOpen(languages[mine]) && isOpen(languages[theirs]) }

    func index(_ side: Int) -> Int { side == 0 ? mine : theirs }

    /// 右边第一种还没和左边配过卡的。
    private func unused(_ pairs: [CardPair]) -> Int? {
        languages.indices.first { index in
            index != mine && isOpen(languages[index]) && !pairs.contains { $0.matches(CardPair(languages[mine], languages[index])) }
        }
    }

    /// 打开窗口时，这一对已经有卡了：右边换一种没用过的。
    func refresh(_ pairs: [CardPair]) {
        guard pairs.contains(where: { $0.matches(pair) }), let next = unused(pairs) else { return }
        spin(1, to: nearest(next, from: turn[1]), speed: 0)
    }

    func nearest(_ index: Int, from position: CGFloat) -> CGFloat {
        let count = CGFloat(languages.count)
        var away = (CGFloat(index) - position).truncatingRemainder(dividingBy: count)
        if away > count / 2 { away -= count }
        if away < -count / 2 { away += count }
        return position + away
    }

    /// 停到 `position` 那一格。没开通的语言停不住，顺着手的方向走到下一种。
    func spin(_ side: Int, to position: CGFloat, speed: CGFloat) {
        let count = languages.count, way: CGFloat = position < turn[side] ? -1 : 1
        var stop = position.rounded()
        for _ in 0..<count where !isOpen(languages[wrap(stop)]) { stop += way }
        let next = wrap(stop), old = index(side)
        settle(side, stop, speed)
        if side == 0 { mine = next } else { theirs = next }
        guard mine == theirs, next != old else { return }
        let other = 1 - side
        if other == 0 { mine = old } else { theirs = old }
        settle(other, nearest(old, from: turn[other]), 0)
    }

    func swap() {
        let (left, right) = (mine, theirs)
        mine = right
        theirs = left
        settle(0, nearest(right, from: turn[0]), 0)
        settle(1, nearest(left, from: turn[1]), 0)
    }

    private func settle(_ side: Int, _ stop: CGFloat, _ speed: CGFloat) {
        let distance = stop - turn[side]
        guard !UIAccessibility.isReduceMotionEnabled else {
            withAnimation(.easeOut(duration: 0.2)) { turn[side] = stop }
            return
        }
        let start = abs(distance) > 0.01 ? Double(max(-30, min(30, speed / distance))) : 0
        withAnimation(.interpolatingSpring(mass: 1, stiffness: 190, damping: 25, initialVelocity: start)) { turn[side] = stop }
    }

    private func wrap(_ position: CGFloat) -> Int {
        let count = languages.count
        return ((Int(position.rounded()) % count) + count) % count
    }
}

/// `open` 从 0（小窗）到 1（占满），窗口里的东西都按它连续地变。两个数都是外面的弹簧一帧一帧给的。
struct AddWindow: View {
    var open: CGFloat
    /// 轮子跟在窗口后面一点点展开。
    var late: CGFloat
    let wheels: AddWheels
    /// 占满时多高。
    let fullHeight: CGFloat
    /// 这一对已经有卡，或者两边一样、没开通：打不了勾。
    let note: String?
    /// 刚打了勾：上面那张跟着窗口缩回去，交给卡叠里真的那张。
    let isSaving: Bool
    let onOpen: () -> Void
    let onPull: (CGFloat) -> Void
    let onRelease: (CGFloat) -> Void

    @Environment(\.settingsUnit) private var u
    @GestureState private var isPulling = false

    static let smallHeight: CGFloat = 272

    static func height(_ open: CGFloat, full: CGFloat) -> CGFloat {
        mix(smallHeight, full, clamp(open)) + max(0, open - 1) * 60
    }

    static func inset(_ open: CGFloat) -> CGFloat { mix(16, 8, clamp(open)) }

    var body: some View {
        let e = Self.clamp(open), height = Self.height(open, full: fullHeight), inset = Self.inset(open)
        let center = Self.mix(137, max(318, fullHeight - 277), e), shape = RoundedRectangle(cornerRadius: Self.mix(26, 47, e) * u, style: .continuous)
        let pose = WheelPose(open: open, late: late, center: center, height: height, unit: u)
        ZStack(alignment: .topLeading) {
            // 里面的按 393 宽摆，比窗口宽：放在 overlay 里，不把窗口撑大。
            shape.fill(LT.Color.card)
                .shadow(color: .black.opacity(0.34), radius: 9 * u, y: -6 * u)
            shape.fill(LT.Color.card)
                .overlay(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        WheelView(wheels: wheels, side: 0, pose: pose)
                        WheelView(wheels: wheels, side: 1, pose: pose)
                        marks(center: center)
                        swapKey(center: center)
                    }
                    .frame(width: 393 * u, height: height * u, alignment: .topLeading)
                    .offset(x: -inset * u)
                    .allowsHitTesting(open > 0.5)
                    .accessibilityHidden(open < 0.5)
                }
                .overlay(alignment: .top) {
                    // 顶边一线亮。
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.1), .white.opacity(0)], startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                        .frame(height: height * u)
                        .mask(alignment: .top) { Rectangle().frame(height: 47 * u) }
                        .allowsHitTesting(false)
                }
                .clipShape(shape)
            preview(inset: inset)
            // 一直留着：拉过一半就拿掉的话，收不到松手，窗口停在半路。
            if !UserDefaults.standard.bool(forKey: "LTOldHandle") { handle.allowsHitTesting(open > 0.5 || isPulling) }
            else if open > 0.5 { handle }
            if open < 0.3 {
                Button(action: onOpen) { Color.clear.contentShape(shape) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("添加翻译卡")
                    .accessibilityIdentifier("custom.window")
            }
        }
        .frame(width: (393 - 2 * inset) * u, height: height * u, alignment: .topLeading)
    }

    private func marks(center: CGFloat) -> some View {
        let shown = Double(Self.clamp(open * 5 - 4))
        return ZStack(alignment: .topLeading) {
            SideMark(wheels: wheels, side: 0, center: center, unit: u)
            SideMark(wheels: wheels, side: 1, center: center, unit: u)
            Text(note ?? " ")
                .font(LTFont.hanFixed(13 * u))
                .frame(width: 393 * u)
                .position(x: 196.5 * u, y: 194 * u)
                .opacity(note != nil && !isSaving && open > 0.95 ? 1 : 0)
                .animation(.easeOut(duration: 0.18), value: note)
        }
        .font(LTFont.hanFixed(12 * u))
        .foregroundStyle(LT.Color.secondary)
        .opacity(shown)
        .allowsHitTesting(false)
        .accessibilityHidden(note == nil)
    }

    private func swapKey(center: CGFloat) -> some View {
        Button { wheels.swap() } label: {
            FigmaIcon.swap(color: LT.Color.secondary, stroke: 1.77)
                .frame(width: 18 * u, height: 18 * u)
                .frame(width: 44 * u, height: 44 * u)
                .contentShape(Circle())
        }
        .buttonStyle(LTPressStyle())
        .accessibilityLabel("对调")
        .accessibilityIdentifier("custom.swap")
        .position(x: 196.5 * u, y: center * u)
    }

    /// 上面那张卡：窗口长大时从外面滑进来，缩回去时停在卡叠里自己的位置上。
    private func preview(inset: CGFloat) -> some View {
        let e = Self.clamp(open), k = isSaving ? e : Self.clamp(e / 0.55)
        return PairPreview(pair: wheels.pair)
            .scaleEffect(Self.mix(1, 0.92, k), anchor: .top)
            .offset(x: (16 - inset) * u, y: Self.mix(-52, 20, k) * u)
            .opacity(Double(Self.clamp((e - 0.1) / 0.4)) * (note != nil && !isSaving ? 0.4 : 1))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// 按住顶上往下拉，窗口跟着手指缩回去。
    private var handle: some View {
        Color.clear
            .frame(height: 200 * u)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .updating($isPulling) { _, pulling, _ in pulling = true }
                .onChanged { onPull($0.translation.height) }
                .onEnded { onRelease($0.velocity.height) })
            .onChange(of: isPulling) { _, isPulling in
                // 来电、系统弹窗打断了：没有「松手」，晚一点补上，窗口不停在半路。
                if !isPulling { afterCancel { if !self.isPulling { onRelease(0) } } }
            }
            .accessibilityHidden(true)
    }

    static func mix(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat { a + (b - a) * x }
    static func clamp(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
}

/// 换一对：旧的缩小往上退，新的从下面浮上来。
private struct PairPreview: View {
    let pair: CardPair
    @Environment(\.settingsUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 一开始就在的那张不用写。
    @State private var first: String?

    var body: some View {
        ZStack {
            PairCard(pair: pair, depth: .preview, writesIn: first != nil && first != pair.key)
                .id("\(pair.sourceLanguage)-\(pair.targetLanguage)")
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .offset(y: 46 * u).combined(with: .scale(scale: 0.96)).combined(with: .opacity)
                        .animation(.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.38)),
                    removal: .offset(y: -10 * u).combined(with: .scale(scale: 0.95)).combined(with: .opacity).animation(.easeOut(duration: 0.26))))
        }
        .onAppear { first = pair.key }
        .animation(.easeOut(duration: 0.38), value: pair.sourceLanguage + pair.targetLanguage)
    }
}

/// 正常松手时 `onEnded` 先走；等一小会儿它还没来，才算被系统打断。
@MainActor private func afterCancel(_ act: @escaping @MainActor () -> Void) {
    Task {
        try? await Task.sleep(for: .seconds(0.08))
        act()
    }
}

private struct WheelPose {
    let open: CGFloat
    let late: CGFloat
    let center: CGFloat
    let height: CGFloat
    let unit: CGFloat
}

/// 一个轮子：国旗和名字沿着大圆排，正中那个最大最亮。转起来只有这一块在动。
private struct WheelView: View {
    let wheels: AddWheels
    let side: Int
    let pose: WheelPose
    @State private var start: CGFloat?
    @GestureState private var isTurning = false

    private static let width: CGFloat = 174

    var body: some View {
        let u = pose.unit
        Springing(value: wheels.turn[side]) { position in
            let first = Int(position.rounded())
            let _ = (wheels.drawn[side] = position)
            ZStack(alignment: side == 0 ? .topTrailing : .topLeading) {
                Color.clear
                ForEach(first - 8 ... first + 8, id: \.self) { slot in label(slot, position) }
            }
            .frame(width: Self.width * u, height: pose.height * u)
            // 手指拨着转过一格才震，刚碰到、松手不算。
            .sensoryFeedback(.selection, trigger: first) { _, _ in start != nil }
        }
        .contentShape(Rectangle())
        .gesture(drag)
        .onChange(of: isTurning) { _, isTurning in
            guard !isTurning else { return }
            afterCancel {
                guard !self.isTurning, start != nil else { return }
                start = nil
                wheels.spin(side, to: wheels.turn[side], speed: 0)
            }
        }
        .offset(x: side == 0 ? 0 : 219 * u)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(side == 0 ? "我方语言" : "对方语言")
        .accessibilityValue(wheels.languages[wheels.index(side)].displayName)
        .accessibilityIdentifier(side == 0 ? "custom.wheel.mine" : "custom.wheel.theirs")
        .accessibilityAdjustableAction { direction in
            wheels.spin(side, to: wheels.turn[side].rounded() + (direction == .increment ? 1 : -1), speed: 0)
        }
    }

    private var gap: CGFloat { AddWindow.mix(42, 43.5, pose.late) }
    private var radius: CGFloat { AddWindow.mix(236, 600, pose.late) }

    /// 离正中越远的名字展开得越晚。
    private func unrolled(_ d: CGFloat) -> CGFloat {
        guard pose.late > 0 else { return 0 }
        let k = pose.late * 1.35 - 0.05 * abs(d)
        return k > 1 ? 1 + max(0, pose.late - 1) : max(0, k)
    }

    /// 正中附近的间隔拉开一点。
    private static func lens(_ d: CGFloat) -> CGFloat { d + 0.2 * tanh(d * 1.5) }

    @ViewBuilder private func label(_ slot: Int, _ position: CGFloat) -> some View {
        let count = wheels.languages.count, language = wheels.languages[((slot % count) + count) % count]
        let u = pose.unit, e = AddWindow.clamp(pose.open), d = CGFloat(slot) - position, out = unrolled(d)
        let gap = AddWindow.mix(42, 43.5, out), radius = AddWindow.mix(236, 600, out)
        let angle = Self.lens(d) * gap / radius, below = AddWindow.clamp(d)
        // 正中下面写着「我方」「对方」，下面那些让出 15。
        // 正中的名字折成两行时，下面再让开一点，上面也往上让。
        let two = wheels.twoLines(at: position), room = 15 * below * below * (3 - 2 * below) * (1 + 0.47 * two) - 5 * two * AddWindow.clamp(-d)
        let y = pose.center + radius * sin(angle) + room * e
        let near = max(0, 1 - abs(d)), m = near * near * (3 - 2 * near)
        let top = (y - AddWindow.mix(10, 204, e)) / AddWindow.mix(52, 96, e), bottom = (pose.height - 6 - y) / AddWindow.mix(50, 104, e)
        let fade = pow(AddWindow.clamp(1 - abs(d) / AddWindow.mix(3.3, 7.6, AddWindow.clamp(pose.late))), 1.1) * AddWindow.clamp(top) * AddWindow.clamp(bottom)
        if fade > 0.01 {
            let name = PairNameFit(language.displayName)
            HStack(spacing: 8 * u) {
                StatsFlag(code: language.id, size: 22 * u).saturation(m > 0.5 ? 1 : 0.8)
                Text(name.text)
                    .font(LTFont.hanFixed(name.size * u, m > 0.5 ? .bold : .regular))
                    .foregroundStyle(LT.Color.text)
                    .lineLimit(2)
                    .fixedSize()
            }
            .frame(height: 52 * u)
            .scaleEffect(AddWindow.mix(0.78, 0.88, out) * (1 + 0.12 * m), anchor: side == 0 ? .trailing : .leading)
            .rotationEffect(.radians(Double(side == 0 ? angle : -angle)), anchor: side == 0 ? .trailing : .leading)
            .offset(x: (side == 0 ? -12 - radius * (1 - cos(angle)) : 12 + radius * (1 - cos(angle))) * u, y: (y - 26) * u)
            .opacity(Double(fade * (0.7 + 0.3 * m)) * (wheels.isOpen(language) ? 1 : 0.3))
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTurning) { _, turning, _ in turning = true }
            .onChanged { value in
                let from = start ?? wheels.drawn[side]
                if start == nil { start = from }
                wheels.turn[side] = from - value.translation.height / pose.unit / gap
            }
            .onEnded { value in
                let from = start ?? wheels.turn[side]
                start = nil
                if abs(value.translation.height) < 5 {
                    // 点哪个就转到哪个，按手指落下时眼前的位置算。
                    let y = value.startLocation.y / pose.unit - pose.center
                    let spots = (-8...8).map { from.rounded() + CGFloat($0) }
                    let hit = spots.min { abs(place($0 - from) - y) < abs(place($1 - from) - y) } ?? from
                    wheels.spin(side, to: hit, speed: 0)
                } else {
                    let speed = max(-14, min(14, -value.velocity.height / pose.unit / gap))
                    wheels.spin(side, to: wheels.turn[side] + speed * 0.24, speed: speed)
                }
            }
    }

    private func place(_ d: CGFloat) -> CGFloat { radius * sin(Self.lens(d) * gap / radius) + (d > 0 ? 15 : 0) }
}

/// 轮子上的长名字：放不下就折成两行，再放不下才缩小。
/// 正中名字底下的「我方」「对方」：名字折成两行时往下让 7。单独一小块，转轮子时只有它跟着重画。
private struct SideMark: View {
    let wheels: AddWheels
    let side: Int
    let center: CGFloat
    let unit: CGFloat

    var body: some View {
        Text(side == 0 ? "我方" : "对方")
            .frame(width: (side == 0 ? 162 : 140) * unit, alignment: side == 0 ? .trailing : .leading)
            .position(x: (side == 0 ? 81 : 331) * unit, y: (center + 20.5 + 7 * wheels.twoLines(at: wheels.turn[side])) * unit)
    }
}

private struct PairNameFit {
    var text: String
    var size: CGFloat = 19
    private static let room: CGFloat = 112

    init(_ name: String) {
        text = name
        guard PairCard.width(name, 19) > Self.room else { return }
        text = PairCard.split(name)
        let most: CGFloat = text == name ? 19 : 16
        size = max(14, min(most, most * Self.room / PairCard.width(text, most)))
    }
}

import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import LiveTransCore

/// 翻译卡叠：最上面那张是默认，完整露着；其余的插在下面，各露一条。
/// 点一张换成默认；按住再拖换顺序；左滑露出删除，滑到底直接删（画板「自定义」第二台手机）。
/// 只有一条动画表达式管每张卡的位置，手指动的时候别的卡不重画。
struct CardDeck: View {
    let pairs: [CardPair]
    /// 后面接着添加窗口：最后一张也只露一条。
    let hasWindow: Bool
    let onArrange: ([CardPair]) -> Void
    let onRemove: (CardPair) -> Void
    /// 手指正拖着一张：外面别让弹窗跟着往下走。
    @Binding var isBusy: Bool
    /// 往下拖过了头：下面的窗口跟着让出这么多。
    @Binding var push: CGFloat

    @Environment(\.settingsUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 拖着的时候先在这里排，松手才存。
    @State private var draft: [CardPair]?
    @State private var lifted: Lift?
    /// 点了一张，正飞去最上面：途中的前后还按原来的。
    @State private var flying: (key: String, level: Double)?
    @State private var swipe: Swipe?
    /// 手指刚按下、还没拿起来的那一张：先往上拱一点。
    @State private var pressed: String?
    /// 停在左滑露出删除的那一张。
    @State private var open: String?
    @State private var gone: [Gone] = []
    /// 打开这一页时，卡从底下升上来。
    @State private var hasRisen = false
    @State private var isRising = false
    @State private var liftTicks = 0
    @State private var slotTicks = 0
    @State private var deleteTicks = 0
    /// 左滑过了松手就删的那条线。
    @State private var farTicks = 0

    private struct Lift: Equatable {
        let key: String
        let start: CGFloat
        var move: CGSize
    }

    private struct Swipe: Equatable {
        let key: String
        let start: CGFloat
        var x: CGFloat
        var isFar: Bool { x < Self.far }
        /// 已经震过了：要往回退 8 才算退出来，停在线上手抖不反复震。删不删只看 `isFar`。
        var isPast = false

        static let far: CGFloat = -190

        /// 刚滑过线时返回 true。
        mutating func pull(to x: CGFloat) -> Bool {
            self.x = x
            let was = isPast
            isPast = x < Self.far + (was ? 8 : 0)
            return isPast && !was
        }
    }

    /// 每张卡这一刻横着画到哪，不触发重画：还在弹的时候手按上来，从这里接着跟。
    @State private var drawn = Drawn()

    private final class Drawn { var x: [String: CGFloat] = [:] }

    private struct Gone: Equatable, Identifiable {
        let pair: CardPair
        let slot: Int
        var x: CGFloat
        /// 减弱动态效果：不飞走，原地淡掉。
        var isFaded = false
        var id: String { pair.key }
    }

    /// 截图用：`custom-swipe-28` 第二张停在左滑 28 的样子。
    private static let frozen: CGFloat = {
        guard let name = LaunchScreen.name, name.hasPrefix("custom-swipe-") else { return 0 }
        return CGFloat(Int(name.dropFirst("custom-swipe-".count)) ?? 0)
    }()

    static func y(_ slot: Int) -> CGFloat { slot == 0 ? 0 : 180 + CGFloat(slot - 1) * PairCard.peek }

    private var order: [CardPair] { draft ?? pairs }
    private var height: CGFloat { hasWindow ? Self.y(order.count) : Self.y(order.count - 1) + PairCard.size.height }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(gone) { item in
                card(item.pair, slot: item.slot, x: item.x).allowsHitTesting(false).accessibilityHidden(true)
                    .opacity(item.isFaded ? 0 : 1)
                    .animation(.easeOut(duration: 0.2), value: item.isFaded)
            }
            ForEach(Array(order.enumerated()), id: \.element.key) { slot, pair in
                card(pair, slot: slot, x: offset(pair.key))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(label(pair, slot))
                    .accessibilityAddTraits(slot == 0 ? [.isButton, .isSelected] : .isButton)
                    .accessibilityHint(slot == 0 ? "打开 App 就用它" : "轻点两下设为默认")
                    .accessibilityIdentifier("custom.card.\(pair.sourceLanguage)-\(pair.targetLanguage)")
                    .accessibilityAction { first(pair.key) }
                    .accessibilityActions {
                        if slot > 0 { Button("上移") { move(pair.key, by: -1) } }
                        if slot < order.count - 1 { Button("下移") { move(pair.key, by: 1) } }
                        if order.count > 1 { Button("删除") { remove(pair.key) } }
                    }
            }
            // 每张卡有自己的前后：接手指的这一层要排在最前，飞起来的那张也盖不住它。
            DeckTouch(canSwipe: { order.count > 1 && key(at: $0) != nil }, onTap: tap, onPress: press, onLift: lift, onMove: drag, onDrop: drop,
                      onSwipe: swipe(from:), onSwipeMove: swipeMoved, onSwipeEnd: swipeEnded)
                .accessibilityHidden(true)
                .zIndex(1000)
        }
        .frame(width: PairCard.size.width * u, height: height * u, alignment: .topLeading)
        .feel(.lifted, trigger: liftTicks)
        .feel(.dial, trigger: slotTicks)
        .feel(.past, trigger: farTicks)
        .feel(.deleted, trigger: deleteTicks)
        .onAppear {
            guard !hasRisen else { return }
            hasRisen = LaunchScreen.name != nil || reduceMotion
            guard !hasRisen else { return }
            isRising = true
            // 先摆在底下，下一帧再升，才有得动。
            DispatchQueue.main.async { hasRisen = true }
            Task {
                try? await Task.sleep(for: .seconds(0.9))
                isRising = false
            }
        }
        .onChange(of: pairs) { _, now in
            guard let lifted else { return draft = nil }
            guard let from = now.firstIndex(where: { $0.key == lifted.key }) else {
                // 手里这张在别处删掉了。
                self.lifted = nil
                draft = nil
                return
            }
            // 手里这张留在现在的格子上，其余的照新的排。
            let slot = draft?.firstIndex { $0.key == lifted.key } ?? from
            var next = now
            next.insert(next.remove(at: from), at: min(slot, now.count - 1))
            draft = next
        }
        .onChange(of: lifted != nil || swipe != nil) { _, busy in isBusy = busy }
        .onChange(of: over) { _, over in
            if over > 0 { push = over } else { withAnimation(.easeOut(duration: 0.2)) { push = 0 } }
        }
    }

    private func label(_ pair: CardPair, _ slot: Int) -> String {
        guard let two = pair.languages else { return "" }
        return "\(two.source.displayName)和\(two.target.displayName)" + (slot == 0 ? "，默认" : "")
    }

    private func offset(_ key: String) -> CGFloat {
        if let swipe, swipe.key == key { return swipe.x }
        if Self.frozen > 0, order.dropFirst().first?.key == key { return -Self.frozen }
        return open == key ? -64 : 0
    }

    /// 拿着的那张比最后一格还低多少。
    private var over: CGFloat {
        guard let lifted else { return 0 }
        return max(0, pulled(lifted.start + lifted.move.height) - Self.y(order.count - 1))
    }

    // MARK: - 画一张

    private func card(_ pair: CardPair, slot: Int, x: CGFloat) -> some View {
        let isLifted = lifted?.key == pair.key, move = isLifted ? lifted?.move ?? .zero : .zero
        // 飞上去的那张和拿在手里的一样：浮起来、影子往下。
        let isUp = isLifted || flying?.key == pair.key, isPressed = pressed == pair.key && !isUp
        let spread = order.count > 1 ? CGFloat(slot) / CGFloat(order.count - 1) * over * 0.8 : 0
        let rest = Self.y(slot) + spread - (isPressed && slot > 0 ? 8 : 0)
        let y = hasRisen ? (isLifted ? pulled((lifted?.start ?? 0) + move.height) : rest) : height - 26 + CGFloat(slot) * 10
        let level = flying?.key == pair.key ? flying?.level ?? 0 : Double(slot * 10 + (isLifted ? 5 : 0))
        return Springing(value: x) { x in
            let _ = (drawn.x[pair.key] = x)
            ZStack(alignment: .topLeading) {
                if x < -0.5 {
                    DeleteBlob(pull: -x, center: slot > 0 ? 30 : 84, paper: Color(hex: CardArt.palette(CardArt.language(of: pair)).paper))
                }
                PairCard(pair: pair, isDefault: slot == 0, depth: isUp ? .lifted : .rest)
                    .offset(x: x * u)
            }
            // 左滑时，被下一张盖着的那一截不从左边露出来。
            .clipShape(SwipeWindow(isCut: x < -0.5 && slot > 0 && !isLifted, unit: u))
            .edgeBlurred()
        }
        // 手指按着时就在手指底下，松手才弹。
        .animation(swipe?.key == pair.key ? nil : reduceMotion ? .easeOut(duration: 0.2) : .interpolatingSpring(stiffness: 320, damping: 32), value: x)
        .scaleEffect(isUp ? 1.02 : isPressed ? 0.992 : hasRisen ? 1 : 0.965)
        .rotationEffect(.degrees(isLifted ? move.width * 0.22 * 0.028 : 0))
        .offset(x: move.width * 0.22 * u, y: y * u)
        .animation(isLifted ? .interactiveSpring(response: 0.12, dampingFraction: 0.9) : settle(slot, flies: flying?.key == pair.key), value: y)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .interpolatingSpring(stiffness: 380, damping: 28), value: isUp)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .interpolatingSpring(stiffness: 380, damping: 28), value: isPressed)
        .zIndex(level)
        .transition(.identity)
    }

    private func settle(_ slot: Int, flies: Bool) -> Animation? {
        if reduceMotion { return .easeOut(duration: 0.2) }
        if flies { return .interpolatingSpring(stiffness: 230, damping: 24) }
        // 离让位的那一格越远，晚一点点再动；刚打开时从上到下一张张升。
        let wait: Double
        if isRising {
            // 从底下升上来走得远，按平时那根弹簧会冲过头，盖住上面的「翻译卡」：这一下收得紧些，到了就停。
            return .interpolatingSpring(stiffness: 300, damping: 34).delay(0.1 + Double(slot) * 0.045)
        } else if let key = lifted?.key ?? flying?.key, let to = order.firstIndex(where: { $0.key == key }) {
            wait = min(0.09, Double(abs(slot - to)) * 0.022)
        } else {
            wait = 0
        }
        return .interpolatingSpring(stiffness: 300, damping: 26).delay(wait)
    }

    /// 拖过头越拉越紧。
    private func pulled(_ y: CGFloat) -> CGFloat {
        let last = Self.y(order.count - 1)
        if y > last { return last + 70 * (1 - exp(-(y - last) / 160)) }
        if y < -40 { return -40 - 60 * (1 - exp((y + 40) / 140)) }
        return y
    }

    // MARK: - 手指

    private func slot(at point: CGPoint) -> Int? {
        let y = point.y / u
        guard y >= 0, y < height, !order.isEmpty else { return nil }
        if y < 180 { return 0 }
        return min(order.count - 1, 1 + Int((y - 180) / PairCard.peek))
    }

    private func key(at point: CGPoint) -> String? { slot(at: point).map { order[$0].key } }

    private func tap(_ point: CGPoint) {
        guard let slot = slot(at: point) else { return }
        let key = order[slot].key
        if open == key, point.x / u > PairCard.size.width - 64 { return remove(key) }
        if open != nil {
            open = nil
            return
        }
        if slot > 0 { first(key) }
    }

    private func first(_ key: String) {
        guard let slot = order.firstIndex(where: { $0.key == key }), slot > 0 else { return }
        open = nil
        slotTicks += 1
        flying = (key, Double(slot * 10 + 5))
        var next = order
        next.insert(next.remove(at: slot), at: 0)
        onArrange(next)
        Task {
            // 快到位了再排到最底下那一层，途中不被别的卡盖住。
            try? await Task.sleep(for: .seconds(0.34))
            if flying?.key == key { flying = nil }
        }
    }

    private func move(_ key: String, by step: Int) {
        guard let slot = order.firstIndex(where: { $0.key == key }), order.indices.contains(slot + step) else { return }
        var next = order
        next.swapAt(slot, slot + step)
        onArrange(next)
    }

    private func press(_ point: CGPoint?) {
        guard let point else { return pressed = nil }
        if open == nil { pressed = key(at: point) }
    }

    private func lift(_ point: CGPoint) {
        pressed = nil
        guard open == nil, let slot = slot(at: point) else { return }
        liftTicks += 1
        draft = order
        lifted = Lift(key: order[slot].key, start: Self.y(slot), move: .zero)
    }

    private func drag(_ move: CGSize) {
        guard var lift = lifted, var next = draft else { return }
        lift.move = CGSize(width: move.width / u, height: move.height / u)
        lifted = lift
        let y = lift.start + lift.move.height
        let to = y < 90 ? 0 : max(1, min(next.count - 1, 1 + Int(((y - 180) / PairCard.peek).rounded())))
        guard next.count > 1, let from = next.firstIndex(where: { $0.key == lift.key }), from != to else { return }
        next.insert(next.remove(at: from), at: to)
        draft = next
        slotTicks += 1
    }

    private func drop() {
        guard lifted != nil else { return }
        lifted = nil
        guard let next = draft else { return }
        if next != pairs { onArrange(next) } else { draft = nil }
    }

    private func swipe(from point: CGPoint) {
        guard let key = key(at: point) else { return }
        pressed = nil
        // 手机忙的时候先当成按住拿起来了，才看到手指早就划走：放下，照滑动算。
        if lifted != nil { (lifted, draft) = (nil, nil) }
        if open != key { open = nil }
        let start = drawn.x[key] ?? (open == key ? -64 : 0)
        swipe = Swipe(key: key, start: start, x: start)
    }

    private func swipeMoved(_ distance: CGFloat) {
        guard var next = swipe else { return }
        let x = next.start + distance / u
        if next.pull(to: x > 0 ? x * 0.12 : x) { farTicks += 1 }
        swipe = next
    }

    /// 来电、切走 App 打断的不是松手：滑过线了也不删，弹回去。
    private func swipeEnded(isCancelled: Bool) {
        guard let last = swipe else { return }
        swipe = nil
        if isCancelled {
            open = nil
        } else if last.isFar {
            // 滑过线那下已经震过了。
            remove(last.key, from: last.x, isFelt: false)
        } else {
            open = last.x < -32 ? last.key : nil
        }
    }

    private func remove(_ key: String, from x: CGFloat = -64, isFelt: Bool = true) {
        guard order.count > 1, let slot = order.firstIndex(where: { $0.key == key }) else { return }
        if isFelt { deleteTicks += 1 }
        open = nil
        let pair = order[slot]
        gone.append(Gone(pair: pair, slot: slot, x: x))
        onRemove(pair)
        DispatchQueue.main.async {
            guard let index = gone.firstIndex(where: { $0.id == key }) else { return }
            if reduceMotion { gone[index].isFaded = true } else { gone[index].x = -430 }
        }
        Task {
            try? await Task.sleep(for: .seconds(0.45))
            gone.removeAll { $0.id == key }
            drawn.x[key] = nil
        }
    }
}

/// 只在左滑时裁：卡片以外左边那一条，只留露出来的 52。
private struct SwipeWindow: Shape {
    let isCut: Bool
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        let all = CGRect(x: -520 * unit, y: -40 * unit, width: 1400 * unit, height: rect.height + 90 * unit)
        guard isCut else { return Path(all) }
        var path = Path(CGRect(x: 0, y: -40 * unit, width: 880 * unit, height: rect.height + 90 * unit))
        path.addRect(CGRect(x: -520 * unit, y: -40 * unit, width: 520 * unit, height: (PairCard.peek + 40) * unit))
        return path
    }
}

/// 左滑时从卡片右边缘长出来的红色圆：先和卡片连着，拉过 48 开始离开，中间拉细、断开。
private struct DeleteBlob: View {
    let pull: CGFloat
    let center: CGFloat
    let paper: Color
    @Environment(\.settingsUnit) private var u

    var body: some View {
        let gap = pull < 48 ? -1.5 + 5.5 * clamp((pull - 14) / 26) : min(20, pull - 44)
        let width = max(0, pull - gap), height = min(44, width)
        // 颜色从卡片的底色过到红色，两者隔得越开过得越快。
        let red = PairCard.size.width - width + 8 * clamp((15 - gap) / 9), from = PairCard.size.width - pull
        ZStack(alignment: .topLeading) {
            if gap < 19 {
                shade(from, red, in: Self.neck.minX, Self.neck.width)
                    .mask { melt(CGRect(x: PairCard.size.width - width, y: center - height / 2, width: width, height: height)) }
                    .frame(width: Self.neck.width * u, height: Self.neck.height * u)
                    .offset(x: Self.neck.minX * u, y: Self.neck.minY * u)
            }
            circle(width, height, shade(from, red, in: PairCard.size.width - width, max(1, width)))
        }
        .frame(width: PairCard.size.width * u, height: PairCard.size.height * u, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    /// 只在卡片右边这一块里画连着的那一段。
    private static let neck = CGRect(x: 262, y: -8, width: 112, height: 150)
    private static let edge = SVGPath.parse("M250 0L331 0C333.66 0 336.21 1.06 338.1 2.9L358.1 22.9C359.95 24.79 361 27.34 361 30L361 150C361 159.94 352.94 168 343 168L250 168Z")

    private func shade(_ from: CGFloat, _ to: CGFloat, in left: CGFloat, _ width: CGFloat) -> LinearGradient {
        LinearGradient(colors: [paper, LT.Color.danger], startPoint: UnitPoint(x: (from - left) / width, y: 0.5),
                       endPoint: UnitPoint(x: (to - left) / width, y: 0.5))
    }

    /// 卡片的边和圆一起糊开再收紧，挨得近就连成一片。
    private func melt(_ blob: CGRect) -> some View {
        Canvas { context, _ in
            context.addFilter(.alphaThreshold(min: 0.5, color: .white))
            context.addFilter(.blur(radius: 7 * u))
            context.drawLayer { layer in
                layer.scaleBy(x: u, y: u)
                layer.translateBy(x: -Self.neck.minX, y: -Self.neck.minY)
                layer.fill(Path(roundedRect: blob, cornerRadius: blob.height / 2), with: .color(.white))
                layer.fill(Self.edge.applying(CGAffineTransform(translationX: -pull, y: 0)), with: .color(.white))
            }
        }
    }

    private func circle(_ width: CGFloat, _ height: CGFloat, _ fill: LinearGradient) -> some View {
        FigmaIcon.Stroke(draws: ["M3 6L21 6", "M19 6L19 20C19 21 18 22 17 22L7 22C6 22 5 21 5 20L5 6", "M8 6L8 4C8 3 9 2 10 2L14 2C15 2 16 3 16 4L16 6",
                                 "M10 11L10 17", "M14 11L14 17"], viewBox: CGSize(width: 24, height: 24), stroke: 2.22, color: .white)
            .frame(width: 20 * u, height: 20 * u)
            .scaleEffect(0.5 + 0.5 * clamp((pull - 22) / 30))
            .scaleEffect(pull > 190 ? 1.2 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pull > 190)
            .opacity(Double(clamp((pull - 26) / 20)))
            .frame(width: width * u, height: height * u)
            .background {
                Capsule(style: .circular).fill(Color(hex: 0x9D988C)).offset(y: 1.3 * u)
                Capsule(style: .circular).fill(fill)
            }
            .offset(x: (PairCard.size.width - width) * u, y: (center - height / 2) * u)
    }

    private func clamp(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
}

/// 卡叠的手指：点、按住再拖、横着滑，三种分得开，竖着划照样滚页面。
/// SwiftUI 的手势在滚动页里抢不过系统，竖划会带动卡片，所以用 UIKit 的三个识别器。
private struct DeckTouch: UIViewRepresentable {
    let canSwipe: (CGPoint) -> Bool
    let onTap: (CGPoint) -> Void
    /// 刚按下在哪；松开或者动了是 nil。
    let onPress: (CGPoint?) -> Void
    let onLift: (CGPoint) -> Void
    let onMove: (CGSize) -> Void
    let onDrop: () -> Void
    let onSwipe: (CGPoint) -> Void
    let onSwipeMove: (CGFloat) -> Void
    /// 被系统打断的给 true。
    let onSwipeEnd: (Bool) -> Void

    /// 按住这么久拿起来。
    private static let hold = 0.24

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let hand = context.coordinator
        let press = UILongPressGestureRecognizer(target: hand, action: #selector(Coordinator.press))
        press.minimumPressDuration = Self.hold
        press.allowableMovement = 8
        let pan = CardSwipe(target: hand, action: #selector(Coordinator.pan))
        pan.maximumNumberOfTouches = 1
        pan.delegate = hand
        pan.hold = press
        pan.dropsStrays = true
        view.addGestureRecognizer(UITapGestureRecognizer(target: hand, action: #selector(Coordinator.tap)))
        view.addGestureRecognizer(press)
        view.addGestureRecognizer(pan)
        // 只看有没有按着，不占手势：点、拖、滚动照常。
        let touch = UILongPressGestureRecognizer(target: hand, action: #selector(Coordinator.touchDown))
        touch.minimumPressDuration = 0.06
        touch.allowableMovement = 8
        touch.cancelsTouchesInView = false
        touch.delegate = hand
        hand.down = touch
        view.addGestureRecognizer(touch)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.touch = self }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var touch: DeckTouch
        private var start = CGPoint.zero
        weak var down: UIGestureRecognizer?
        #if DEBUG
        private lazy var log = DeckLog()
        #endif
        private var downAt = CGPoint.zero
        private var isSwiping = false

        init(_ touch: DeckTouch) { self.touch = touch }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            // 系统的「点」容许挪 45 左右。手机忙的时候，在红圆上划一下、按住再松开，都会先当成点，把卡删掉：再核对一遍。
            let point = gesture.location(in: gesture.view)
            TapGuard.tap(within: DeckTouch.hold + 0.06) { [self] in
                note("点", gesture)
                touch.onTap(point)
            }
        }

        private func note(_ name: String, _ gesture: UIGestureRecognizer) {
            #if DEBUG
            log.note(name, gesture)
            #endif
        }

        @objc func press(_ gesture: UILongPressGestureRecognizer) {
            // 卡片会动，位置从窗口量。
            let point = gesture.location(in: nil)
            if gesture.state != .changed { note(gesture.state == .began ? "拿起" : "放下", gesture) }
            switch gesture.state {
            case .began:
                start = point
                touch.onLift(gesture.location(in: gesture.view))
            case .changed: touch.onMove(CGSize(width: point.x - start.x, height: point.y - start.y))
            case .ended:
                touch.onMove(CGSize(width: point.x - start.x, height: point.y - start.y))
                touch.onDrop()
            case .cancelled, .failed: touch.onDrop()
            default: break
            }
        }

        @objc func touchDown(_ gesture: UILongPressGestureRecognizer) {
            let point = gesture.location(in: nil)
            switch gesture.state {
            case .began:
                downAt = point
                touch.onPress(gesture.location(in: gesture.view))
            case .changed: if hypot(point.x - downAt.x, point.y - downAt.y) > 6 { touch.onPress(nil) }
            default: touch.onPress(nil)
            }
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            gesture === down || (gesture as? CardSwipe)?.hold === other
        }

        @objc func pan(_ gesture: CardSwipe) {
            if gesture.state != .changed { note(gesture.state == .began ? "滑" : "滑完\(Int(gesture.pull))", gesture) }
            switch gesture.state {
            case .began: begin(gesture)
            case .changed: touch.onSwipeMove(gesture.pull)
            case .ended:
                // 滑得快的时候，最后一段和松手会并成一次送来：不读这一下，滑过线了也不删。
                // 整个滑动一次送来时，开始那一下可能没有单独来。
                if !isSwiping { begin(gesture) }
                touch.onSwipeMove(gesture.pull)
                end()
            case .cancelled, .failed: end(isCancelled: true)
            default: break
            }
        }

        private func begin(_ gesture: CardSwipe) {
            isSwiping = true
            touch.onSwipe(gesture.start)
            touch.onSwipeMove(gesture.pull)
        }

        private func end(isCancelled: Bool = false) {
            isSwiping = false
            touch.onSwipeEnd(isCancelled)
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let swipe = gesture as? CardSwipe else { return true }
            return swipe.isSideways && !swipe.isHeld && touch.canSwipe(swipe.start)
        }
    }
}

/// 左右滑卡片、翻月历和日程。系统的位移从「认出是滑动」那一点才开始数，滑得快或手机正忙时，前面那一大段就丢了：
/// 手指明明滑过了删除线，松手卡片却弹回去。这里从手指按下的地方量。
final class CardSwipe: UIPanGestureRecognizer {
    /// 按下的地方，按这叠卡片的坐标。
    private(set) var start = CGPoint.zero
    private var finger: UITouch?
    /// 按下和现在，都按窗口的坐标。
    private var down = CGPoint.zero
    private var now = CGPoint.zero
    /// 认出滑动之前允许的那一点挪动不算进去，慢慢滑时卡片不会跳一下。
    private var slack: CGFloat?

    private static let slop: CGFloat = 10

    /// 卡叠才开：滑到一半松手没送到，下一次点按会接在后面，像一步滑过了删除线。认出来就作废，弹回去，不删。
    /// 翻页的不用管，翻错了翻回来就是。
    var dropsStrays = false
    private var gap: TouchGap?

    private var way: CGPoint { CGPoint(x: now.x - down.x, y: now.y - down.y) }

    var isSideways: Bool { abs(way.x) > abs(way.y) }

    /// 同一根手指「按住」归谁认。按住只看计时器：手机一忙，时间到了还没看到手指早就划走，会先当成按住。
    weak var hold: UILongPressGestureRecognizer?
    /// 离开按下的地方是按下以后多久，照触摸自己记的时间。
    private var downAt: TimeInterval = 0
    private var leftAfter: TimeInterval?

    /// 真的按住了才动的，不算滑。
    var isHeld: Bool {
        guard let hold, [.began, .changed, .ended].contains(hold.state) else { return false }
        return (leftAfter ?? .infinity) >= hold.minimumPressDuration
    }

    /// 横着滑了多远。
    var pull: CGFloat {
        let slack = slack ?? max(-Self.slop, min(Self.slop, way.x))
        self.slack = slack
        return way.x - slack
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if finger == nil, let touch = touches.first {
            finger = touch
            start = touch.location(in: view)
            down = touch.location(in: nil)
            now = down
            (downAt, leftAfter) = (touch.timestamp, nil)
            gap = dropsStrays ? TouchGap(x: Double(down.x), y: Double(down.y), at: touch.timestamp) : nil
            #if DEBUG
            DeckLog.stall()
            #endif
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        follow(touches, event)
        if breaks() { return }
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        follow(touches, event)
        if breaks() { return }
        // 手机忙的时候整个滑动一次送到，到松手系统还没认出来：滑过的距离够了就照样算。
        if state == .possible, let finger, touches.contains(finger), abs(way.x) > Self.slop, isSideways, !isHeld { state = .began }
        super.touchesEnded(touches, with: event)
    }

    override func reset() {
        super.reset()
        finger = nil
        slack = nil
        gap = nil
    }

    /// 滑到一半接上了别的点按：和被系统打断一样收场。
    private func breaks() -> Bool {
        guard gap?.isBroken == true else { return false }
        if state == .began || state == .changed { state = .cancelled }
        return state == .cancelled
    }

    private func follow(_ touches: Set<UITouch>, _ event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        now = finger.location(in: nil)
        #if DEBUG
        if finger.phase == .ended { now.x -= DeckLog.leap }
        #endif
        // 几段并成一次送来时，里面每一段的时间都还在。
        let steps = event.coalescedTouches(for: finger) ?? [finger]
        if gap != nil {
            for step in steps {
                let place = step.location(in: nil)
                gap?.move(x: Double(place.x), y: Double(place.y), at: step.timestamp)
            }
            gap?.move(x: Double(now.x), y: Double(now.y), at: finger.timestamp)
        }
        guard leftAfter == nil else { return }
        let left = steps.first { hypot($0.location(in: nil).x - down.x, $0.location(in: nil).y - down.y) > Self.slop }
        leftAfter = left.map { $0.timestamp - downAt }
    }
}

#if DEBUG
/// 只给界面测试看（`-LTDeckLog YES`）：卡叠上的手指被认成了什么，读屏元素 debug.deck，像「拿起@120 放下@131 滑@131 滑完-240@140」，毫秒。
/// `-LTDeckStall 0.5`：手指一按下，App 先卡这么久再往下处理。
/// `-LTDeckLeap 200`：松手那一步往左多挪这么远（启动参数的值不能以「-」开头，会被当成另一个参数名），像松手没送到、下一次点按接在了后面。
@MainActor final class DeckLog {
    static let leap = CGFloat(UserDefaults.standard.double(forKey: "LTDeckLeap"))
    private let spot = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    private var beats: [String] = []

    func note(_ name: String, _ gesture: UIGestureRecognizer) {
        guard UserDefaults.standard.bool(forKey: "LTDeckLog"), let window = gesture.view?.window else { return }
        if spot.superview == nil {
            spot.isAccessibilityElement = true
            spot.accessibilityIdentifier = "debug.deck"
            spot.isUserInteractionEnabled = false
            window.addSubview(spot)
        }
        beats.append("\(name)@\(Int(CACurrentMediaTime() * 1000) % 1_000_000)")
        spot.accessibilityValue = beats.suffix(24).joined(separator: " ")
    }

    static func stall() {
        let seconds = UserDefaults.standard.double(forKey: "LTDeckStall")
        guard seconds > 0 else { return }
        // 按下这一下先处理完再卡：计时器已经在走了。
        RunLoop.main.perform(inModes: [.common]) { Thread.sleep(forTimeInterval: seconds) }
    }
}
#endif

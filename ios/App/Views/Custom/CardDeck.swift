import SwiftUI
import UIKit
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

    @Environment(\.settingsUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 拖着的时候先在这里排，松手才存。
    @State private var draft: [CardPair]?
    @State private var lifted: Lift?
    /// 点了一张，正飞去最上面：途中的前后还按原来的。
    @State private var flying: (key: String, level: Double)?
    @State private var swipe: Swipe?
    /// 停在左滑露出删除的那一张。
    @State private var open: String?
    @State private var gone: [Gone] = []
    /// 打开这一页时，卡从底下升上来。
    @State private var hasRisen = false
    @State private var liftTicks = 0
    @State private var slotTicks = 0
    @State private var deleteTicks = 0

    private struct Lift: Equatable {
        let key: String
        let start: CGFloat
        var move: CGSize
    }

    private struct Swipe: Equatable {
        let key: String
        let start: CGFloat
        var x: CGFloat
        var isFar: Bool { x < -190 }
    }

    private struct Gone: Equatable, Identifiable {
        let pair: CardPair
        let slot: Int
        var x: CGFloat
        var id: String { pair.key }
    }

    static func y(_ slot: Int) -> CGFloat { slot == 0 ? 0 : 180 + CGFloat(slot - 1) * PairCard.peek }

    private var order: [CardPair] { draft ?? pairs }
    private var height: CGFloat { hasWindow ? Self.y(order.count) : Self.y(order.count - 1) + PairCard.size.height }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(gone) { item in
                card(item.pair, slot: item.slot, x: item.x).allowsHitTesting(false).accessibilityHidden(true)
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
            DeckTouch(canSwipe: { order.count > 1 && key(at: $0) != nil }, onTap: tap, onLift: lift, onMove: drag, onDrop: drop,
                      onSwipe: swipe(from:), onSwipeMove: swipeMoved, onSwipeEnd: swipeEnded)
                .accessibilityHidden(true)
                .zIndex(1000)
        }
        .frame(width: PairCard.size.width * u, height: height * u, alignment: .topLeading)
        .sensoryFeedback(.impact(weight: .medium), trigger: liftTicks)
        .sensoryFeedback(.selection, trigger: slotTicks)
        .sensoryFeedback(.impact(weight: .light), trigger: swipe?.isFar == true) { _, isFar in isFar }
        .sensoryFeedback(.impact(weight: .medium), trigger: deleteTicks)
        .onAppear {
            guard !hasRisen else { return }
            hasRisen = LaunchScreen.name != nil || reduceMotion
            // 先摆在底下，下一帧再升，才有得动。
            DispatchQueue.main.async { hasRisen = true }
        }
        .onChange(of: pairs) { _, _ in draft = nil }
        .onChange(of: lifted != nil || swipe != nil) { _, busy in isBusy = busy }
    }

    private func label(_ pair: CardPair, _ slot: Int) -> String {
        guard let two = pair.languages else { return "" }
        return "\(two.source.displayName)和\(two.target.displayName)" + (slot == 0 ? "，默认" : "")
    }

    private func offset(_ key: String) -> CGFloat {
        if let swipe, swipe.key == key { return swipe.x }
        return open == key ? -64 : 0
    }

    // MARK: - 画一张

    private func card(_ pair: CardPair, slot: Int, x: CGFloat) -> some View {
        let isLifted = lifted?.key == pair.key, move = isLifted ? lifted?.move ?? .zero : .zero
        let rest = Self.y(slot)
        let y = hasRisen ? (isLifted ? pulled((lifted?.start ?? 0) + move.height) : rest) : height - 26 + CGFloat(slot) * 10
        let level = flying?.key == pair.key ? flying?.level ?? 0 : Double(slot * 10 + (isLifted ? 5 : 0))
        return Springing(value: x) { x in
            ZStack(alignment: .topLeading) {
                if x < -0.5 {
                    DeleteBlob(pull: -x, center: slot > 0 ? 30 : 84)
                }
                PairCard(pair: pair, isDefault: slot == 0, isLifted: isLifted)
                    .offset(x: x * u)
            }
            // 左滑时，被下一张盖着的那一截不从左边露出来。
            .clipShape(SwipeWindow(isCut: x < -0.5 && slot > 0 && !isLifted, unit: u))
        }
        .animation(.interpolatingSpring(stiffness: 320, damping: 32), value: x)
        .scaleEffect(isLifted ? 1.02 : hasRisen ? 1 : 0.965)
        .rotationEffect(.degrees(isLifted ? move.width * 0.22 * 0.028 : 0))
        .offset(x: move.width * 0.22 * u, y: y * u)
        .animation(isLifted ? .interactiveSpring(response: 0.12, dampingFraction: 0.9) : settle(slot, flies: flying?.key == pair.key), value: y)
        .animation(.interpolatingSpring(stiffness: 380, damping: 28), value: isLifted)
        .zIndex(level)
        .transition(.identity)
    }

    private func settle(_ slot: Int, flies: Bool) -> Animation? {
        if reduceMotion { return .easeOut(duration: 0.2) }
        if flies { return .interpolatingSpring(stiffness: 230, damping: 24) }
        let wait = lifted == nil && flying == nil ? 0 : min(0.09, Double(slot) * 0.022)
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

    private func lift(_ point: CGPoint) {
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
        if open != key { open = nil }
        swipe = Swipe(key: key, start: open == key ? -64 : 0, x: open == key ? -64 : 0)
    }

    private func swipeMoved(_ distance: CGFloat) {
        guard var next = swipe else { return }
        let x = next.start + distance / u
        next.x = x > 0 ? x * 0.12 : x
        swipe = next
    }

    private func swipeEnded() {
        guard let last = swipe else { return }
        swipe = nil
        if last.isFar {
            remove(last.key, from: last.x)
        } else {
            open = last.x < -32 ? last.key : nil
        }
    }

    private func remove(_ key: String, from x: CGFloat = -64) {
        guard order.count > 1, let slot = order.firstIndex(where: { $0.key == key }) else { return }
        deleteTicks += 1
        open = nil
        let pair = order[slot]
        gone.append(Gone(pair: pair, slot: slot, x: x))
        onRemove(pair)
        DispatchQueue.main.async {
            if let index = gone.firstIndex(where: { $0.id == key }) { gone[index].x = -430 }
        }
        Task {
            try? await Task.sleep(for: .seconds(0.45))
            gone.removeAll { $0.id == key }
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

/// 左滑时从卡片右边缘长出来的红色圆，拉到 48 左右和卡片断开。
private struct DeleteBlob: View {
    let pull: CGFloat
    let center: CGFloat
    @Environment(\.settingsUnit) private var u

    var body: some View {
        let gap = pull < 48 ? -1.5 + 5.5 * clamp((pull - 14) / 26) : min(20, pull - 44)
        let width = max(0, pull - gap), height = min(44, width)
        FigmaIcon.Stroke(draws: ["M3 6L21 6", "M19 6L19 20C19 21 18 22 17 22L7 22C6 22 5 21 5 20L5 6", "M8 6L8 4C8 3 9 2 10 2L14 2C15 2 16 3 16 4L16 6",
                                 "M10 11L10 17", "M14 11L14 17"], viewBox: CGSize(width: 24, height: 24), stroke: 1.7, color: .white)
            .frame(width: 20 * u, height: 20 * u)
            .scaleEffect(0.5 + 0.5 * clamp((pull - 22) / 30))
            .scaleEffect(pull > 190 ? 1.2 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pull > 190)
            .opacity(Double(clamp((pull - 26) / 20)))
            .frame(width: width * u, height: height * u)
            .background(Capsule(style: .circular).fill(LT.Color.danger))
            .position(x: (PairCard.size.width - width / 2) * u, y: center * u)
            .frame(width: PairCard.size.width * u, height: PairCard.size.height * u)
            .accessibilityHidden(true)
    }

    private func clamp(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
}

/// 卡叠的手指：点、按住再拖、横着滑，三种分得开，竖着划照样滚页面。
/// SwiftUI 的手势在滚动页里抢不过系统，竖划会带动卡片，所以用 UIKit 的三个识别器。
private struct DeckTouch: UIViewRepresentable {
    let canSwipe: (CGPoint) -> Bool
    let onTap: (CGPoint) -> Void
    let onLift: (CGPoint) -> Void
    let onMove: (CGSize) -> Void
    let onDrop: () -> Void
    let onSwipe: (CGPoint) -> Void
    let onSwipeMove: (CGFloat) -> Void
    let onSwipeEnd: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let hand = context.coordinator
        let press = UILongPressGestureRecognizer(target: hand, action: #selector(Coordinator.press))
        press.minimumPressDuration = 0.24
        press.allowableMovement = 8
        let pan = UIPanGestureRecognizer(target: hand, action: #selector(Coordinator.pan))
        pan.maximumNumberOfTouches = 1
        pan.delegate = hand
        view.addGestureRecognizer(UITapGestureRecognizer(target: hand, action: #selector(Coordinator.tap)))
        view.addGestureRecognizer(press)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.touch = self }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var touch: DeckTouch
        private var start = CGPoint.zero

        init(_ touch: DeckTouch) { self.touch = touch }

        @objc func tap(_ gesture: UITapGestureRecognizer) { touch.onTap(gesture.location(in: gesture.view)) }

        @objc func press(_ gesture: UILongPressGestureRecognizer) {
            // 卡片会动，位置从窗口量。
            let point = gesture.location(in: nil)
            switch gesture.state {
            case .began:
                start = point
                touch.onLift(gesture.location(in: gesture.view))
            case .changed: touch.onMove(CGSize(width: point.x - start.x, height: point.y - start.y))
            case .ended, .cancelled, .failed: touch.onDrop()
            default: break
            }
        }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .began:
                let point = gesture.location(in: gesture.view), move = gesture.translation(in: gesture.view)
                touch.onSwipe(CGPoint(x: point.x - move.x, y: point.y - move.y))
                touch.onSwipeMove(move.x)
            case .changed: touch.onSwipeMove(gesture.translation(in: gesture.view).x)
            case .ended, .cancelled, .failed: touch.onSwipeEnd()
            default: break
            }
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) && touch.canSwipe(pan.location(in: pan.view))
        }
    }
}

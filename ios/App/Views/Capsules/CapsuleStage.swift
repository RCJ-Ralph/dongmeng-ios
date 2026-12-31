import SwiftUI
import UIKit
import Observation
import LiveTransCore

/// 主页底栏上面那几行翻译卡胶囊，此刻该在哪、该不该在（画板「自定义」第四台手机，2026-12-27 做进 App）。
///
/// 规则：点有卡的胶囊直接换，不开面板；面板一开、一开始说话、一进专注，胶囊就让开，之后从同一边回来。
/// 手指碰着时跟着屏幕刷新；没人碰、自己慢慢流的时候交给系统合成器放循环动画，App 不占处理器，一分钟没人碰就停。
@MainActor @Observable final class CapsuleStage {
    struct Input: Equatable {
        var capsules: [CardCapsule] = []
        /// 现在选着的那一对。
        var pair = CardPair("", "")
        var isFace = false
        /// 单向最多几行：屏幕矮的少一行，不压到问候语。
        var limit = 3
        var page: CGFloat = CapsuleFlow.pageWidth
        /// 问候语在、没进专注、开场放完：胶囊可以在。
        var isWanted = false
        var isPanelOpen = false
        /// 面板打开是为了换我方语言：转盘要先转过去，不是停在原来那一种上。
        var isTurning = false
        /// 主屏正露着，没有别的东西盖住：可以自己流。
        var canFlow = false
        /// 截图用：停在切换模式的第几秒。
        var stillTurn: Double?
    }

    /// 选中的那枚：面板上来时缩小，落到转盘指针上变成那个语言名，面板下去再长回来。
    struct Hero: Equatable {
        let image: UIImage
        /// 还没存成卡：虚线边。
        let isLoose: Bool
        /// 在胶囊那一条里的位置，单位是点。
        let frame: CGRect
        fileprivate let spot: CapsuleFlow.Spot
    }

    /// 右下角的小键、消息走到哪了：面对面那一行给它们让路。
    struct Follow: Equatable {
        var fan: CGFloat = 0
        var notice: CGFloat = 0
        /// 消息左边缘，从屏幕左边量；没有消息是 nil。
        var left: CGFloat?
        var isOpen = false
    }

    /// 菜单打开了多少，那一行就往左退多少：始终比「×」多退一点，开着的一路和停稳时都不碰它。
    struct Retreat: Equatable {
        /// 开满时退多远（393 画板单位）；「×」自己走 317（`MenuKeyShift`）。
        static let travel: CGFloat = 336
        var push: CGFloat = 0
        /// 快到位时整行收走：点不到，旁白也不读。
        var isGone = false

        init() {}
        init(share: CGFloat, unit: CGFloat) {
            push = -Self.travel * max(0, share) * unit
            isGone = share > 0.985
        }
    }

    /// 那一行现在一共往左让了多少：给消息让的，加上给「×」让的。
    var push: CGFloat { yield.push + retreat.push }

    /// 胶囊那一条多高：三行，加上底下离底栏的 12。
    static let clearance: CGFloat = 12
    static let bandHeight = 3 * CapsuleFlow.pitch - CapsuleFlow.gap + clearance

    private(set) var hero: Hero?
    /// 手指正碰着：消息先等着。
    private(set) var isHeld = false
    /// 都在屏幕上、停稳了。
    private(set) var isHome = false
    /// 转盘停在 `hero` 那种语言上，名字由 `hero` 画，转盘自己的先藏起来。
    private(set) var coversPill = false

    @ObservationIgnored private(set) var flow = CapsuleFlow(widths: [], isFace: false)
    @ObservationIgnored private(set) var dash = CapsuleDash(rows: 0, isOut: true)
    @ObservationIgnored private(set) var exit: CapsuleExit?
    @ObservationIgnored private(set) var yield = CapsuleYield()
    @ObservationIgnored private(set) var follow = Follow()
    /// 菜单打开时跟着「×」往左退到哪。
    @ObservationIgnored private(set) var retreat = Retreat()
    /// 切换模式的路上：几行正合成一行，或者分回去。这会儿画的是它，`flow` 已经是停下来以后的那一套。
    @ObservationIgnored private(set) var merge: CapsuleMerge?
    /// 切到面对面（true）、切回单向要走多久：翻译卡和问候语一起停。
    @ObservationIgnored var turnTime: (Bool) -> Double = { _ in 0.9 }
    /// 这一刻商标键长到哪：换模式时胶囊的淡出跟着它。
    @ObservationIgnored var keyGrowth: () -> Double = { 1 }
    @ObservationIgnored private(set) var capsules: [CardCapsule] = []
    @ObservationIgnored private(set) var selected: Int?
    @ObservationIgnored var onSelect: (CardPair) -> Void = { _ in }
    @ObservationIgnored var onSave: () -> Void = {}
    @ObservationIgnored weak var band: CapsuleBand?

    @ObservationIgnored private var input: Input?
    @ObservationIgnored private var isOnPointer = true
    /// 转盘已经停到 `hero` 那种语言上过了。
    @ObservationIgnored private var hasLanded = true
    @ObservationIgnored private var ticker: FrameTicker?
    @ObservationIgnored private var returning: Task<Void, Never>?
    @ObservationIgnored private var landing: Task<Void, Never>?
    @ObservationIgnored private var painting: Task<Void, Never>?
    /// 打开 App 以后出来过了。
    @ObservationIgnored private var hasCome = false
    /// 截图时直接停在原位，不演。
    @ObservationIgnored private let isStill = LaunchScreen.name != nil

    private var isCalm: Bool { UIAccessibility.isReduceMotionEnabled }
    var height: CGFloat { isHome ? flow.height : 0 }
    /// 点开面板时，胶囊先走这么久，面板再上来。
    var headStart: Double { isHome && !isCalm && !isPushedOut ? 0.15 : 0 }
    /// 被展开的消息顶出屏幕了。
    var isPushedOut: Bool { yield.push <= -200 }
    /// 小键开着、消息顶着的时候点不到。正飞回来快到位时，点得到、拖不动。
    func isTouchable(at point: CGPoint) -> Bool {
        guard follow.fan <= 0.05, push > -4 else { return false }
        return isHome || landing(at: point) != nil
    }

    /// 飞回来快到位时，手指底下是哪一枚。
    private func landing(at point: CGPoint) -> (spot: CapsuleFlow.Spot, shift: CGFloat)? {
        guard !isHome, merge == nil, input?.isPanelOpen == false, let exit else { return nil }
        return exit.spot(at: CGPoint(x: point.x - push, y: point.y), in: flow, dash)
    }

    /// 省电模式、发热：系统一说就停，好了再接着流。
    func powerChanged() { refreshDrift() }

    // MARK: - 该在还是不该在

    func update(_ next: Input) {
        let last = input
        guard next != last else { return }
        input = next
        var delay = 0.25
        if let last {
            if last.isPanelOpen, !next.isPanelOpen { delay = 0.17 }
            if last.isFace != next.isFace { delay = 0.09 }
        } else {
            delay = 0.2
        }
        // 第一次出来跟着开场那一拍，不再另外等；图在开场里就先画好。
        if !hasCome, last != nil { delay = 0 }
        if !hasCome, !next.isWanted { warm(next.capsules) }
        sync(after: delay)
        refreshDrift()
        refreshPill()
    }

    func setOnPointer(_ isOnPointer: Bool) {
        self.isOnPointer = isOnPointer
        if isOnPointer { hasLanded = true }
        refreshPill()
    }

    private func refreshPill() {
        let covers = hero != nil && (input?.isPanelOpen != true || isOnPointer || !hasLanded)
        if coversPill != covers { coversPill = covers }
    }

    private func sync(after delay: Double) {
        guard let input else { return }
        let isUp = input.isPanelOpen
        let isIn = input.isWanted && !isUp && input.capsules.count > 1
        let isStale = input.capsules != capsules || input.isFace != flow.isFace || input.page != flow.page
            || CapsuleFlow.rowCount(max(2, input.capsules.count), isFace: input.isFace, limit: input.limit) != max(1, flow.rows.count)
        let isShown = !dash.isGone && !flow.rows.isEmpty
        if merge != nil {
            // 走到一半：面板开了、开始说话了就淡掉；又点了切换就往回走；别的等停稳再说。
            if !isIn { dropMerge() } else if input.isFace != flow.isFace { turnMerge(input) }
            return
        }
        if isShown, input.isFace != flow.isFace {
            // 换模式：几行直接合成一行，或者分回去。对不上的时候，旧的几行先走，走完再换新的一套。
            if !isIn || !startMerge(input) { leave() }
            return
        }
        if isIn {
            // 正往外走时卡变了：先走完，`left` 里再换新的一套回来，不在半路上忽然消失。
            if isShown, isStale, dash.isOut { return }
            if !isShown {
                if isStale || selection(in: input) != selected { build(input) }
                come(after: delay)
            } else {
                if isStale { refresh(input) } else if selection(in: input) != selected { choose(input) }
                if dash.isOut { come(after: delay) }
            }
        } else {
            if isUp, input.isWanted { lift() } else { dropHero() }
            leave()
        }
    }

    private func selection(in input: Input) -> Int? { input.capsules.firstIndex { $0.pair.matches(input.pair) } }

    // MARK: - 排好

    private func build(_ input: Input) {
        // 手指正按着时换了一套：这一下作废，松手不会点到别的卡。
        endTouch()
        stopDrift()
        dropHero()
        capsules = input.capsules
        flow = CapsuleFlow(widths: capsules.map(CapsuleFace.width), isFace: input.isFace, limit: input.limit, page: input.page)
        selected = selection(in: input)
        if let selected { flow.reveal(selected, isInstant: true) }
        dash = CapsuleDash(rows: flow.rows.count, isOut: true)
        exit = nil
        settleYield()
        band?.rebuild()
        paint()
    }

    /// 胶囊正露着，卡变了：存成卡以后加号收起来，或者别的手机上加了、删了。
    private func refresh(_ input: Input) {
        let isSameCards = input.capsules.map(\.pair) == capsules.map(\.pair)
        guard isSameCards, input.page == flow.page else {
            build(input)
            dash = CapsuleDash(rows: flow.rows.count, isOut: false)
            band?.fadeIn()
            setHome(true)
            return
        }
        stopDrift()
        capsules = input.capsules
        for (index, capsule) in capsules.enumerated() { flow.resize(index, to: CapsuleFace.width(capsule)) }
        selected = selection(in: input)
        band?.rebuild(isChanging: true, isSliding: !isCalm)
        paint()
        refreshDrift()
    }

    private func choose(_ input: Input) {
        let before = selected
        selected = selection(in: input)
        stopDrift()
        if dash.isHome {
            if let selected { flow.reveal(selected, at: tapped?.card == selected ? tapped : nil, isInstant: isCalm) }
        } else {
            revealsLater = true
        }
        tapped = nil
        if let hero, hero.spot.card == before {
            dimsLater = before
            band?.highlight(from: nil, to: selected)
        } else {
            band?.highlight(from: before, to: selected)
        }
        band?.place()
        if flow.isCoasting { run() } else { refreshDrift() }
    }

    /// 开场还在放：先把每张卡的图画好存着。
    private func warm(_ jobs: [CardCapsule]) {
        guard !isStill, jobs.count > 1 else { return }
        let scale = band?.scale ?? UIScreen.main.scale
        painting?.cancel()
        painting = Task.detached(priority: .userInitiated) {
            for capsule in jobs where !Task.isCancelled {
                _ = CapsuleFace.image(capsule, isOn: false, scale: scale)
                _ = CapsuleFace.image(capsule, isOn: true, scale: scale)
            }
        }
    }

    /// 图在后台画，画好才放人进来。
    private func paint() {
        let jobs = capsules, scale = band?.scale ?? UIScreen.main.scale
        painting?.cancel()
        guard !isStill else {
            band?.fill()
            return
        }
        painting = Task { [weak self] in
            await Task.detached(priority: .userInitiated) {
                for capsule in jobs {
                    _ = CapsuleFace.image(capsule, isOn: false, scale: scale)
                    _ = CapsuleFace.image(capsule, isOn: true, scale: scale)
                }
            }.value
            guard !Task.isCancelled else { return }
            self?.band?.fill()
        }
    }

    // MARK: - 换模式：几行合成一行

    private func startMerge(_ input: Input) -> Bool {
        guard isHome, !isStill, !isCalm, hero == nil, !isPushedOut, follow.fan <= 0.05, input.capsules == capsules, input.page == flow.page else { return false }
        endTouch()
        stopDrift()
        guard let next = merged(from: flow, input) else { return false }
        go(next)
        run()
        return true
    }

    private func merged(from flow: CapsuleFlow, _ input: Input) -> CapsuleMerge? {
        CapsuleMerge(from: flow, to: CapsuleFlow(widths: capsules.map(CapsuleFace.width), isFace: input.isFace, limit: input.limit, page: input.page),
                     selected: selected, duration: turnTime(input.isFace))
    }

    private func go(_ next: CapsuleMerge) {
        merge = next
        flow = next.flow
        dash = CapsuleDash(rows: flow.rows.count, isOut: false)
        exit = nil
        setHome(false)
        band?.rebuild()
    }

    private func turnMerge(_ input: Input) {
        guard var next = merge else { return }
        next.turn(toFace: input.isFace, duration: turnTime(input.isFace))
        merge = next
        flow = next.flow
        dash = CapsuleDash(rows: flow.rows.count, isOut: false)
        run()
    }

    /// 停稳了：换回真的那几行，路上变过的卡、换过的选中这时补上。
    private func endMerge() {
        merge = nil
        if !flow.isFace { settleYield() }
        band?.rebuild(isChanging: true)
        settled()
        sync(after: 0.05)
    }

    private func dropMerge() {
        band?.fadeOut()
        merge = nil
        dash = CapsuleDash(rows: flow.rows.count, isOut: true)
        left()
        band?.rebuild()
    }

    /// 截图：停在切换的半路。
    private func freezeTurn() {
        guard let input, let time = input.stillTurn, merge == nil, !capsules.isEmpty else { return }
        var before = CapsuleFlow(widths: capsules.map(CapsuleFace.width), isFace: !input.isFace, limit: input.limit, page: input.page)
        if let selected { before.reveal(selected, isInstant: true) }
        guard var next = merged(from: before, input) else { return }
        for _ in 0..<Int((time * 60).rounded()) { _ = next.step(1.0 / 60) }
        go(next)
    }

    // MARK: - 让开、回来

    private func setHome(_ home: Bool) {
        if isHome != home {
            isHome = home
            if UIAccessibility.isVoiceOverRunning { UIAccessibility.post(notification: .layoutChanged, argument: nil) }
        }
    }

    /// 选中的那枚留在原地，等面板带着它走；别的往两边散。
    private func lift() {
        guard hero == nil, isHome, !isCalm, let selected, let spot = flow.shown(selected), !isPushedOut else { return }
        stopDrift()
        hold(spot)
    }

    private func hold(_ spot: CapsuleFlow.Spot) {
        landing?.cancel()
        landing = nil
        exit = CapsuleExit(flow, stay: spot)
        hasLanded = input?.isTurning != true
        hero = Hero(image: CapsuleFace.image(capsules[spot.card], isOn: true, scale: band?.scale ?? 3, isBare: true), isLoose: capsules[spot.card].isLoose, frame: home(of: spot), spot: spot)
        band?.hide(spot)
        refreshPill()
    }

    private func home(of spot: CapsuleFlow.Spot) -> CGRect {
        flow.frame(spot.row, spot.place).offsetBy(dx: yield.push, dy: Self.bandHeight - Self.clearance - flow.height)
    }

    /// 选中的那枚正往回长，消息把整排推开了：落点跟着走，换回真的那一枚时不错开。
    private func placeHero() {
        guard let hero, input?.isPanelOpen == false else { return }
        let frame = home(of: hero.spot)
        guard frame != hero.frame else { return }
        self.hero = Hero(image: hero.image, isLoose: hero.isLoose, frame: frame, spot: hero.spot)
    }

    private func leave() {
        returning?.cancel()
        returning = nil
        landing?.cancel()
        landing = nil
        endTouch()
        guard !dash.isOut else { return }
        revealsLater = false
        stopDrift()
        setHome(false)
        flow = flow.settled()
        if hero == nil || exit == nil { exit = CapsuleExit(flow) }
        band?.hideUnseen()
        dash.go(out: true)
        if isStill || isCalm || flow.rows.isEmpty {
            if isCalm, !isStill { band?.fadeOut() }
            dash = CapsuleDash(rows: flow.rows.count, isOut: true)
            left()
        } else {
            run()
        }
    }

    /// 全出去了。
    private func left() {
        settleYield()
        if flow.rest() { exit = nil }
        band?.place()
        guard let input else { return }
        guard input.isFace != flow.isFace else { return sync(after: 0.05) }
        flow = CapsuleFlow(widths: [], isFace: input.isFace, page: input.page)
        dash = CapsuleDash(rows: 0, isOut: true)
        capsules = []
        dropHero()
        sync(after: 0.09)
    }

    private func come(after delay: Double) {
        guard returning == nil else { return }
        hasCome = true
        // 面板下去的时候，选中的那枚从指针上长回胶囊。
        if delay == 0.17, !isCalm, !isStill, dash.isGone, let selected {
            flow.reveal(selected, isInstant: true)
            // 消息正展开着、那一行还在屏幕外：不往外飞，留在转盘上跟着面板下去。
            if let spot = flow.shown(selected), !isPushedOut { hold(spot) }
        }
        if exit == nil, !flow.rows.isEmpty { exit = CapsuleExit(flow) }
        if isStill {
            arrive()
            // 问候语、要走多久这时还没给齐，晚一拍再停到半路。
            if input?.stillTurn != nil { DispatchQueue.main.async { [weak self] in self?.freezeTurn() } }
            return
        }
        returning = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            await self?.painting?.value
            guard !Task.isCancelled, let self else { return }
            returning = nil
            band?.hideUnseen()
            if isCalm {
                arrive()
                band?.fadeIn()
            } else {
                dash.go(out: false)
                run()
            }
        }
        guard hero != nil else { return }
        landing = Task { [weak self] in
            // 面板压平要这么久，之后换回真的那一枚。
            guard (try? await Task.sleep(for: .seconds(0.62))) != nil, !Task.isCancelled, let self else { return }
            dropHero()
        }
    }

    private func arrive() {
        dash = CapsuleDash(rows: flow.rows.count, isOut: false)
        settled()
    }

    private func settled() {
        exit = nil
        band?.showAll(except: hero?.spot)
        band?.place()
        setHome(true)
        if revealsLater {
            revealsLater = false
            if let selected { flow.reveal(selected) }
            if flow.isCoasting { run() }
        }
        refreshDrift()
    }

    private func dropHero() {
        landing?.cancel()
        landing = nil
        guard let spot = hero?.spot else { return }
        hero = nil
        band?.show(spot)
        if let dimsLater, dimsLater != selected { band?.highlight(from: dimsLater, to: nil) }
        dimsLater = nil
        refreshPill()
        refreshDrift()
    }

    // MARK: - 给小键和消息让路

    func track(_ next: Follow) {
        guard next != follow else { return }
        let closes = follow.fan > 0.05 && next.fan <= 0.05
        follow = next
        if flow.isFace {
            // 飞回来、让开的半路上消息来了或走了，也一样推着走，不直接跳到位。
            if isCalm || isStill || dash.isGone { settleYield() } else { run() }
            band?.place()
        }
        // 手指还按着那一行，另一只手点开了小键：这一下作废，拖歪了的弹回去。
        if next.fan > 0.05 { touchUp(.zero, at: 0, isCancelled: true) }
        if closes || next.fan > 0.05 || next.isOpen { refreshDrift() }
    }

    /// 菜单走一帧，这里跟一帧，不另起动画。
    func retreat(to next: Retreat) {
        guard next != retreat else { return }
        retreat = next
        band?.place()
    }

    var edge: CGFloat { CapsuleYield.edge(fan: follow.fan, notice: follow.notice, page: flow.page) }

    private func settleYield() {
        yield.settle(edge: edge, isOpen: flow.isFace && follow.isOpen)
    }

    // MARK: - 手指

    /// `shift`：按下时这一枚离原位还差多远。`isTapOnly`：还没停稳，只认点，不认拖。
    @ObservationIgnored private var touch: (spot: CapsuleFlow.Spot?, start: CGPoint, isDragging: Bool, isTap: Bool, shift: CGFloat, isTapOnly: Bool)?
    /// 还没停稳就换了一枚：停稳了再挪进屏幕。
    @ObservationIgnored private var revealsLater = false
    /// 飞着的那枚已经不是选中的了：落稳、换回真的那一枚时再淡下去。
    @ObservationIgnored private var dimsLater: Int?
    @ObservationIgnored private var tapped: CapsuleFlow.Spot?
    @ObservationIgnored private var speed: CGFloat = 0
    @ObservationIgnored private var last: (x: CGFloat, time: TimeInterval) = (0, 0)

    /// 坐标从第一行顶上量。
    func touchDown(_ point: CGPoint, at time: TimeInterval) {
        guard isTouchable(at: point), let row = flow.row(at: point.y) else { return }
        if !isHome {
            guard let (spot, shift) = landing(at: point) else { return }
            touch = (spot, point, false, true, shift, true)
            isHeld = true
            Hand.ready()
            return
        }
        stopDrift()
        dropHero()
        let spot = flow.spot(at: point)
        let counts = flow.grab(row)
        band?.place()
        touch = (counts ? spot : nil, point, false, counts, 0, false)
        last = (point.x, time)
        speed = 0
        isHeld = true
        Hand.ready()
        if counts, let spot, capsules[spot.card].isUsable { band?.press(spot) }
    }

    func touchMoved(_ point: CGPoint, at time: TimeInterval) {
        guard var touch else { return }
        let dx = point.x - touch.start.x, dy = point.y - touch.start.y
        if abs(dy) > 10 { touch.isTap = false }
        if !touch.isDragging, abs(dx) >= 5 {
            touch.isDragging = !touch.isTapOnly
            touch.isTap = false
        }
        if !touch.isTap { band?.press(nil) }
        self.touch = touch
        guard touch.isDragging else { return }
        speed = speed * 0.5 + (point.x - last.x) / CGFloat(max(0.004, time - last.time)) * 0.5
        last = (point.x, time)
        flow.drag(dx)
        band?.place()
    }

    func touchUp(_ point: CGPoint, at time: TimeInterval, isCancelled: Bool) {
        // 手机忙的时候，整个滑动可能只在松手里才有：先走到那儿，不当成点。
        if !isCancelled, touch?.isTap == true { touchMoved(point, at: time) }
        guard let touch else { return }
        let speed = time - last.time > 0.09 || isCancelled ? 0 : speed
        endTouch()
        if touch.isDragging {
            flow.release(speed: speed)
            run()
        } else {
            // 只有两三枚、不循环的：弹回来的路上又碰了一下，接着弹回原位。
            if !flow.loops, dash.isHome {
                flow.release(speed: 0)
                run()
            }
            if touch.isTap, !isCancelled, let spot = touch.spot { tap(spot, at: CGPoint(x: point.x - touch.shift, y: point.y)) }
        }
        refreshDrift()
    }

    private func endTouch() {
        touch = nil
        if isHeld { isHeld = false }
        band?.press(nil)
    }

    private func tap(_ spot: CapsuleFlow.Spot, at point: CGPoint) {
        guard capsules.indices.contains(spot.card) else { return }
        let capsule = capsules[spot.card], frame = flow.frame(spot.row, spot.place)
        if capsule.canSave, CapsuleFace.buttonFrame(width: frame.width).insetBy(dx: -8, dy: -8).contains(CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)) {
            onSave()
            return
        }
        tapped = spot
        select(spot.card)
    }

    /// 旁白选中，或者手指点中。
    func select(_ card: Int) {
        guard capsules.indices.contains(card), capsules[card].isUsable, card != selected else { return }
        Hand.tick()
        onSelect(capsules[card].pair)
    }

    /// 旁白读到这一枚：先挪进屏幕。
    func show(_ card: Int) {
        guard isHome, flow.shown(card) == nil || flow.frame(flow.shown(card)!.row, flow.shown(card)!.place).minX < 0 else { return }
        flow.reveal(card, isInstant: true)
        band?.place()
    }

    // MARK: - 一帧一帧走

    private func run() {
        guard ticker == nil else {
            ticker?.pace = .quick
            return
        }
        ticker = FrameTicker { [weak self] dt in MainActor.assumeIsolated { self?.tick(dt) ?? false } }
    }

    private func tick(_ dt: Double) -> Bool {
        let step = CGFloat(dt)
        var moves = false, rests = false
        if flow.isCoasting {
            if flow.step(step) { moves = true } else { rests = true }
        }
        if !dash.isHome, !dash.isGone {
            if isHalted {
                rests = true
            } else if dash.step(step) {
                moves = true
            } else if dash.isOut {
                left()
            } else {
                settled()
            }
        }
        if merge?.step(step) == true { moves = true }
        if flow.isFace || merge != nil, !dash.isGone {
            // 正往外走时消息收了：停在被顶开的地方走完，不先滑回来露一下。
            if !dash.isOut || follow.isOpen {
                if yield.step(step, edge: edge, left: follow.left, isOpen: follow.isOpen) { moves = true } else { rests = true }
            }
            placeHero()
        }
        if let merge, merge.isDone, flow.isFace || yield.push == 0 {
            endMerge()
            moves = flow.isCoasting
        }
        let isBusy = moves
        if ramp(step) { moves = true }
        band?.place()
        if moves {
            ticker?.pace = isBusy ? .quick : .relaxed
        } else {
            ticker = nil
        }
        if rests { refreshDrift() }
        return moves
    }

    /// 测试用：往回飞时停在离原位还差这么多的地方，`-LTCardHalt 0.05`。
    private var isHalted: Bool {
        #if DEBUG
        let halt = UserDefaults.standard.double(forKey: "LTCardHalt")
        return halt > 0 && !dash.isOut && (dash.outs.max() ?? 0) <= CGFloat(halt)
        #else
        return false
        #endif
    }

    // MARK: - 自己慢慢流

    private enum Drift: Equatable {
        case none
        /// 正慢慢起步（1）或慢慢停下（−1），走到几成。
        case ramp(share: CGFloat, sign: CGFloat)
        /// 交给系统合成器了，从什么时候开始。
        case steady(since: CFTimeInterval)
    }

    @ObservationIgnored private var drift = Drift.none
    @ObservationIgnored private var drifting: Task<Void, Never>?
    /// 碰过以后歇多久再起步、起步要多久、没人碰多久就停。
    private static let rise: CGFloat = 1.2, span = 60.0
    /// 停稳多久开始自己流。界面测试机器慢，点下去时那一枚已经流走了，用 `-LTCapsuleRest 600` 让它停着。
    private static let rest: Double = {
        #if DEBUG || PREVIEW_BYPASS
        let override = UserDefaults.standard.double(forKey: "LTCapsuleRest")
        if override > 0 { return override }
        #endif
        return 1
    }()

    private var canDrift: Bool {
        guard isHome, flow.loops, touch == nil, hero == nil, !flow.isCoasting, !isStill, !isCalm, input?.canFlow == true,
              follow.fan <= 0.05, yield.push == 0 else { return false }
        let device = ProcessInfo.processInfo
        return !device.isLowPowerModeEnabled && device.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
            && !UIAccessibility.isVoiceOverRunning && !UIAccessibility.isSwitchControlRunning
    }

    private func refreshDrift() {
        guard canDrift else { return stopDrift() }
        guard drift == .none, drifting == nil else { return }
        drifting = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(Self.rest))) != nil, !Task.isCancelled, let self else { return }
            guard canDrift else {
                drifting = nil
                return
            }
            drift = .ramp(share: 0, sign: 1)
            run()
            ticker?.pace = .relaxed
            guard (try? await Task.sleep(for: .seconds(Self.span))) != nil, !Task.isCancelled else { return }
            settleDrift()
            drift = .ramp(share: 1, sign: -1)
            run()
            ticker?.pace = .relaxed
        }
    }

    /// 起步、停下那一小段自己走，匀速以后交出去。
    private func ramp(_ dt: CGFloat) -> Bool {
        guard case .ramp(var share, let sign) = drift else { return false }
        share = max(0, min(1, share + sign * dt / Self.rise))
        flow.drift(dt, share: share * share * (3 - 2 * share))
        if sign > 0, share >= 1 {
            let now = CACurrentMediaTime()
            drift = .steady(since: now)
            band?.place()
            band?.stream(from: now)
            return false
        }
        if sign < 0, share <= 0 {
            // 没人碰，歇着；下次碰过再流。`drifting` 留着，免得马上又起步。
            drift = .none
            return false
        }
        drift = .ramp(share: share, sign: sign)
        return true
    }

    /// 从合成器那里接回来，停在它此刻画着的地方。
    private func settleDrift() {
        guard case .steady(let since) = drift else { return }
        flow.drift(CGFloat(CACurrentMediaTime() - since), share: 1)
        drift = .none
        band?.stopFlow()
        band?.place()
    }

    /// 这一刻画面上真正的位置。系统在播的时候 `flow` 停在起点，报给辅助功能的要按时间补上。
    var flowNow: CapsuleFlow {
        guard case .steady(let since) = drift else { return flow }
        var now = flow
        now.drift(CGFloat(CACurrentMediaTime() - since), share: 1)
        return now
    }

    private func stopDrift() {
        drifting?.cancel()
        drifting = nil
        settleDrift()
        drift = .none
    }
}

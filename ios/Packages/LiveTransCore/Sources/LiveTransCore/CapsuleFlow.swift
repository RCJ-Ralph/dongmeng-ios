import CoreGraphics
import Foundation

/// 主页底栏上面那几行翻译卡胶囊怎么排、怎么动（画板「自定义」第四台手机，2026-12-27 Ralph 定）。
///
/// 手指按着的那一行跟手，旁边一行反着走 0.6，再旁边一行 0.35；没人碰的时候自己慢慢流，靠底栏的一行最快。
/// 首尾相接：同一行重复排几遍，挪过一整遍就悄悄回到原处。胶囊和旁边的键一样是固定 44 点高，屏幕宽了只是多露一些。
public struct CapsuleFlow: Equatable, Sendable {
    public static let height: CGFloat = 44
    /// 左右、上下的空。
    public static let gap: CGFloat = 8
    public static let pitch: CGFloat = height + gap
    /// 离屏幕两边。
    public static let margin: CGFloat = 16
    /// 画板的宽度。
    public static let pageWidth: CGFloat = 393
    /// 面对面右边有商标键：选中的那张要停在它左边，离屏幕右边至少这么多。
    public static let faceInset: CGFloat = 101
    /// 自己流的时候每秒走多少：最底下一行、往上一行、再往上一行。负的往左。
    public static let paces: [CGFloat] = [-22, 16, -11]
    /// 手指落在两枚之间、稍微偏一点，也算点中旁边那枚。
    public static let slop: CGFloat = 14

    /// 屏幕上的一枚：第几行、这一行第几枚（数着重复的）、是哪张卡。
    public struct Spot: Hashable, Sendable {
        public let row: Int
        public let place: Int
        public let card: Int

        public init(row: Int, place: Int, card: Int) {
            self.row = row
            self.place = place
            self.card = card
        }
    }

    public struct Row: Equatable, Sendable {
        public let cards: [Int]
        public let widths: [CGFloat]
        /// 每枚离这一行开头多远。
        public let stops: [CGFloat]
        /// 排完一遍多长，含最后一枚后面的空。
        public let period: CGFloat
        /// 重复排几遍，保证滑到哪儿都填满屏幕。
        public let copies: Int
        /// 开头在屏幕上的位置。
        fileprivate let start: CGFloat
        fileprivate var base: CGFloat
        fileprivate var ratio: CGFloat = 1

        public var count: Int { cards.count * copies }
        public func card(_ place: Int) -> Int { cards[place % cards.count] }
        public func width(_ place: Int) -> CGFloat { widths[place % cards.count] }
        fileprivate func stop(_ place: Int) -> CGFloat { stops[place % cards.count] + CGFloat(place / cards.count) * period }
    }

    public private(set) var rows: [Row]
    /// 首尾相接，能一直滑。两张就放得下时不滑，停在中间。
    public let loops: Bool
    public let isFace: Bool
    /// 屏幕多宽。
    public let page: CGFloat
    /// 选中的那张最多排到哪里。
    public var edge: CGFloat { page - (isFace ? Self.faceInset : Self.margin) }
    private var x: CGFloat = 0
    private var speed: CGFloat = 0
    private var goal: CGFloat?
    /// 手指松开以后还在自己走。
    public private(set) var isCoasting = false

    /// 几张卡排几行：面对面一行；单向每三张多一行，最多 `limit` 行。
    public static func rowCount(_ cards: Int, isFace: Bool, limit: Int = 3) -> Int {
        isFace ? 1 : max(1, min(limit, cards / 3))
    }

    /// `widths`：每张卡的胶囊多宽。不到两张不用选，一行都没有。
    public init(widths: [CGFloat], isFace: Bool, limit: Int = 3, page: CGFloat = pageWidth) {
        self.isFace = isFace
        self.page = page
        guard widths.count > 1 else {
            rows = []
            loops = false
            return
        }
        let count = Self.rowCount(widths.count, isFace: isFace, limit: limit)
        let whole = widths.reduce(0, +) + Self.gap * CGFloat(widths.count - 1)
        // 两张名字都长、一屏放不下时也得能滑。
        let loops = widths.count > 2 || whole > page - (isFace ? Self.faceInset : Self.margin) - Self.margin
        self.loops = loops
        rows = (0..<count).map { row in
            let cards = widths.indices.filter { $0 % count == row }
            let own = cards.map { widths[$0] }
            var stops: [CGFloat] = [], end: CGFloat = 0
            for width in own {
                stops.append(end)
                end += width + Self.gap
            }
            let copies = loops ? Int((page / end).rounded(.up)) + 1 : 1
            let start = loops || isFace ? Self.margin : (page - end + Self.gap) / 2
            // 相邻两行错开半枚，不排成一列。
            let isOdd = (count - 1 - row) % 2 == 1
            return Row(cards: cards, widths: own, stops: stops, period: end, copies: copies, start: start,
                       base: loops && isOdd ? -own[0] / 2 - Self.gap / 2 : 0)
        }
    }

    /// 几行一共多高。
    public var height: CGFloat { rows.isEmpty ? 0 : CGFloat(rows.count) * Self.pitch - Self.gap }

    // MARK: 在哪

    /// 这一行开头现在在屏幕上哪里。
    public func offset(_ row: Int) -> CGFloat {
        let own = rows[row], raw = own.base + x * own.ratio
        guard loops else { return own.start + raw }
        // 开头总在屏幕左边以外不到一遍的地方，左右两边都不会露出缺口。
        let turned = (own.start + raw).truncatingRemainder(dividingBy: own.period)
        return turned >= 0 ? turned - own.period : turned
    }

    /// 左上角从第一行顶上量。
    public func frame(_ row: Int, _ place: Int) -> CGRect {
        CGRect(x: offset(row) + rows[row].stop(place), y: CGFloat(row) * Self.pitch, width: rows[row].width(place), height: Self.height)
    }

    /// 手指在这里点中的是哪枚。
    public func spot(at point: CGPoint) -> Spot? {
        guard let row = row(at: point.y) else { return nil }
        var place = 0, far = CGFloat.infinity
        for index in 0..<rows[row].count {
            let box = frame(row, index), gap = max(box.minX - point.x, point.x - box.maxX, 0)
            if gap < far { (place, far) = (index, gap) }
        }
        return far < Self.slop ? Spot(row: row, place: place, card: rows[row].card(place)) : nil
    }

    public func row(at y: CGFloat) -> Int? {
        rows.isEmpty ? nil : max(0, min(rows.count - 1, Int(((y + Self.gap / 2) / Self.pitch).rounded(.down))))
    }

    /// 这张卡露在屏幕上的那几枚里，最靠中间的一枚。`edge`：右边到哪里算看不见。
    public func shown(_ card: Int) -> Spot? {
        let limit = isFace ? page - 48 : page + 40
        var best: Spot?, far = CGFloat.infinity
        for spot in spots(of: card) {
            let box = frame(spot.row, spot.place)
            guard box.minX > -40, box.maxX < limit, abs(box.midX - page / 2) < far else { continue }
            (best, far) = (spot, abs(box.midX - page / 2))
        }
        return best
    }

    private func spots(of card: Int) -> [Spot] {
        rows.indices.flatMap { row in
            (0..<rows[row].count).filter { rows[row].card($0) == card }.map { Spot(row: row, place: $0, card: card) }
        }
    }

    // MARK: 手指

    /// 以这一行为准：它跟手，别的行按远近反着走、走得慢。
    private mutating func lead(_ row: Int) {
        guard loops else { return }
        for index in rows.indices {
            rows[index].base = (rows[index].base + x * rows[index].ratio).truncatingRemainder(dividingBy: rows[index].period)
            rows[index].ratio = [1, -0.6, 0.35][min(2, abs(index - row))]
        }
        x = 0
        speed = 0
        goal = nil
    }

    /// 手指按下。正滑得飞快时按一下只是停住，返回 false：这一下不算点。
    @discardableResult
    public mutating func grab(_ row: Int) -> Bool {
        let isFast = isCoasting && goal == nil && abs(speed) > 110
        isCoasting = false
        lead(row)
        speed = 0
        goal = nil
        return !isFast
    }

    /// 手指横着挪了多远（从按下算）。
    public mutating func drag(_ distance: CGFloat) {
        x = loops ? distance : (distance < 0 ? -1 : 1) * 46 * (1 - exp(-abs(distance) / 110))
    }

    /// 松手。`speed`：每秒多少。
    public mutating func release(speed velocity: CGFloat) {
        isCoasting = true
        if loops {
            speed = max(-8000, min(8000, velocity))
        } else {
            speed = 0
            goal = 0
        }
    }

    /// 选中的有一截在屏幕外，就挪到刚好露全。`spot`：点的就是这一枚。
    public mutating func reveal(_ card: Int, at spot: Spot? = nil, isInstant: Bool = false) {
        guard loops, let row = rows.firstIndex(where: { $0.cards.contains(card) }) else { return }
        lead(row)
        let places = spot.map { [$0.place] } ?? spots(of: card).map(\.place)
        var move = CGFloat.infinity
        for place in places {
            let box = frame(row, place), last = max(Self.margin, edge - box.width)
            let shift = box.minX < Self.margin ? Self.margin - box.minX : min(0, last - box.minX)
            if abs(shift) < abs(move) { move = shift }
        }
        guard abs(move) > 0.01, move.isFinite else {
            isCoasting = false
            return
        }
        if isInstant {
            x = move
            isCoasting = false
        } else {
            goal = move
            isCoasting = true
        }
    }

    /// 这一行挪一挪，让这张卡的左边正好在 `x`（差几遍都算到了）。别的行不动。
    public mutating func put(_ card: Int, at x: CGFloat) {
        guard loops, let row = rows.firstIndex(where: { $0.cards.contains(card) }), let index = rows[row].cards.firstIndex(of: card) else { return }
        lead(row)
        rows[row].base += (x - rows[row].start - rows[row].stops[index] - rows[row].base).truncatingRemainder(dividingBy: rows[row].period)
    }

    /// 这张卡离屏幕正中最近的那一枚的左边。
    fileprivate func nearest(_ card: Int, to x: CGFloat) -> CGFloat {
        spots(of: card).map { frame($0.row, $0.place).minX }.min { abs($0 - x) < abs($1 - x) } ?? 0
    }

    /// 就停在这里：手指甩出去的不再滑。
    public func settled() -> CapsuleFlow {
        var next = self
        next.speed = 0
        next.goal = nil
        next.isCoasting = false
        return next
    }

    /// 全出去、看不见以后：不循环的两三枚拖歪了就摆回正中。返回有没有挪。
    public mutating func rest() -> Bool {
        guard !loops, x != 0 else { return false }
        self = settled()
        x = 0
        return true
    }

    // MARK: 一帧一帧走

    /// 松手以后滑、弹回、挪到位。返回还动不动。
    public mutating func step(_ dt: CGFloat) -> Bool {
        guard isCoasting else { return false }
        if let goal {
            let parts = max(1, Int((dt / 0.008).rounded(.up))), h = dt / CGFloat(parts)
            for _ in 0..<parts {
                speed += (220 * (goal - x) - 24 * speed) * h
                x += speed * h
            }
            if abs(goal - x) < 0.2, abs(speed) < 4 {
                x = goal
                speed = 0
                self.goal = nil
                isCoasting = false
            }
        } else {
            // 按时间算准的衰减，帧率高低滑得一样远。
            let keep = exp(-3.2 * dt)
            x += speed * (1 - keep) / 3.2
            speed *= keep
            if abs(speed) < 6 {
                speed = 0
                isCoasting = false
            }
        }
        return isCoasting
    }

    /// 没人碰的时候自己流。`share`：慢慢起步，0…1。最底下一行 22，往上 16、11，方向相反。
    public mutating func drift(_ dt: CGFloat, share: CGFloat) {
        guard loops else { return }
        for index in rows.indices {
            rows[index].base = (rows[index].base + pace(index) * share * dt).truncatingRemainder(dividingBy: rows[index].period)
        }
    }

    /// 这一行自己流多快，往左是负的。
    public func pace(_ row: Int) -> CGFloat { Self.paces[min(2, rows.count - 1 - row)] }

    /// 一枚变宽、变窄（存成卡以后加号收起来）：它的左边不动，后面的跟着靠过来。别的行不动。
    public mutating func resize(_ card: Int, to width: CGFloat) {
        guard let row = rows.firstIndex(where: { $0.cards.contains(card) }), let index = rows[row].cards.firstIndex(of: card),
              rows[row].widths[index] != width else { return }
        let before = shown(card).map { frame($0.row, $0.place).minX }
        lead(row)
        let old = rows[row]
        var widths = old.widths, stops: [CGFloat] = [], end: CGFloat = 0
        widths[index] = width
        for width in widths {
            stops.append(end)
            end += width + Self.gap
        }
        rows[row] = Row(cards: old.cards, widths: widths, stops: stops, period: end,
                        copies: loops ? Int((page / end).rounded(.up)) + 1 : 1,
                        start: loops || isFace ? Self.margin : (page - end + Self.gap) / 2, base: old.base, ratio: old.ratio)
        guard loops, let before else { return }
        rows[row].base += (before - rows[row].start - stops[index] - rows[row].base).truncatingRemainder(dividingBy: end)
    }

    /// 这一行自己流的方向：让位时顺着它冲出去。
    public func heading(_ row: Int) -> CGFloat { (rows.count - 1 - row) % 2 == 1 ? 1 : -1 }
}

/// 胶囊让位：几行各顺着自己流的方向冲出屏幕，回来时从同一边冲回来，底下一行先动。
/// 有一枚留在原地（它要飞去转盘的指针）时，它左边的往左、右边的往右，谁也不穿过谁。
public struct CapsuleDash: Equatable, Sendable {
    /// 要不要出去。
    public private(set) var isOut: Bool
    /// 每一行出去了多少，0…1。
    public private(set) var outs: [CGFloat]
    private var from: [CGFloat]
    private var time: CGFloat = 0
    private var isMoving = false

    public static let leave: CGFloat = 0.21, back: CGFloat = 0.44

    public init(rows: Int, isOut: Bool) {
        self.isOut = isOut
        outs = Array(repeating: isOut ? 1 : 0, count: rows)
        from = outs
    }

    /// 全在外面，看不见了。
    public var isGone: Bool { isOut && !isMoving }
    /// 全在里面，停稳了。
    public var isHome: Bool { !isOut && !isMoving }

    /// 往回飞时离原位还差这么多就能点（2026-12-29 Ralph 同意），不用等停稳。
    public static let near: CGFloat = 0.15

    /// 这一行眼看就到位了。
    public func isNear(_ row: Int) -> Bool { !isOut && outs.indices.contains(row) && outs[row] <= Self.near }

    public mutating func go(out: Bool) {
        guard isOut != out else { return }
        isOut = out
        from = outs
        time = 0
        isMoving = !outs.isEmpty
    }

    public mutating func step(_ dt: CGFloat) -> Bool {
        guard isMoving else { return false }
        time += dt
        var ends = true
        for row in outs.indices {
            let late = CGFloat(outs.count - 1 - row) * (isOut ? 0.02 : 0.036)
            let u = max(0, min(1, (time - late) / (isOut ? Self.leave : Self.back)))
            let share = isOut ? 0.3 * u + 0.7 * u * u : 1 - pow(1 - u, 3.4)
            outs[row] = from[row] + ((isOut ? 1 : 0) - from[row]) * share
            if u < 1 { ends = false }
        }
        if ends { isMoving = false }
        return isMoving
    }
}

/// 让位时每一枚往哪边走、这一行要走多远才全出去。原来就在屏幕外的先藏起来，免得跟着冲进来。
public struct CapsuleExit: Equatable, Sendable {
    /// 往左 −1，往右 1；不在里面的是看不见的。
    public private(set) var sides: [CapsuleFlow.Spot: CGFloat] = [:]
    public private(set) var reach: [CGFloat] = []

    public init() {}

    /// `stay`：留在原地的那一枚。
    public init(_ flow: CapsuleFlow, stay: CapsuleFlow.Spot? = nil) {
        for row in flow.rows.indices {
            var far: CGFloat = 0
            for place in 0..<flow.rows[row].count {
                let box = flow.frame(row, place)
                guard box.maxX > 0, box.minX < flow.page else { continue }
                let spot = CapsuleFlow.Spot(row: row, place: place, card: flow.rows[row].card(place))
                var side = flow.heading(row)
                if let stay, stay.row == row {
                    if stay == spot { side = 0 } else { side = place < stay.place ? -1 : 1 }
                }
                sides[spot] = side
                if side != 0 { far = max(far, side < 0 ? box.maxX : flow.page - box.minX) }
            }
            reach.append(far + 12)
        }
    }

    public func shift(_ spot: CapsuleFlow.Spot, out: CGFloat) -> CGFloat {
        guard let side = sides[spot], reach.indices.contains(spot.row) else { return 0 }
        return side * reach[spot.row] * out
    }

    /// 往回飞的路上点到了哪一枚：按这一刻看到的位置算。`shift`：它离原位还差多远。
    public func spot(at point: CGPoint, in flow: CapsuleFlow, _ dash: CapsuleDash) -> (spot: CapsuleFlow.Spot, shift: CGFloat)? {
        guard let row = flow.row(at: point.y), dash.isNear(row) else { return nil }
        // 同一行有往左的、往右的、留在原地的，各按自己挪了多远去找，最后取离手指最近的。
        var best: (spot: CapsuleFlow.Spot, shift: CGFloat)?, far = CGFloat.infinity
        for place in 0..<flow.rows[row].count {
            let spot = CapsuleFlow.Spot(row: row, place: place, card: flow.rows[row].card(place))
            guard sides[spot] != nil else { continue }
            let shift = shift(spot, out: dash.outs[row]), box = flow.frame(row, place).offsetBy(dx: shift, dy: 0)
            let gap = max(box.minX - point.x, point.x - box.maxX, 0)
            if gap < far { (best, far) = ((spot, shift), gap) }
        }
        return far < CapsuleFlow.slop ? best : nil
    }
}

/// 面对面那一行的右边界跟着商标键的小键和消息走：小键、消息一出来先收窄；消息再拉长，就顶着整排往左走，顶出屏幕。
public struct CapsuleYield: Equatable, Sendable {
    /// 整排被顶开多少，往左是负的。
    public private(set) var push: CGFloat = 0
    private var speed: CGFloat = 0

    public init() {}

    /// 右边从哪里开始看不见。`fan`、`notice`：左边那枚小键、消息从商标键里出来了多少。
    public static func edge(fan: CGFloat, notice: CGFloat, page: CGFloat = CapsuleFlow.pageWidth) -> CGFloat {
        min(page - 71, page - 68 - 56 * max(0, max(fan, notice)))
    }

    /// 消息展开着时整排都得出去。`left`：消息左边缘在哪，nil 是没有消息。返回还动不动。
    public mutating func step(_ dt: CGFloat, edge: CGFloat, left: CGFloat?, isOpen: Bool) -> Bool {
        let goal = isOpen ? -(edge + 14) : 0
        let parts = max(1, Int((dt / 0.008).rounded(.up))), h = dt / CGFloat(parts), before = push
        for _ in 0..<parts {
            speed += ((goal - push) * (isOpen ? 150 : 190) - speed * (isOpen ? 22 : 24)) * h
            push += speed * h
        }
        // 一直贴着消息的左边，不会被它压住。
        if let left, push > min(0, left - 8 - edge) {
            push = min(0, left - 8 - edge)
            // 被推着走，就带上消息的速度。
            speed = min(speed, 0, (push - before) / max(dt, 0.001))
        }
        if abs(goal - push) < 0.3, abs(speed) < 4 {
            push = goal
            speed = 0
            return false
        }
        return true
    }

    /// 减弱动态效果、换模式：直接到位。
    public mutating func settle(edge: CGFloat, isOpen: Bool) {
        push = isOpen ? -(edge + 14) : 0
        speed = 0
    }
}

/// 单向的几行翻译卡和面对面的一行互相变：几行的卡轮流插成一行，切回来再分开（2026-12-27 Ralph 定）。
///
/// 正在用的那张留在原地，别的先在自己那行里横着让出空，再落下来插进去；放不下的从两边滑出去。
/// 每一枚都只挪位置，不消失再出现；半路再点一次就从眼前的位置往回走。
public struct CapsuleMerge: Equatable, Sendable {
    /// 一枚：两边各在哪。`y` 从最底下一行的顶上量，往上是负的。
    public struct Item: Equatable, Sendable {
        public let card: Int
        public let width: CGFloat
        public let solo: CGPoint
        public let face: CGPoint
    }

    public let solo: CapsuleFlow
    public let face: CapsuleFlow
    /// 后面的盖在前面的上面，正在用的那张最后。
    public let items: [Item]
    /// 正往哪边走。
    public private(set) var isFace: Bool
    /// 走到哪了：0 是单向的几行，1 是面对面的一行。
    public private(set) var share: CGFloat
    private var speed: CGFloat
    private var duration: CGFloat

    /// 从 `flow` 此刻的样子变成 `next`（同样的卡，刚排好）。两边对不上就返回 nil，还是先走再来。
    /// `duration`：和问候语一样长，一起停。
    public init?(from flow: CapsuleFlow, to next: CapsuleFlow, selected: Int?, duration: Double) {
        let count = flow.rows.reduce(0) { $0 + $1.cards.count }
        guard count > 1, count == next.rows.reduce(0, { $0 + $1.cards.count }), flow.isFace != next.isFace,
              flow.loops == next.loops, flow.page == next.page, duration > 0 else { return nil }
        let start = flow.settled(), middle = flow.page / 2
        // 以正在用的那张为准；没有的话，以屏幕正中那张为准。
        let anchor = selected ?? (0..<count).min {
            abs(start.nearest($0, to: middle - 60) + 60 - middle) < abs(start.nearest($1, to: middle - 60) + 60 - middle)
        } ?? 0
        guard anchor >= 0, anchor < count else { return nil }
        let from = start.shown(anchor).map { start.frame($0.row, $0.place).minX } ?? start.nearest(anchor, to: middle)
        var end = next
        end.put(anchor, at: from)
        end.reveal(anchor, isInstant: true)
        let to = end.shown(anchor).map { end.frame($0.row, $0.place).minX } ?? end.nearest(anchor, to: from)
        let toFace = next.isFace
        let solo = toFace ? start : end, face = toFace ? end : start
        let here = Line(solo, anchor: anchor, at: toFace ? from : to, count: count)
        let there = Line(face, anchor: anchor, at: toFace ? to : from, count: count)
        var items: [Item] = []
        let steps = flow.loops ? (-3 * count)..<(3 * count) : (-anchor)..<(count - anchor)
        for step in steps {
            let one = here.spot(step), other = there.spot(step)
            guard one.x < flow.page && one.x + one.width > 0 || other.x < flow.page && other.x + other.width > 0 else { continue }
            items.append(Item(card: one.card, width: one.width, solo: CGPoint(x: one.x, y: one.y), face: CGPoint(x: other.x, y: other.y)))
        }
        self.solo = solo
        self.face = face
        self.items = items.filter { $0.card != anchor }.sorted { $0.solo.y < $1.solo.y } + items.filter { $0.card == anchor }
        isFace = toFace
        share = toFace ? 0 : 1
        self.duration = CGFloat(duration)
        speed = (toFace ? 1 : -1) / CGFloat(duration)
    }

    /// 停下来以后就是这一套。
    public var flow: CapsuleFlow { isFace ? face : solo }
    public var isDone: Bool { share == (isFace ? 1 : 0) }

    /// 半路又切回来。
    public mutating func turn(toFace next: Bool, duration: Double) {
        isFace = next
        self.duration = max(0.1, CGFloat(duration))
    }

    public mutating func step(_ dt: CGFloat) -> Bool {
        // 半路折回时先收住再往回，不是一下子掉头。
        let goal = (isFace ? 1 : -1) / duration, change = 2 / duration * dt / 0.12
        speed += max(-change, min(change, goal - speed))
        share = max(0, min(1, share + speed * dt))
        return !isDone
    }

    /// 这一枚现在在哪。先横着让开，再上下走，谁也不压着谁。
    public func origin(_ item: Item) -> CGPoint {
        let across = Self.soft(share / 0.62), down = Self.soft((share - 0.4) / 0.6)
        return CGPoint(x: item.solo.x + (item.face.x - item.solo.x) * across, y: item.solo.y + (item.face.y - item.solo.y) * down)
    }

    private static func soft(_ value: CGFloat) -> CGFloat {
        let x = max(0, min(1, value))
        return x * x * (3 - 2 * x)
    }

    /// 把一套里重复排的那些枚按「离正在用的那张第几张」数下来，两边同一个数就是同一枚。
    private struct Line {
        let flow: CapsuleFlow
        let anchor: Int
        let count: Int
        /// 每一行各要挪几遍，才和正在用的那张挨着。
        var turns: [Int]

        init(_ flow: CapsuleFlow, anchor: Int, at x: CGFloat, count: Int) {
            self.flow = flow
            self.anchor = anchor
            self.count = count
            turns = Array(repeating: 0, count: flow.rows.count)
            guard flow.loops else { return }
            let own = flow.rows.firstIndex { $0.cards.contains(anchor) } ?? 0, middle = x + width(anchor) / 2
            for row in flow.rows.indices {
                var near = 0, away = 1
                while row != own, near == 0, away < count {
                    if self.row(of: card(away)) == row { near = away } else if self.row(of: card(-away)) == row { near = -away }
                    away += 1
                }
                let want = row == own ? x : middle - width(card(near)) / 2
                turns[row] = Int(((want - spot(near).x) / flow.rows[row].period).rounded())
            }
        }

        func card(_ step: Int) -> Int { ((anchor + step) % count + count) % count }
        private func row(of card: Int) -> Int { card % flow.rows.count }
        private func width(_ card: Int) -> CGFloat { flow.rows[row(of: card)].widths[card / flow.rows.count] }

        func spot(_ step: Int) -> (card: Int, x: CGFloat, y: CGFloat, width: CGFloat) {
            let card = card(step), row = row(of: card), own = flow.rows[row]
            let turn = turns[row] + (anchor + step - card) / count
            return (card, flow.offset(row) + own.stops[card / flow.rows.count] + CGFloat(turn) * own.period,
                    CGFloat(row - flow.rows.count + 1) * CapsuleFlow.pitch, width(card))
        }
    }
}

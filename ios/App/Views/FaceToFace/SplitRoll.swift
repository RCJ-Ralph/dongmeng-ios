import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import Observation
import LiveTransCore

/// 半页字幕滚到哪了。刻度、文字颜色、圆圈都看同一个带小数的位置，所以拖哪一个，其余的都一起连续地走。
/// 位置记成「哪一句 + 滑过去几分之几」，不记序号：前面插进新的一句时，往回看的这一半不会动。
@Observable final class SplitRoll {
    /// 滑到最前面的那一句；nil 是最新一句。
    var id: UUID?
    /// 这一句往中线滑出去了几分之几，0..<1。
    var fraction: Double = 0
    /// 正在看的那句有多高（两句之间按比例），橙格对准它的正中。
    var lineHeight: CGFloat = 0

    /// 高过半页的句子怎么停，跟着半页的大小走。
    @ObservationIgnored var long = LongSentence(page: .infinity, fade: 0)
    /// 正在看的那句放不下半页时，开头已经滑出去多少。
    @ObservationIgnored var slid: CGFloat = 0
    /// 停在句尾。最新一句再变长就跟着走；自己往上翻了就不跟。
    @ObservationIgnored var atTail = true
    /// 上次滑到位时，这一句放不下的部分有多少；比它多了就是又变长了。
    @ObservationIgnored var aimed: CGFloat = 0

    /// 单向：各句停在哪另有算法（`SoloStops`），每次排版变了算一次。nil 是面对面，每句都停在自己的开头。
    @ObservationIgnored private(set) var stops: SoloStops?

    /// 系统量停靠位置时，比从第一句顶上量少多少，见 `SplitSnap`。
    @ObservationIgnored var snapShift: CGFloat = 0

    /// 正在自己滑到位（松手、点一格、来新句子）时用的动画；没在滑是 nil。
    @ObservationIgnored private(set) var glide: Animation?
    @ObservationIgnored var rows: [SplitRowSpot] = []
    @ObservationIgnored weak var scrollView: UIScrollView?
    /// 手指最后一次动和抬起的时间。
    @ObservationIgnored var touch = TouchRest()
    /// 自己滑的途中手来过没有。
    @ObservationIgnored var finish = GlideFinish()
    /// App 忙时系统漏算的那段，见 `SlideCatchUp`。
    @ObservationIgnored var late = SlideCatchUp()
    /// 这一下补回了多少，屏幕上往下是正；没漏是 0。
    @ObservationIgnored private(set) var missed: CGFloat = 0
    @ObservationIgnored var proxy: ScrollViewProxy?
    /// 上次排版时的文字，见 `stamp`。变了就是前面插进了新句子，或者前面那句变长了。
    @ObservationIgnored private var seenStamp: Int?
    @ObservationIgnored private var holdUntil: ContinuousClock.Instant?
    /// 文字变的那一刻正在看哪一句。
    @ObservationIgnored private var pinned: UUID?
    @ObservationIgnored private var glideEnd: Task<Void, Never>?
    @ObservationIgnored private var rest: Task<Void, Never>?

    /// 单向：自己一帧一帧滑过去，见 `run`。没有是 nil。
    private struct Run {
        let goal: @MainActor () -> CGFloat?
        let duration: Double
        /// 去的是最新一句。
        let isHome: Bool
        /// 半路被打断。
        let lost: () -> Void
        let ended: @MainActor () -> Void
        var start: CGFloat
        /// 这一帧滑到哪了。
        var now: CGFloat
        var time: Double = 0
    }
    @ObservationIgnored private var running: Run?
    @ObservationIgnored private var runner: FrameTicker?
    /// 第几次滑。上一次的帧可能还会再来一下，认出来就不理它。
    @ObservationIgnored private var runs = 0
    /// 和 `LT.Motion.settle` 同一条曲线。
    private static let settling = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.22, y: 1), endControlPoint: UnitPoint(x: 0.36, y: 1))

    /// 手指拖着字幕每走一步都来一次，松手、取消也来。
    @ObservationIgnored var onPan: (@MainActor (UIPanGestureRecognizer) -> Void)?
    @ObservationIgnored fileprivate var panWatcher: PanWatcher?
    /// 点在这儿（屏幕上的位置）要不要管；要管的点一下，叫 `onTap`。
    @ObservationIgnored var takesTap: (@MainActor (CGPoint) -> Bool)?
    @ObservationIgnored var onTap: (@MainActor () -> Void)?
    /// 滚动位置只能停在整像素上，差的那一点攒着，下一帧补上，不然字会一点点漂。
    @ObservationIgnored private var owed: CGFloat = 0

    /// 正在看的（大字）是哪句；nil 是最新一句。
    @ObservationIgnored var large: UUID?
    /// 松手后中线还在走，字由这里带着滑到位，见 `SlideCarry`；没有是 nil。
    @ObservationIgnored private var carry: SlideCarry?
    @ObservationIgnored private var carrier: FrameTicker?
    /// 字由这里带着时，滚动位置该在哪；中线还要走多少；带了多久。
    @ObservationIgnored private var spot: CGFloat = 0
    @ObservationIgnored private var fallLeft: CGFloat = 0
    @ObservationIgnored private var carried: Double = 0

    #if DEBUG
    /// 系统每次来问「停在哪」：什么时候问的、答的是第几句（从 1 数）、那时的速度。只给测试看。
    struct Aim {
        let time: CFTimeInterval
        let index: Int
        let speed: CGFloat
    }
    @ObservationIgnored private(set) var aims: [Aim] = []
    /// 每句真的画在屏幕哪里。
    let dots = SlideDots()

    func aim(at y: CGFloat, speed: CGFloat) {
        guard let nearest = rows.indices.min(by: { abs(rows[$0].y - y) < abs(rows[$1].y - y) }) else { return }
        if aims.count > 200 { aims.removeFirst(100) }
        aims.append(Aim(time: CACurrentMediaTime(), index: nearest + 1, speed: speed))
    }
    #endif

    @MainActor func beginHold() {
        #if DEBUG
        if running != nil { GlideTrace.shared.reread += 1 }
        #endif
        owed = 0
        cancelCarry()
        cancelRun()
    }

    // MARK: - 单向：停在哪、自己滑过去

    /// 排版变了：重新算各句停在哪。只是滚动，各句的位置不变，不重算。
    func layStops(from before: [SplitRowSpot], unit: CGFloat, isWhole: Bool) {
        let isSame = stops?.stops.count == rows.count && before.elementsEqual(rows) { (one: SplitRowSpot, two: SplitRowSpot) -> Bool in
            one.id == two.id && one.y == two.y && one.height == two.height && one.line == two.line
        }
        guard !isSame || isWhole != wasWhole else { return }
        wasWhole = isWhole
        let all: [SoloStops.Row] = rows.map { (row: SplitRowSpot) -> SoloStops.Row in
            SoloStops.Row(y: Double(row.y), height: Double(row.height), overflow: Double(overflow(row)))
        }
        stops = SoloStops(rows: all, unit: Double(unit), isWhole: isWhole)
    }
    @ObservationIgnored private var wasWhole = false

    /// 滚到哪了，从最新一句量起，往旧的是正。
    private func here(_ inset: CGFloat) -> CGFloat? { rows.first.map { $0.y - $0.top + inset } }

    /// 离最新一句多远。
    func away(inset: CGFloat) -> CGFloat { stops == nil ? 0 : max(0, (here(inset) ?? 0) - (rows.first?.y ?? 0)) }

    /// 第几句停在哪；排不到是 nil。
    private func stop(_ index: Int) -> CGFloat? {
        if let stops { return stops.stops.indices.contains(index) ? CGFloat(stops.stops[index]) : nil }
        return rows.indices.contains(index) ? rows[index].y : nil
    }

    /// 这一句停下以后，还能往旧的那头翻多远。
    private func extra(_ index: Int) -> CGFloat {
        if let stops { return stops.ends.indices.contains(index) ? CGFloat(stops.ends[index] - stops.stops[index]) : 0 }
        return rows.indices.contains(index) ? overflow(rows[index]) : 0
    }

    func stop(of id: UUID) -> CGFloat? { rows.firstIndex { $0.id == id }.flatMap { stop($0) } }

    /// 一帧一帧滑到 `goal`。途中刻度、深浅照样看字滑到了哪；排版变了，去的地方跟着变。手一按上来就停。
    @MainActor func run(duration: Double, isHome: Bool, to goal: @escaping @MainActor () -> CGFloat?, lost: @escaping () -> Void,
                        ended: @escaping @MainActor () -> Void) {
        cancelCarry()
        cancelRun()
        cancelGlide()
        rest?.cancel()
        guard let scrollView else { return }
        // 惯性还在滑的，先停住。
        if scrollView.isDecelerating { scrollView.setContentOffset(scrollView.contentOffset, animated: false) }
        let from: CGFloat = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        finish.begin(touching: isTouched)
        #if DEBUG
        GlideTrace.shared.began += 1
        // 测试用：滑这么久，来得及在途中再甩一下。
        let duration: Double = max(duration, UserDefaults.standard.double(forKey: "LTGlideLong"))
        #endif
        running = Run(goal: goal, duration: duration, isHome: isHome, lost: lost, ended: ended, start: from, now: from)
        runs += 1
        let turn = runs
        runner = FrameTicker { [weak self] dt in
            guard let self, self.runs == turn else { return false }
            return MainActor.assumeIsolated { self.stepRun(dt) }
        }
    }

    @MainActor private func stepRun(_ dt: Double) -> Bool {
        guard var next = running, let scrollView else { return false }
        guard !scrollView.isTracking else {
            #if DEBUG
            GlideTrace.shared.reread += 1
            #endif
            cancelRun()
            return false
        }
        next.time += dt
        guard let goal = next.goal() else {
            // 那一句还没排出来，等一下。
            running = next
            guard next.time > 0.3 else { return true }
            cancelRun()
            return false
        }
        let share: Double = next.duration > 0 ? min(1, next.time / next.duration) : 1
        let y: CGFloat = next.start + (goal - next.start) * CGFloat(share < 1 ? Self.settling.value(at: share) : 1)
        scrollView.contentOffset.y = y - scrollView.adjustedContentInset.top
        next.now = y
        running = next
        guard share >= 1 else { return true }
        running = nil
        runner = nil
        next.ended()
        return false
    }

    func cancelRun() {
        let lost = running?.lost
        running = nil
        runner = nil
        lost?()
    }

    var isRunning: Bool { running != nil }
    /// 正往最新一句滑：途中又来新句子，也算停在最新。
    var headsHome: Bool { running?.isHome ?? false }
    /// 手指动过、自己滑过：停下以后要对准一句。只是上面多出句子、挪了一下补回来的，不算。
    @ObservationIgnored var isLoose = false

    /// 一屏放得下：手指往哪边拉都只挪一点点就拉不动了。`place`：手指往旧的那边走了多少，`unit`：画布 1 点多长。
    @MainActor func stretch(to place: Double, unit: CGFloat) {
        guard let scrollView, scrollView.isDragging else { return }
        let most = 30.0, pull = abs(place)
        let shift: Double = (1 - 1 / (pull * 0.55 / most + 1)) * most
        scrollView.contentOffset.y = CGFloat(place < 0 ? -shift : shift) * unit - scrollView.adjustedContentInset.top
    }

    /// 松手了，中线还要走 `fall`（往下是正）。惯性和它方向相反、又滑不远时，不让系统自己滑：
    /// 停在同一个地方，字只往一边走。单向轻甩时不管方向都由这里带，见 `SlideCarry.isDropped`。
    /// `speed`：每秒往旧的滑多少；`ahead`：照惯性还要滑多远。
    @MainActor func beginCarry(speed: CGFloat, ahead: CGFloat, inset: CGFloat, fall: CGFloat) {
        guard let scrollView, let first = rows.first, let last = rows.last else { return }
        // 从滚动区自己量，不看 `rows`：手指走得快，松手时那一份还是上一次排版的，照它算会停偏。
        let now = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        #if DEBUG
        defer { if SlideTrial.asked != nil { SlideTrace.shared.release(speed: speed, ahead: ahead, fall: fall, isCarried: carry != nil) } }
        #endif
        // 拉过了头，让系统弹回来。
        let far: CGFloat = stops.map { first.y + CGFloat($0.room) } ?? last.y + overflow(last)
        guard now >= first.y, now <= far else { return }
        let reading = rows.contains { $0.id == large } ? large : first.id
        let goal: CGFloat = now + ahead
        // 分开写，编译器才推得快。
        let nearest: CGFloat? = rows.map(\.y).min { (one: CGFloat, two: CGFloat) -> Bool in abs(one - goal) < abs(two - goal) }
        let end: CGFloat = settle(at: goal, from: now, inset: inset, large: reading) ?? nearest ?? now
        // `stops` 有就是单向。面对面两样总是反着来，`isNeeded` 已经管到了。
        // 系统当成没有惯性时，停在离松手的地方最近的那句；和照手指的速度停的不是一处，就是真的要翻。
        let near: CGFloat = settle(at: now, from: now, inset: inset, large: reading) ?? now
        let isDropped: Bool = stops != nil && SlideCarry.isDropped(ahead: Double(ahead), fall: Double(fall), turns: abs(end - near) > 1)
        guard isDropped || SlideCarry.isNeeded(glide: Double(end - now), fall: Double(fall)) else { return }
        carry = SlideCarry(left: Double(fall - (end - now)), speed: Double(-speed))
        spot = scrollView.contentOffset.y
        fallLeft = fall
        carried = 0
        carrier = FrameTicker { [weak self] dt in
            guard let self else { return false }
            return MainActor.assumeIsolated { self.stepCarry(dt) }
        }
    }

    /// 字正由 `carry` 带着走、或者自己一帧一帧滑过去（`run`）时，它现在该在哪，从第一句顶上量；都没有是 nil。
    var carriedTo: CGFloat? {
        if let running { return running.now }
        guard carry != nil, let scrollView else { return nil }
        return spot + scrollView.adjustedContentInset.top
    }

    #if DEBUG
    /// 带到头停在哪，从第一句顶上量。
    var carriedGoal: CGFloat? { carry.flatMap { carry in carriedTo.map { $0 + fallLeft - CGFloat(carry.left) } } }
    #endif

    @MainActor private func stepCarry(_ dt: Double) -> Bool {
        guard var next = carry, let scrollView else { return false }
        carried += dt
        // 手又按上来，或者半路底栏改了主意、等太久了：放手，照常对齐到一句。
        guard !scrollView.isTracking, carried < 1.5 else {
            cancelCarry()
            return false
        }
        // 系统自己的惯性还在，停掉它。
        if scrollView.isDecelerating { scrollView.setContentOffset(scrollView.contentOffset, animated: false) }
        spot -= CGFloat(next.step(dt))
        scrollView.contentOffset.y = spot
        carry = next
        guard next.isDone, abs(fallLeft) < 0.05 else { return true }
        cancelCarry()
        return false
    }

    /// 帧还会再来一次，那时 `carry` 已经没了，自己停。
    func cancelCarry() {
        carry = nil
        carrier = nil
    }

    /// 手指按着时中线往下挪了 `distance`：滚动位置加上同样多，字还在手指底下。松手后由 `carry` 带着时也一样。
    func hold(against distance: CGFloat) {
        if carry != nil, let scrollView {
            fallLeft -= distance
            spot += distance
            scrollView.contentOffset.y = spot
            return
        }
        guard let scrollView, scrollView.isDragging, !scrollView.isDecelerating, distance != 0 else { return }
        let before = scrollView.contentOffset.y
        owed += distance
        scrollView.contentOffset.y = before + owed
        owed -= scrollView.contentOffset.y - before
    }

    /// 刚认出在滑：前面漏掉的一次补上，字回到手指底下。
    @MainActor func catchUp(_ pan: UIPanGestureRecognizer) {
        missed = 0
        #if DEBUG
        guard SlideTrial.catchesUp else { return }
        #endif
        // 忙的时候手指可能已经抬了，那时是 0 根；两根手指不管。
        guard let scrollView, pan.numberOfTouches <= 1 else { return }
        let gap = CGFloat(late.missed(counted: Double(pan.translation(in: nil).y)))
        guard gap != 0 else { return }
        missed = gap
        // 对方那半是倒着的，换成滚动区自己的上下。
        let from = scrollView.convert(CGPoint.zero, from: nil), to = scrollView.convert(CGPoint(x: 0, y: gap), from: nil)
        let now = scrollView.contentOffset.y
        let top = -scrollView.adjustedContentInset.top
        let bottom = max(top, scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - scrollView.bounds.height)
        scrollView.contentOffset.y = min(max(now - (to.y - from.y), min(top, now)), max(bottom, now))
    }

    /// 再往旧的走 `ahead`，停下来的是不是最新一句。
    func isLatest(ahead: CGFloat, inset: CGFloat) -> Bool {
        if let stops, let now = here(inset) {
            let place = stops.place(at: Double(now + ahead))
            return Double(place.index) + place.fraction < 0.5
        }
        let place = PositionBar.place(tops: rows.map { Double($0.top) }, overflows: rows.map { Double(overflow($0)) }, at: Double(inset + ahead))
        return Double(place.index) + place.fraction < 0.5
    }

    var isTouched: Bool { scrollView?.isTracking ?? false }
    var isMoving: Bool { isTouched || carry != nil || running != nil || scrollView?.isDecelerating ?? false }

    private func overflow(_ row: SplitRowSpot) -> CGFloat { CGFloat(long.overflow(row.height, line: row.line)) }

    /// 这一句放不下半页的部分；放得下、还没排出来都是 0。
    func overflow(of id: UUID) -> CGFloat {
        guard let row = rows.first(where: { $0.id == id }) else { return 0 }
        return overflow(row)
    }

    /// 屏幕上现在是第几句。`slid` 是放不下半页的一句已经滑出去多少。
    func place(inset: CGFloat) -> (id: UUID, fraction: Double, lineHeight: CGFloat, slid: CGFloat)? {
        if let stops, let now = here(inset) {
            let spot = stops.place(at: Double(now))
            guard let start = stop(spot.index), rows.indices.contains(spot.index) else { return nil }
            return (rows[spot.index].id, spot.fraction, 0, min(max(0, now - start), extra(spot.index)))
        }
        let place = PositionBar.place(tops: rows.map { Double($0.top) }, overflows: rows.map { Double(overflow($0)) }, at: Double(inset))
        guard rows.indices.contains(place.index) else { return nil }
        let row = rows[place.index]
        let next = rows.indices.contains(place.index + 1) ? rows[place.index + 1] : row
        // 放不下的一句，橙格对准看得见的那部分的正中。
        let clear = CGFloat(long.clear)
        let height = min(row.height, clear), nextHeight = min(next.height, clear)
        return (row.id, place.fraction, height + (nextHeight - height) * place.fraction, min(max(0, inset - row.top), overflow(row)))
    }

    /// 手抬起后停在哪，从第一句顶上量；nil 是照常对齐。`large` 是正在看的那句；`now`：现在滚到哪，不给就看上次排版的。
    func settle(at proposed: CGFloat, from now: CGFloat? = nil, inset: CGFloat, large: UUID?) -> CGFloat? {
        guard let first = rows.first else { return nil }
        // 单向、面对面都从同一个数算起，别各写各的：单向漏过一次 `now`，快甩长句会停偏（2027-01-02）。
        let current: Double = Double(now ?? first.y - first.top + inset)
        if let stops {
            let spots = zip(stops.stops, stops.ends).map { LongSentence.Row(top: $0, end: $1) }
            let reading = rows.firstIndex { $0.id == large }
            if let y = LongSentence.rest(at: Double(proposed), from: current, rows: spots, reading: reading) { return CGFloat(y) }
            let goal = Double(proposed)
            return stops.stops.min { (one: Double, two: Double) -> Bool in abs(one - goal) < abs(two - goal) }.map { CGFloat($0) }
        }
        let spots = rows.map { LongSentence.Row(top: Double($0.y), end: Double($0.y + overflow($0))) }
        guard let y = LongSentence.rest(at: Double(proposed), from: current, rows: spots,
                                        reading: rows.firstIndex(where: { $0.id == large })) else { return nil }
        return CGFloat(y)
    }

    /// 往回看时前面多出内容，要不要把正在看的按在原处。排版可能分几次到位，所以按住 0.3 秒。
    /// 只认文字变没变，不认它排的位置：没露出来的句子高度是系统估的，自己滚一下估的就会变，
    /// 按位置认会滚一下、变一点、再滚一下，停不下来（2026-12-27，单向松手后卡死）。
    func holds(_ stamp: Int, reading id: UUID?) -> Bool {
        if let seenStamp, seenStamp != stamp {
            holdUntil = .now + .milliseconds(300)
            pinned = id
        }
        seenStamp = stamp
        return holdUntil.map { ContinuousClock.now < $0 } ?? false
    }

    /// 手指还在动、还在滑、还拖着定位条时，前面多出内容：正在看的那句挪了多少，眼前的位置就加多少，手和惯性接着走，不设回旧位置。
    /// 中途换了一句就不补了：正在看的字大一号，换一句两句的高矮都变，再补会在两句之间来回跳。
    func nudge(from before: [SplitRowSpot], reading id: UUID) -> Bool {
        guard pinned == id, let scrollView, let old = before.first(where: { $0.id == id }),
              let new = rows.first(where: { $0.id == id }), abs(new.y - old.y) > 0.3 else { return false }
        if carry != nil { spot += new.y - old.y }
        running?.start += new.y - old.y
        running?.now += new.y - old.y
        scrollView.contentOffset.y += new.y - old.y
        return true
    }

    /// 正在看第 `index` 句时，从最新往回要排多少句：后面至少还有三十句，一次加三十。
    /// 不用 `LazyVStack`：没露出来的句子高度是它估的，甩一下松手，滑行途中估的高度一变它又重新预备，
    /// 每一帧都把自己叫醒，滑到半路停住，整个 App 卡死（2026-12-27）。
    static func reach(for index: Int) -> Int { (index / 30 + 2) * 30 }

    /// 每一句是谁、有多长，合成一个数。
    static func stamp(_ sentences: some Sequence<(UUID, Int)>) -> Int {
        var hasher = Hasher()
        for (id, length) in sentences {
            hasher.combine(id)
            hasher.combine(length)
        }
        return hasher.finalize()
    }

    @MainActor func beginGlide(_ animation: Animation, duration: Double, ended: @escaping @MainActor () -> Void) {
        cancelCarry()
        cancelRun()
        rest?.cancel()
        glideEnd?.cancel()
        glide = animation
        finish.begin(touching: isTouched)
        #if DEBUG
        GlideTrace.shared.began += 1
        // 测试用：对准的那一次晚这么久才来，来得及在这之前再甩一下。
        let wait = max(duration, UserDefaults.standard.double(forKey: "LTGlideLong"))
        #else
        let wait = duration
        #endif
        glideEnd = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(wait + 0.05))) != nil, !Task.isCancelled else { return }
            self?.glide = nil
            ended()
        }
    }

    /// 手又按上来，接着跟手。
    func cancelGlide() {
        glideEnd?.cancel()
        glide = nil
    }

    /// 手抬起、也不再滑了，再过 0.11 秒算停下。
    func waitForRest(_ rested: @escaping @MainActor () -> Void) {
        rest?.cancel()
        rest = Task { @MainActor [weak self] in
            repeat {
                guard (try? await Task.sleep(for: .milliseconds(110))) != nil, !Task.isCancelled else { return }
            } while self?.isMoving == true
            rested()
        }
    }

    /// 直接滚到 `id` 滑过去 `fraction` 的地方；没滑过去时，停在开头滑出去 `slid` 的地方。
    /// 这一句或下一句还没排出来时返回 false。`animated` 只在差得多时才有动画。
    @discardableResult
    func scroll(to id: UUID, fraction: Double = 0, slid: CGFloat = 0, animated: Bool = false) -> Bool {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return false }
        guard let start = stop(index) else { return false }
        guard fraction > 0 else { return scroll(to: start + min(slid, extra(index)), animated: animated) }
        guard let next = stop(index + 1) else { return false }
        let end = start + extra(index)
        return scroll(to: end + (next - end) * fraction, animated: animated)
    }

    /// 拖定位条时整句按比例走，长的句子也连续滑过去。`lead` 是开始拖时正文比这个比例多走的一段，拖满一句就补平。
    @discardableResult
    func scrub(to id: UUID, fraction: Double, lead: CGFloat) -> Bool {
        guard let y = even(id, fraction) else { return false }
        return scroll(to: y + lead, animated: false)
    }

    /// 开始拖定位条时，正文比按比例算的位置多走了多少。
    func lead(id: UUID, fraction: Double, inset: CGFloat) -> CGFloat {
        guard let first = rows.first, let y = even(id, fraction) else { return 0 }
        return first.y - first.top + inset - y
    }

    private func even(_ id: UUID, _ fraction: Double) -> CGFloat? {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return nil }
        guard let y = stop(index) else { return nil }
        guard fraction > 0 else { return y }
        guard let next = stop(index + 1) else { return nil }
        return y + (next - y) * fraction
    }

    private func scroll(to y: CGFloat, animated: Bool) -> Bool {
        guard let scrollView else { return false }
        let offset = y - scrollView.adjustedContentInset.top
        let distance = abs(scrollView.contentOffset.y - offset)
        if distance > 4, animated {
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: offset), animated: true)
        } else if distance > 0.3 {
            scrollView.contentOffset.y = offset
        }
        return true
    }
}

/// 定位条从哪开始拖的。记的是哪一句，不是第几句：拖着时前面插进新的，起点跟着往后挪，正在看的不跳。
struct SplitScrub {
    let id: UUID
    let fraction: Double
    /// 开始拖时正文多走的一段，见 `SplitRoll.lead`。
    let lead: CGFloat
    let bar: PositionBar

    /// 起点现在是第几句，拖到了第几句；那一句已经不在了是 nil。
    func position(draggedBy distance: Double, in ids: [UUID]) -> (start: Double, now: Double)? {
        guard let index = ids.firstIndex(of: id) else { return nil }
        let start = Double(index) + fraction
        return (start, bar.growing(to: ids.count).position(from: start, draggedBy: distance))
    }
}

/// 一句排在哪：`y` 从第一句顶上量，`top` 从中线量。
struct SplitRowSpot: Equatable {
    let id: UUID
    let y: CGFloat
    let top: CGFloat
    let height: CGFloat
    /// 一行多高。
    let line: CGFloat
}

/// 放不下半页的一句停在句尾时，滚动区顶上对着的地方。
struct SplitTail: Hashable {
    let id: UUID
}

/// 停下时对齐到一句的开头；高过半页的句子，中间和句尾也能停。
struct SplitSnap: ScrollTargetBehavior {
    let roll: SplitRoll
    let large: UUID?
    let inset: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        var aligned = target
        ViewAlignedScrollTargetBehavior().updateTarget(&aligned, context: context)
        // `rect` 从第一句顶上量起，还是把顶部留白也算在里面，看系统对齐到一句开头时落在哪，认出来就记住。
        // 高过半页的句子系统不对齐，原样还回来，这时认不出来，照上次的算。
        let top = aligned.rect.minY
        if abs(top - target.rect.minY) > 1 {
            if roll.rows.contains(where: { abs($0.y - top) < 1 }) {
                roll.snapShift = 0
            } else if roll.rows.contains(where: { abs($0.y - inset - top) < 1 }) {
                roll.snapShift = inset
            }
        }
        let shift = roll.snapShift
        // 松手以后半页还在跟着底栏变高变矮，每变一次系统都来问停在哪，答了就马上摆过去。字正由 App 带着走，就答它现在的位置；
        // 照常答某一句的开头，字会一格一格地跳（53159151642：滚动位置停在 42.5、75.4、108.5，正好是各句的开头）。带完了再照常对齐。
        if let y = roll.carriedTo {
            target.rect.origin.y = y - shift
            #if DEBUG
            // 记的是带到头停在哪，和别的时候一样能拿来对「说好停哪句，就停哪句」。
            if SlideTrial.asked != nil { roll.aim(at: roll.carriedGoal ?? y, speed: context.velocity.dy) }
            #endif
            return
        }
        // 停住再抬手，系统有时仍把停之前的速度交过来（2026-12-28 实测：停了 0.33 秒，速度还有 0.28），照它算会自己滑走。
        // 手指已经不动了，就从现在的位置算停在哪。
        if context.velocity.dy != 0, roll.touch.wasStill, let first = roll.rows.first {
            target.rect.origin.y = first.y - first.top + inset - shift
            aligned = target
            ViewAlignedScrollTargetBehavior().updateTarget(&aligned, context: context)
        }
        if let y = roll.settle(at: target.rect.minY + shift, inset: inset, large: large) {
            target.rect.origin.y = y - shift
        } else {
            target = aligned
        }
        #if DEBUG
        if SlideTrial.asked != nil { roll.aim(at: target.rect.minY + shift, speed: context.velocity.dy) }
        #endif
    }
}

struct SplitRowSpots: PreferenceKey {
    static let defaultValue: [SplitRowSpot] = []
    static func reduce(value: inout [SplitRowSpot], nextValue: () -> [SplitRowSpot]) {
        value += nextValue()
    }
}

/// 放在滚动内容里，找到外面的 `UIScrollView`。iOS 17 的 SwiftUI 没有「手指在不在」「真的停了没有」，也不能滚到两句中间。
struct ScrollViewFinder: UIViewRepresentable {
    let roll: SplitRoll

    func makeUIView(context: Context) -> FinderView {
        let view = FinderView()
        view.found = { [roll] scrollView in
            guard roll.scrollView !== scrollView else { return }
            roll.scrollView = scrollView
            scrollView.addGestureRecognizer(LiftWatcher(roll: roll))
            let watcher = PanWatcher(roll: roll)
            roll.panWatcher = watcher
            scrollView.panGestureRecognizer.addTarget(watcher, action: #selector(PanWatcher.panned))
            let tap = UITapGestureRecognizer(target: watcher, action: #selector(PanWatcher.tapped))
            tap.cancelsTouchesInView = false
            tap.delegate = watcher
            scrollView.addGestureRecognizer(tap)
        }
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: FinderView, context: Context) {}

    final class FinderView: UIView {
        var found: ((UIScrollView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var view = superview
            while let current = view {
                if let scrollView = current as? UIScrollView {
                    found?(scrollView)
                    return
                }
                view = current.superview
            }
        }
    }
}

/// 滚动区自己的拖动手势走到哪了。系统先滚字幕，再叫它。
@MainActor final class PanWatcher: NSObject, UIGestureRecognizerDelegate {
    private weak var roll: SplitRoll?

    init(roll: SplitRoll) { self.roll = roll }

    @objc func panned(_ pan: UIPanGestureRecognizer) {
        if pan.state == .began { roll?.catchUp(pan) }
        roll?.onPan?(pan)
    }
    @objc func tapped() { roll?.onTap?() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        roll?.takesTap?(touch.location(in: nil)) == true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
}

/// 只看手指什么时候动、什么时候抬，不认任何手势，也不挡别的手势。
final class LiftWatcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private weak var roll: SplitRoll?

    init(roll: SplitRoll) {
        self.roll = roll
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        #if DEBUG
        RollTrace.shared.press(roll?.scrollView)
        if let time = touches.map(\.timestamp).max() { SlideFarTrace.shared.press(roll, at: time) }
        if let touch = touches.first, SlideFarTrace.shared.roll !== roll { SlideTrace.shared.press(roll?.scrollView, at: touch.location(in: nil).y) }
        #endif
        roll?.touch = TouchRest()
        roll?.finish.touch()
        if let touch = touches.first { roll?.late.press(at: touch.location(in: nil), fingers: down(event).union(touches).count) }
        moved(touches, event)
        #if DEBUG
        // 测试用：按下以后 App 卡这么久，手指后面的动作攒在一起才到。
        let stall = UserDefaults.standard.double(forKey: "LTSlideStall")
        if stall > 0 { Thread.sleep(forTimeInterval: stall) }
        #endif
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        #if DEBUG
        if let touch = touches.first {
            SlideFarTrace.shared.move(roll, touch, event.coalescedTouches(for: touch) ?? [])
            if SlideFarTrace.shared.roll !== roll { SlideTrace.shared.move(to: touch.location(in: nil).y) }
        }
        #endif
        moved(touches, event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        #if DEBUG
        RollTrace.shared.lift(roll?.scrollView)
        #endif
        if let time = touches.map(\.timestamp).max() {
            roll?.touch.lift(at: time)
            #if DEBUG
            SlideFarTrace.shared.lift(roll, at: time)
            #endif
        }
        finish(event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        #if DEBUG
        SlideFarTrace.shared.cancel(roll)
        #endif
        roll?.late.forget()
        finish(event)
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

    /// 连系统并在这一步里的采样一起交过去，见 `TouchRest`。
    private func moved(_ touches: Set<UITouch>, _ event: UIEvent) {
        let all: [UITouch] = touches.flatMap { (touch: UITouch) -> [UITouch] in event.coalescedTouches(for: touch) ?? [touch] }
        let samples: [TouchRest.Sample] = all.map { (touch: UITouch) -> TouchRest.Sample in
            TouchRest.Sample(time: touch.timestamp, place: touch.location(in: nil))
        }
        let ordered = samples.sorted { $0.time < $1.time }
        roll?.touch.move(ordered)
        roll?.late.move(ordered)
    }

    /// 手指全抬起了才收工，等下一次。
    private func finish(_ event: UIEvent) {
        if down(event).isEmpty { state = .failed }
    }

    /// 这一半现在按着的手指。
    private func down(_ event: UIEvent) -> Set<UITouch> {
        (event.touches(for: self) ?? []).filter { $0.phase != .ended && $0.phase != .cancelled }
    }
}

/// 一句的字，连着旁白读的那一份。只看字、字号、语言，滑动时这些都不变，就不重做。
/// 53026794416 取样：滑动时每行每帧都重做一遍带语言的旁白文字，再和上一帧的逐个比，占主线程约 9%。颜色跟着滑动变，留在外面。
private struct SplitLineText: View, Equatable {
    let text: String
    let isLarge: Bool
    let language: DialLanguage

    var body: some View {
        Text(text)
            .modifier(SubtitleStyle(text: text, isLarge: isLarge, language: language))
            .spoken(text, in: language.id)
    }
}

/// 半页里的一句。大字 22（很长时 18），其余 15；正在看的一句是白色，相邻两句按滑过去的比例交接。
/// 自己说的一句前面有个圆圈，对方说的没有（2026-12-25 Ralph 定）。
struct SplitRow: View {
    let line: FaceToFaceSplitView.Sentence
    let index: Int
    /// `roll.id` 是第几句。
    let base: Int
    let roll: SplitRoll
    let isLarge: Bool
    let isCurrent: Bool
    let language: DialLanguage
    let name: String
    let long: LongSentence
    /// 正文第一行离滚动区顶多远。
    let inset: CGFloat
    /// 正在念这一句（只在短频快）。
    let isVoiced: Bool
    let sx: CGFloat
    let sy: CGFloat

    /// 「自己说的」圆圈：直径，和离正文左边多远。
    private static let markSize: CGFloat = 8
    private static let markOffset: CGFloat = -17
    /// 大字和下面一句多隔一点。
    static let currentGap: CGFloat = 2

    var body: some View {
        let distance = abs(Double(index - base) - roll.fraction)
        let weight = max(0, 1 - distance)
        let style = SubtitleStyle(text: line.text, isLarge: isLarge, language: language)
        Group {
            if line.text.isEmpty {
                WaitingDots(unit: sx).frame(height: style.lineHeight)
            } else {
                SplitLineText(text: line.text, isLarge: isLarge, language: language)
                    .equatable()
                    .modifier(RightAligned(isOn: language.isRightToLeft))
                    .foregroundStyle(LT.Color.subtitle(isMine: line.isMine, current: weight))
                    // 还在出字时直接换上新文字，不整句淡入淡出；说完以后换字号仍有过渡。
                    .contentTransition(line.isOpen ? .identity : .interpolate)
                    .modifier(VoiceGlow(isOn: isVoiced))
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: SplitRowSpots.self,
                                       value: [SplitRowSpot(id: line.id,
                                                            y: proxy.frame(in: .named("lines")).minY,
                                                            top: proxy.frame(in: .named("roll")).minY,
                                                            height: proxy.size.height,
                                                            line: style.lineHeight)])
                // 滑到句尾时对准这里。
                VStack(spacing: 0) {
                    Color.clear.frame(width: 1, height: CGFloat(long.overflow(proxy.size.height, line: style.lineHeight)))
                    Color.clear.frame(width: 1, height: 1).id(SplitTail(id: line.id))
                }
                .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topLeading) {
            if line.isMine {
                GeometryReader { row in
                    let overflow = CGFloat(long.overflow(row.size.height, line: style.lineHeight))
                    let inset = self.inset
                    mark(weight)
                        .offset(x: Self.markOffset * sx, y: (style.lineHeight - Self.markSize * sx) / 2)
                        // 长的句子开头滑出去以后，圆圈留在看得见的第一行，还认得出是谁说的。
                        .visualEffect { content, proxy in
                            content.offset(y: min(max(0, inset - proxy.frame(in: .named("roll")).minY), overflow))
                        }
                }
            }
        }
        .padding(.bottom, isLarge ? Self.currentGap * sy : 0)
        // 离正在看的那句越远越淡，每句淡一点；最淡 0.72。
        .opacity(distance <= 1 ? 1 : max(0.72, 1.07 - distance * 0.07))
        .accessibilityValue(line.isMine ? "自己说的" : "对方说的")
        .accessibilityIdentifier(isCurrent ? "f2f.\(name).current" : "f2f.\(name).line")
    }

    /// 用 Apple 蓝，灰白的空心圆会像句号（2026-12-25 Ralph 定）。平时是小空心圆；正在看的那句变大、变实心，和右边最长那格呼应。
    private func mark(_ weight: Double) -> some View {
        Circle()
            .strokeBorder(LT.Color.talk, lineWidth: 1.5 * sx)
            .background(Circle().fill(LT.Color.talk).opacity(weight))
            .frame(width: Self.markSize * sx, height: Self.markSize * sx)
            .scaleEffect(0.8 + 0.2 * weight)
            .accessibilityHidden(true)
    }
}

/// 阿拉伯语从右往左写，每行从右边起；圆圈仍在左边那一列。
private struct RightAligned: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            content
        }
    }
}

/// 字幕的字号和行高：22/29、18/25、15/21，中英文一样，字在一行的正中。
/// 字体自带的行高不一样（思源黑体 1.448、Sora 1.26），不管的话两半疏密不同，圆圈和橙格也对不准。
struct SubtitleStyle: ViewModifier {
    let lineHeight: CGFloat
    private let font: Font
    private let natural: CGFloat

    init(text: String, isLarge: Bool, language: DialLanguage) {
        self.init(size: isLarge ? (SubtitleSize.isLong(text) ? 18 : 22) : 15, lineHeight: Self.lineHeight(text: text, isLarge: isLarge),
                  han: isLarge ? .bold : .medium, sora: isLarge ? .semibold : .regular, language: language)
    }

    init(size: CGFloat, lineHeight: CGFloat, han: LTFont.HanWeight, sora: LTFont.SoraWeight, language: DialLanguage) {
        self.lineHeight = lineHeight
        let isChinese = language == .chinese
        font = isChinese ? LTFont.hanFixed(size, han) : LTFont.soraFixed(size, sora)
        natural = Self.natural(isChinese ? han.name : sora.name, size) ?? lineHeight
    }

    /// 字体自带的行高：一共就那么几种字号，滑动时每行每帧都要，记下来不重复造字体。
    private static let naturals = NSCache<NSString, NSNumber>()

    private static func natural(_ name: String, _ size: CGFloat) -> CGFloat? {
        let key = "\(name) \(size)" as NSString
        if let known = naturals.object(forKey: key) { return CGFloat(known.doubleValue) }
        guard let height = UIFont(name: name, size: size)?.lineHeight else { return nil }
        naturals.setObject(NSNumber(value: Double(height)), forKey: key)
        return height
    }

    static func lineHeight(text: String, isLarge: Bool) -> CGFloat {
        isLarge ? (SubtitleSize.isLong(text) ? 25 : 29) : 21
    }

    func body(content: Content) -> some View {
        content
            .font(font)
            .environment(\._lineHeightMultiple, lineHeight / natural)
            .fixedSize(horizontal: false, vertical: true)
            // 行高的增减都算在字的上方，挪一半回来，字才在正中。
            .offset(y: (natural - lineHeight) / 2)
    }
}

/// 快速定位条的刻度。一格一句，像拨轮：橙色那格最长，始终对准正在看的那句的正中，换句子时是刻度在动。
/// 左右各四格逐格变短，其余一样短；长短和颜色一起过渡。
/// 句子少就短，多一句长出一格；格距、粗细、颜色从头到尾不变（2026-12-25 Ralph 定）。
struct SplitTicks: View {
    let ids: [UUID]
    let base: Int
    let roll: SplitRoll
    let bar: PositionBar
    let isTalking: Bool
    let height: CGFloat
    /// 正文第一行的顶离中线多远。
    let textTop: CGFloat
    let sx: CGFloat
    let sy: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let position = Double(base) + roll.fraction
        let anchor = textTop + (roll.lineHeight > 0 ? roll.lineHeight : 29) / 2
        let visible = bar.visible(around: Int(position.rounded()), before: Double(anchor), after: Double(height - anchor))
        // 每格认自己的句子，不认序号：来了新句子，整条往外滚一格；往回看的这一半前后一样，自然不动。
        let ticks = visible.filter(ids.indices.contains).map { Tick(id: ids[$0], index: $0) }
        ZStack(alignment: .topTrailing) {
            Color.clear
            ForEach(ticks) { tick in
                TickMark(distance: abs(Double(tick.index) - position), current: isTalking ? LT.Color.talk : LT.Color.accent, sx: sx, sy: sy)
                    .transition(reduceMotion ? .opacity
                                : .modifier(active: GrowAcross(scale: 0.01), identity: GrowAcross(scale: 1)).combined(with: .opacity))
                    .offset(y: anchor + CGFloat((Double(tick.index) - position) * bar.pitch) - TickMark.height * sy / 2)
            }
            .padding(.trailing, TickMark.trailing * sx)
        }
        .animation(roll.glide, value: roll.lineHeight)
        .animation(LT.Motion.settle(reduceMotion, 0.46), value: ids.count)
    }

    private struct Tick: Identifiable {
        let id: UUID
        let index: Int
    }
}

/// 一格刻度：离正在看的那句 `distance` 句远。
struct TickMark: View {
    let distance: Double
    /// 正在看的那一格的颜色。
    let current: Color
    let sx: CGFloat
    let sy: CGFloat

    static let trailing: CGFloat = 8.9
    static let height: CGFloat = 2

    var body: some View {
        let width = PositionBar.value([14, 11.5, 9.5, 8, 7, 6], at: distance)
        let opacity = PositionBar.value([1, 0.85, 0.7, 0.57, 0.46, 0.38], at: distance)
        let weight = max(0, 1 - distance)
        ZStack {
            Capsule().fill(LT.Color.icon).opacity(opacity * (1 - weight))
            Capsule().fill(current).opacity(weight)
                .animation(LT.Motion.quick, value: current)
        }
        .frame(width: CGFloat(width) * sx, height: Self.height * sy)
    }
}

/// 新刻度从右往左横着长出来，高低不变。
struct GrowAcross: ViewModifier {
    let scale: CGFloat

    func body(content: Content) -> some View {
        content.scaleEffect(x: scale, y: 1, anchor: .trailing)
    }
}

#if DEBUG
/// 只给界面测试看：最近一次拖动，抬手那一刻手指和字幕各走了多少。
/// 手指从系统认出拖动时算起：认出之前那一截（实测 10 到 21 点）系统不给，App 管不着。
@MainActor @Observable
final class RollTrace {
    static let shared = RollTrace()
    private(set) var text = ""
    @ObservationIgnored private var start: CGFloat = 0

    func press(_ view: UIScrollView?) { start = view?.contentOffset.y ?? 0 }

    func lift(_ view: UIScrollView?) {
        guard let view else { return }
        let finger = view.panGestureRecognizer.translation(in: nil).y
        text = String(format: "%.2f %.2f", finger, start - view.contentOffset.y)
    }
}

/// 只给界面测试看：字幕自己滑了几次，其中几次途中手来过、没有拽回去。单向一帧一帧滑的（`run`）也算。
@MainActor @Observable
final class GlideTrace {
    static let shared = GlideTrace()
    var began = 0
    var reread = 0
}

/// 眼睛看不到的 1×1 元素 debug.glide，值是「滑了几次 手来过几次」。
struct GlideTraceElement: View {
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("对准记录")
            .accessibilityValue("\(GlideTrace.shared.began) \(GlideTrace.shared.reread)")
            .accessibilityIdentifier("debug.glide")
    }
}

/// 眼睛看不到的 1×1 元素 debug.roll，值是「手指 字幕」。
struct RollTraceElement: View {
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("拖动记录")
            .accessibilityValue(RollTrace.shared.text)
            .accessibilityIdentifier("debug.roll")
    }
}
#endif

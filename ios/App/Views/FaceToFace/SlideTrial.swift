import SwiftUI
import UIKit
import LiveTransCore
import Observation

/// 面对面「滑一滑就专注」：平时一直是 `fall`。测试包带 `-LTSlide` 可以换成别的做法来比，也才记下每一帧（`SlideTrace`）。
/// - `fall`：照画板，推过一半中线就往下走，同时补滚动位置。
/// - `wait`：退路，手指按着时中线不动，松手才走。
/// - `plain`：对照，底栏、中线都不带，只记滑字幕这一件事：同一台机器一秒画几帧、松手以后字怎么停。
enum SlideTrial: String {
    case fall, wait, plain

    #if DEBUG
    static let asked = UserDefaults.standard.string(forKey: "LTSlide").flatMap { SlideTrial(rawValue: $0) }
    static let current = asked ?? .fall
    /// 测试用：`-LTSlideCatch NO` 不补 App 忙时漏掉的那段（见 `SlideCatchUp`），拿来对照。
    static let catchesUp = UserDefaults.standard.object(forKey: "LTSlideCatch") == nil || UserDefaults.standard.bool(forKey: "LTSlideCatch")
    #else
    static let current = SlideTrial.fall
    #endif
}

#if DEBUG
/// 只给界面测试看：从按下到松手后全停稳（最多 10 秒），每次画面排好以后，手指和字幕各在哪、底栏和中线走到几分。
@MainActor @Observable final class SlideTrace {
    static let shared = SlideTrace()

    private struct Spot: Equatable {
        var finger: CGFloat
        var text: CGFloat
        var sink: CGFloat
        var focus: CGFloat
        var offset: CGFloat
        var time: CFTimeInterval
        /// 松手以后每句的顶上在屏幕哪里。换大字时上面的句子变矮，整块字幕跟着挪，正在看的那句其实没动，只看 `text` 会当成来回。
        var lines: [UUID: CGFloat] = [:]
        /// 同一时刻，每句真的画在屏幕哪里（`SlideDots`）。
        var drawn: [UUID: CGFloat] = [:]

        func isSamePlace(as other: Spot) -> Bool {
            finger == other.finger && text == other.text && sink == other.sink && focus == other.focus && lines == other.lines && drawn == other.drawn
        }
    }

    /// 第一行是总结，第二行是每一次的「第几毫秒,手指,字幕,底栏,中线」：手指、字幕乘了 10，后两个乘 100。
    private(set) var text = ""
    @ObservationIgnored private var spots: [Spot] = []
    @ObservationIgnored private var lifted: Int?
    /// App 自己叫字滑到第几句：「第几毫秒,第几句,要滑几秒,那一刻滚动位置,系统还在滑没有」。
    @ObservationIgnored private var glides: [String] = []
    @ObservationIgnored private weak var view: UIScrollView?
    @ObservationIgnored private var state: (() -> (CGFloat, CGFloat))?
    @ObservationIgnored private weak var roll: SplitRoll?
    /// 字由 App 带着走时，每一帧画出来的滚动位置和 App 刚写进去的差多少。系统半路把它摆到别处，这里就看得出来，和机器快慢无关。
    @ObservationIgnored private var slips: [CGFloat] = []
    /// 松手那一刻：手指多快、照惯性还要滑多远、那时滚动位置、中线还要走多少、字有没有由 App 带着走。
    @ObservationIgnored private var letGo = ""
    @ObservationIgnored private var observer: CFRunLoopObserver?
    @ObservationIgnored private var end: Task<Void, Never>?
    /// 按下那一刻手指和字幕各在哪，手指现在在哪：都是手指真的位置，不是系统算的位移。
    @ObservationIgnored private var origin: (finger: CGFloat, text: CGFloat)?
    @ObservationIgnored private var live: CGFloat = 0
    /// 认出在滑以后每一帧，字幕走的减去手指走的，都从按下算。App 忙时补没补对，只有这样量得到：补的那一下在 `start` 前面。
    @ObservationIgnored private var drifts: [CGFloat] = []

    func press(_ view: UIScrollView?, at finger: CGFloat) {
        guard let view else { return }
        origin = (finger: finger, text: view.convert(CGPoint.zero, to: nil).y)
        live = finger
    }

    func move(to finger: CGFloat) { live = finger }

    /// `state`：底栏、中线各走到几分。
    func start(_ view: UIScrollView, roll: SplitRoll, state: @escaping () -> (CGFloat, CGFloat)) {
        finish()
        self.view = view
        self.state = state
        self.roll = roll
        slips = []
        spots = []
        glides = []
        drifts = []
        letGo = ""
        lifted = nil
        text = ""
        // 排在 SwiftUI 排版和系统提交画面（2000000）后面，看到的就是这一帧真的画出来的。
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 2_000_001) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.note()
                self?.measure()
            }
        }
        self.observer = observer
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        // 起点马上记，不等下一帧：慢的机器上等到第一帧，手指已经走掉一大截。
        note()
    }

    /// 不是手指拖的：还没在记就从现在记起，记到停稳。
    func follow(_ view: UIScrollView, roll: SplitRoll, state: @escaping () -> (CGFloat, CGFloat)) {
        guard observer == nil else { return }
        start(view, roll: roll, state: state)
        lift()
    }

    func lift() {
        guard observer != nil, lifted == nil else { return }
        lifted = spots.count
        if !spots.isEmpty {
            spots[spots.count - 1].lines = placed(at: spots[spots.count - 1].text)
            spots[spots.count - 1].drawn = roll?.dots.places ?? [:]
        }
        end = Task { @MainActor [weak self] in
            // 底栏、中线都到头，字也不滑了，再没有新的一帧，才算停稳。
            let limit = CACurrentMediaTime() + 10
            while CACurrentMediaTime() < limit {
                guard (try? await Task.sleep(for: .milliseconds(100))) != nil, !Task.isCancelled, let self else { return }
                if isSettled { break }
            }
            self?.finish()
        }
    }

    func release(speed: CGFloat, ahead: CGFloat, fall: CGFloat, isCarried: Bool) {
        guard observer != nil, let view, let first = spots.first else { return }
        let time = Int((CACurrentMediaTime() - first.time) * 1000)
        letGo = "\(time)，手指每秒 \(Int(speed))，还要滑 \(Int(ahead))，滚动位置 \(Int(view.contentOffset.y.rounded()))，中线还要走 \(Int(fall))，\(isCarried ? "App 带着走" : "系统自己滑")"
    }

    /// 52997615117 甩回来停在最新一句，53008272611 快到时一帧里跳回 67 点、停在第 3 句。记下是谁叫它滑的。
    func mark(to index: Int, duration: Double) {
        guard observer != nil, let view, let first = spots.first else { return }
        let time = Int((CACurrentMediaTime() - first.time) * 1000)
        let place = Int(view.contentOffset.y.rounded())
        glides.append("\(time),\(index + 1),\(duration),\(place),\(view.isDecelerating ? "还在滑" : "停了")")
    }

    private var isSettled: Bool {
        guard let view, let last = spots.last else { return true }
        let atEnds = [last.sink, last.focus].allSatisfy { $0 < 0.002 || $0 > 0.998 }
        return atEnds && !view.isDecelerating && roll?.isMoving != true && CACurrentMediaTime() - last.time > 0.8
    }

    /// 排版说每句在屏幕哪里。单向的滚动区是倒着的，往上减。
    private func placed(at text: CGFloat) -> [UUID: CGFloat] {
        guard let view, let roll else { return [:] }
        let way: CGFloat = view.convert(CGPoint(x: 0, y: 1), to: nil).y < text ? -1 : 1
        return Dictionary(roll.rows.map { ($0.id, text + $0.y * way) }, uniquingKeysWith: { first, _ in first })
    }

    private func note() {
        guard let view, let state else { return }
        let (sink, focus) = state()
        let finger = lifted == nil ? view.panGestureRecognizer.translation(in: nil).y : spots.last?.finger ?? 0
        let text = view.convert(CGPoint.zero, to: nil).y
        // 按着的时候不量每一句，免得量法自己拖慢画面。
        if let meant = roll?.carriedTo { slips.append(abs(view.contentOffset.y + view.adjustedContentInset.top - meant)) }
        let spot = Spot(finger: finger, text: text, sink: sink, focus: focus, offset: view.contentOffset.y, time: CACurrentMediaTime(),
                        lines: lifted == nil ? [:] : placed(at: text), drawn: lifted == nil ? [:] : roll?.dots.places ?? [:])
        if spots.last.map({ $0.isSamePlace(as: spot) }) != true { spots.append(spot) }
    }

    /// 只在手指按着时量。
    private func measure() {
        guard let view, let origin, lifted == nil else { return }
        drifts.append((view.convert(CGPoint.zero, to: nil).y - origin.text) - (live - origin.finger))
    }

    private func finish() {
        end?.cancel()
        end = nil
        guard let observer else { return }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = nil
        guard let first = spots.first else { return }
        let held = spots.prefix(max(1, lifted ?? spots.count))
        // 字幕走的减去手指走的。
        let gaps = held.map { ($0.text - first.text) - ($0.finger - first.finger) }
        let worst = gaps.map(abs).max() ?? 0
        let jump = zip(gaps.dropFirst(), gaps).map { abs($0 - $1) }.max() ?? 0
        let last = held.last ?? first, still = spots.last ?? first
        // 松手以后字来回走了多少：走过的路减去首尾的距离，一路往一边走就是 0。
        let after = spots.suffix(from: max(0, held.count - 1))
        let path = zip(after.dropFirst(), after).map { abs($0.text - $1.text) }.reduce(0, +)
        let turned = path - abs(still.text - last.text)
        // 停下来看的那一句，在屏幕上来回走了多少；人眼看到的是这个。
        // 量真的画出来的位置。原来用「滚动位置加上排版说它在哪」来算（53159151642），换大字那一下对不上：照两份记录算，排版一开头就报换完以后的位置，
        // 滚动位置却是跟着动画一点点挪的，两样不是同一刻；第一帧里排版报的还正好多减了滚动位置刚走的那段（9.7 和 9.7，对照里 7 和 7）。
        // 两样都还印出来，好对照。
        let id = roll?.id ?? roll?.rows.first?.id
        let line: [CGFloat] = after.compactMap { spot in id.flatMap { spot.drawn[$0] } }
        let laid: [CGFloat] = after.compactMap { spot in id.flatMap { spot.lines[$0] } }
        var lineTurned: CGFloat = -1
        if let from = line.first, let to = line.last, line.count > 1 {
            let walked: CGFloat = zip(line.dropFirst(), line).map { abs($0 - $1) }.reduce(0, +)
            lineTurned = walked - abs(to - from)
        }
        // 按着的时候相邻两帧隔多久，取中间那个。
        let waits = zip(held.dropFirst(), held).map { $0.time - $1.time }.sorted()
        let pace = waits.isEmpty ? 0 : waits[waits.count / 2] * 1000
        var parts: [String] = []
        for (index, spot) in spots.enumerated() {
            if index == lifted { parts.append("|") }
            parts.append(String(format: "%.0f,%.0f,%.0f,%.0f,%.0f", (spot.time - first.time) * 1000, (spot.finger - first.finger) * 10, (spot.text - first.text) * 10,
                                spot.sink * 100, spot.focus * 100))
        }
        let sums: [CGFloat] = [worst, jump, last.finger - first.finger, last.text - first.text, last.sink, last.focus, still.sink, still.focus, turned, CGFloat(pace), lineTurned, slips.max() ?? -1]
        // 分开写：连成一句，编译器推不出来（52996257156）。
        let total: String = sums.map { String(format: "%.3f", Double($0)) }.joined(separator: " ")
        let each: String = parts.joined(separator: " ")
        func moves(_ places: [CGFloat]) -> String {
            let origin: CGFloat = places.first ?? 0
            let steps: [String] = places.map { (y: CGFloat) -> String in String(format: "%.0f", Double(y - origin) * 10) }
            return steps.joined(separator: " ")
        }
        // 滚动位置本身，乘了 10。一路连续地走才对；一下跳一整句，就是又被系统对齐到了某句的开头。
        let offsets: [String] = after.map { (spot: Spot) -> String in String(format: "%.0f", Double(spot.offset) * 10) }
        let asked: String = glides.joined(separator: " ")
        // 「第几毫秒,第几句,速度」。松手那一问带着速度；滚动区变大变小时系统也可能来问，那时速度是 0。
        let recent: [SplitRoll.Aim] = (roll?.aims ?? []).filter { $0.time >= first.time }
        let answers: [String] = recent.map { (aim: SplitRoll.Aim) -> String in
            let time = Int((aim.time - first.time) * 1000)
            return "\(time),\(aim.index),\(String(format: "%.2f", Double(aim.speed)))"
        }
        // 「几帧,最小,最大」。
        let low: String = String(format: "%.1f", Double(drifts.min() ?? 0)), high: String = String(format: "%.1f", Double(drifts.max() ?? 0))
        let drift: String = "从按下算：\(drifts.count),\(low),\(high)"
        text = "\(held.count) \(total)\n\(each)\n看的那句：\(moves(line))\n排版说的：\(moves(laid))\n滚动位置：\(offsets.joined(separator: " "))\n松手：\(letGo)\n叫它滑：\(asked)\n问停在哪：\(answers.joined(separator: " "))\n\(drift)"
    }
}

/// 每句左上角放一个看不见的小块，量的是它：系统把它和字一起摆上屏幕，动画走到哪它就在哪。
final class SlideDots {
    /// `-LTSlideDots YES` 才放。只给量「来回走没走」的那几条用，别的照旧，不多出东西拖慢画面。
    static let isOn = UserDefaults.standard.bool(forKey: "LTSlideDots")
    private let views = NSMapTable<NSUUID, UIView>.strongToWeakObjects()

    @MainActor func add(_ view: UIView, for id: UUID) { views.setObject(view, forKey: id as NSUUID) }

    /// 每句的小块在屏幕上多高。
    @MainActor var places: [UUID: CGFloat] {
        var places: [UUID: CGFloat] = [:]
        for case let id as NSUUID in views.keyEnumerator() {
            guard let view = views.object(forKey: id), view.window != nil else { continue }
            places[id as UUID] = view.convert(CGPoint.zero, to: nil).y
        }
        return places
    }
}

struct SlideDot: ViewModifier {
    let id: UUID
    let dots: SlideDots

    func body(content: Content) -> some View {
        content.background(alignment: .topLeading) {
            if SlideDots.isOn {
                Dot(id: id, dots: dots).frame(width: 1, height: 1).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    private struct Dot: UIViewRepresentable {
        let id: UUID
        let dots: SlideDots

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            dots.add(view, for: id)
            return view
        }

        func updateUIView(_ view: UIView, context: Context) { dots.add(view, for: id) }
    }
}

/// 对方那半有时拖了没翻（52975335637、52997615117），第一次又翻了。记下 App 收到的每一步：手指到没到、走了多少、字动没动。
/// 「按下」「抬起」后面是第几毫秒、App 比手指晚了几毫秒；中间每一步是「状态,第几毫秒,手指走了几点,滚动位置,速度」；最后「停」是抬手 1.5 秒以后。
/// 后面再接两段：App 自己叫它滑到第几句（第几毫秒,第几句,要滑几秒），系统问停在哪、App 答第几句（第几毫秒,第几句,速度）。
/// 最后「手指」一段是每一步带的时间：「收到,时间戳,位置[合并在里面的每个采样 时间戳:位置]」，都从 App 收到按下那一刻算，位置乘 10。
/// 53026794416 里 80 次有 10 次，手指停了 0.2 秒才抬，App 却当成没停住：53037974075 看清了，系统把停着的那段并进最后一步，盖上最后的时间，已改成看位置（`TouchRest`）。
/// 只记，不碰滚动。
@MainActor @Observable final class SlideFarTrace {
    static let shared = SlideFarTrace()

    private(set) var text = ""
    @ObservationIgnored weak var roll: SplitRoll?
    @ObservationIgnored private var start: CFTimeInterval = 0
    @ObservationIgnored private var steps: [String] = []
    @ObservationIgnored private var glides: [String] = []
    @ObservationIgnored private var stamps: [String] = []

    private var now: Int { Int((CACurrentMediaTime() - start) * 1000) }

    func press(_ touched: SplitRoll?, at time: TimeInterval) {
        guard let roll, touched === roll else { return }
        start = CACurrentMediaTime()
        steps = ["按下,0,晚\(Int((start - time) * 1000))"]
        glides = []
        stamps = []
        text = ""
    }

    func move(_ touched: SplitRoll?, _ touch: UITouch, _ samples: [UITouch]) {
        guard let roll, touched === roll else { return }
        let inside: [String] = samples.map { (sample: UITouch) -> String in "\(stamp(sample)):\(place(sample))" }
        stamps.append("\(now),\(stamp(touch)),\(place(touch))[\(inside.joined(separator: " "))]")
    }

    private func stamp(_ touch: UITouch) -> Int { Int((touch.timestamp - start) * 1000) }

    private func place(_ touch: UITouch) -> Int { Int(touch.location(in: nil).y * 10) }

    func lift(_ touched: SplitRoll?, at time: TimeInterval) {
        guard let roll, touched === roll else { return }
        let late = Int((CACurrentMediaTime() - time) * 1000)
        steps.append("抬起,\(now),晚\(late),\(roll.touch.wasStill ? "停住了" : "没停住")")
        rest()
    }

    /// 系统把这一下收走了，没有「抬起」。
    func cancel(_ touched: SplitRoll?) {
        guard let roll, touched === roll else { return }
        steps.append("取消,\(now)")
        rest()
    }

    func mark(to index: Int, duration: Double) { glides.append("\(now),\(index + 1),\(duration)") }

    private func rest() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, let roll = self.roll, let view = roll.scrollView else { return }
            self.steps.append("停,\(self.now),\(Int(view.contentOffset.y.rounded()))")
            let recent: [SplitRoll.Aim] = roll.aims.filter { $0.time >= self.start }
            let answers: [String] = recent.map { (aim: SplitRoll.Aim) -> String in
                let time = Int((aim.time - self.start) * 1000)
                return "\(time),\(aim.index),\(String(format: "%.2f", Double(aim.speed)))"
            }
            let walked: String = self.steps.joined(separator: " ")
            let asked: String = self.glides.joined(separator: " ")
            let fingers: String = self.stamps.joined(separator: " ")
            self.text = "\(walked) 叫它滑：\(asked) 问停在哪：\(answers.joined(separator: " ")) 手指：\(fingers)"
        }
    }

    func note(_ pan: UIPanGestureRecognizer) {
        guard let view = roll?.scrollView else { return }
        let finger = Int(pan.translation(in: nil).y.rounded()), speed = Int(pan.velocity(in: nil).y.rounded())
        let place = Int(view.contentOffset.y.rounded())
        steps.append("\(pan.state.rawValue),\(now),\(finger),\(place),\(speed)")
        if pan.state == .began, let missed = roll?.missed, missed != 0 { steps.append("补了\(Int(missed.rounded()))点") }
    }
}

/// 眼睛看不到的 1×1 元素 debug.slide.far。
struct SlideFarElement: View {
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("对方滑动记录")
            .accessibilityValue(SlideFarTrace.shared.text)
            .accessibilityIdentifier("debug.slide.far")
    }
}

/// `-LTCarryCheck YES`：长的一句里快甩，松手时排版还停在上一次的地方，App 该从滚动区真的在的地方算停在哪。
/// 真手指甩出来的差多少说不准，算错了 App 也照错的地方滑过去、停在那里，看不出来；所以摆好位置直接问 App 自己的算法。
@MainActor enum SlideCarryCheck {
    static let isOn = UserDefaults.standard.bool(forKey: "LTCarryCheck")
    static let text: String = {
        var parts: [String] = []
        for isSolo in [true, false] {
            let name: String = isSolo ? "单向" : "面对面"
            parts.append("\(name)往旧 \(goal(isSolo: isSolo, laid: 60, now: 80, ahead: 70))")
            parts.append("\(name)往新 \(goal(isSolo: isSolo, laid: 190, now: 160, ahead: -60))")
        }
        return parts.joined(separator: "，")
    }()

    /// 三句，中间那句高 400，一页 300：开头停在 72，句尾停在 172，中间哪里都能停。`laid`：上次排版时在哪；`now`：滚动区真的在哪。
    private static func goal(isSolo: Bool, laid: CGFloat, now: CGFloat, ahead: CGFloat) -> String {
        let places: [(y: CGFloat, height: CGFloat)] = [(0, 60), (72, 400), (484, 60)]
        let roll = SplitRoll()
        roll.long = LongSentence(page: 300, fade: 0)
        roll.rows = places.map { SplitRowSpot(id: UUID(), y: $0.y, top: $0.y - laid, height: $0.height, line: 20) }
        roll.large = roll.rows[1].id
        if isSolo { roll.layStops(from: [], unit: 1, isWhole: false) }
        let view = UIScrollView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        view.contentInsetAdjustmentBehavior = .never
        view.contentSize = CGSize(width: 300, height: 1000)
        view.contentOffset.y = now
        roll.scrollView = view
        // 底栏还要走的那段和惯性同号，才归 App 带着走。
        roll.beginCarry(speed: ahead * 5, ahead: ahead, inset: 0, fall: ahead > 0 ? 40 : -40)
        let end: CGFloat? = withExtendedLifetime(view) { roll.carriedGoal }
        roll.cancelCarry()
        return end.map { String(format: "%.0f", Double($0)) } ?? "没接手"
    }
}

/// 眼睛看不到的 1×1 元素 debug.carry。
struct SlideCarryElement: View {
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("快甩停在哪")
            .accessibilityValue(SlideCarryCheck.text)
            .accessibilityIdentifier("debug.carry")
    }
}

/// 眼睛看不到的 1×1 元素 debug.slide。
struct SlideTraceElement: View {
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("滑动记录")
            .accessibilityValue(SlideTrace.shared.text)
            .accessibilityIdentifier("debug.slide")
    }
}
#endif

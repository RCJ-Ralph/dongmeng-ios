import CoreGraphics
import Foundation

/// 侧边菜单打开、关上、用手划的整套动作（画板「侧边菜单 · 新布局」，2026-12-27 做进 App）。
///
/// 只有一个数 `share`：0 关着，1 全开，页面、圆角、变暗、那枚键都照它算。菜单每一行另有自己的弹簧追着页面走：
/// 离手指按下的地方近的先到，远的慢半拍，像水波荡开。关的时候一起快收，点中的那一行最后走。
public struct MenuFlow: Equatable, Sendable {
    /// 现在要去哪。
    public struct Goal: Equatable, Sendable {
        public var isOpen: Bool
        /// 搜索框要不要拉开。
        public var isSearching: Bool
        /// 正往下看列表：「新建翻译」缩成一个圆。
        public var isSlim: Bool

        public init(isOpen: Bool = false, isSearching: Bool = false, isSlim: Bool = false) {
            self.isOpen = isOpen
            self.isSearching = isSearching
            self.isSlim = isSlim
        }
    }

    private struct Spring: Equatable, Sendable {
        var value: CGFloat = 0
        var velocity: CGFloat = 0

        mutating func pull(to target: CGFloat, response: CGFloat, damping: CGFloat, _ time: CGFloat) {
            let w = 2 * CGFloat.pi / response
            var rest = time
            while rest > 0 {
                let h = min(rest, 0.004)
                velocity += (-w * w * (value - target) - 2 * damping * w * velocity) * h
                value += velocity * h
                rest -= 0.004
            }
        }

        /// 走一步；到了就停在 `target` 上。还在动返回 true。
        mutating func chase(_ target: CGFloat, response: CGFloat, damping: CGFloat, _ time: CGFloat, isCalm: Bool) -> Bool {
            if isCalm {
                self = Spring(value: target)
                return false
            }
            pull(to: target, response: response, damping: damping, time)
            guard abs(value - target) < 0.001, abs(velocity) < 0.02 else { return true }
            self = Spring(value: target)
            return false
        }
    }

    /// 菜单多宽，393 画板。
    public static let width: CGFloat = 310.26
    /// 离手指这么远就是最慢的那一档。
    public static let ripple: CGFloat = 560
    /// 从最近到最远分这么多档，中间的按比例取。
    private static let rails = 21

    private var page = Spring()
    private var rows = [Spring](repeating: Spring(), count: MenuFlow.rails)
    private var hitRow = Spring()
    private var newSpring = Spring()
    private var searchSpring = Spring()
    /// 手指正拖着页面。
    public private(set) var isDragging = false
    /// 减弱动态效果：只淡，不挪。
    public private(set) var isCalm = false

    public init() {}

    /// 直接停在 `goal`。
    public init(settled goal: Goal) {
        let share: CGFloat = goal.isOpen ? 1 : 0
        page = Spring(value: share)
        rows = [Spring](repeating: Spring(value: share), count: Self.rails)
        hitRow = Spring(value: share)
        newSpring = Spring(value: goal.isOpen && !goal.isSlim && !goal.isSearching ? 1 : 0)
        searchSpring = Spring(value: goal.isOpen && goal.isSearching ? 1 : 0)
    }

    /// 页面让开多少；手指多拉一点会过 1，有拉不动的感觉。
    public var share: CGFloat { page.value }

    // MARK: - 手指拖着

    /// 认出是横着划的那一刻，手指走了 `moved`，页面该已经走了多少。平时认得及时，从 0 开始，起步不跳；
    /// 手机卡一下、认得晚了，多走的那段补上，不然手指划完了菜单也开不了。`slop`：走这么远才认。
    public static func caughtUp(_ moved: CGFloat, slop: CGFloat) -> CGFloat {
        let late = max(0, abs(moved) - slop - 12)
        return moved < 0 ? -late : late
    }

    /// 手指抓住页面。
    public mutating func grab() {
        isDragging = true
        page.velocity = 0
    }

    public mutating func drag(to share: CGFloat) {
        guard isDragging else { return }
        page.value = share < 0 ? 0 : share > 1 ? 1 + (share - 1) * 0.15 : share
    }

    /// 松手。`velocity`：每秒走几个整程。返回该开着还是关上：过了一半，或者甩得够快就过去。
    public mutating func drop(velocity: CGFloat) -> Bool {
        isDragging = false
        page.velocity = max(-9, min(9, velocity))
        return page.value + page.velocity * 0.16 > 0.5
    }

    // MARK: - 一帧一帧走

    /// 走 `dt` 秒。还在动返回 true。
    public mutating func step(_ dt: Double, to goal: Goal, isCalm: Bool = false) -> Bool {
        let time = CGFloat(dt), target: CGFloat = goal.isOpen ? 1 : 0
        self.isCalm = isCalm
        var isStill = false
        if !isDragging {
            if isCalm {
                let left = target - page.value
                page = Spring(value: page.value + (left < 0 ? -1 : 1) * min(abs(left), time / 0.22))
            } else {
                page.pull(to: target, response: goal.isOpen ? 0.46 : 0.4, damping: goal.isOpen ? 0.88 : 1, time)
                if page.value < 0 { page = Spring(value: 0, velocity: max(0, page.velocity)) }
            }
            if abs(page.value - target) < 0.0006, abs(page.velocity) < 0.01 {
                page = Spring(value: target)
                isStill = true
            }
        }
        let isLive = stepRows(time, goal)
        if isStill, !goal.isOpen, page.value == 0 {
            // 关严了，下次从头荡开。
            self = MenuFlow()
            self.isCalm = isCalm
            return false
        }
        return !isStill || isLive
    }

    private mutating func stepRows(_ time: CGFloat, _ goal: Goal) -> Bool {
        let p = page.value, isOn = goal.isOpen || isDragging
        var isLive = false
        for i in rows.indices {
            let far = CGFloat(i) / CGFloat(Self.rails - 1)
            let to = isOn ? smooth((p - 0.04 - 0.3 * far) / 0.5) : smooth((p - 0.3) / 0.62)
            if rows[i].chase(to, response: isOn ? 0.2 + 0.2 * far : 0.13, damping: isOn ? 0.84 : 1, time, isCalm: isCalm) { isLive = true }
        }
        let hitTo = isOn ? smooth((p - 0.04) / 0.5) : smooth((p - 0.05) / 0.5)
        if hitRow.chase(hitTo, response: isOn ? 0.2 : 0.13, damping: isOn ? 0.84 : 1, time, isCalm: isCalm) { isLive = true }

        let searches = goal.isSearching && isOn && p > 0.86
        let grows = isOn && p > 0.86 && !goal.isSlim && !searches
        if newSpring.chase(grows ? 1 : 0, response: isOn ? (goal.isSlim ? 0.28 : 0.4) : 0.17, damping: isOn ? 0.8 : 1, time,
                           isCalm: isCalm) { isLive = true }
        if searchSpring.chase(searches ? 1 : 0, response: searches ? 0.44 : isOn ? 0.34 : 0.17, damping: searches ? 0.82 : 1, time,
                              isCalm: isCalm) { isLive = true }
        return isLive
    }

    // MARK: - 这一刻怎么画

    /// 一行：挪开多少、有多淡。
    public struct Row: Equatable, Sendable {
        /// 露出来多少，会冲过一点再回来。
        public var out: CGFloat
        /// 往左偏多少。
        public var shift: CGFloat
        /// 字比图标再慢一点点。
        public var textShift: CGFloat
        public var opacity: CGFloat { unit(out) }
        /// 左下角的头像从小长到原样。
        public var scale: CGFloat { 0.7 + 0.3 * out }
    }

    /// `y`、`origin`：这一行和手指按下的地方在哪，393 画板。
    public static func distance(_ y: CGFloat, from origin: CGFloat) -> CGFloat { min(1, abs(y - origin) / ripple) }

    /// 离手指 `far`（0 最近，1 最远）的那一行。`isHit`：点中的就是它，关的时候最后走。
    public func row(_ far: CGFloat, isHit: Bool = false) -> Row {
        let place = unit(far) * CGFloat(Self.rails - 1), index = min(Self.rails - 2, Int(place)), part = place - CGFloat(index)
        let out = isHit ? hitRow.value : rows[index].value + (rows[index + 1].value - rows[index].value) * part
        guard !isCalm else { return Row(out: out, shift: 0, textShift: 0) }
        return Row(out: out, shift: -(16 + 18 * unit(far)) * (1 - out), textShift: -12 * (1 - unit(out)))
    }

    /// 页面压暗多少，和它的边亮出来多少。
    public var veil: CGFloat { 0.55 * unit(share) }
    public var rim: CGFloat { smooth(share / 0.16) }

    private var edge: CGFloat { Self.width * share }
    /// 右边那两枚键贴着页面的边一起出来，不会被切掉。
    public var edgeShift: CGFloat { min(0, edge - Self.width) }
    /// 每行右边的时间和小箭头。
    public var trailing: CGFloat { smooth((edge - 236) / 64) }
    public var searchKey: CGFloat { smooth((edge - 212) / 56) }
    /// 「新建翻译」：搜索时收走。
    public var newKey: CGFloat { smooth((edge - 104) / 72) * (1 - smooth(unit(searchSpring.value) / 0.6)) }
    /// 那两枚键露出 `share` 时多大。
    public static func keyScale(_ share: CGFloat) -> CGFloat { 0.5 + 0.5 * share }

    /// 「新建翻译」拉长了多少，0 是一个圆。
    public var newLength: CGFloat { max(0, newSpring.value) }
    public var newText: CGFloat { smooth((newSpring.value - 0.3) / 0.55) }
    public var newTextShift: CGFloat { 10 * (1 - unit(newSpring.value)) }
    /// 搜索框拉开多少，0 是一个圆。
    public var searchLength: CGFloat { max(0, searchSpring.value) }
    /// 搜索框里的字和「×」。
    public var searchText: CGFloat { smooth((searchSpring.value - 0.45) / 0.5) }
    /// 搜索框拉开时商标让开多少。
    public var titleGone: CGFloat { smooth(unit(searchSpring.value) / 0.5) }

    /// 商标的一个点有多大：从正中往外亮开。`far`：离正中多远，0 到 1。
    public static func dot(_ far: CGFloat, out: CGFloat) -> CGFloat { smooth(1.9 * unit(out) - 0.9 * far) }
}

/// 菜单键的三条横线弯成「×」：上面那条斜下来，下面那条斜上去，中间那条往里收，半路上带一点弧。20 画板。
public struct MenuBars: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        /// `bend`：二次曲线的控制点。
        public let from, bend, to: CGPoint
        public let opacity: CGFloat
    }

    public let lines: [Line]

    /// `share`：页面让开多少。
    public init(share: CGFloat) {
        let q = smooth(share), bow = 3.4 * sin(CGFloat.pi * q)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * q }
        func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ side: CGFloat) -> Line {
            let dx = x1 - x0, dy = y1 - y0, length = max(0.001, hypot(dx, dy))
            let bend = CGPoint(x: (x0 + x1) / 2 - dy / length * bow * side, y: (y0 + y1) / 2 + dx / length * bow * side)
            return Line(from: CGPoint(x: x0, y: y0), bend: bend, to: CGPoint(x: x1, y: y1), opacity: 1)
        }
        let left = CGPoint(x: mix(2.5, 10), y: 10), right = CGPoint(x: mix(12.5, 10), y: 10)
        lines = [
            line(mix(2.5, 4.77), mix(5, 4.77), mix(17.5, 15.23), mix(5, 15.23), 1),
            Line(from: left, bend: CGPoint(x: (left.x + right.x) / 2, y: 10), to: right, opacity: max(0, 1 - q * 1.7)),
            line(mix(2.5, 4.77), mix(15, 15.23), mix(14.17, 15.23), mix(15, 4.77), -1),
        ]
    }
}

private func unit(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }

private func smooth(_ value: CGFloat) -> CGFloat {
    let x = unit(value)
    return x * x * (3 - 2 * x)
}

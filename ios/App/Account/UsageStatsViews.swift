import SwiftUI

// 用量统计几个页面共用的部件。尺寸都是画布 393 宽上的数，乘 settingsUnit。
// 画布：「C · 详细统计 · 周 / 日」「C · 语言对详情 · 周 / 日」「C · 用量页」。

enum StatsColor {
    static let grid = Color(hex: 0x343433)
    static let dash = Color(hex: 0x3A3A39)
    static let gray = Color(hex: 0x3A3A39)
    static let chevron = Color(hex: 0x6B6B68)
    static let segment = Color(hex: 0x2A2A29)
    static let segmentOn = Color(hex: 0x5A5A58)
    static let other = Color(hex: 0x8E8E93)
    static let otherText = Color(hex: 0xC7C7CC)
    /// 用得最多的三个语言对依次蓝、青、橙（同屏幕使用时间）。
    static let rank = [Color(hex: 0x0A84FF), Color(hex: 0x40C8E0), Color(hex: 0xFF9F0A)]
    static let blue = Color(hex: 0x0A84FF)
    static let green = LT.Color.success
}

/// 分钟、时长的写法（同中文版屏幕使用时间：数字和单位同样大，写成 1小时 23分钟）。
enum StatsFormat {
    static func minutes(_ seconds: Int) -> Int { Int((Double(max(seconds, 0)) / 60).rounded()) }

    static func short(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60)小时" + (minutes % 60 > 0 ? " \(minutes % 60)分钟" : "") : "\(minutes)分钟"
    }

    /// 旁白读的一天 24 小时：只读用过的钟点。
    static func spokenHours(_ minutes: [Int]) -> String {
        let used = minutes.indices.filter { minutes[$0] > 0 }
        return used.isEmpty ? "没有使用" : used.map { "\($0)点 \(short(minutes[$0]))" }.joined(separator: "，")
    }

    static func parts(_ minutes: Int) -> [(num: String, unit: String)] {
        var result: [(num: String, unit: String)] = []
        if minutes >= 60 {
            result.append((num: "\(minutes / 60)", unit: "小时"))
            if minutes % 60 > 0 { result.append((num: "\(minutes % 60)", unit: "分钟")) }
        } else {
            result.append((num: "\(minutes)", unit: "分钟"))
        }
        return result
    }

    static func axis(_ minutes: Int) -> String {
        minutes == 0 ? "0" : minutes % 60 == 0 ? "\(minutes / 60)小时" : "\(minutes)分"
    }

    /// 柱状图顶端刻度：一个半小时以上按整小时，否则按 30 分，最少 30 分。
    static func weekTop(_ maxMinutes: Int) -> Int {
        maxMinutes > 90 ? Int((Double(maxMinutes) / 60).rounded(.up)) * 60 : max(30, Int((Double(maxMinutes) / 30).rounded(.up)) * 30)
    }

    static func md(_ date: Date, _ calendar: Calendar) -> String {
        "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日"
    }

    static func ymd(_ date: Date, _ calendar: Calendar, now: Date) -> String {
        let year = calendar.component(.year, from: date)
        return (year != calendar.component(.year, from: now) ? "\(year)年" : "") + md(date, calendar)
    }

    static let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    static let dayLetters = ["一", "二", "三", "四", "五", "六", "日"]

    static func hm(_ date: Date, _ calendar: Calendar) -> String {
        String(format: "%02d:%02d", calendar.component(.hour, from: date), calendar.component(.minute, from: date))
    }
}

/// 分组标题：17 粗体灰色，左缩进 34。
struct StatsHeader: View {
    var title: String
    var top: CGFloat = 30
    @Environment(\.settingsUnit) private var u

    var body: some View {
        Text(title)
            .font(LTFont.hanFixed(17 * u, .bold))
            .foregroundStyle(LT.Color.secondary)
            .frame(height: 22 * u, alignment: .leading)
            .padding(.leading, 34 * u)
            .padding(.top, top * u)
            .padding(.bottom, 8 * u)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .edgeBlurred()
    }
}

/// 卡片圆角：用量页定的，393 宽屏上 26pt 连续圆角（画布 40px superellipse）。
/// 2026-12-16 Ralph：项目、存档这些按 532 原稿的页面，卡片圆角也统一成这个。
enum CardRadius {
    static let at393: CGFloat = 26
    /// 乘 settingsUnit（屏宽 / 393）的页面用。
    static func settings(_ u: CGFloat) -> CGFloat { at393 * u }
    /// 乘 archiveUnit（屏宽 / 532）的页面用：换算后和用量页在同一块屏上一样大。
    static func archive(_ u: CGFloat) -> CGFloat { at393 * 532 / 393 * u }
}

/// 卡片：左右各 16，圆角见 CardRadius。
struct StatsCard<Content: View>: View {
    var top: CGFloat = 19
    var horizontal: CGFloat = 18
    var bottom: CGFloat = 0
    @ViewBuilder var content: Content
    @Environment(\.settingsUnit) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.top, top * u)
            .padding(.horizontal, horizontal * u)
            .padding(.bottom, bottom * u)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: CardRadius.settings(u), style: .continuous).fill(LT.Color.card))
            .padding(.horizontal, 16 * u)
            .edgeBlurred()
    }
}

/// 卡片头：灰色小标题 + 大号时长（Sora 34 数字 + 34 汉字单位）。
struct StatsHeadline<Trailing: View>: View {
    var label: String
    var minutes: Int?
    /// 还没取到：`minutes` 是留着的上一份，或者没有。旁白读「正在加载」，不读旧数字。
    var isLoading = false
    /// 等久了：旧数字变淡。
    var isFaint = false
    @ViewBuilder var trailing: Trailing
    @Environment(\.settingsUnit) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 2 * u) {
            Text(label)
                .font(LTFont.hanFixed(17 * u))
                .foregroundStyle(LT.Color.secondary)
                .frame(height: 22 * u)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                StatsBigDuration(minutes: minutes)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(isLoading ? "正在加载" : minutes.map(StatsFormat.short) ?? "—")
                Spacer(minLength: 8 * u)
                trailing
                    .accessibilityHidden(isLoading)
            }
            .opacity(isFaint ? StatsMotion.faint : 1)
            .frame(height: 41 * u)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stats.headline")
    }
}

extension StatsHeadline where Trailing == EmptyView {
    init(label: String, minutes: Int?, isLoading: Bool = false, isFaint: Bool = false) {
        self.init(label: label, minutes: minutes, isLoading: isLoading, isFaint: isFaint) { EmptyView() }
    }
}

struct StatsBigDuration: View {
    var minutes: Int?
    @Environment(\.settingsUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            if let minutes {
                let parts = StatsFormat.parts(minutes)
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    // 换周 / 换天时数字逐位滚到新值（同系统的数字滚动）。
                    Text(part.num)
                        .font(LTFont.soraFixed(34 * u, .semibold))
                        .tracking(-0.3 * u)
                        .contentTransition(.numericText(value: Double(part.num) ?? 0))
                    Text(part.unit)
                        .font(LTFont.hanFixed(34 * u))
                        .padding(.trailing, index < parts.count - 1 ? 6 * u : 0)
                }
            } else {
                Text("—").font(LTFont.soraFixed(34 * u, .semibold))
            }
        }
        .foregroundStyle(LT.Color.text)
        .lineLimit(1)
        .fixedSize()
        .animation(reduceMotion ? nil : StatsMotion.settle, value: minutes)
    }
}

/// 用量页的几条动画曲线。
enum StatsMotion {
    /// 翻到没取过的一周：旧数字等 `faintAfter` 秒还没换就淡到 `faint`。
    static let faint = 0.32
    static let faintAfter = 0.15
    /// 柱子长出来、进度条：快起慢停。
    static let grow = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.42)
    /// 数字滚动、分段滑块、松手回位：不回弹的弹簧，接得上手指的速度。
    static let settle = Animation.spring(duration: 0.35, bounce: 0)
    /// 拖动时跟手。
    static let follow = Animation.interactiveSpring(response: 0.18, dampingFraction: 0.86)
}

/// 柱子里的一段。
struct StatsSegment {
    var color: Color
    var minutes: Double
}

/// 把一天（或一个钟点）按语言对的分钟叠成一根柱子：顺序是从下往上。
enum StatsStack {
    static func segments(_ parts: [StatsSegment], height: CGFloat) -> [(color: Color, height: CGFloat)] {
        let total = parts.reduce(0) { $0 + $1.minutes }
        guard total > 0 else { return [] }
        return parts.filter { $0.minutes > 0 }.map { ($0.color, height * CGFloat($0.minutes / total)) }
    }
}

/// 从底线长出来的一根柱子（约 0.4 秒，按 delay 错开）。key 变了重新长一次；grow 为 false（翻页）时直接是满的，只跟着整块滑进来。
struct StatsBar: View {
    var segments: [(color: Color, height: CGFloat)]
    var width: CGFloat
    var radius: CGFloat
    var delay: Double
    var grow = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(segments.enumerated().reversed()), id: \.offset) { index, segment in
                Rectangle()
                    .fill(segment.color)
                    .frame(width: width, height: segment.height)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: index == segments.count - 1 ? radius : 0,
                                                      topTrailingRadius: index == segments.count - 1 ? radius : 0))
            }
        }
        .scaleEffect(x: 1, y: grown || reduceMotion || !grow ? 1 : 0, anchor: .bottom)
        .onAppear {
            guard grow else { return }
            withAnimation(StatsMotion.grow.delay(delay)) { grown = true }
        }
    }
}

/// 图区 280×98 分 4 格；竖虚线延伸到 120；刻度在右边（x 286）。
struct StatsGrid: View {
    var columns: [CGFloat]
    @Environment(\.settingsUnit) private var u

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<5, id: \.self) { index in
                StatsColor.grid.frame(width: 280 * u, height: 1)
                    .offset(y: CGFloat(index) * 98 / 4 * u)
            }
            ForEach(Array(columns.enumerated()), id: \.offset) { _, x in
                Path { path in
                    path.move(to: CGPoint(x: 0.5, y: 0))
                    path.addLine(to: CGPoint(x: 0.5, y: 120 * u))
                }
                .stroke(StatsColor.dash, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .frame(width: 1, height: 120 * u)
                .offset(x: x * u)
            }
        }
        .frame(width: 280 * u, height: 120 * u, alignment: .topLeading)
    }
}

/// 一周柱状图（周一到周日）。
struct StatsWeekChart: View {
    /// 每天从下往上的几段；未来的日子给空。
    var days: [[StatsSegment]]
    var future: [Bool]
    var top: Int
    /// 日均（分钟）；0 不画线。
    var average: Int
    var averageColor: Color
    /// 选中的那天（「日」里那一列有浅色底，日期变白）。
    var highlight: Int?
    var labels: [String]
    var growKey: String
    /// 第一次出现、点选时柱子长出来；翻页时不长（整块已经在滑了）。
    var grow = true
    var onTap: (Int) -> Void
    @Environment(\.settingsUnit) private var u
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let plot: CGFloat = 98
    private let column: CGFloat = 40

    private var highlightBox: some View {
        RoundedRectangle(cornerRadius: 8 * u, style: .continuous)
            .fill(Color.white.opacity(0.06))
            .frame(width: column * u, height: 122 * u)
    }

    var body: some View {
        let averageY = plot - plot * CGFloat(average) / CGFloat(max(top, 1))
        ZStack(alignment: .topLeading) {
            StatsGrid(columns: (0...7).map { CGFloat($0) * column })
            if reduceMotion, highlight != nil {
                // 不滑过去：原来的淡掉，新的淡出来。
                ForEach(0..<7, id: \.self) { index in
                    highlightBox
                        .offset(x: CGFloat(index) * column * u)
                        .opacity(index == highlight ? 1 : 0)
                        .animation(.easeOut(duration: 0.2), value: highlight)
                }
            } else if let highlight {
                highlightBox
                    .offset(x: CGFloat(highlight) * column * u)
                    .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.32), value: highlight)
            }
            axisLabel(StatsFormat.axis(top), y: -10)
                .opacity(average == 0 || averageY > 18 ? 1 : 0)
            axisLabel("0", y: plot - 10)
                .opacity(average == 0 || averageY < plot - 18 ? 1 : 0)
            ForEach(0..<7, id: \.self) { index in
                let minutes = days[index].reduce(0) { $0 + $1.minutes }
                let height = minutes > 0 ? max(3, plot * CGFloat(minutes) / CGFloat(max(top, 1))) : 0
                StatsBar(segments: StatsStack.segments(days[index], height: height * u), width: 20 * u, radius: 3 * u,
                         delay: Double(index) * 0.03, grow: grow)
                    .id("\(growKey)-\(index)")
                    .frame(width: 20 * u, height: plot * u, alignment: .bottom)
                    .offset(x: (CGFloat(index) * column + 10) * u)
                Text(StatsFormat.dayLetters[index])
                    .font(LTFont.hanFixed(15 * u))
                    .foregroundStyle(highlight == index ? LT.Color.text : LT.Color.secondary)
                    .frame(height: 20 * u)
                    .offset(x: (CGFloat(index) * column + 5) * u, y: 101 * u)
                Button { onTap(index) } label: {
                    Color.clear.frame(width: column * u, height: 120 * u).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(future[index])
                .offset(x: CGFloat(index) * column * u)
                .accessibilityLabel(labels[index])
                .accessibilityAddTraits(highlight == index ? .isSelected : [])
                .accessibilityIdentifier("stats.bar.\(index)")
            }
            if average > 0 {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 0.75))
                    path.addLine(to: CGPoint(x: 280 * u, y: 0.75))
                }
                .stroke(averageColor, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                .frame(width: 280 * u, height: 1.5)
                .offset(y: averageY * u)
                .allowsHitTesting(false)
                axisLabel("平均", y: averageY - 10, color: averageColor)
            }
        }
        .frame(width: 325 * u, height: 120 * u, alignment: .topLeading)
    }

    private func axisLabel(_ text: String, y: CGFloat, color: Color = LT.Color.secondary) -> some View {
        Text(text)
            .font(LTFont.hanFixed(15 * u))
            .foregroundStyle(color)
            .fixedSize()
            .frame(height: 20 * u)
            .offset(x: 286 * u, y: y * u)
            .allowsHitTesting(false)
    }
}

/// 一天 24 小时的柱状图：每 6 小时一条竖虚线，刻度最大 / 一半 / 0。
struct StatsHourChart: View {
    var hours: [[StatsSegment]]
    var top: Int
    var axis: [String]
    var barWidth: CGFloat
    /// 柱子左缘离那一格左缘。
    var inset: CGFloat
    var growKey: String
    var grow = true
    @Environment(\.settingsUnit) private var u

    private let plot: CGFloat = 98

    var body: some View {
        let cell: CGFloat = 280 / 24
        ZStack(alignment: .topLeading) {
            StatsGrid(columns: [0, 6, 12, 18, 24].map { CGFloat($0) * cell })
            ForEach([0, 6, 12, 18], id: \.self) { hour in
                Text("\(hour)时")
                    .font(LTFont.hanFixed(15 * u))
                    .foregroundStyle(LT.Color.secondary)
                    .fixedSize()
                    .frame(height: 20 * u)
                    .offset(x: (CGFloat(hour) * cell + 5) * u, y: 101 * u)
            }
            ForEach(Array(axis.enumerated()), id: \.offset) { index, label in
                Text(label)
                    .font(LTFont.hanFixed(15 * u))
                    .foregroundStyle(LT.Color.secondary)
                    .fixedSize()
                    .frame(height: 20 * u)
                    .offset(x: 286 * u, y: ([-10, plot / 2 - 10, plot - 10][min(index, 2)]) * u)
            }
            ForEach(0..<24, id: \.self) { hour in
                let minutes = hours[hour].reduce(0) { $0 + $1.minutes }
                let height = minutes > 0 ? max(2, plot * CGFloat(minutes) / CGFloat(max(top, 1))) : 0
                StatsBar(segments: StatsStack.segments(hours[hour], height: height * u), width: barWidth * u, radius: 2 * u,
                         delay: Double(hour) * 0.012, grow: grow)
                    .id("\(growKey)-\(hour)")
                    .frame(width: barWidth * u, height: plot * u, alignment: .bottom)
                    .offset(x: (CGFloat(hour) * cell + inset) * u)
            }
        }
        .frame(width: 325 * u, height: 120 * u, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// 国旗圆圈。资源在 Assets.xcassets/Flags/<语言代码>；没有的画灰圈。
struct StatsFlag: View {
    var code: String
    var size: CGFloat

    var body: some View {
        Group {
            if UIImage(named: "Flags/\(code)") != nil {
                Image("Flags/\(code)").resizable().scaledToFill()
            } else {
                StatsColor.gray
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
    }
}

/// 两个叠在一起的国旗：左源语言、右目标语言，右边那个外面一圈卡片底色。
struct StatsFlagPair: View {
    var pair: LangPair
    var size: CGFloat
    @Environment(\.settingsUnit) private var u

    var body: some View {
        ZStack(alignment: .topLeading) {
            StatsFlag(code: pair.source, size: size * u)
            StatsFlag(code: pair.target, size: size * u)
                .background(Circle().fill(LT.Color.card).padding(-2 * u))
                .offset(x: 14 * u)
        }
        .frame(width: (size + 14) * u, height: size * u, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// 「?」灰圈：没记录语言的会话。
struct StatsUnknownMark: View {
    var size: CGFloat
    @Environment(\.settingsUnit) private var u

    var body: some View {
        Text("?")
            .font(LTFont.hanFixed((size > 22 ? 13 : 12) * u))
            .foregroundStyle(LT.Color.value)
            .frame(width: size * u, height: size * u)
            .background(Circle().fill(StatsColor.gray))
            .accessibilityHidden(true)
    }
}

/// 日期行两边的圆形箭头：24pt 蓝底，到头了变灰。
struct StatsArrow: View {
    var back: Bool
    var enabled: Bool
    var label: String
    var action: () -> Void
    @Environment(\.settingsUnit) private var u

    var body: some View {
        Button(action: action) {
            Image(systemName: back ? "chevron.left" : "chevron.right")
                .font(.system(size: 11 * u, weight: .heavy))
                .foregroundStyle(enabled ? LT.Color.text : StatsColor.chevron)
                .frame(width: 24 * u, height: 24 * u)
                .background(Circle().fill(enabled ? StatsColor.blue : StatsColor.gray))
                .frame(width: 44 * u, height: 44 * u)
                .contentShape(Rectangle())
        }
        .buttonStyle(StatsPressStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// 按下变淡一点（画布：所有按钮、返回、列表行按下时 opacity .55）。
struct StatsPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// 竖向留白（按 393 宽缩放）。
struct StatsGap: View {
    var height: CGFloat
    @Environment(\.settingsUnit) private var u

    var body: some View {
        Color.clear.frame(height: height * u)
    }
}

/// 卡片里的一行：左标题、右灰色值，行高 52。
struct StatsValueRow: View {
    var label: String
    var value: String
    var divider: Bool
    @Environment(\.settingsUnit) private var u

    var body: some View {
        HStack {
            Text(label).font(LTFont.hanFixed(17 * u)).foregroundStyle(LT.Color.text)
            Spacer(minLength: 8 * u)
            Text(value).font(LTFont.hanFixed(17 * u)).foregroundStyle(LT.Color.secondary)
        }
        .frame(height: 52 * u)
        .overlay(alignment: .bottom) {
            if divider { LT.Color.divider.frame(height: 0.5) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 换页时新内容从一侧滑进来（280ms，44pt + 淡入）；拖动时跟着手指走。
struct StatsSlide: ViewModifier {
    var trigger: Int
    var direction: Int
    var drag: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shift: CGFloat = 0
    @State private var fade: Double = 1

    func body(content: Content) -> some View {
        content
            .offset(x: shift + drag)
            .opacity(fade)
            // 拖动时紧跟手指；松手回位用弹簧，接着手指的速度停下来。
            .animation(reduceMotion ? nil : drag == 0 ? StatsMotion.settle : StatsMotion.follow, value: drag)
            .onChange(of: trigger) {
                guard direction != 0, !reduceMotion else { return }
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) {
                    shift = direction > 0 ? -44 : 44
                    fade = 0
                }
                DispatchQueue.main.async {
                    withAnimation(.spring(duration: 0.3, bounce: 0)) {
                        shift = 0
                        fade = 1
                    }
                }
            }
    }
}

extension View {
    func statsSlide(trigger: Int, direction: Int, drag: CGFloat = 0) -> some View {
        modifier(StatsSlide(trigger: trigger, direction: direction, drag: drag))
    }
}

/// 换页的动画计数：dir 1 = 往前翻（新内容从左边进来），-1 往后，0 只重新长柱子。
struct StatsPageTurn: Equatable {
    var n = 0
    var dir = 0

    mutating func bump(_ direction: Int) {
        n += 1
        dir = direction
    }
}

/// 卡片上左右滑翻页：跟手一半，到头了只有一点橡皮筋，松手超过 40pt 才翻。
struct StatsSwipe {
    static func offset(_ dx: CGFloat, blocked: Bool) -> CGFloat {
        max(-80, min(80, dx * (blocked ? 0.2 : 0.55)))
    }

    static func isHorizontal(_ value: DragGesture.Value) -> Bool {
        abs(value.translation.width) > abs(value.translation.height) * 1.2
    }
}

/// 页面外壳：系统导航栏，内容按 393 宽缩放。
struct StatsPage<Content: View>: View {
    var title: String
    /// 有一行会钉在导航栏底下（用量统计的日期）：导航栏照旧铺底，不然滑过去的内容会从那一行上面又露出来。
    var hasPinnedRow = false
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                content
                    .frame(width: proxy.size.width, alignment: .leading)
                    .padding(.bottom, 40)
            }
            .environment(\.settingsUnit, proxy.size.width / 393)
            .modifier(EdgeBar(unit: proxy.size.width / 393, isOn: !hasPinnedRow))
        }
        .background(LT.Color.page.ignoresSafeArea())
        .settingsTitle(title, weight: .medium)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .settingsBackButton()
    }
}

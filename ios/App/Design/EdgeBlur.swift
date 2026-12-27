import SwiftUI

/// 边上的渐变玻璃（2026-12-27）：字滑到边上，越靠边越虚，一句话里靠边的半截虚、另半截清楚。
/// 全 App 同一条：离开始变淡的地方多远，就虚多少、淡多少（`EdgeFade`）。画板是五层高矮不一的虚化叠在一起，
/// 这里照它的数值逐点算，只在碰到边的那几行上跑，静止和滑到别处时不花力气。
struct EdgeVeil: Sendable {
    /// 三个一组：虚化多大、到哪还是满的、到哪没有了（393 画板）。
    fileprivate let bands: [Float]
    /// 从这里往下完全清楚。
    let end: CGFloat

    /// 五层：虚化多大、离开始变淡处多远开始有、多远才满。
    private static let layers: [(blur: Double, starts: Double, full: Double)] = [
        (0.6, 2, 14), (0.7, 10, 32), (0.9, 22, 54), (1.2, 40, 86), (1.5, 70, 116),
    ]

    /// `top`：开始变淡的地方有多高。`count`：用到第几层。
    private init(top: Double, count: Int = 5) {
        bands = Self.layers.prefix(count).flatMap { [Float($0.blur), Float(top - $0.full), Float(top - $0.starts)] }
        end = CGFloat(top - Self.layers[0].starts)
    }

    /// 字幕顶上：从屏幕顶量，168 开始变淡，64 淡完。
    static let subtitles = EdgeVeil(top: 168)
    /// 菜单和二级页：从顶上那排键的下缘量，往下 22 开始变淡。
    static let pages = EdgeVeil(top: 22)
    /// 面对面下半的底边：从开始变淡的地方往下量（倒着）。
    static let foot = EdgeVeil(top: 0, count: 4)

    /// 这么高的地方虚多少。
    func blur(at y: CGFloat) -> CGFloat {
        var square: Float = 0
        for i in stride(from: 0, to: bands.count, by: 3) {
            square += min(max(0, (bands[i + 2] - Float(y)) / (bands[i + 2] - bands[i + 1])), 1) * bands[i] * bands[i]
        }
        return CGFloat(square.squareRoot())
    }

    fileprivate func shader(start: CGFloat, isFlipped: Bool, unit: CGFloat, strength: CGFloat, axis: CGPoint) -> Shader {
        ShaderLibrary.edgeBlur(.float(start), .float(isFlipped ? -1 : 1), .float(max(unit, 0.01)), .float(strength), .float2(axis),
                               .floatArray(bands))
    }
}

extension VisualEffect {
    /// `start`：这一块的顶边在哪；倒着画的（`isFlipped`）给底边。`isOn` 是 false 时什么都不做。
    func edgeBlur(_ veil: EdgeVeil, start: CGFloat, isFlipped: Bool = false, unit: CGFloat, strength: CGFloat = 1,
                  isOn: Bool) -> some VisualEffect {
        let reach = 6.5 * unit * strength
        func shader(_ axis: CGPoint) -> Shader {
            veil.shader(start: start, isFlipped: isFlipped, unit: unit, strength: strength, axis: axis)
        }
        return layerEffect(shader(CGPoint(x: 1, y: 0)), maxSampleOffset: CGSize(width: reach, height: 0), isEnabled: isOn)
            .layerEffect(shader(CGPoint(x: 0, y: 1)), maxSampleOffset: CGSize(width: 0, height: reach), isEnabled: isOn)
    }
}

/// 边上淡掉的那条线：开始淡得慢，中间快，最后又慢（画板同一条）。
enum EdgeFade {
    /// 离开始变淡处多远（一共 104）、还剩多少。
    private static let curve: [(away: Double, left: Double)] = [
        (0, 1), (4, 0.98), (8, 0.93), (13, 0.86), (18, 0.77), (24, 0.67), (32, 0.56), (42, 0.45), (58, 0.33), (78, 0.18), (94, 0.06), (104, 0),
    ]
    static let height: CGFloat = 104

    /// 从 `start` 开始变淡，到 `end` 淡完（都是渐变里的位置）。
    static func stops(from start: CGFloat, to end: CGFloat) -> [Gradient.Stop] {
        let stops = curve.map { Gradient.Stop(color: .black.opacity($0.left), location: start + (end - start) * CGFloat($0.away) / height) }
        return start < end ? stops : stops.reversed()
    }
}

/// 虚化会往外散，四边先各让出一点再还回去，不然边上被切齐。
enum EdgeRoom {
    static let side: CGFloat = 20, height: CGFloat = 12

    static let out = EdgeInsets(top: height, leading: side, bottom: height, trailing: side)
    static let back = EdgeInsets(top: -height, leading: -side, bottom: -height, trailing: -side)
}

// MARK: - 菜单和二级页

/// 顶上那排键的下缘在页面里多高，和这一页的缩放。
struct EdgeLine: Equatable, Sendable {
    let y: CGFloat
    let unit: CGFloat

    static let space = "edge.page"
    /// 不在这样的页面里：远在屏幕外，碰不到。
    fileprivate static let away = EdgeLine(y: -10_000, unit: 1)

    /// 用系统导航栏的页面：从导航栏底下量。
    static func bar(_ unit: CGFloat) -> EdgeLine { EdgeLine(y: SettingsMetrics.lift - 6.5, unit: unit) }
}

private struct EdgeLineKey: EnvironmentKey { static let defaultValue: EdgeLine? = nil }

extension EnvironmentValues {
    var edgeLine: EdgeLine? {
        get { self[EdgeLineKey.self] }
        set { self[EdgeLineKey.self] = newValue }
    }
}

/// 里面有系统画的东西（呼吸的点、转圈），着色器画不出来，那一行改用整行一样的虚化。
struct HoldsSystemView: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

private struct EdgeBlurred: ViewModifier {
    let isWanted: Bool
    @Environment(\.edgeLine) private var line
    @State private var holdsSystemView = false

    func body(content: Content) -> some View {
        let line = isWanted ? self.line ?? .away : .away, isWhole = holdsSystemView
        content
            .onPreferenceChange(HoldsSystemView.self) { holdsSystemView = $0 }
            .padding(EdgeRoom.out)
            .visualEffect { content, proxy in
                let frame = proxy.frame(in: .named(EdgeLine.space)), start = frame.minY - line.y, veil = EdgeVeil.pages
                // 停着的时候第一行离边还有一点，不算碰到。滑出屏幕的也不算。
                let isOn = start + EdgeRoom.height < (veil.end - 10) * line.unit && frame.maxY - line.y > -130 * line.unit
                return content
                    .edgeBlur(veil, start: start, unit: line.unit, isOn: isOn && !isWhole)
                    .blur(radius: isOn && isWhole ? veil.blur(at: (start + frame.height / 2) / line.unit) * line.unit : 0)
            }
            .padding(EdgeRoom.back)
    }
}

/// 顶上的渐暗：和虚化叠在一起，画板「自定义」和菜单的那一层。放在页面的最上边，键画在它上面。
struct EdgeShade: View {
    let line: EdgeLine

    private static let depths: [(dark: Double, y: CGFloat)] = [
        (0.97, 0), (0.91, 24), (0.8, 46), (0.67, 68), (0.55, 84), (0.44, 94), (0.33, 102), (0.23, 108), (0.14, 113), (0.07, 118), (0.02, 122), (0, 126),
    ]
    private static let stops = depths.map { Gradient.Stop(color: LT.Color.page.opacity($0.dark), location: $0.y / 126) }

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 0)
            .overlay(alignment: .bottom) {
                VStack(spacing: 0) {
                    LT.Color.page.opacity(0.97).frame(height: 80 * line.unit)
                    LinearGradient(stops: Self.stops, startPoint: .top, endPoint: .bottom).frame(height: 126 * line.unit)
                }
                .offset(y: line.y + 22 * line.unit)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// 列表里的一行：滑到顶上那排键后面时，按高度渐变地虚掉。
    func edgeBlurred(_ isWanted: Bool = true) -> some View { modifier(EdgeBlurred(isWanted: isWanted)) }

    /// 用系统导航栏的页面：导航栏不铺底，内容从键后面滑过去。
    func edgeBar(_ unit: CGFloat, isShaded: Bool = true) -> some View { modifier(EdgeBar(unit: unit, isShaded: isShaded)) }

    /// 自己画顶栏的页面：顶栏浮在上面，内容从它后面滑过去。`line`：键的下缘离顶栏顶多远。
    func edgeHeader(_ line: EdgeLine, @ViewBuilder header: () -> some View) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            header()
                .frame(maxWidth: .infinity)
                .background(alignment: .top) { EdgeShade(line: line) }
        }
        .environment(\.edgeLine, line)
        .coordinateSpace(.named(EdgeLine.space))
        .modifier(NoSystemEdge())
    }
}

struct EdgeBar: ViewModifier {
    let unit: CGFloat
    var isOn = true
    /// 页面被别的窗口整个盖住时不要那层暗。
    var isShaded = true

    @ViewBuilder func body(content: Content) -> some View {
        if isOn {
            content
                .overlay(alignment: .top) {
                    EdgeShade(line: .bar(unit)).opacity(isShaded ? 1 : 0).animation(.easeOut(duration: 0.2), value: isShaded)
                }
                .environment(\.edgeLine, .bar(unit))
                .coordinateSpace(.named(EdgeLine.space))
                .toolbarBackground(.hidden, for: .navigationBar)
                .modifier(NoSystemEdge())
        } else {
            content.toolbarBackground(LT.Color.page, for: .navigationBar)
        }
    }
}

/// iOS 26 会自己在顶上加一层虚化，和画板的叠在一起就重了。
private struct NoSystemEdge: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}

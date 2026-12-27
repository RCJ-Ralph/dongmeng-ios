import SwiftUI

/// 顶边的渐变玻璃（2026-12-27）：字滑到顶上那排键后面，越靠上越虚，一句话里上半截虚、下半截清楚。
/// 画板是几层高矮不一的虚化叠在一起，这里照它的数值逐点算，只在碰到顶边的那几行上跑，静止和滑到别处时不花力气。
struct EdgeVeil: Sendable {
    /// 三个一组：虚化多大、到哪还是满的、到哪没有了（393 画板）。
    fileprivate let bands: [Float]
    /// 从这里往下完全清楚。
    let end: CGFloat

    private init(_ layers: [(blur: Double, full: Double, none: Double)]) {
        bands = layers.flatMap { [Float($0.blur), Float($0.full), Float($0.none)] }
        end = CGFloat(layers.map(\.none).max() ?? 0)
    }

    /// 字幕：从屏幕顶上量。
    static let subtitles = EdgeVeil([(1, 98.2, 136), (2, 88.3, 118), (3, 78.4, 100)])
    /// 菜单和二级页：从顶上那排键的下缘量（画板上在 104）。
    static let pages = EdgeVeil([(0.6, 8, 20), (0.7, -10, 12), (0.9, -32, 0), (1.2, -64, -18), (1.5, -104, -48)])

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
        let reach = 10 * unit
        func shader(_ axis: CGPoint) -> Shader {
            veil.shader(start: start, isFlipped: isFlipped, unit: unit, strength: strength, axis: axis)
        }
        return layerEffect(shader(CGPoint(x: 1, y: 0)), maxSampleOffset: CGSize(width: reach, height: 0), isEnabled: isOn)
            .layerEffect(shader(CGPoint(x: 0, y: 1)), maxSampleOffset: CGSize(width: 0, height: reach), isEnabled: isOn)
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

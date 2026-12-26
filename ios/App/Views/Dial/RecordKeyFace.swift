import SwiftUI
import LiveTransCore

/// 一圈贴着边缘内侧的光：实线 2.5，下面垫一层同样形状的虚化当光晕。录音键用；说话键的蓝边会收短，见 `TalkLight`。
struct EdgeLight<S: InsettableShape>: View {
    var shape: S
    var color: Color = LT.Color.accent
    /// 1pt 画板长度在屏幕上的长度。
    var unit: CGFloat = 1

    private static var width: CGFloat { 2.5 }
    private static var glowRadius: CGFloat { 3.4 }
    private static var glowOpacity: Double { 0.7 }

    var body: some View {
        ZStack {
            shape.strokeBorder(color, lineWidth: Self.width * unit)
                .blur(radius: Self.glowRadius * unit)
                .opacity(Self.glowOpacity)
            shape.strokeBorder(color, lineWidth: Self.width * unit)
        }
        .allowsHitTesting(false)
    }
}

/// 录音键键面，单向转盘和面对面底栏共用。井和圆点出自 Figma `20:3963` 的待机 `20:3958`（88 组件，按 65.008pt 键换算）。
///
/// - 圆点始终一样：填 `#FFA27D`、内描边 `#F9804F` 4。原稿录音中 `20:3959` 的实心圆盘和方块不用了。
/// - 录音中：整圈边缘亮橙光并呼吸（`Breathing`：透明度 15%–100%，3.2s），井和圆点保持 100%。没录音时没有光。
///   减弱动态效果时光静止在 100%。
///   2026-12-25 Ralph 定，取代 2026-11-29 的键外光环，见 DECISIONS.md。
struct RecordKeyFace: View {
    /// 边缘亮呼吸灯。
    var isLit: Bool
    /// 只给截图入口用：把呼吸冻结在第几秒。nil 时按真实时间走。
    var frozenAt: Double?
    /// 1pt 画板长度在屏幕上的长度。
    var unit: CGFloat
    /// 单向进专注走到哪了：缩成和菜单键一样大的玻璃键（2026-12-27 做进 App）。
    var focus: CGFloat = 0
    /// 装着录音时间时往右拉长多少、时间看得清多少（2026-12-27 做进 App）。
    var stretch: CGFloat = 0
    var time: CGFloat = 0
    var clocks: ClockStage?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 这一轮呼吸的起点。每次亮起都从 100% 开始。
    @State private var litSince = Date()

    static let diameter: CGFloat = 65.008
    private static let k: CGFloat = diameter / 88
    static let dot: CGFloat = 32 * k          // 23.640
    /// 4 × k = 2.95501；沿用转盘原来的 2.955，现有截图逐字节不变。
    static let dotStroke: CGFloat = DialLayout.dotStroke

    var body: some View {
        let glass = Double(min(1, max(0, focus)))
        let size = Self.diameter * unit + (ArchiveTopBarMetrics.key - Self.diameter * unit) * focus
        let shape = Capsule(style: .circular)
        ZStack {
            if glass > 0 {
                shape.fill(LT.Color.page).shadow(color: .black.opacity(0.28 * glass), radius: 7, y: 4)
            }
            shape.fill(LT.Color.pressed)
            if glass > 0 {
                shape.fill(LT.Color.glassOnPage.opacity(glass))
                shape.strokeBorder(LT.glassEdge, lineWidth: 0.75).opacity(glass)
            }
            if isLit { light.transition(.opacity) }
            Circle()
                .strokeBorder(LT.Color.accent, lineWidth: Self.dotStroke * unit)
                .background(Circle().fill(LT.Color.accentLight))
                .frame(width: Self.dot * unit, height: Self.dot * unit)
                .scaleEffect(1 - 0.3 * focus)
                .offset(x: -stretch / 2)
            if let clocks { KeyTime(clocks: clocks, reveal: stretch, leading: 40, opacity: time) }
        }
        .frame(width: size + stretch, height: size)
        // 往右长，左边不动。
        .offset(x: stretch / 2)
        .animation(.easeOut(duration: 0.3), value: isLit)
        .onChange(of: isLit) { _, on in
            if on { litSince = .now }
        }
    }

    @ViewBuilder private var light: some View {
        let edge = EdgeLight(shape: Capsule(style: .circular), unit: unit)
        if let frozenAt {
            edge.opacity(Breathing.opacity(at: frozenAt))
        } else if reduceMotion {
            edge
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
                edge.opacity(Breathing.opacity(at: context.date.timeIntervalSince(litSince)))
            }
        }
    }
}

/// 截图入口用：底栏录音键固定在「录音中」，呼吸冻结在某一刻。
struct RecordKeyPreview: Equatable {
    var frozenAt: Double

    /// t = 0：边缘光 100%。
    static let full = RecordKeyPreview(frozenAt: 0)
    /// t = 1.6：边缘光最暗 15%。
    static let dim = RecordKeyPreview(frozenAt: 1.6)
}

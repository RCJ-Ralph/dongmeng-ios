import SwiftUI
import LiveTransCore

/// 详情键这一刻画成什么样，动作由 `DetailKeyMotion` 一帧一帧走过去。
@Observable final class DetailStage {
    /// 每帧都变，只让真正要重画的小块去读。
    private(set) var motion = DetailKeyMotion()
    /// 两团正连着、或者刚断开：菜单键的底也由那一团来画。
    private(set) var isMoving = false
    /// 缩回去了，胶囊可以出来。
    private(set) var isClear = true
    /// 出来了，点得到。
    private(set) var isReady = false
    @ObservationIgnored private var input = Input()
    @ObservationIgnored private let notices: NoticeStage
    @ObservationIgnored private var ticker: FrameTicker?

    struct Input: Equatable {
        /// 有记录可看，菜单也没开着。
        var isWanted = false
        /// 胶囊要展开，而且会碰到它。
        var isBlocked = false
        /// 胶囊最多多长才碰不到它。
        var room: CGFloat = 0
        /// 减弱动态效果：只淡入淡出。
        var isCalm = false
        /// 侧边菜单打开时要赶紧收。
        var haste: Double = 1
    }

    init(notices: NoticeStage) { self.notices = notices }

    func show(_ input: Input) {
        self.input = input
        guard ticker == nil else { return }
        ticker = FrameTicker { [weak self] dt in
            guard let self else { return false }
            let moves = step(dt)
            if !moves { ticker = nil }
            return moves
        }
    }

    private func step(_ dt: Double) -> Bool {
        let capsule = notices.motion
        // 胶囊还没收到位：看着它，收得差不多了就出来。
        let isWaiting = input.isWanted && !input.isBlocked
            && !(capsule.notice == nil || DetailKeyMotion.hasRoom(length: capsule.length, open: capsule.open, room: input.room))
        let isOut = input.isWanted && !input.isBlocked && !isWaiting
        var next = motion
        let moves: Bool
        if input.isCalm {
            next = DetailKeyMotion(isOut: isOut)
            moves = false
        } else {
            moves = next.step(dt, isOut: isOut, haste: input.haste)
        }
        if motion != next { motion = next }
        if isMoving != next.isMoving { isMoving = next.isMoving }
        if isClear != next.isClear { isClear = next.isClear }
        if isReady != next.isReady { isReady = next.isReady }
        return moves || isWaiting
    }
}

/// 菜单键和详情键连着的那一团，画在菜单键底下。原点是菜单键圆心。
private struct DetailGoo: View {
    let stage: DetailStage

    var body: some View {
        let motion = stage.motion, bodies = motion.outlines(), rims = motion.outlines(inset: 0.375), m = motion.healed
        ZStack(alignment: .topLeading) {
            ForEach(bodies.indices, id: \.self) { index in
                path(bodies[index]).fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
            }
            ForEach(bodies.indices, id: \.self) { path(bodies[$0]).fill(LT.Color.glassTint) }
            ForEach(rims.indices, id: \.self) { index in
                // 断开以后，详情键那一团的亮边慢慢变成绕着它自己的圆心。
                rim(rims[index], around: 0).opacity(index == 0 ? 1 : 1 - m)
                if index > 0 { rim(rims[index], around: motion.distance).opacity(m) }
            }
        }
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 画布四周留出阴影和冲过头的地方。
    static let margin: CGFloat = 40
    static let width = margin * 2 + DetailKeyMotion.travel, height = margin * 2

    private func path(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.x + Self.margin, y: $0.y + Self.margin) })
        path.closeSubpath()
        return path
    }

    private func rim(_ points: [CGPoint], around x: CGFloat) -> some View {
        path(points).stroke(AngularGradient(stops: LT.glassEdgeStops, center: UnitPoint(x: (x + Self.margin) / Self.width, y: 0.5),
                                            startAngle: .degrees(0), endAngle: .degrees(360)), lineWidth: 0.75)
    }
}

/// 单向翻译的详情键：这条记录的详情和录音。以菜单键圆心为原点摆。
struct DetailKey: View {
    let stage: DetailStage
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if stage.isMoving {
                DetailGoo(stage: stage).offset(x: DetailKeyMotion.travel / 2)
            }
            DetailMoving(stage: stage) { motion in
                Button(action: action) {
                    PuffInk { color in
                        FigmaIcon.Stroke(draws: ["M6 3L15 3L19 7L19 21L6 21Z", "M9.5 12L15.5 12", "M9.5 16L15.5 16"],
                                         viewBox: CGSize(width: 24, height: 24), stroke: 2, color: color)
                            .frame(width: 20, height: 20)
                    }
                    .opacity(motion.icon)
                    .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
                    .background {
                        MenuKeyFace(isHidden: stage.isMoving)
                        PuffGlow()
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(PuffStyle())
                .accessibilityLabel("这条记录的详情和录音")
                .accessibilityIdentifier("solo.detail")
                // 减弱动态效果时原地淡入淡出，不从菜单键里走出来。
                .offset(x: reduceMotion ? DetailKeyMotion.travel : motion.distance)
                .opacity(motion.out > 0.001 ? 1 : 0)
            }
            .animation(reduceMotion ? LT.Motion.appear : nil, value: stage.isReady)
            .allowsHitTesting(stage.isReady)
            .accessibilityHidden(!stage.isReady)
        }
    }
}

/// 每动一帧，只重画里面这一小块。
private struct DetailMoving<Content: View>: View {
    let stage: DetailStage
    @ViewBuilder let content: (DetailKeyMotion) -> Content

    var body: some View { content(stage.motion) }
}

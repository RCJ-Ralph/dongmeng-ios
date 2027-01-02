import SwiftUI
import LiveTransCore

/// 面对面的商标键，和它分裂出来的小键（画板「专注界面」，2026-12-27 做进 App）。
///
/// 点一下全部展开：缩放键在正上方，菜单键在旁边，再往左是换用法（讨论、短频快），专注时那里是录音键；按住只长出缩放键，往上推就进出专注。
/// 短频快没有专注：正上方是录音键，按住也是全部展开（2026-12-29 Ralph 定）。
/// 有事要说时胶囊从它左边分裂出来（`NoticeCapsule`），专注时它自己拉长变成胶囊。
struct BrandKey: View {
    let keys: KeyStage
    let stage: NoticeStage
    let clocks: ClockStage
    let spin: DialSpin
    /// 专注走到哪时，商标键在哪一行。
    let row: (CGFloat) -> NoticeRow
    let size: CGSize
    /// 等着的那条提示要不要让键亮边：红或者黄。
    let hint: Color?
    /// 换到面对面时，商标从正中旋着散开到哪了。
    let bloom: CGFloat
    let isRecording: Bool
    /// 我方正在说：橙边先让给话筒的蓝边。
    let isTalking: Bool
    /// 没有麦克风，录不了音。
    let isMicOff: Bool
    /// 换模式的途中只有画面。
    let isActive: Bool
    /// 侧边菜单开着时它是「×」，点一下关上菜单。
    let menu: MenuStage
    /// 手指一碰到键：大转盘先收起来。
    let onDown: () -> Void
    let onPetal: (KeyStage.Role) -> Void
    let onMenu: () -> Void

    var body: some View {
        KeyMoving(keys: keys) { fan in
            ClockMoving(clocks: clocks) { clock in
                drawing(fan, clock)
            }
        }
    }

    private func drawing(_ fan: KeyFan, _ clock: RecordClock) -> some View {
        let pill = clock.pill(focus: fan.focus)
        // 录音时间只装在专注的录音键里。
        let isNear = fan.focus > 0.5
        let pose = KeyFanPose(fan, isOpen: keys.isOpen, pill: pill, time: isNear ? clock.width * min(1, max(0, clock.shown)) : 0,
                              isDuo: keys.isDuo && !isNear, row: row)
        return ZStack(alignment: .topLeading) {
            if pose.isDrawn { KeyFanArt(pose: pose, fan: fan, size: size) }
            BrandKeyFace(stage: stage, clocks: clocks, spin: spin, fan: fan, pose: pose, pill: pill, tilt: tilt(fan), hint: hint, bloom: bloom,
                         isLit: isRecording && !keys.isOpen && (menu.isAway ? !isTalking : hint == nil),
                         menuRim: menu.isAway ? 0 : min(1, max(0, fan.fold)),
                         isDuo: keys.isDuo, isDuoLit: keys.isDuo && isRecording && menu.isAway && hint == nil)
                .modifier(BrandKeyTouch(keys: keys, clocks: clocks, menu: menu, center: pose.center, length: NoticeRow.height + pill, isActive: isActive,
                                        isCovered: stage.isCovering && menu.isAway, isRecording: isRecording, onDown: onDown,
                                        onPetal: { onPetal(keys.role($0)) }, onMenu: onMenu))
                .position(x: pose.center.x + pill / 2, y: pose.center.y)
            if pose.isFanned {
                ForEach(pose.keys, id: \.petal) { key in
                    petal(key)
                        .frame(width: NoticeRow.height + key.tail, height: NoticeRow.height)
                        .position(x: key.center.x + key.tail / 2, y: key.center.y)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // 每一帧的位置都已经算好，不再叠别处的动画。
        .transaction { $0.animation = nil }
    }

    private func tilt(_ fan: KeyFan) -> CGFloat {
        let line = row(fan.focus)
        return line.spot(line.key).degrees
    }

    // MARK: - 小键

    private func petal(_ key: KeyFanPose.Key) -> some View {
        let role = keys.role(key.petal)
        return ZStack {
            if key.tint > 0.003 { Capsule(style: .circular).fill(LT.Color.text.opacity(Double(key.tint))) }
            PetalArt(role: role, isFocused: keys.isFocused, isDimmed: isMicOff && !isRecording)
                .frame(width: NoticeRow.height, height: NoticeRow.height)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay {
                    if role == .record, clocks.isShown {
                        RecordRim().opacity(isRecording ? Double(key.ring) : 0)
                        if key.petal == .record { KeyTime(clocks: clocks, reveal: key.tail, leading: 38, opacity: key.time) }
                    }
                }
                .scaleEffect(key.scale)
                .blur(radius: key.blur)
                .opacity(Double(key.opacity))
            // 收回的途中只剩画面，旁白读不到、也点不到。
            if keys.isOpen, isActive {
                Button {
                    // 录音键开始、停下各有自己的一下。
                    if role != .record { Hand.press() }
                    onPetal(role)
                } label: { Color.clear.contentShape(Capsule(style: .circular)) }
                    .buttonStyle(PressReport { isPressed in
                        if isPressed, role != .record { Hand.press() }
                        keys.press(isPressed ? key.petal : nil)
                    })
                    .allowsHitTesting(key.isReady)
                    .accessibilityLabel(label(role))
                    .modifier(ClockValue(clocks: clocks, isOn: isRecording && role == .record))
                    .accessibilityIdentifier("f2f.key.\(name(role))")
                    .transition(.identity)
            }
        }
    }

    private func label(_ role: KeyStage.Role) -> String {
        switch role {
        case .zoom: keys.isFocused ? "退出专注" : "专注"
        case .menu: "菜单"
        case .record: isRecording ? "停止录音" : "开始录音"
        case .toDuo: "换成短频快"
        case .toTalk: "换成讨论"
        }
    }

    private func name(_ role: KeyStage.Role) -> String {
        switch role {
        case .zoom: "zoom"
        case .menu: "menu"
        case .record: "record"
        case .toDuo, .toTalk: "switch"
        }
    }
}

/// 只报手指按着没有，样子由别处管。
struct PressReport: ButtonStyle {
    let onPress: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onChange(of: configuration.isPressed) { _, isPressed in onPress(isPressed) }
    }
}

/// 小键上的图标。
private struct PetalArt: View {
    let role: KeyStage.Role
    let isFocused: Bool
    let isDimmed: Bool

    var body: some View {
        switch role {
        case .zoom:
            ZoomArt(isFocused: isFocused)
        case .menu:
            FigmaIcon.Stroke(draws: ["M2.5 5H17.5", "M2.5 10H12.5", "M2.5 15H14.17"], viewBox: CGSize(width: 20, height: 20),
                             stroke: 2, color: LT.Color.icon)
                .frame(width: 20, height: 20)
        case .record:
            Circle()
                .strokeBorder(LT.Color.accent, lineWidth: 2)
                .background(Circle().fill(LT.Color.accentLight))
                .frame(width: 16, height: 16)
                .compositingGroup()
                .opacity(isDimmed ? 0.38 : 1)
        case .toDuo:
            DuoSwitchArt(toDuo: true)
        case .toTalk:
            DuoSwitchArt(toDuo: false)
        }
    }
}

/// 缩放键：平时箭头朝外，专注时朝里。
struct ZoomArt: View {
    let isFocused: Bool

    private static let outward = ["M14.5 4H20V9.5", "M20 4L13.6 10.4", "M9.5 20H4V14.5", "M4 20L10.4 13.6"]
    private static let inward = ["M19.2 10.4H13.6V4.8", "M13.6 10.4L20 4", "M4.8 13.6H10.4V19.2", "M10.4 13.6L4 20"]

    var body: some View {
        FigmaIcon.Stroke(draws: isFocused ? Self.inward : Self.outward, viewBox: CGSize(width: 24, height: 24),
                         stroke: 2.2, color: LT.Color.onLight)
            .frame(width: 20, height: 20)
    }
}

/// 单向右上角的白色缩放键，一直在；点它进出专注（画板 SoloFocus，2026-12-27 做进 App）。
/// 胶囊从它左边分裂出来，连着的时候玻璃底由那一团来画，白底跟着收细、化开。
struct ZoomKey: View {
    let keys: KeyStage
    let stage: NoticeStage
    let onTap: () -> Void

    var body: some View {
        Button {
            Hand.press()
            onTap()
        } label: {
            ZStack {
                MenuKeyFace(stage: stage)
                NoticeMoving(stage: stage) { motion in
                    let (scale, softness) = motion.zoomKey
                    Circle().fill(LT.Color.primaryButton)
                        .mask {
                            LinearGradient(stops: [.init(color: .black.opacity(Double(1 - softness)), location: 0),
                                                   .init(color: .black, location: 0.48 * softness),
                                                   .init(color: .black, location: 1)], startPoint: .leading, endPoint: .trailing)
                        }
                        .scaleEffect(scale)
                        .transaction { $0.animation = nil }
                }
                FocusMoving(keys: keys) { focus in
                    ZoomArrows(turn: focus)
                        .stroke(LT.Color.onLight, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 20, height: 20)
                }
            }
            .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
            .contentShape(Circle().inset(by: -8))
        }
        .buttonStyle(FeltStyle(PuffStyle()))
        .accessibilityLabel(keys.isFocused ? "退出专注" : "专注")
        .accessibilityIdentifier("solo.zoom")
    }
}

/// 两个箭头的尖顺着斜线滑到另一头：0 朝外，1 朝里。24 画板。
private struct ZoomArrows: Shape {
    let turn: CGFloat

    func path(in rect: CGRect) -> Path {
        let z = max(0, min(1, turn)), k = z * z * (3 - 2 * z), unit = rect.width / 24
        let x = 19.6 - 5.6 * k, y = 24 - x, a = 5.3 * (1 - 2 * k)
        func at(_ px: CGFloat, _ py: CGFloat) -> CGPoint { CGPoint(x: rect.minX + px * unit, y: rect.minY + py * unit) }
        var path = Path()
        path.move(to: at(x - a, y))
        path.addLine(to: at(x, y))
        path.addLine(to: at(x, y + a))
        path.move(to: at(19.6, 4.4))
        path.addLine(to: at(14, 10))
        path.move(to: at(24 - x + a, 24 - y))
        path.addLine(to: at(24 - x, 24 - y))
        path.addLine(to: at(24 - x, 24 - y - a))
        path.move(to: at(4.4, 19.6))
        path.addLine(to: at(10, 14))
        return path
    }
}

// MARK: - 商标键自己

private struct BrandKeyFace: View {
    let stage: NoticeStage
    let clocks: ClockStage
    let spin: DialSpin
    let fan: KeyFan
    let pose: KeyFanPose
    /// 专注时录着音，往右拉长多少来装时间。
    let pill: CGFloat
    let tilt: CGFloat
    let hint: Color?
    let bloom: CGFloat
    /// 外面那圈橙色呼吸亮不亮。
    let isLit: Bool
    /// 菜单开着、正录着音：「×」外面也留一圈。
    let menuRim: CGFloat
    let isDuo: Bool
    /// 短频快录着音：录音键收在里面，外面这圈橙色一直亮着。
    let isDuoLit: Bool

    var body: some View {
        NoticeMoving(stage: stage) { motion in
            let gone = motion.gone
            let clock = clocks.clock.brandKey(focus: fan.focus, merge: motion.merge, out: motion.out, hasNotice: motion.notice != nil,
                                              fan: KeyFan.Petal.allCases.map { fan.out($0) }.max() ?? 0)
            let mark = KeyMark(fold: fan.fold, spin: fan.spin, bloom: bloom)
            DialGear(spin: spin) { gear in
                PuffInk { BrandMarkArt(mark: mark, color: $0) }
                    .rotationEffect(.degrees(Double(KeyMark.degrees(tilt: tilt, gear: gear, fold: fan.fold, focus: fan.focus))))
            }
            .scaleEffect(1 - 0.45 * gone)
            .opacity(Double(max(0, 1 - 2.4 * gone)))
            .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
            .frame(width: ArchiveTopBarMetrics.key + pill, alignment: .leading)
            .background {
                // 和小键融成一团时，底由那一团来画。减弱动态效果时那一团是淡入的，底先留着。
                MenuKeyFace(stage: stage).opacity(pose.isDrawn && fan.fade >= 1 ? 0 : 1)
                PuffGlow().opacity(Double(max(0, 1 - 2.4 * gone)))
            }
            .overlay {
                if clocks.isShown {
                    RecordRim()
                        .opacity(Double(max(clock.rim, menuRim)))
                        .opacity(isLit ? 1 : 0)
                        .animation(LT.Motion.appear, value: isLit)
                    if isDuo {
                        // 小键出来、胶囊正从旁边分开时先让开，和专注时一样。
                        let fanned = fan.out(.zoom), leaving = motion.merge * min(1, max(0, (motion.out - 0.06) / 0.5))
                        let clear = min(1, max(0, 1 - 1.8 * max(0, fanned))), free = min(1, max(0, 1 - 3 * leaving))
                        RecordRim()
                            .opacity(Double(clear * free))
                            .opacity(isDuoLit ? 1 : 0)
                            .animation(LT.Motion.appear, value: isDuoLit)
                            .transition(.opacity.animation(LT.Motion.appear))
                    }
                    KeyTime(clocks: clocks, reveal: pill, leading: 40, opacity: clock.time)
                }
            }
            .overlay { KeyHint(color: hint) }
            .scaleEffect(1 + max(-0.03, fan.swell) + (pose.isDrawn ? 0 : max(-0.02, motion.swell)))
        }
    }
}

/// 展开着的时候来了提示：「×」亮起同色的边，收起以后胶囊再出来。
struct KeyHint: View {
    let color: Color?

    var body: some View {
        ZStack {
            // 撑住大小：拿掉以后淡出的那圈还留在键上。
            Color.clear
            if let color {
                ZStack {
                    Capsule(style: .circular).strokeBorder(color, lineWidth: 2).blur(radius: 3).opacity(0.7)
                    Capsule(style: .circular).strokeBorder(color, lineWidth: 2)
                }
                .transition(.opacity)
            }
        }
        .animation(LT.Motion.quick, value: color)
        .allowsHitTesting(false)
    }
}

/// 手指在商标键上：点一下展开、收起；按住长出缩放键；滑到哪个小键松手就选哪个。
private struct BrandKeyTouch: ViewModifier {
    let keys: KeyStage
    let clocks: ClockStage
    let menu: MenuStage
    let center: CGPoint
    /// 装着录音时间时键有多长。
    let length: CGFloat
    let isActive: Bool
    /// 专注时商标键变成了胶囊，这时点的是胶囊。
    let isCovered: Bool
    let isRecording: Bool
    let onDown: () -> Void
    let onPetal: (KeyStage.Petal) -> Void
    let onMenu: () -> Void
    @GestureState private var isDown = false
    @State private var hasBegun = false
    /// 按下那一刻键的圆心。转盘开着时一按它就收，键跟着往下走一百来点；照走掉以后的位置比，手指没动也成了「推上去」。
    @State private var pressed = CGPoint.zero
    /// 这一下按在「×」上：只管菜单，不展开小键。
    @State private var isForMenu = false

    func body(content: Content) -> some View {
        if isActive {
            content
                .modifier(Puff(isPressed: isDown && !isCovered, length: length))
                // 专注时在屏幕角上，点按范围一直到屏幕边。
                .contentShape(ReachShape(top: 14, right: 8, bottom: 28, left: 16, share: keys.isFocused ? 1 : 0))
                // 旁白的框贴着看得见的键。
                .contentShape(.accessibility, Capsule(style: .circular))
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($isDown) { _, down, _ in down = true }
                    .onChanged { value in
                        if !hasBegun {
                            hasBegun = true
                            pressed = center
                            // 「＋」「×」、菜单开着时的「×」都是：手指一碰到就震，一次按只这一下。
                            Hand.press()
                            isForMenu = !menu.isAway
                            if !isForMenu {
                                onDown()
                                keys.keyDown(at: value.time)
                            }
                        }
                        guard !isForMenu else { return }
                        keys.keyMoved(by: value.translation, to: value.location, center: pressed, at: value.time)
                    }
                    .onEnded { value in
                        // 手机忙的时候，最后一段滑动只在松手里才有：先走到那儿，推到哪个小键就选哪个。
                        if hasBegun, !isForMenu { keys.keyMoved(by: value.translation, to: value.location, center: pressed, at: value.time) }
                        finish(at: value.time)
                    })
                .onChange(of: isDown) { _, down in
                    // 来电、切后台时没有 `onEnded`，靠这里收尾；正常松手时等它先走。
                    if !down { DispatchQueue.main.async { finish(at: nil) } }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(menu.isOpen ? "关闭菜单" : keys.isOpen ? "收起" : "更多")
                .modifier(ClockValue(clocks: clocks, isOn: isRecording && keys.isFocused && !keys.isOpen))
                .accessibilityHint(keys.isOpen || menu.isOpen ? "" : keys.isFocused ? "退出专注、菜单、录音" : keys.isDuo ? "录音、菜单、换成讨论" : "专注、菜单、换成短频快")
                .accessibilityIdentifier("f2f.more")
                .accessibilityAction {
                    Hand.press()
                    if menu.isOpen { onMenu() } else { keys.toggle() }
                }
                .allowsHitTesting(!isCovered)
        } else {
            content.allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    /// `time`：手指离开的时刻，取消的是 nil。
    private func finish(at time: Date?) {
        guard hasBegun else { return }
        hasBegun = false
        if isForMenu {
            isForMenu = false
            if time != nil { onMenu() }
            return
        }
        if let petal = keys.keyUp(at: time) { onPetal(petal) }
    }
}

/// 点按范围比看到的大一圈。`share`：0 就是原样，1 是全部。
struct ReachShape: Shape {
    let top, right, bottom, left: CGFloat
    var share: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        let share = max(0, min(1, share))
        return Path(CGRect(x: rect.minX - left * share, y: rect.minY - top * share,
                           width: rect.width + (left + right) * share, height: rect.height + (top + bottom) * share))
    }
}

// MARK: - 融成一团的底

/// 小键后面压暗的那一圈，画在字幕上面、所有键下面。
struct KeyShade: View {
    let keys: KeyStage
    let row: (CGFloat) -> NoticeRow

    var body: some View {
        KeyMoving(keys: keys) { fan in
            let pose = KeyFanPose(fan, isOpen: keys.isOpen, row: row), radius = KeyFanPose.shadeRadius
            if pose.shade > 0 {
                RadialGradient(stops: [.init(color: LT.Color.page.opacity(0.9), location: 0.3),
                                       .init(color: LT.Color.page.opacity(0.66), location: 0.62),
                                       .init(color: LT.Color.page.opacity(0), location: 1)],
                               center: .center, startRadius: 0, endRadius: radius)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(pose.shadeCenter)
                    .opacity(Double(pose.shade))
                    .transaction { $0.animation = nil }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 商标键和小键的底：融着的时候是一团，断开以后是几个圆，都由 `GooField` 描出来。
private struct KeyFanArt: View {
    let pose: KeyFanPose
    let fan: KeyFan
    let size: CGSize

    var body: some View {
        let field = GooField(pose.drops)
        let body = Self.path(field.outlines())
        ZStack(alignment: .topLeading) {
            body.fill(LT.Color.page).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
            body.fill(LT.Color.glassTint)
            if pose.white > 0, pose.drops.count > 1 { white(body, pose.drops[1]) }
            // 蓝边压在玻璃亮边上面，整圈是实色；光晕在最底下。
            let line = fan.link > 0.01 ? Self.path(field.outlines(inset: 1)) : nil, link = Double(min(1, fan.link))
            if let line { line.stroke(LT.Color.talk, lineWidth: 3).blur(radius: 3).opacity(0.6 * link) }
            GooRims(outlines: field.outlines(inset: 0.375), size: size)
            // 按住时连着的那一团亮一圈蓝边，告诉人往哪推。
            if let line { line.stroke(LT.Color.talk, lineWidth: 2).opacity(link) }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .compositingGroup()
        .opacity(Double(fan.fade))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func path(_ outlines: [[CGPoint]]) -> Path {
        var path = Path()
        for points in outlines where !points.isEmpty {
            path.addLines(points)
            path.closeSubpath()
        }
        return path
    }

    /// 缩放键单独是白的：从它的圆心往外化开，脖子里由白过渡到灰，不碰到商标键。
    private func white(_ body: Path, _ drop: GooField.Drop) -> some View {
        let light = LT.Color.primaryButton
        return body.fill(RadialGradient(stops: [.init(color: light, location: pose.whiteStop), .init(color: light.opacity(0), location: 1)],
                                        center: UnitPoint(x: drop.center.x / size.width, y: drop.center.y / size.height),
                                        startRadius: 0, endRadius: drop.radius + 5))
            .opacity(Double(pose.white))
    }
}

/// 每一团自己的玻璃亮边：左上最亮，右下还有一圈淡的反光。
struct GooRims: View {
    let outlines: [[CGPoint]]
    let size: CGSize

    var body: some View {
        ForEach(outlines.indices, id: \.self) { index in
            let line = Self.path(outlines[index]), box = line.boundingRect
            line.stroke(LinearGradient(stops: Self.stops, startPoint: at(box, -0.105, 0.257), endPoint: at(box, 1.105, 0.743)),
                        lineWidth: 0.75)
        }
    }

    private static func path(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }

    private func at(_ box: CGRect, _ x: CGFloat, _ y: CGFloat) -> UnitPoint {
        UnitPoint(x: (box.minX + box.width * x) / size.width, y: (box.minY + box.height * y) / size.height)
    }

    private static let stops: [Gradient.Stop] = [
        .init(color: .white.opacity(0.5), location: 0),
        .init(color: .white.opacity(0.22), location: 0.3),
        .init(color: .white.opacity(0.1), location: 0.6),
        .init(color: .white.opacity(0.36), location: 1),
    ]
}

// MARK: - 专注时键底下垫的页面底色

/// 专注时字幕一直铺到底，几枚键周围淡出一圈，字不会贴着键被切断。
struct FocusGlow: View {
    let keys: KeyStage
    let clocks: ClockStage
    /// 每枚键多大、在哪，屏幕坐标。
    let spots: [CGRect]
    /// 左下角那枚装着录音时间时会拉长。
    let growing: Int

    var body: some View {
        FocusMoving(keys: keys) { focus in
            if focus > 0.002 {
                ZStack(alignment: .topLeading) {
                    Color.clear
                    ForEach(spots.indices, id: \.self) { index in
                        let spot = spots[index]
                        let width = spot.width + (index == growing ? max(0, clocks.clock.width * clocks.clock.carry) : 0)
                        Capsule(style: .circular).fill(LT.Color.page)
                            .frame(width: width + 20, height: spot.height + 20)
                            .blur(radius: 7)
                            .overlay { Capsule(style: .circular).fill(LT.Color.page).frame(width: width, height: spot.height) }
                            .offset(x: spot.minX - 10, y: spot.minY - 10)
                    }
                }
                .opacity(Double(0.94 * min(1, focus)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

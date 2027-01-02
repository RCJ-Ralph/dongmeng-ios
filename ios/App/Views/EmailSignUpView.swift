import SwiftUI
import LiveTransCore

/// 用邮箱登录、注册，同一条路（注册页甲，照小样二做，2026-12-31 Jason 定）：填邮箱 → 填 6 位验证码 → 进主界面。
/// 老账户的邮箱没验证过，中间补一次密码；没有邮箱的老账户去「用密码登录」。开关见 `EmailSignUpSwitch`，关着时用的还是 `EmailLoginView`。
///
/// 几屏叠在一起，换屏时框不离开跳鼠脚下，标题和说明原地淡入淡出。走到哪由 `EmailSignUpStage` 管。
struct EmailSignUpView: View {
    @EnvironmentObject private var app: AppModel
    var pet: JerboaStage?
    var onBack: () -> Void = {}

    @State private var stage: EmailSignUpStage
    /// 标题右边到哪、邮箱框在哪、大键在哪：都是屏幕上的位置。
    @State private var titleEnd: CGFloat = 0
    @State private var spot = CGRect.zero
    @State private var key = CGRect.zero
    /// 键盘起来以后最矮的那次有多高。小屏上几种键盘不一样高，照最矮的排，换屏时框不会上下动。
    @State private var tight = CGFloat.infinity
    /// 正在问要不要换账户：键盘收着，不转圈，光也不扫。
    private var isAsking: Bool { app.switching != nil }

    init(pet: JerboaStage? = nil, stage: EmailSignUpStage? = nil, onBack: @escaping () -> Void = {}) {
        self.pet = pet
        self.onBack = onBack
        _stage = State(initialValue: stage ?? EmailSignUpStage(pet: pet))
    }

    var body: some View {
        GeometryReader { proxy in
            page(height: min(proxy.size.height, tight))
                .background { if let pet { JerboaTouch(stage: pet) } }
                .onChange(of: proxy.size.height, initial: true) { _, height in tight = min(tight, height) }
                // 键盘起落、标题量好以后都告诉跳鼠一次。
                .onChange(of: spots(proxy), initial: true) { _, spots in place(spots) }
        }
        .background(LT.Color.page)
        .watchesKeyboard()
        .onChange(of: stage.focused) { _, field in if let field { stage.focus(field) } }
        .onChange(of: isAsking) { _, isAsking in if isAsking { stage.focused = nil } }
        // 截图要看完整的一屏，不弹键盘。
        .onAppear {
            #if DEBUG
            KeyboardLog.note("邮箱页出现")
            #endif
            guard !stage.isStill else { return }
            stage.pet = pet
            stage.focused = .name
        }
    }

    // MARK: 跳鼠要知道的位置

    private struct Spots: Equatable {
        var width, top, titleEnd: CGFloat
        var box, key: CGRect
        var step: EmailSignUp.Step
    }

    private func spots(_ proxy: GeometryProxy) -> Spots {
        Spots(width: proxy.size.width, top: proxy.frame(in: .global).minY, titleEnd: titleEnd, box: spot, key: key, step: stage.flow.step)
    }

    private func place(_ spots: Spots) {
        guard spots.titleEnd > 0, spots.box.height > 0, spots.key.height > 0 else { return }
        stage.measure(cells: CGRect(x: spots.box.minX, y: spots.box.minY, width: spots.box.width, height: CodeCells.height))
        // 报错那行字在哪（小样二）。
        let below: CGFloat = switch spots.step {
        case .email, .proof: 74
        case .code: 82
        case .password: 136
        }
        pet?.place(width: spots.width, top: spots.top, titleEnd: spots.titleEnd, box: spots.box.origin,
                   error: CGPoint(x: spots.box.minX + (spots.step == .password ? 48 : 94), y: spots.box.minY + below),
                   key: CGPoint(x: spots.key.midX, y: spots.key.midY))
    }

    // MARK: 一屏

    /// 框下面到大键这一段，最高的是填邮箱那屏：框 52、说明 54、「用密码登录」55。
    private static let below: CGFloat = 161

    /// 高度不够时只收标题那一段（返回键 52、大键 64）；四屏留的一样多，框就不动。
    private func page(height: CGFloat) -> some View {
        let room = max(0, height - 52 - Self.below - 64)
        return VStack(alignment: .leading, spacing: 0) {
            GlassCircleButton(action: leave) { FigmaIcon.chevronLeft() }
                // 正在等服务器时先不能退：请求取消不干净，人退出去了还会登录进来。
                .disabled(stage.flow.isBusy)
                .accessibilityLabel("返回")
                .padding(.top, 8)
            heading(room: room)
            ZStack(alignment: .topLeading) {
                Color.clear.frame(height: 52)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spot = $0 }
                    .allowsHitTesting(false)
                fields
                notes
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            keys.padding(.bottom, 12)
        }
        .padding(.horizontal, LT.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private static func title(of step: EmailSignUp.Step) -> String {
        switch step {
        case .email: "用邮箱继续"
        case .code: "输入验证码"
        case .proof: "确认是本人"
        case .password: "用密码登录"
        }
    }

    /// 和原来的登录页一样高，框就在同一个地方。
    private func heading(room: CGFloat) -> some View {
        Squeeze(limit: room) {
            VStack(alignment: .leading, spacing: 0) {
                Text("用邮箱登录").font(.system(size: 34, weight: .semibold)).padding(.top, 28)
                Text("输入你的账户和密码").font(.system(size: 15)).padding(.top, 8).padding(.bottom, 28)
            }
            .hidden()
        }
        .overlay(alignment: .bottomLeading) {
            ZStack(alignment: .leading) {
                ForEach(EmailSignUp.Step.allCases, id: \.self) { step in
                    Text(Self.title(of: step)).modifier(Here(isOn: stage.flow.step == step))
                }
            }
            .font(.system(size: 34, weight: .semibold))
            .foregroundStyle(LT.Color.title)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxX } action: { titleEnd = $0 }
            .frame(height: 41)
            .padding(.bottom, room >= 60 ? 19 : max(0, room - 41))
            .opacity(room >= 41 ? 1 : 0)
        }
        .allowsHitTesting(false)
    }

    // MARK: 框

    private var email: Binding<String> { Binding { stage.flow.email } set: { stage.type(email: $0) } }

    /// 两格密码共用一个：不在那一屏的是空的。
    private func password(for step: EmailSignUp.Step) -> Binding<String> {
        Binding { stage.flow.step == step ? stage.password : "" } set: { if stage.flow.step == step { stage.type(password: $0) } }
    }

    /// 同一时候只有一格密码要键盘。
    private func passwordFocus(for step: EmailSignUp.Step) -> Binding<JerboaScene.Field?> {
        Binding {
            stage.focused == .password && stage.flow.step != step ? .code : stage.focused
        } set: { field in
            if stage.flow.step == step || field != nil { stage.focused = field }
        }
    }

    @ViewBuilder private var fields: some View {
        // 用密码登录：密码框从邮箱框背后落下来。
        passwordBox(.password)
            .offset(y: stage.isDropped ? 64 : 0)
            .animation(stage.isDropped && !stage.isCalm ? .timingCurve(0.25, 1.25, 0.4, 1, duration: 0.4) : nil, value: stage.isDropped)
            .modifier(Shown(isOn: stage.flow.step == .password))
            .modifier(Aside(isAway: stage.flow.step != .password && !stage.isDropped, wait: 0.3))
        emailBox
            .modifier(Dent(pet: pet))
            .modifier(Shown(isOn: stage.box == .email, isPlain: !stage.isCalm))
        passwordBox(.proof)
            .modifier(Dent(pet: pet))
            .modifier(Shown(isOn: stage.box == .password, isPlain: !stage.isCalm))
            .modifier(Aside(isAway: stage.flow.step != .proof && stage.box != .password, wait: stage.isCalm ? 0.3 : 0))
        ZStack(alignment: .topLeading) {
            CodeBoxes(stage: stage, pet: pet, width: spot.width, isAsking: isAsking)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .modifier(Aside(isAway: stage.box != .cells, wait: stage.isCalm ? 0.3 : 0))
            CodeField(code: stage.flow.code, focused: $stage.focused) { text in
                stage.enter(text, app: app)
                return stage.flow.code
            }
            .frame(height: CodeCells.height)
            // 看不见，点得到：系统填进来时会把框涂成黄的，那也不该看见。
            .opacity(0.02)
            .modifier(Aside(isAway: stage.flow.step != .code))
        }
        .modifier(Shown(isOn: stage.box == .cells, isPlain: !stage.isCalm))
        // 格子还没并回去时已经是别的屏了，旁白和手指都不该再碰到它。
        .allowsHitTesting(stage.flow.step == .code)
        .accessibilityHidden(stage.flow.step != .code)
        if let ghost = stage.ghost {
            GhostEmail(text: stage.flow.email, isLeaving: ghost.isLeaving).id(ghost.id)
        }
    }

    private var emailBox: some View {
        let isLogin = stage.flow.step == .password
        return LoginField(field: .name, placeholder: isLogin ? "邮箱或用户名" : "邮箱", text: email, focused: $stage.focused,
                          returnKey: isLogin ? .next : .send, content: isLogin ? .username : .emailAddress, isLocked: stage.flow.isBusy,
                          onReturn: { if stage.flow.step == .password { stage.focused = .password } else { stage.send(app: app) } },
                          onCaret: { pet?.moveCaret($0) })
            .modifier(BoxEdge(color: emailEdge))
            .simultaneousGesture(TapGesture().onEnded { stage.touch(.name) })
    }

    private var emailEdge: Color {
        if stage.flow.step == .email, stage.flow.problem == .unfinished { return LT.Color.danger }
        return stage.focused == .name && !stage.flow.isBusy ? LT.Color.accent : LT.Color.divider
    }

    private func passwordBox(_ step: EmailSignUp.Step) -> some View {
        let isHere = stage.flow.step == step, isEmpty = !isHere || stage.password.isEmpty
        let edge = !isHere ? LT.Color.divider : stage.isWrongPassword ? LT.Color.danger
            : stage.focused == .password && !stage.flow.isBusy ? LT.Color.accent : LT.Color.divider
        return LoginField(field: .password, placeholder: "密码", text: password(for: step), focused: passwordFocus(for: step),
                          isShown: isHere && stage.isShown, trailing: isEmpty ? 18 : 44,
                          returnKey: step == .proof ? .continue : .go, isLocked: stage.flow.isBusy,
                          mark: step == .proof ? "signup.proof" : "signup.password",
                          onReturn: { if step == .proof { stage.submit(app: app) } else { stage.signIn(app: app) } },
                          onCaret: { pet?.moveCaret($0) }, onCover: { if stage.flow.step == step { stage.cover() } })
            .modifier(BoxEdge(color: edge))
            .simultaneousGesture(TapGesture().onEnded { stage.touch(.password) })
            .overlay(alignment: .trailing) { if !isEmpty { eye } }
    }

    /// 看密码的小眼睛，有字才出来。
    private var eye: some View {
        Button { stage.toggleShown() } label: {
            EyeShape(isOpen: stage.isShown)
                .stroke(LT.Color.icon, style: StrokeStyle(lineWidth: 2 * 23 / 24, lineCap: .round, lineJoin: .round))
                .frame(width: 23, height: 23)
                .frame(width: 44, height: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stage.isShown ? "隐藏密码" : "显示密码")
    }

    // MARK: 说明、报错、小键

    private func message(in step: EmailSignUp.Step) -> String? { stage.flow.step == step ? stage.message : nil }

    @ViewBuilder private var notes: some View {
        emailNotes.modifier(Here(isOn: stage.flow.step == .email))
        codeNotes.modifier(Here(isOn: stage.flow.step == .code))
        Tip(lines: ["这个邮箱以前用密码注册过。", "输入一次密码，以后只用验证码。"], error: message(in: .proof))
            .padding(.top, 64)
            .modifier(Here(isOn: stage.flow.step == .proof))
        Tip(lines: [], error: message(in: .password))
            .padding(.top, 126)
            .modifier(Here(isOn: stage.flow.step == .password))
    }

    private var emailNotes: some View {
        ZStack(alignment: .topLeading) {
            if let fixed = stage.flow.suggestion {
                Button { stage.takeSuggestion() } label: {
                    (Text("是不是 ") + Text(verbatim: fixed).foregroundStyle(LT.Color.accent) + Text("？"))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(LT.Color.primaryButton)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("改成这个邮箱")
                .padding(.top, 53)
            } else {
                Tip(lines: ["我们发一个 6 位验证码给你。", "第一次用会自动创建账户。"], error: message(in: .email)).padding(.top, 64)
            }
            Button { stage.openPassword() } label: {
                Text("用密码登录")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(LT.Color.primaryButton)
                    .frame(width: 200, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }

    private var codeNotes: some View {
        ZStack(alignment: .topLeading) {
            Tip(lines: ["已发到 \(stage.flow.sentTo ?? stage.flow.address)", "10 分钟内有效"], error: message(in: .code)).padding(.top, 72)
            // 倒数按钟点算，切到邮件再回来不会停。不在这一屏就不走。
            TimelineView(.periodic(from: stage.ticksFrom, by: stage.flow.step == .code && !stage.isStill ? 1 : 3600)) { _ in
                resendLine(stage.flow.line(secondsLeft: stage.flow.secondsLeft(at: stage.now)))
            }
            .font(.system(size: 15))
            .foregroundStyle(LT.Color.secondary)
            .frame(height: 44)
            .padding(.top, 116)
        }
    }

    @ViewBuilder private func resendLine(_ line: EmailSignUp.Line) -> some View {
        switch line {
        case .signingIn: Text("正在登录")
        case .nothing: Color.clear.frame(width: 1).allowsHitTesting(false).accessibilityHidden(true)
        case .wait(let seconds): Text(verbatim: "\(seconds) 秒后可以重新发送").monospacedDigit()
        case .resend:
            Button { stage.resend(app: app) } label: {
                Text("重新发送")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(LT.Color.primaryButton)
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 大白键

    private var keys: some View {
        let flow = stage.flow, step = flow.step, turns = flow.isBusy && !isAsking
        return ZStack {
            BigKey(title: "发送验证码", doing: "正在发送", isLit: !flow.address.isEmpty, isBusy: turns && step == .email) { stage.send(app: app) }
                .modifier(Here(isOn: step == .email))
            if flow.canRetry {
                BigKey(title: "重试", doing: "", isLit: true, isBusy: false) { stage.submit(app: app) }
            }
            BigKey(title: "继续", doing: "正在登录", isLit: !stage.password.isEmpty, isBusy: turns && step == .proof) { stage.submit(app: app) }
                .modifier(Here(isOn: step == .proof))
            BigKey(title: "登录", doing: "正在登录", isLit: !flow.address.isEmpty && !stage.password.isEmpty, isBusy: turns && step == .password,
                   isFelt: true) { stage.signIn(app: app) }
                .modifier(Here(isOn: step == .password))
        }
        .frame(height: 52)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { key = $0 }
    }

    private func leave() {
        guard !stage.back() else { return }
        // 这一页淡出要半秒多，键盘先收，和它一起走。
        stage.focused = nil
        Keyboard.leave(onBack)
    }
}

/// 换屏时原地淡入淡出：走的 0.2 秒，来的晚 0.07 秒。`isPlain`：直接换，不淡（框换框）。
private struct Shown: ViewModifier {
    let isOn: Bool
    var isPlain = false

    private var fade: Animation? {
        guard !isPlain else { return nil }
        let fade = Animation.easeInOut(duration: 0.2)
        return isOn ? fade.delay(0.07) : fade
    }

    func body(content: Content) -> some View {
        content
            .animation(fade) { $0.opacity(isOn ? 1 : 0) }
            .allowsHitTesting(isOn)
            .accessibilityHidden(!isOn)
    }
}

/// 不在用的框挪到屏幕外面。几格叠在同一处，光是看不见、点不到、不给旁白读还不够：
/// 旁白的手指摸下去还是摸到最上面那格，底下正在用的就摸不到了（52886402065）。画出来的六格也一样，只挪输入框不够（52904887878）。
/// `wait`：还要淡出的，等淡完再挪；回来时马上回来。
private struct Aside: ViewModifier {
    let isAway: Bool
    var wait = 0.0

    func body(content: Content) -> some View {
        content.animation(isAway && wait > 0 ? .linear(duration: 0.001).delay(wait) : nil) { $0.offset(x: isAway ? 3000 : 0) }
    }
}

/// 标题、说明、大白键：几屏的叠在同一处，不在这一屏的淡完就挪走，不然最上面那枚「登录」压着底下的「发送验证码」「重试」「继续」（52920594901）。
private struct Here: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content.modifier(Shown(isOn: isOn)).modifier(Aside(isAway: !isOn, wait: 0.3))
    }
}

/// 跟着跳鼠落脚往下沉；没有跳鼠就不沉。
private struct Dent: ViewModifier {
    let pet: JerboaStage?
    var share = 1.0

    func body(content: Content) -> some View {
        if let pet { content.modifier(JerboaDent(stage: pet, share: share)) } else { content }
    }
}

private struct BoxEdge: ViewModifier {
    let color: Color

    func body(content: Content) -> some View {
        content
            .frame(height: 52)
            .background(LT.Color.page, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(color, lineWidth: 1.1).allowsHitTesting(false))
    }
}

/// 框下面的说明；出错时换成一行红字。
private struct Tip: View {
    let lines: [String]
    let error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error {
                Text(verbatim: error).font(.system(size: 14)).foregroundStyle(LT.Color.danger).frame(minHeight: 21)
            } else {
                ForEach(lines, id: \.self) { line in
                    Text(verbatim: line).font(.system(size: 15)).foregroundStyle(LT.Color.secondary)
                        .lineLimit(1).truncationMode(.tail)
                        .frame(height: 21)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// 底下的大白键，样子和原来的「登录」一样。
private struct BigKey: View {
    let title, doing: String
    let isLit, isBusy: Bool
    /// 按下去震一下：只有「登录」，照原来的；别的键不另加（2026-12-31 Jason）。
    var isFelt = false
    let action: () -> Void
    @GestureState private var isPressed = false

    var body: some View {
        Button {
            // 旁白激活时没有「按下」。
            if isFelt, isLit, !isBusy { Hand.press() }
            action()
        } label: {
            ZStack {
                if isBusy { ProgressView().tint(LT.Color.page) } else { Text(title).font(.system(size: 17, weight: .medium)) }
            }
            .foregroundStyle(LT.Color.page)
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(isLit || isBusy ? LT.Color.primaryButton : LT.Color.disabled, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(LoginKeyStyle())
        .simultaneousGesture(DragGesture(minimumDistance: 0).updating($isPressed) { _, isDown, _ in isDown = true })
        .onChange(of: isPressed) { _, isDown in
            guard isFelt, isDown, isLit, !isBusy else { return }
            // 认手指的那一层在主页上，登录页要自己报：这是新的一次触摸。
            Hand.touched(at: ProcessInfo.processInfo.systemUptime)
            Hand.press()
        }
        .disabled(!isLit && !isBusy)
        // 转圈时字没了，旁白照样知道这是哪枚键、在做什么。
        .accessibilityLabel(title)
        .accessibilityValue(isBusy ? doing : "")
    }
}

// MARK: - 六格

/// 六格验证码。并着的时候正好拼成一个邮箱框；等登录时光从左往右扫。
private struct CodeBoxes: View {
    let stage: EmailSignUpStage
    let pet: JerboaStage?
    let width: CGFloat
    let isAsking: Bool

    /// 跳鼠站在第 5 格上：它全沉，两边的沉六成（小样二）。
    private static let sinks = [0, 0, 0, 0.6, 1, 0.6]

    var body: some View {
        let flow = stage.flow, waits = flow.isBusy && flow.step == .code && !stage.isCalm && !isAsking
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !waits || stage.isStill)) { context in
            let time = stage.isStill ? 0.5 : context.date.timeIntervalSince(stage.waitsSince)
            ZStack(alignment: .topLeading) {
                ForEach(0..<EmailSignUp.length, id: \.self) { index in
                    cell(index, flow)
                        .opacity(waits ? CodeCells.glow(index, at: time) : 1)
                        .modifier(Dent(pet: pet, share: Self.sinks[index]))
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(height: CodeCells.height, alignment: .top)
    }

    private func cell(_ index: Int, _ flow: EmailSignUp) -> some View {
        let digits = Array(flow.code), isHere = flow.step == .code, isApart = stage.open > 0
        let isActive = isHere && isApart && index == stage.revealed && !flow.isBusy && flow.problem == nil && !flow.isSpent
        return CodeCell(index: index, width: width, open: stage.open, isApart: isApart,
                        digit: index < min(stage.revealed, digits.count) ? String(digits[index]) : nil,
                        isActive: isActive, isWrong: isHere && flow.problem == .wrong, batch: stage.batch, isPlain: stage.isCalm || stage.isStill)
            .animation(stage.isCalm || stage.isStill ? nil : .timingCurve(0.3, 1.2, 0.4, 1, duration: 0.36), value: stage.open)
    }
}

private struct CodeCell: View, Animatable {
    let index: Int
    let width: CGFloat
    /// 分开了几成，会稍微过头。
    var open: Double
    let isApart: Bool
    let digit: String?
    let isActive, isWrong: Bool
    let batch: Int
    let isPlain: Bool

    var animatableData: Double {
        get { open }
        set { open = newValue }
    }

    var body: some View {
        let near = CodeCells.frame(index, in: width, isJoined: true), far = CodeCells.frame(index, in: width, isJoined: false)
        let x = near.x + (far.x - near.x) * open, wide = near.width + (far.width - near.width) * open
        let high = near.height + (far.height - near.height) * open
        let inner: CGFloat = max(0, 16 * open), left: CGFloat = index == 0 ? 16 : inner
        let right: CGFloat = index == EmailSignUp.length - 1 ? 16 : inner
        let shape = UnevenRoundedRectangle(topLeadingRadius: left, bottomLeadingRadius: left, bottomTrailingRadius: right, topTrailingRadius: right,
                                           style: .continuous)
        let edge = isWrong ? LT.Color.danger : isActive ? LT.Color.accent : LT.Color.divider
        ZStack {
            shape.fill(LT.Color.page)
            shape.stroke(edge, lineWidth: 1.1)
                .animation(isPlain ? nil : .easeInOut(duration: 0.15), value: edge)
                .mask { sides }
            if isApart {
                if let digit {
                    CodeDigit(digit: digit, isPlain: isPlain).id("\(batch).\(digit)").transition(.identity)
                } else if isActive {
                    CodeCaret(isPlain: isPlain).transition(.identity)
                }
            }
        }
        .frame(width: max(0, wide), height: max(0, high))
        .offset(x: x)
    }

    /// 并着时中间那几道竖边不画，拼起来就是一个框。
    private var sides: some View {
        HStack(spacing: 0) {
            side(isOn: isApart || index == 0)
            Color.black
            side(isOn: isApart || index == EmailSignUp.length - 1)
        }
        .padding(-1)
    }

    private func side(isOn: Bool) -> some View {
        VStack(spacing: 0) {
            Color.black.frame(height: 2)
            Color.black.animation(isPlain ? nil : .easeInOut(duration: 0.15)) { $0.opacity(isOn ? 1 : 0) }
            Color.black.frame(height: 2)
        }
        .frame(width: 2)
    }
}

/// 一位数字，出来时弹 0.2 秒。
private struct CodeDigit: View {
    let digit: String
    @State private var isIn: Bool

    init(digit: String, isPlain: Bool) {
        self.digit = digit
        _isIn = State(initialValue: isPlain)
    }

    var body: some View {
        Text(verbatim: digit)
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(LT.Color.text)
            .fixedSize()
            .scaleEffect(isIn ? 1 : 0.55)
            .opacity(isIn ? 1 : 0.2)
            .onAppear { withAnimation(.timingCurve(0.2, 1.6, 0.4, 1, duration: 0.2)) { isIn = true } }
    }
}

/// 橙色光标，1.06 秒闪一下，刚到这一格时是亮的。
private struct CodeCaret: View {
    let isPlain: Bool
    @State private var start = Date()

    var body: some View {
        TimelineView(.periodic(from: start, by: 0.53)) { context in
            let beat = Int((context.date.timeIntervalSince(start) / 0.53).rounded())
            RoundedRectangle(cornerRadius: 1).fill(LT.Color.accent)
                .frame(width: 2, height: 26)
                .opacity(isPlain || beat.isMultiple(of: 2) ? 1 : 0)
        }
    }
}

/// 换屏时的邮箱：去的时候往下飘着淡掉，回来时淡进框里。
private struct GhostEmail: View {
    let text: String
    let isLeaving: Bool
    @State private var isDone = false

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 17))
            .foregroundStyle(LT.Color.text)
            .lineLimit(1)
            .frame(height: 52)
            .scaleEffect(isLeaving && isDone ? 0.88 : 1)
            .offset(x: isLeaving && isDone ? -6 : 0, y: isLeaving && isDone ? 50 : 0)
            .opacity(isLeaving == isDone ? 0 : 1)
            .padding(.leading, 18).padding(.trailing, 18)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(isLeaving ? .timingCurve(0.4, 0, 0.6, 1, duration: 0.3) : .linear(duration: 0.245).delay(0.105)) { isDone = true }
            }
    }
}

// MARK: - 截图

/// 截图用：注册页甲的几种样子，不弹键盘，跳鼠真的一步一步走到那一刻。`signup-split-<毫秒>` 是邮箱框正在分成六格。
struct EmailSignUpScreenshot: View {
    static let moods = ["signup", "signup-email", "signup-typo", "signup-unfinished", "signup-unsent", "signup-code", "signup-wait", "signup-offline",
                        "signup-wrong", "signup-spent", "signup-proof", "signup-proof-wrong", "signup-password", "signup-password-wrong"]
    static func handles(_ screen: String) -> Bool { moods.contains(screen) || screen.hasPrefix("signup-split-") }

    @State private var pet: JerboaStage
    @State private var stage: EmailSignUpStage

    init(screen: String) {
        let width = Double(UIScreen.main.bounds.width)
        let pet = JerboaStage(from: nil) { scene in Self.play(screen, width: width, &scene) }
        _pet = State(initialValue: pet)
        _stage = State(initialValue: EmailSignUpStage(pet: pet, still: screen))
    }

    private static func play(_ screen: String, width: Double, _ scene: inout JerboaScene) {
        func run(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { scene.step(1.0 / 60) } }
        func look(_ filled: Int) { scene.moveCaret(x: 16 + CodeCells.center(min(5, filled), in: width - 32), y: scene.layout.y + 30) }
        run(1.4)
        guard screen != "signup" else { return run(0.8) }
        scene.moveCaret(x: 150, y: scene.layout.y + 26)
        scene.typedEmail(isEmpty: false)
        run(1)
        switch screen {
        case "signup-email", "signup-typo": return
        case "signup-unfinished":
            scene.check()
            return run(0.7)
        case "signup-unsent":
            scene.wait()
            run(1)
            scene.fail(isWrong: false, looking: 0)
            return run(0.7)
        case "signup-password", "signup-password-wrong":
            scene.turn(to: .password, isNameEmpty: false)
            scene.typed(isNameEmpty: false, isPasswordEmpty: false)
            run(1.2)
            guard screen == "signup-password-wrong" else { return }
            scene.wait()
            run(1)
            scene.fail(isWrong: true)
            return run(2)
        default: break
        }
        scene.wait()
        run(1)
        let far = width - 6 - 108 * scene.layout.scale
        scene.turn(to: .code, standingAt: min(far, 16 + CodeCells.center(4, in: width - 32)), isNameEmpty: false)
        look(0)
        if screen.hasPrefix("signup-split-") { return run((Double(screen.split(separator: "-").last ?? "") ?? 0) / 1000) }
        run(1.2)
        scene.typedCode()
        look(screen == "signup-code" ? 2 : 6)
        run(0.6)
        guard screen != "signup-code" else { return }
        scene.wait()
        run(0.5)
        switch screen {
        case "signup-offline":
            scene.fail(isWrong: false, looking: 1.2)
            run(0.7)
        case "signup-wrong", "signup-spent":
            scene.fail(isWrong: true, looking: 1.2)
            run(2)
        case "signup-proof", "signup-proof-wrong":
            scene.turn(to: .password, isNameEmpty: false)
            run(1.2)
            guard screen == "signup-proof-wrong" else { return }
            scene.wait()
            run(1)
            scene.fail(isWrong: true)
            run(2)
        default: break
        }
    }

    var body: some View {
        ZStack {
            EmailSignUpView(pet: pet, stage: stage)
            JerboaLayer(stage: pet)
        }
    }
}

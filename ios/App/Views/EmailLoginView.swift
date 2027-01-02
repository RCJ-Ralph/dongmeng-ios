import SwiftUI
import LiveTransCore

/// 登录 · 输入邮箱。
/// 设计稿是「邮箱 + 6 位验证码」，但同事的后端现在只有「用户名或邮箱 + 密码」，
/// 所以这一版先用密码登录接通后端，验证码登录等后端补接口再换（见 docs/后端接口差距.md）。
///
/// 第一格的上沿坐着跳鼠（2026-12-30 Jason 看过小样同意，见 `JerboaStage`）。它只知道光标在哪、两格空不空，不知道打了什么。
struct EmailLoginView: View {
    @EnvironmentObject private var app: AppModel
    var pet: JerboaStage?
    var onBack: () -> Void = {}

    @State private var identifier = ""
    @State private var password = ""
    /// 密码显示着。
    @State private var isShown = false
    @State private var busy = false
    @State private var error: String?
    /// 账户或密码不对：密码那一格是红边，改了字就收。没网、服务忙没有。
    @State private var isWrong = false
    @State private var focused: JerboaScene.Field?
    /// 标题右边到哪、两格在哪、「登录」键在哪：都是屏幕上的位置。
    @State private var titleEnd: CGFloat = 0
    @State private var fields = CGRect.zero
    @State private var key = CGRect.zero
    /// 手指按在「登录」上。
    @GestureState private var isPressed = false
    /// 正在问要不要换账户：键盘收着，这一页停在按下「登录」之前的样子（画板）。
    private var isAsking: Bool { app.switching != nil }

    init(pet: JerboaStage? = nil, sample: Sample = Sample(), onBack: @escaping () -> Void = {}) {
        self.pet = pet
        self.onBack = onBack
        _identifier = State(initialValue: sample.name)
        _password = State(initialValue: sample.password)
        _isShown = State(initialValue: sample.isShown)
        _busy = State(initialValue: sample.isBusy)
        _error = State(initialValue: sample.error)
        _isWrong = State(initialValue: sample.isWrong)
    }

    /// 截图用：先填好的样子。
    struct Sample {
        var name = "", password = "", isShown = false, isBusy = false, error: String?, isWrong = false
    }

    var body: some View {
        GeometryReader { proxy in
            page(height: proxy.size.height)
                .background { if let pet { JerboaTouch(stage: pet) } }
                // 键盘起落、标题量好以后都告诉跳鼠一次。
                .onChange(of: spots(proxy), initial: true) { _, spots in place(spots) }
        }
        .background(LT.Color.page)
        .watchesKeyboard()
        .onChange(of: identifier) { edited() }
        .onChange(of: password) { edited() }
        .onChange(of: focused) { _, field in if let field { pet?.focus(field) } }
        .onChange(of: isAsking) { _, isAsking in if isAsking { focused = nil } }
        // 截图要看完整的一屏，不弹键盘。
        .onAppear { if LaunchScreen.name == nil { focused = .name } }
    }

    private struct Spots: Equatable { var width, top, titleEnd: CGFloat, fields, key: CGRect }

    private func spots(_ proxy: GeometryProxy) -> Spots {
        Spots(width: proxy.size.width, top: proxy.frame(in: .global).minY, titleEnd: titleEnd, fields: fields, key: key)
    }

    private func place(_ spots: Spots) {
        guard spots.titleEnd > 0, spots.fields.height > 0, spots.key.height > 0 else { return }
        pet?.place(width: spots.width, top: spots.top, titleEnd: spots.titleEnd, box: spots.fields.origin,
                   error: CGPoint(x: LT.margin + 48, y: spots.fields.maxY + 20), key: CGPoint(x: spots.key.midX, y: spots.key.midY))
    }

    private func edited() {
        error = nil
        isWrong = false
        pet?.typed(isNameEmpty: identifier.isEmpty, isPasswordEmpty: password.isEmpty)
    }

    /// 返回键、两格、「登录」都不会动；高度不够时只收标题那一段（返回键 52、两格 116、「登录」64，报错那行 29）。
    private func page(height: CGFloat) -> some View {
        let room = height - 232 - (error == nil ? 0 : 29)
        return VStack(alignment: .leading, spacing: 0) {
            GlassCircleButton(action: leave) { FigmaIcon.chevronLeft() }
                // 正在登录时先不能退：请求取消不干净，人退出去了还会登录进来。
                .disabled(busy)
                .accessibilityLabel("返回")
                .padding(.top, 8)
            // 标题落下来靠近输入框；「输入你的账户和密码」拿掉了，原来那一块的高度还留着，两格就不会动。
            Squeeze(limit: max(0, room)) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("用邮箱登录").font(.system(size: 34, weight: .semibold)).padding(.top, 28)
                    Text("输入你的账户和密码").font(.system(size: 15)).padding(.top, 8).padding(.bottom, 28)
                }
                .hidden()
            }
            .overlay(alignment: .bottomLeading) {
                Text("用邮箱登录")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(LT.Color.title)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxX } action: { titleEnd = $0 }
                    .frame(height: 41)
                    .padding(.bottom, room >= 60 ? 19 : max(0, room - 41))
                    .opacity(room >= 41 ? 1 : 0)
            }
            .allowsHitTesting(false)

            VStack(spacing: 12) {
                box(.name) {
                    LoginField(field: .name, placeholder: "邮箱或用户名", text: $identifier, focused: $focused,
                               onReturn: { focused = .password }, onCaret: { pet?.moveCaret($0) })
                }
                .modifier(DentIfAny(pet: pet))
                box(.password) {
                    LoginField(field: .password, placeholder: "密码", text: $password, focused: $focused, isShown: isShown,
                               trailing: password.isEmpty ? 18 : 44, onReturn: { if canSubmit { submit() } },
                               onCaret: { pet?.moveCaret($0) }, onCover: cover)
                }
                .overlay(alignment: .trailing) { if !password.isEmpty { eye } }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { fields = $0 }

            ErrorRow {
                if let error {
                    Text(error)
                        .font(.system(size: 14))
                        .foregroundStyle(LT.Color.danger)
                }
            }

            Button {
                // 旁白激活时没有「按下」。按键盘上的「前往」没碰到这枚键，不震（2026-12-30 Jason 定）。
                PressOrder.action()
                if canSubmit { Hand.press() }
                submit()
            } label: {
                ZStack {
                    if busy, !isAsking { ProgressView().tint(LT.Color.page) }
                    else { Text("登录").font(.system(size: 17, weight: .medium)) }
                }
                .foregroundStyle(LT.Color.page)
                .frame(maxWidth: .infinity).frame(height: 52)
                .background(canSubmit || busy ? LT.Color.primaryButton : LT.Color.disabled, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(LoginKeyStyle())
            // 手指一碰到就震，样子还是系统的 .plain。
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($isPressed) { _, isDown, _ in isDown = true })
            .onChange(of: isPressed) { _, isDown in
                guard isDown, canSubmit else { return }
                // 是哪一次触摸由最外面那层报（`TapGuard`），这里不报：手机卡的时候这里会比动作晚到，再报就成了新的一次，多震一下（53243783872）。
                PressOrder.down { Hand.press() }
            }
            // 等登录时照小样还是亮的，看得见在转；点了也没用，`submit` 不会再发一次。
            .disabled(!canSubmit && !busy)
            // 转圈时字没了，旁白照样知道这是哪枚键、在做什么。
            .accessibilityLabel("登录")
            .accessibilityValue(busy ? "正在登录" : "")
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { key = $0 }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, LT.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func leave() {
        // 这一页淡出要半秒多，键盘先收，和它一起走。
        focused = nil
        Keyboard.leave(onBack)
    }

    private var canSubmit: Bool { !busy && !identifier.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty }

    private func box<Content: View>(_ field: JerboaScene.Field, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(height: 52)
            .background(LT.Color.page, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(edge(of: field), lineWidth: 1.1)
                .allowsHitTesting(false))
    }

    private func edge(of field: JerboaScene.Field) -> Color {
        if isWrong, field == .password { return LT.Color.danger }
        return focused == field || (isAsking && field == .password) ? LT.Color.accent : LT.Color.divider
    }

    /// 看密码的小眼睛，有字才出来。
    private var eye: some View {
        Button {
            guard !busy else { return }
            isShown.toggle()
            error = nil
            isWrong = false
            focused = .password
            pet?.show(isShown)
        } label: {
            EyeShape(isOpen: isShown)
                .stroke(LT.Color.icon, style: StrokeStyle(lineWidth: 2 * 23 / 24, lineCap: .round, lineJoin: .round))
                .frame(width: 23, height: 23)
                .frame(width: 44, height: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isShown ? "隐藏密码" : "显示密码")
    }

    /// 切走 App：看着的密码盖回去，跳鼠也捂回眼睛（2026-12-30 Jason 定）。
    private func cover() {
        isShown = false
        pet?.cover()
    }

    private func submit() {
        guard !busy else { return }
        busy = true
        error = nil
        isWrong = false
        pet?.wait()
        Task {
            do {
                try await app.login(identifier: identifier, password: password)
                // 成功了：键盘收起，这一页让开（见 `LaunchFlow`）；按钮一直转到看不见，不跳回「登录」。
                focused = nil
            } catch is SwitchDeclined {
                // 点了「取消」：填好的还在，什么都没变；跳鼠回到捂着眼。
                busy = false
                pet?.resume()
            } catch {
                busy = false
                let reason = app.loginMessage(for: error)
                self.error = reason
                // 报错出来那一刻一下。在后台等到的不震，回来也不补。
                let isWrong = (error as? CloudAPIError)?.isWrongPassword == true
                // 只有账户或密码不对，跳鼠才掉耳朵，看着的密码也盖回去；没网、服务忙这些它只看一眼报错。
                self.isWrong = isWrong
                if isWrong { isShown = false }
                pet?.fail(isWrong: isWrong)
                if UIApplication.shared.applicationState != .background { Hand.play(.refused, share: isWrong ? 1 : HandFeel.softRefusal) }
                // 红字在输入框下面，旁白的焦点不在那儿，说一声。
                AccessibilityNotification.Announcement(reason).post()
            }
        }
    }
}

/// 「登录」键：能点时就是系统的 .plain；不能点时不让系统再压淡一层，颜色就是 `LT.Color.disabled`，和小样一样
/// （2026-12-31 Jason 定。.plain 会把不能点的键画成一半透明，`#4A4946` 成了 `#302F2E`）。旁白照样读得出不能点。
struct LoginKeyStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Key(configuration: configuration) }

    private struct Key: View {
        @Environment(\.isEnabled) private var isEnabled
        let configuration: PrimitiveButtonStyleConfiguration

        var body: some View {
            if isEnabled { Button(configuration).buttonStyle(.plain) } else { Button(configuration).buttonStyle(Steady()) }
        }
    }

    private struct Steady: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label }
    }
}

/// 把里面那块最多留这么高，不够高就从上面收。
struct Squeeze: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: size.width, height: min(size.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading, proposal: .unspecified)
    }
}

/// 报错那行字，占满框和「登录」键之间的空：平常离框 12；空不够时（iPhone SE）上下居中，不贴着键（2026-12-31 Jason 定）。
private struct ErrorRow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let row = subviews.first else { return }
        let space = ProposedViewSize(width: bounds.width, height: nil), height = row.sizeThatFits(space).height
        row.place(at: CGPoint(x: bounds.minX, y: bounds.minY + min(12, max(0, (bounds.height - height) / 2))), anchor: .topLeading, proposal: space)
    }
}

private struct DentIfAny: ViewModifier {
    let pet: JerboaStage?

    func body(content: Content) -> some View {
        if let pet { content.modifier(JerboaDent(stage: pet)) } else { content }
    }
}

/// 截图用：跳鼠的几种样子，不弹键盘。名字见 `moods`。
struct EmailScreenshot: View {
    static let moods = ["email-name", "email-cover", "email-peek", "email-wrong", "email-busy", "email-wait", "email-sleep"]
    @State private var pet: JerboaStage
    private let sample: EmailLoginView.Sample

    init(screen: String) {
        func run(_ scene: inout JerboaScene, _ seconds: Double) {
            for _ in 0..<Int(seconds * 60) { scene.step(1.0 / 60) }
        }
        var sample = EmailLoginView.Sample()
        if screen != "email", screen != "email-sleep" { sample.name = "anna@mail.com" }
        if !["email", "email-name", "email-sleep"].contains(screen) { sample.password = "hello777" }
        sample.isShown = screen == "email-peek"
        sample.isBusy = screen == "email-wait"
        if screen == "email-wrong" { (sample.error, sample.isWrong) = ("账户或密码不对", true) }
        if screen == "email-busy" { sample.error = "网络不可用" }
        self.sample = sample
        // 真的一步一步走到那一刻，不是另外摆的。
        _pet = State(initialValue: JerboaStage(from: nil) { scene in
            run(&scene, 1.4)
            guard screen != "email" else { return run(&scene, 0.8) }
            if screen == "email-sleep" { return run(&scene, 18) }
            scene.moveCaret(x: 138, y: 262)
            scene.typed(isNameEmpty: false, isPasswordEmpty: true)
            run(&scene, 1)
            guard screen != "email-name" else { return }
            scene.focus(.password)
            scene.typed(isNameEmpty: false, isPasswordEmpty: false)
            run(&scene, 1)
            switch screen {
            case "email-peek":
                scene.show(true)
                run(&scene, 1.5)
            case "email-wait":
                scene.wait()
                run(&scene, 1)
            case "email-wrong", "email-busy":
                scene.wait()
                run(&scene, 1)
                scene.fail(isWrong: screen == "email-wrong")
                run(&scene, screen == "email-wrong" ? 2 : 0.7)
            default: break
            }
        })
    }

    var body: some View {
        ZStack {
            EmailLoginView(pet: pet, sample: sample)
            JerboaLayer(stage: pet)
        }
    }
}

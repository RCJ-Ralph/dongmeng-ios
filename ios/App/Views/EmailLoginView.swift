import SwiftUI
import LiveTransCore

/// 登录 · 输入邮箱。
/// 设计稿是「邮箱 + 6 位验证码」，但同事的后端现在只有「用户名或邮箱 + 密码」，
/// 所以这一版先用密码登录接通后端，验证码登录等后端补接口再换（见 docs/后端接口差距.md）。
struct EmailLoginView: View {
    @EnvironmentObject private var app: AppModel
    var onBack: () -> Void = {}

    @State private var identifier = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Field?
    /// 手指按在「登录」上。
    @GestureState private var isPressed = false
    /// 正在问要不要换账户：键盘收着，这一页停在按下「登录」之前的样子（画板）。
    private var isAsking: Bool { app.switching != nil }
    private enum Field { case identifier, password }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GlassCircleButton(action: leave) { FigmaIcon.chevronLeft() }
                // 正在登录时先不能退：请求取消不干净，人退出去了还会登录进来。
                .disabled(busy)
                .accessibilityLabel("返回")
                .padding(.top, 8)
            Text("用邮箱登录")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(LT.Color.title)
                .padding(.top, 28)
            Text("输入你的账户和密码")
                .font(.system(size: 15))
                .foregroundStyle(LT.Color.secondary)
                .padding(.top, 8)

            VStack(spacing: 12) {
                field("邮箱或用户名", text: $identifier, secure: false, focus: .identifier)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .submitLabel(.next)
                    .onSubmit { focused = .password }
                field("密码", text: $password, secure: true, focus: .password)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .onSubmit { if canSubmit { submit() } }
            }
            .padding(.top, 28)

            if let error {
                Text(error)
                    .font(.system(size: 14))
                    .foregroundStyle(LT.Color.danger)
                    .padding(.top, 12)
            }

            Spacer()

            Button {
                // 旁白激活时没有「按下」。按键盘上的「前往」没碰到这枚键，不震（2026-12-30 Jason 定）。
                if canSubmit { Hand.press() }
                submit()
            } label: {
                ZStack {
                    if busy, !isAsking { ProgressView().tint(LT.Color.page) }
                    else { Text("登录").font(.system(size: 17, weight: .medium)) }
                }
                .foregroundStyle(LT.Color.page)
                .frame(maxWidth: .infinity).frame(height: 52)
                .background(canSubmit || isAsking ? LT.Color.primaryButton : LT.Color.disabled, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            // 手指一碰到就震，样子还是系统的 .plain。
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($isPressed) { _, isDown, _ in isDown = true })
            .onChange(of: isPressed) { _, isDown in
                guard isDown, canSubmit else { return }
                // 认手指的那一层在主页上，登录页要自己报：这是新的一次触摸。
                Hand.touched(at: ProcessInfo.processInfo.systemUptime)
                Hand.press()
            }
            .disabled(!canSubmit && !isAsking)
            // 转圈时字没了，旁白照样知道这是哪枚键、在做什么。
            .accessibilityLabel("登录")
            .accessibilityValue(busy ? "正在登录" : "")
            .padding(.bottom, 12)
        }
        .padding(.horizontal, LT.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LT.Color.page)
        .watchesKeyboard()
        .onChange(of: identifier) { error = nil }
        .onChange(of: password) { error = nil }
        .onChange(of: isAsking) { _, isAsking in if isAsking { focused = nil } }
        // 截图要看完整的一屏，不弹键盘。
        .onAppear { if LaunchScreen.name == nil { focused = .identifier } }
    }

    private func leave() {
        #if DEBUG
        KeyboardLog.note("返回")
        #endif
        // 这一页淡出要半秒多，键盘先收，和它一起走。
        focused = nil
        Keyboard.drop()
        onBack()
    }

    private var canSubmit: Bool { !busy && !identifier.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty }

    private func field(_ placeholder: String, text: Binding<String>, secure: Bool, focus: Field) -> some View {
        Group {
            if secure { SecureField("", text: text, prompt: Text(placeholder).foregroundColor(LT.Color.placeholder)) }
            else { TextField("", text: text, prompt: Text(placeholder).foregroundColor(LT.Color.placeholder)) }
        }
        .focused($focused, equals: focus)
        // 打了字以后提示就没了，旁白还要知道这是哪一格。
        .accessibilityLabel(placeholder)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .font(.system(size: 17))
        .foregroundStyle(LT.Color.text)
        .tint(LT.Color.accent)
        .padding(.horizontal, 18)
        .frame(height: 52)
        .background(LT.Color.page, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(focused == focus || (isAsking && focus == .password) ? LT.Color.accent : LT.Color.divider, lineWidth: 1.1))
    }

    private func submit() {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            do {
                try await app.login(identifier: identifier, password: password)
                // 成功了：键盘收起，这一页让开（见 `LaunchFlow`）；按钮一直转到看不见，不跳回「登录」。
                focused = nil
            } catch is SwitchDeclined {
                // 点了「取消」：填好的还在，什么都没变。
                busy = false
            } catch {
                busy = false
                let reason = app.loginMessage(for: error)
                self.error = reason
                // 报错出来那一刻一下。在后台等到的不震，回来也不补。
                let isWrong = (error as? CloudAPIError)?.isWrongPassword == true
                if UIApplication.shared.applicationState != .background { Hand.play(.refused, share: isWrong ? 1 : HandFeel.softRefusal) }
                // 红字在输入框下面，旁白的焦点不在那儿，说一声。
                AccessibilityNotification.Announcement(reason).post()
            }
        }
    }
}

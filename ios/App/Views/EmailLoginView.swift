import SwiftUI
import UIKit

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

            Button(action: submit) {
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

    /// 只为了量：几种收法轮着来。
    private func leave() {
        let way = Leave.next()
        KeyboardLog.note(way, Leave.worked)
        KeyboardLog.note("返回", Leave.worked)
        switch way {
        case "甲":
            focused = nil
            Keyboard.drop()
            KeyboardLog.note("放", Leave.holds)
            onBack()
        case "乙":
            Keyboard.drop()
            KeyboardLog.note("放", Leave.holds)
            focused = nil
            onBack()
        case "丙":
            Keyboard.drop()
            KeyboardLog.note("放", Leave.holds)
            focused = nil
            DispatchQueue.main.async { onBack() }
        default:
            // 对照：只收键盘，1.5 秒以后才走。
            Keyboard.drop()
            KeyboardLog.note("放", Leave.holds)
            focused = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { onBack() }
        }
        KeyboardLog.note("走", Leave.worked)
        DispatchQueue.main.async { KeyboardLog.note("转", Leave.worked) }
        Leave.watch()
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
                // 红字在输入框下面，旁白的焦点不在那儿，说一声。
                AccessibilityNotification.Announcement(reason).post()
            }
        }
    }
}

@MainActor final class Leave: NSObject {
    static let shared = Leave()
    private var count = 0, frames = 0
    private var link: CADisplayLink?

    static func next() -> String {
        shared.count += 1
        return ["甲", "乙", "丙", "丁"][(shared.count - 1) % 4]
    }

    /// 主线程自己算了多少毫秒。
    static var worked: Int { Int(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) / 1_000_000) }

    /// 还有没有输入框握着键盘。
    static var holds: Int {
        func find(_ view: UIView) -> Bool { view.isFirstResponder || view.subviews.contains(where: { find($0) }) }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.contains(where: { find($0) }) ? 1 : 0
    }

    static func watch() {
        shared.link?.invalidate()
        shared.frames = 0
        let link = CADisplayLink(target: shared, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        shared.link = link
    }

    @objc private func tick() {
        frames += 1
        KeyboardLog.note("帧", Self.worked)
        if frames >= 8 { link?.invalidate() }
    }
}

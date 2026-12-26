import SwiftUI
import AuthenticationServices
import LiveTransCore

/// 欢迎 · 登录（设计稿 431:30183）。
struct WelcomeView: View {
    var onEmail: () -> Void = {}
    @EnvironmentObject private var app: AppModel
    @State private var notice: String?
    @State private var appleCoordinator = AppleSignInCoordinator()
    @State private var signingIn = false
    /// Apple 的登录框正开着。
    @State private var isAsking = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 96)
            BrandMark()
                .frame(width: 120, height: 120)
            Text("LiveTrans")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(LT.Color.title)
                .padding(.top, 20)
            Text("耳机里的同声传译")
                .font(.system(size: 15))
                .foregroundStyle(LT.Color.secondary)
                .padding(.top, 8)
            Spacer()
            VStack(spacing: 12) {
                // 三个按钮共用一个组件：同字体、同字号、同字重、同字间距，标志左对齐、文字居中。
                // Apple 按钮按人机界面指南「自定义 Sign in with Apple 按钮」制作：官方标志素材、规定标题。
                LoginButton(title: "通过 Apple 继续", logo: .apple, fill: .white, busy: signingIn) {
                    Task { await signInWithApple() }
                }
                LoginButton(title: "使用 Google 继续", logo: .google, fill: .white) {
                    notice = "Google 登录还没开通，请先用邮箱登录"
                }
                LoginButton(title: "使用邮箱继续", logo: nil, fill: LT.Color.pressed, action: onEmail)
            }
            .padding(.horizontal, LT.margin)
            Text(terms)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(LT.Color.secondary)
                .tint(LT.Color.secondary)
                .padding(.top, 20)
                .padding(.bottom, 12)
            #if DEBUG || PREVIEW_BYPASS
            Button {
                app.enterPreviewGuest()
            } label: {
                Text("跳过登录（预览）")
                    .font(.system(size: 12))
                    .foregroundStyle(LT.Color.disabled)
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .padding(.bottom, 16)
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LT.Color.page)
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("好", role: .cancel) {}
        }
    }

    private func signInWithApple() async {
        // 连点两下时，第二下会顶掉第一下的登录框，验证就对不上了。
        guard !signingIn, !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        let nonce = AppleNonce.random()
        do {
            let authorization = try await appleCoordinator.signIn(hashedNonce: nonce.hashed)
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.identityToken,
                  let token = String(data: data, encoding: .utf8) else {
                notice = "Apple 登录没有返回身份信息，请重试"
                return
            }
            signingIn = true
            defer { signingIn = false }
            try await app.signInWithApple(identityToken: token, nonce: nonce)
        } catch let error as ASAuthorizationError where error.code == .canceled {
            return
        } catch is ASAuthorizationError {
            notice = "Apple 登录没有完成，请重试"
        } catch {
            notice = app.message(for: error)
        }
    }

    private var terms: AttributedString {
        var text = AttributedString("继续即表示你同意我们的服务条款和使用政策，\n并确认已阅读隐私政策")
        for word in ["服务条款", "使用政策", "隐私政策"] {
            if let range = text.range(of: word) { text[range].underlineStyle = .single }
        }
        return text
    }
}

/// 品牌标志：橙色圆点拼成的六边形。
struct BrandMark: View {
    var color: Color = LT.Color.accent

    var body: some View {
        Canvas { context, size in
            let rows = [4, 5, 6, 7, 6, 5, 4]
            let step = size.width / 7.6
            let radius = step * 0.36
            for (rowIndex, count) in rows.enumerated() {
                let y = size.height / 2 + CGFloat(rowIndex - 3) * step * 0.87
                let rowWidth = CGFloat(count - 1) * step
                for column in 0..<count {
                    let x = size.width / 2 - rowWidth / 2 + CGFloat(column) * step
                    context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                                 with: .color(color))
                }
            }
        }
    }
}

#Preview { WelcomeView() }

import SwiftUI
import AuthenticationServices

/// 欢迎页的三个登录按钮共用的组件，保证字体、字号、字重、字间距、标志位置完全一致。
///
/// 规格照 Apple 人机界面指南「Sign in with Apple」：
/// - 按钮高 44pt，标题 19pt（标题字号 = 按钮高度的 43%），也是设计规范的「白色主按钮文字 19 / 500」；
/// - 自定义 Apple 按钮使用 Apple Design Resources 下载的官方标志（Left-aligned · Black · Medium），
///   标志文件高度等于按钮高度，不裁剪、不加上下留白；标题只用规定的「通过 Apple 继续」；
/// - 多个登录按钮时标志左对齐成一列（指南里的示例做法），标题居中，与右缘留白 ≥ 按钮宽度 8%。
/// Google 的 G 来自 Google 登录品牌素材包，高度与 Apple 标志图形（约 18.7pt）对齐，中心在同一条竖线上。
struct LoginButton: View {
    enum Logo { case apple, google }

    static let height: CGFloat = 44
    static let titleSize: CGFloat = 19
    /// 标志列距按钮左缘的距离（指南允许调整，以便多个登录标志对齐）。
    static let logoInset: CGFloat = 14
    /// Apple 官方标志文件 31×44pt，图形中心在左起 15.3pt 处。
    static let logoSlotWidth: CGFloat = 31

    let title: String
    let logo: Logo?
    let fill: Color
    var busy = false
    let action: () -> Void

    init(title: String, logo: Logo?, fill: Color, busy: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.logo = logo
        self.fill = fill
        self.busy = busy
        self.action = action
    }

    private var isLight: Bool { fill != LT.Color.pressed }

    var body: some View {
        Button(action: action) {
            ZStack {
                if busy {
                    ProgressView().tint(isLight ? .black : LT.Color.text)
                } else {
                    Text(title)
                        .font(.system(size: Self.titleSize, weight: .medium))
                        .foregroundStyle(isLight ? Color.black : LT.Color.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, Self.logoInset + Self.logoSlotWidth + 8)
                }
                HStack(spacing: 0) {
                    logoView
                        .frame(width: Self.logoSlotWidth, height: Self.height)
                        .padding(.leading, Self.logoInset)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .background(fill, in: Capsule(style: .circular))
            // Apple 标志素材自带白底，裁成胶囊形，避免盖住按钮左端圆角。
            .clipShape(Capsule(style: .circular))
            .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(LoginButtonStyle())
        .disabled(busy)
        .accessibilityLabel(title)
    }

    @ViewBuilder
    private var logoView: some View {
        switch logo {
        case .apple:
            Image("AppleLogoBlack").resizable().interpolation(.high)
        case .google:
            Image("GoogleG").resizable().interpolation(.high)
                .frame(width: 19, height: 19)
                .offset(x: -0.2, y: -2) // 与 Apple 图形中心（15.3, 20）对齐
        case nil:
            Color.clear
        }
    }
}

/// 按下时轻微变暗，和设计规范「按钮按下」一致。
private struct LoginButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // Apple 标志图自带白底，先合成一层再变淡，不然那一块比旁边亮。
            .compositingGroup()
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.timingCurve(0.2, 0.8, 0.3, 1, duration: 0.2), value: configuration.isPressed)
    }
}

/// 自定义 Apple 登录按钮背后的系统登录流程（与系统按钮相同的 ASAuthorizationController）。
final class AppleSignInCoordinator: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<ASAuthorization, Error>?
    private var controller: ASAuthorizationController?

    @MainActor
    func signIn(hashedNonce: String) async throws -> ASAuthorization {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.email, .fullName]
        request.nonce = hashedNonce
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        continuation?.resume(returning: authorization)
        continuation = nil
        self.controller = nil
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
        self.controller = nil
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}

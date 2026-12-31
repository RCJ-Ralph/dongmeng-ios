import SwiftUI
import AuthenticationServices
import LiveTransCore

/// 登录页（画板「登录页（27 种语言轮播）」「登录页 · 小交互」，2026-12-27 Ralph 定）。
/// 字标和正中的标志画在上面一层（`LaunchArt`），这里是那句话、按钮、条款和手指的动作。
struct WelcomeView: View {
    let stage: LaunchStage
    var onEmail: () -> Void = {}
    @EnvironmentObject private var app: AppModel
    @State private var notice: String?
    @State private var appleCoordinator = AppleSignInCoordinator()
    /// Apple 的登录框正开着。
    @State private var isAsking = false
    /// 手指从哪开始的。
    @State private var touch: Touch?
    @GestureState private var isTouching = false

    private enum Touch { case mark, line, none }

    /// 离屏幕底边多远，画板上量的。
    private enum L {
        static let apple: CGFloat = 195
        static let email: CGFloat = 139
        static let terms: CGFloat = 75
        static let margin: CGFloat = 16
    }

    var body: some View {
        let u = stage.unit, size = stage.size
        ZStack(alignment: .topLeading) {
            touchArea(u)
            LoginLine(stage: stage)
                .offset(y: stage.layout.text * u)
            LoginButton(title: "通过 Apple 继续", logo: .apple, fill: .white) { Task { await signInWithApple() } }
                .modifier(Rising(stage: stage, row: 0))
                .padding(.horizontal, L.margin * u)
                .offset(y: size.height - L.apple * u)
            LoginButton(title: "通过邮箱继续", logo: nil, fill: LT.Color.pressed) { if !isAsking { onEmail() } }
                .modifier(Rising(stage: stage, row: 1))
                .padding(.horizontal, L.margin * u)
                .offset(y: size.height - L.email * u)
            Text(terms)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(LT.Color.secondary)
                .tint(LT.Color.secondary)
                .frame(maxWidth: .infinity)
                .modifier(Rising(stage: stage, row: 2))
                .offset(y: size.height - L.terms * u)
            #if DEBUG || PREVIEW_BYPASS
            if !stage.isStill {
                Button { app.enterPreviewGuest() } label: {
                    Text("跳过登录（预览）")
                        .font(.system(size: 12))
                        .foregroundStyle(LT.Color.disabled)
                        .frame(height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .modifier(Rising(stage: stage, row: 2))
                .offset(y: size.height - 42 * u)
            }
            #endif
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("好", role: .cancel) {}
        }
    }

    // MARK: - 手指

    /// 点标志换下一种语言，在标志上滑过点会亮、会让开，左右滑那句话换前后一句；开场时点哪都跳过。
    private func touchArea(_ u: CGFloat) -> some View {
        let mark = stage.layout.mark * u, text = stage.layout.text * u
        return Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouching) { _, touching, _ in touching = true }
                    .onChanged { value in
                        let distance = hypot(value.translation.width, value.translation.height)
                        if touch == nil {
                            // 登录成功以后点哪都快进到主页，用 Apple、用邮箱一样。
                            guard stage.isOpen, !stage.isLeaving else {
                                stage.skip()
                                touch = Touch.none
                                return
                            }
                            let y = value.startLocation.y
                            touch = abs(y - mark) <= 130 * u ? .mark : (text - 10 * u...text + 110 * u).contains(y) ? .line : Touch.none
                        }
                        if touch == .mark, distance > 6 { stage.rub(value.location) }
                        if touch == .line { stage.drag(value.translation.width) }
                    }
                    .onEnded { value in
                        let distance = hypot(value.translation.width, value.translation.height)
                        if touch == .mark {
                            stage.lift()
                            if distance <= 6 { stage.tap(value.location) }
                        }
                        if touch == .line { stage.swipe(value.translation.width) }
                        touch = nil
                    }
            )
            .onChange(of: isTouching) { _, isTouching in
                guard !isTouching else { return }
                Task {
                    // 来电、系统手势打断了，没有「松手」：晚一点补上，画面不停在按着的样子。
                    try? await Task.sleep(for: .seconds(0.08))
                    guard !self.isTouching, let left = touch else { return }
                    if left == .mark { stage.lift() }
                    if left == .line { stage.swipe(0) }
                    touch = nil
                }
            }
            .accessibilityHidden(true)
    }

    // MARK: - 登录

    private func signInWithApple() async {
        // 连点两下时，第二下会顶掉第一下的登录框，验证就对不上了。
        guard !stage.isSigningIn, !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        let nonce = AppleNonce.random()
        do {
            guard let token = try await askApple(nonce) else {
                return refuse("Apple 登录没有返回身份信息，请重试")
            }
            // 标志转起来，等服务器；成功以后由 `LaunchFlow` 接着走。
            stage.beginSignIn()
            // 转圈看得见、读不到，旁白说一声。
            AccessibilityNotification.Announcement("正在登录").post()
            do {
                try await app.signInWithApple(identityToken: token, nonce: nonce)
            } catch {
                stage.fail()
                throw error
            }
        } catch let error as ASAuthorizationError where error.code == .canceled {
            return
        } catch is SwitchDeclined {
            // 换账户的提示上点了「取消」：标志转回来，停在登录页。
            return
        } catch is ASAuthorizationError {
            refuse("Apple 登录没有完成，请重试")
        } catch {
            refuse(app.loginMessage(for: error), isSoft: CloudAPIError.isBusyOrOffline(error))
        }
    }

    /// 没登录成：说原因，同时震一下，和邮箱那边密码不对是同一种；没网、超时、服务忙轻一点（2026-12-31 Jason 定）。
    /// 自己点了取消不走这里。在后台等到的不震，回来也不补。
    private func refuse(_ reason: String, isSoft: Bool = false) {
        notice = reason
        if UIApplication.shared.applicationState != .background { Hand.play(.refused, share: isSoft ? HandFeel.softRefusal : 1) }
    }

    /// 弹 Apple 的登录框，拿回身份令牌；没给是 nil。
    private func askApple(_ nonce: AppleNonce) async throws -> String? {
        #if DEBUG || PREVIEW_BYPASS
        // 模拟器里登录不了 Apple 账户：连着假服务器时跳过那个框，后面走的都是真的。
        if TestServer.isOn { return try TestServer.appleToken() }
        #endif
        let authorization = try await appleCoordinator.signIn(hashedNonce: nonce.hashed)
        return (authorization.credential as? ASAuthorizationAppleIDCredential)?.identityToken.flatMap { String(data: $0, encoding: .utf8) }
    }

    private var terms: AttributedString {
        var text = AttributedString("继续即表示你同意我们的服务条款和使用政策，\n并确认已阅读隐私政策")
        for word in ["服务条款", "使用政策", "隐私政策"] {
            if let range = text.range(of: word) { text[range].underlineStyle = .single }
        }
        return text
    }
}

/// 按钮、条款跟着开场升上来，登录时变暗，成功后落下去。
private struct Rising: ViewModifier {
    let stage: LaunchStage
    let row: Int

    func body(content: Content) -> some View {
        let button = stage.buttons[row]
        content
            .opacity(button.opacity)
            .offset(y: button.drop * stage.unit)
            // 登录中按不到，旁白也读得出来是灰的。
            .disabled(!stage.isOpen || stage.isSigningIn)
            .transaction { $0.animation = nil }
    }
}

/// 正中那句「听懂每个人」，一个字一个字打出来，轮着换语言。旁白只读手机语言的那一句。
private struct LoginLine: View {
    let stage: LaunchStage

    var body: some View {
        let line = stage.line, text = stage.text, width = stage.size.width, u = stage.unit
        ZStack(alignment: .topLeading) {
            ForEach(Array(text.rows.enumerated()), id: \.offset) { index, row in
                let shown = text.shown(index, letters: line.letters)
                if shown > 0 {
                    letters(row, font: text.font, shown: shown, newest: line.letters <= row.start + row.count ? line.newest : 1)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(height: text.lineHeight)
                        .offset(x: text.leading(index, letters: line.letters, width: width) + line.shifts[index] * u,
                                y: CGFloat(index) * text.lineHeight)
                }
            }
            if line.caret > 0.001 {
                caret(text, letters: line.letters, width: width, unit: u, shifts: line.shifts)
                    .opacity(line.caret)
            }
        }
        .frame(width: width, height: text.lineHeight * 2, alignment: .topLeading)
        .offset(x: stage.linePull * u)
        .opacity(line.opacity)
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stage.phrases[0].text)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("welcome.phrase")
    }

    private func letters(_ row: LoginText.Row, font: UIFont, shown: Int, newest: Double) -> Text {
        let characters = Array(row.text)
        let head = Text(verbatim: String(characters.prefix(shown - 1))).foregroundColor(LT.Color.text)
        let last = Text(verbatim: String(characters[shown - 1])).foregroundColor(LT.Color.text.opacity(newest))
        // 没打出来的照样占着位置，字母连写的语言才不会变形。
        let tail = Text(verbatim: String(characters.dropFirst(shown))).foregroundColor(.clear)
        return (head + last + tail).font(Font(font))
    }

    /// 光标 2 宽、36 高，离字 2，比基线低 6。
    private func caret(_ text: LoginText, letters: Int, width: CGFloat, unit: CGFloat, shifts: [Double]) -> some View {
        let index = text.caretRow(letters: letters), row = text.rows[index]
        let stop = text.leading(index, letters: letters, width: width) + row.stops[text.shown(index, letters: letters)] + shifts[index] * unit
        let baseline = text.lineHeight * (CGFloat(index) + 0.5) + (text.font.ascender + text.font.descender) / 2
        return RoundedRectangle(cornerRadius: unit)
            .fill(LT.Color.text)
            .frame(width: 2 * unit, height: 36 * unit)
            .offset(x: stop + (text.isRightToLeft ? -4 : 2) * unit, y: baseline - 30 * unit)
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

#Preview { LaunchFlow(isLoggedIn: false).environmentObject(AppModel()) }

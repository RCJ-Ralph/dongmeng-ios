import SwiftUI
import LiveTransCore

/// 打开 App 以后的三种情况（画板「打开 App 的三种情况」，2026-12-27 Ralph 定）：
/// 没登录，开场放完停在登录页，登录成功橙点落到话筒上、主页接上；登录着，开场放完直接落到话筒上；
/// 从后台回来，停在哪就是哪，什么动画都没有。
struct LaunchFlow: View {
    @EnvironmentObject private var app: AppModel
    @State private var stage: LaunchStage?
    @State private var showEmail = false

    private static let fade = Animation.spring(response: 0.45, dampingFraction: 0.9)

    init(isLoggedIn: Bool) {
        // 界面测试、截图直接进主屏时不放开场，要看开场就带 `-LTOpening`。
        let arguments = ProcessInfo.processInfo.arguments
        let skips = arguments.contains("-skipLogin") && !arguments.contains("-LTOpening")
        // 减弱动态效果时，登录着的直接进主页。
        let isPlain = skips || (isLoggedIn && UIAccessibility.isReduceMotionEnabled)
        _stage = State(initialValue: isPlain ? nil : LaunchStage(isLoggedIn ? .home : .welcome))
    }

    var body: some View {
        ZStack {
            LT.Color.page.ignoresSafeArea()
            if app.isLoggedIn {
                let isHere = stage == nil || stage?.isHomeShown == true
                // 打开时用「自定义」里选的方式和第一张翻译卡；开着的时候改了，下次打开再换。
                let start = app.preferences.current, pair = start.languagePairs.lazy.compactMap(\.languages).first
                MainView(translator: app.translator, faceToFace: start.startMode == .faceToFace,
                         initialSource: pair?.source, initialTarget: pair?.target)
                    .environment(stage)
                    .opacity(isHere ? 1 : 0)
                    .allowsHitTesting(isHere)
                    .accessibilityHidden(!isHere)
                    // 退出登录、点「重新登录」都淡过去；用 Apple 登录时由开场那一层接上，不用自己淡。
                    .transition(.asymmetric(insertion: stage == nil ? .opacity : .identity, removal: .modifier(active: FadeLog(name: "主页", value: 0), identity: FadeLog(name: "主页", value: 1))))
            }
            if showEmail, !app.isLoggedIn {
                EmailLoginView(onBack: { showEmail = false })
                    .transition(.opacity)
            } else if let stage, !stage.isOver {
                LaunchLayer(stage: stage, onEmail: { showEmail = true })
                    .id(ObjectIdentifier(stage))
                    .transition(.modifier(active: FadeLog(name: "登录页", value: 0), identity: FadeLog(name: "登录页", value: 1)))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: showEmail)
        // 减弱动态效果：登录成功没有落点的动画，淡过去。
        .transaction(value: stage?.isOver == true) { transaction in
            if let stage, stage.isCalm, stage.isOver { transaction.animation = .easeOut(duration: 0.2) }
        }
        .animation(app.isLoggedIn && stage?.isSigningIn == true ? nil : Self.fade, value: app.isLoggedIn)
        .onChange(of: app.isLoggedIn) { _, isLoggedIn in
            if !isLoggedIn {
                // 退出登录：直接到登录页，不再放开场。主页淡出的同时登录页淡入；这一步在上面那条动画之外，要自己带上。
                showEmail = false
                NSLog("ASK 退出 旧=%d", UserDefaults.standard.bool(forKey: "LTOldOut") ? 1 : 0)
                if UserDefaults.standard.bool(forKey: "LTOldOut") { stage = LaunchStage(.page) } else { withAnimation(Self.fade) { stage = LaunchStage(.page) } }
            } else if let stage, stage.isSigningIn {
                stage.succeed()
            } else {
                // 用邮箱登录、预览访客：和以前一样淡过去。
                showEmail = false
                stage = nil
            }
        }
    }
}

/// 只在测试里用：把每一步的透明度写进日志。
private struct FadeLog: ViewModifier, Animatable {
    let name: String
    var value: Double
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    func body(content: Content) -> some View {
        NSLog("ASK 淡 %@ %.3f", name, value)
        return content.opacity(value)
    }
}

/// 开场和登录页；登录着时只有开场，点一下就快进。
struct LaunchLayer: View {
    let stage: LaunchStage
    var onEmail: () -> Void = {}

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                if stage.scene == .home {
                    if !stage.isHomeShown {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { stage.skip() }
                            .accessibilityHidden(true)
                    }
                } else if !stage.isHomeShown {
                    WelcomeView(stage: stage, onEmail: onEmail)
                }
                LaunchArt(stage: stage)
            }
            .onChange(of: proxy.size, initial: true) { _, size in stage.resize(size) }
        }
        .ignoresSafeArea()
        .onAppear { stage.start() }
        .onDisappear { stage.stop() }
    }
}

/// 和画板逐帧对照用：`opening-at-<毫秒>` 登录着打开，`welcome-at-<毫秒>` 没登录打开，`login-at-<毫秒>` 按下登录以后（1.6 秒时成功）。
struct LaunchScreenshot: View {
    let translator: TranslationController
    @State private var stage: LaunchStage

    static func handles(_ screen: String) -> Bool {
        ["opening-at-", "welcome-at-", "login-at-"].contains { screen.hasPrefix($0) }
    }

    init(screen: String, translator: TranslationController) {
        self.translator = translator
        let moment = Double(screen.split(separator: "-").last ?? "") ?? 0
        func run(_ show: inout LoginShow, _ milliseconds: Double) {
            for _ in 0..<Int((milliseconds * 0.06).rounded()) { show.step(1.0 / 60) }
        }
        _stage = State(initialValue: LaunchStage(screen.hasPrefix("opening") ? .home : .welcome, isCalm: false) { show in
            guard screen.hasPrefix("login") else { return run(&show, moment) }
            run(&show, 3600)
            show.beginSignIn()
            show.succeed(least: 1.6)
            run(&show, moment)
        })
    }

    var body: some View {
        ZStack {
            LT.Color.page.ignoresSafeArea()
            MainView(translator: translator)
                .environment(stage)
                .opacity(stage.home == nil ? 0 : 1)
            LaunchLayer(stage: stage)
        }
    }
}

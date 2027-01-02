import SwiftUI
import LiveTransCore

/// 打开 App 以后的三种情况（画板「打开 App 的三种情况」，2026-12-27 Ralph 定）：
/// 没登录，开场放完停在登录页，登录成功橙点落到话筒上、主页接上（用 Apple、用邮箱都是）；登录着，开场放完直接落到话筒上；
/// 从后台回来，停在哪就是哪，什么动画都没有。
struct LaunchFlow: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.scenePhase) private var phase
    @State private var stage: LaunchStage?
    @State private var showEmail = false
    /// 邮箱页上的跳鼠。点返回以后它还要把橙点送回字标，所以不跟着邮箱页一起没。
    @State private var pet: JerboaStage?

    private static let fade = Animation.spring(response: 0.45, dampingFraction: 0.9)
    /// 邮箱登录成功，表单让开：0.24 秒，两头慢中间快，和画板的曲线一样。
    private static let clear = Animation.timingCurve(1.0 / 3, 0, 2.0 / 3, 1, duration: 0.24)

    init(isLoggedIn: Bool) {
        // 界面测试、截图直接进主屏时不放开场，要看开场就带 `-LTOpening`。
        let arguments = ProcessInfo.processInfo.arguments
        let skips = arguments.contains("-skipLogin") && !arguments.contains("-LTOpening")
        // 减弱动态效果时，登录着的直接进主页。
        let isPlain = skips || (isLoggedIn && LaunchStage.prefersCalm)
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
                    // 退出登录、点「重新登录」都淡过去；登录成功由开场那一层接上，不用自己淡。
                    .transition(.asymmetric(insertion: stage == nil ? .opacity : .identity, removal: .opacity))
            }
            // 登录成功的那一下它还在：下面换好了接着放的那一层，两样一起换。
            if showEmail, EmailSignUpSwitch.isOn {
                EmailSignUpView(pet: pet, onBack: {
                    showEmail = false
                    pet?.leave()
                })
                    .accessibilityHidden(app.switching != nil)
                    .transition(.opacity)
            } else if showEmail {
                EmailLoginView(pet: pet, onBack: {
                    showEmail = false
                    pet?.leave()
                })
                    .accessibilityHidden(app.switching != nil)
                    .transition(.opacity)
            } else if let stage, !stage.isOver {
                LaunchLayer(stage: stage, onEmail: openEmail)
                    .accessibilityHidden(app.switching != nil)
                    .id(ObjectIdentifier(stage))
                    // 邮箱登录接上来的：橙点自己会弹出来，在正让开的表单上面。
                    .transition(.asymmetric(insertion: stage.isArriving ? .identity : .opacity, removal: .opacity))
                    .zIndex(stage.isArriving ? 1 : 0)
            }
            if let pet {
                JerboaLayer(stage: pet)
                    .id(ObjectIdentifier(pet))
                    .transition(.identity)
                    .zIndex(1.5)
            }
            // 换一个账户登录会丢东西：先问（邮箱、Apple 都在这里）。直接盖在上面，不另开一层：Apple 的登录框可能还没收完，那时开不出来。
            if let question = app.switching {
                UnsyncedWarning(switching: question.loss) { app.answerSwitch($0) }
                    .id(question.id)
                    .ignoresSafeArea()
                    .transition(.identity)
                    .zIndex(2)
            }
            #if DEBUG
            // 震动记录平常挂在主页上，登录页上也要读得到。
            if !app.isLoggedIn, HandLog.isOn { Color.clear.frame(width: 1, height: 1).modifier(HandTrace()).allowsHitTesting(false).zIndex(3) }
            #endif
            #if DEBUG || PREVIEW_BYPASS
            if TestServer.showsLedger {
                Color.clear.frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel(app.ledger)
                    .accessibilityValue(app.history.talksForTest)
                    .accessibilityIdentifier("debug.ledger")
                    .zIndex(3)
            }
            if TestServer.showsHistory {
                // 推送在后台做，没有东西带着这里重画，自己隔一会儿看一次。
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    Color.clear.frame(width: 1, height: 1)
                        .accessibilityElement()
                        .accessibilityLabel(TestServer.shared.historyLedger)
                        .accessibilityIdentifier("debug.history")
                }
                .allowsHitTesting(false)
                .zIndex(3)
            }
            #endif
        }
        .animation(stage?.isArriving == true ? Self.clear : Self.fade, value: showEmail)
        // 减弱动态效果：登录成功没有落点的动画，淡过去。
        .transaction(value: stage?.isOver == true) { transaction in
            if let stage, stage.isCalm, stage.isOver { transaction.animation = .easeOut(duration: 0.2) }
        }
        .animation(app.isLoggedIn && stage?.isSigningIn == true ? nil : Self.fade, value: app.isLoggedIn)
        .onChange(of: app.isLoggedIn) { _, isLoggedIn in
            if !isLoggedIn {
                // 退出登录：直接到登录页，不再放开场。主页淡出的同时登录页淡入；这一步在上面那条动画之外，要自己带上。
                showEmail = false
                pet = nil
                withAnimation(Self.fade) { stage = LaunchStage(.page) }
            } else if let stage, stage.isSigningIn {
                stage.succeed()
            } else if showEmail, phase != .background, !LaunchStage.prefersCalm {
                // 用邮箱登录成功：接上橙点落到话筒那一段（2026-12-29 Ralph：「接上」）。
                // 跳鼠先轻轻蹦一下，橙点从它的尾巴尖飞出去；它不在时直接从正中弹出来。
                if pet?.win({ arrive(from: $0) }) != true {
                    pet?.vanish()
                    arrive(from: nil)
                }
            } else {
                // 预览访客，减弱动态效果，登录成功时 App 在后台：淡过去。
                // 减弱动态效果时没有那一层来放震动，成功那一下在这里；在后台的不震，回来也不补。
                if showEmail, phase != .background { Hand.play(.signedIn) }
                skipArrival()
            }
        }
        // 放到一半切到后台：回来就在主页，不接着放。
        .onChange(of: phase) { _, phase in
            // 只是盖了一层（比如系统问要不要存密码）还看得见，照样走。
            pet?.isAwake = phase != .background
            if phase == .background {
                stage?.settle()
                // 跳鼠还在蹦、橙点还没飞出去就切走了：回来直接在主页，错过的不补。
                if app.isLoggedIn, showEmail { skipArrival() }
            }
        }
        // 问要不要换账户时，跳鼠停在等登录的样子不动。
        .onChange(of: app.switching != nil) { _, isAsking in pet?.isFrozen = isAsking }
        // 主页接上了，旁白从主页重新开始读。
        .onChange(of: stage?.isLanded == true && stage?.isLeaving == true) { _, isHome in
            if isHome { AccessibilityNotification.ScreenChanged().post() }
        }
        .background(HomeShade(isOn: app.isLoggedIn && stage != nil && stage?.isHomeShown != true))
    }

    private func openEmail() {
        #if DEBUG
        KeyboardLog.pressesEmail()
        #endif
        if let pet { pet.enter() } else {
            let pet = JerboaStage(from: stage)
            pet.onGone = { [weak pet] in if self.pet === pet { self.pet = nil } }
            self.pet = pet
        }
        showEmail = true
    }

    private func arrive(from ball: LoginShow.Ball?) {
        let next = LaunchStage(.page, isCalm: false)
        next.arrive(from: ball)
        stage = next
        showEmail = false
    }

    private func skipArrival() {
        pet?.vanish()
        showEmail = false
        stage = nil
    }
}

/// 主页还没露出来时，整个 App 先不给旁白读：在主页外面写 accessibilityHidden，里面的键照样读得到（52547180526）。
private struct HomeShade: UIViewRepresentable {
    let isOn: Bool

    func makeUIView(context: Context) -> Shade {
        let view = Shade()
        // 它只管整个 App 给不给读，自己不接手指，也不让旁白摸到：登录页上点「通过邮箱继续」时按到过它（52904887878）。
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }
    func updateUIView(_ view: Shade, context: Context) { view.isOn = isOn }

    final class Shade: UIView {
        var isOn = false { didSet { apply() } }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
            #if DEBUG || PREVIEW_BYPASS
            if let window { LaunchTrace.shared.show(in: window) }
            #endif
            #if DEBUG
            if let window, PageProbe.isOn { PageProbe.shared.show(in: window) }
            #endif
        }

        private func apply() {
            guard let root = window?.rootViewController?.view, root.accessibilityElementsHidden != isOn else { return }
            root.accessibilityElementsHidden = isOn
        }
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

/// 和画板逐帧对照用：`opening-at-<毫秒>` 登录着打开，`welcome-at-<毫秒>` 没登录打开，`login-at-<毫秒>` 按下登录以后（1.6 秒时成功），
/// `email-at-<毫秒>` 邮箱登录成功以后，橙点从正中弹出来；`email-tail-at-<毫秒>` 从跳鼠的尾巴尖飞过来。
struct LaunchScreenshot: View {
    let translator: TranslationController
    @State private var stage: LaunchStage
    /// 橙点飞走时还在往下缩的跳鼠。
    @State private var pet: JerboaStage?

    static func handles(_ screen: String) -> Bool {
        ["opening-at-", "welcome-at-", "login-at-", "email-at-", "email-tail-at-"].contains { screen.hasPrefix($0) }
    }

    init(screen: String, translator: TranslationController) {
        self.translator = translator
        let moment = Double(screen.split(separator: "-").last ?? "") ?? 0
        func run(_ show: inout LoginShow, _ milliseconds: Double) {
            for _ in 0..<Int((milliseconds * 0.06).rounded()) { show.step(1.0 / 60) }
        }
        let scene: LoginShow.Scene = screen.hasPrefix("opening") ? .home : screen.hasPrefix("email") ? .page : .welcome
        _stage = State(initialValue: LaunchStage(scene, isCalm: false) { show in
            if screen.hasPrefix("email") {
                show.arrive(from: screen.hasPrefix("email-tail") ? LoginShow.Ball(x: 352, y: 164, radius: 9) : nil)
                return run(&show, moment)
            }
            guard screen.hasPrefix("login") else { return run(&show, moment) }
            run(&show, 3600)
            show.beginSignIn()
            show.succeed(least: 1.6)
            run(&show, moment)
        })
        _pet = State(initialValue: !screen.hasPrefix("email-tail") ? nil : JerboaStage(from: nil) { scene in
            func run(_ seconds: Double) { for _ in 0..<Int((seconds * 60).rounded()) { scene.step(1.0 / 60) } }
            run(1.4)
            scene.focus(.password)
            scene.typed(isNameEmpty: false, isPasswordEmpty: false)
            scene.wait()
            run(1)
            _ = scene.win()
            run(0.32 + moment / 1000)
            _ = scene.takeFlight()
        })
    }

    var body: some View {
        ZStack {
            LT.Color.page.ignoresSafeArea()
            MainView(translator: translator)
                .environment(stage)
                .opacity(stage.home == nil ? 0 : 1)
            LaunchLayer(stage: stage)
            if let pet { JerboaLayer(stage: pet) }
        }
        // 和 393 宽那台手机上的邮箱页一样的位置。
        .onAppear { pet?.place(width: 393, top: 59, titleEnd: 174, box: CGPoint(x: 16, y: 236), error: .zero, key: .zero) }
    }
}

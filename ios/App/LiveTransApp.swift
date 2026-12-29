import SwiftUI
import LiveTransCore

@main
struct LiveTransApp: App {
    @StateObject private var app = AppModel()

    init() {
        #if DEBUG
        TestLog.quiet()
        #endif
        GreetingWarm.begin()
        Busy.begin()
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG || PREVIEW_BYPASS
            if EchoCheck.isOn { EchoCheckView() } else { root }
            #else
            root
            #endif
        }
    }

    private var root: some View {
        RootView()
            .environmentObject(app)
            .environment(\.planTable, app.planTable)
            .preferredColorScheme(.dark)
    }
}

/// CI 截图用的启动参数。`-LTScreen welcome|email|main|main-arc|main-dial|main-f2f|main-f2f-dial|main-key-recording|main-key-dim|main-f2f-key-recording|plans`，
/// 以及置灰态 `main-dial-disabled|main-f2f-dial-disabled`（目标语言停在法语，两边邻居多是没开通的灰色），
/// `main-arc`、`main-f2f-arc` 底部是弧形。开场和登录的某一刻是 `opening-at-<毫秒>`、`welcome-at-<毫秒>`、`login-at-<毫秒>`、`email-at-<毫秒>`，见 `LaunchScreenshot`。单向翻译的字幕是 `solo-lines-<几句>`，见 `SoloScreenshot`。
/// `main-switch-<第几帧>` 停在单向翻译切到面对面的那一帧，`main-switch-back-<第几帧>` 是切回来。
/// 提示胶囊 `main-notice-connecting|main-notice-mic|main-notice-error|main-notice-f2f`（连接中、没给麦克风权限 `21:17876`、启动失败、面对面对话中启动失败）。
/// 其余几种提示胶囊都是 `main-notice-<名字>`（面对面，我方这边），名字见 `RootView.notice(_:)`。
/// 截图模式的可用语言固定为内置四种（中、英、法、越），不联网。
/// 师兄安卓端结构的原生界面（DECISIONS 2026-12-06）：`account`（设置首页 466:35768）、`side-menu`（侧边菜单 80:6848）、`account-security`、`account-settings`、`account-usage`、
/// `history`（历史列表）、`f2f-conversation`（面对面对话视图）、`f2f-split`（面对面视图）。都用示例数据，不联网。
enum LaunchScreen {
    static var name: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-LTScreen"), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    /// 测试用：一进主屏底部就是弧形。
    static var opensArc: Bool { ProcessInfo.processInfo.arguments.contains("-LTArc") }

    /// 截图用（`-LTScroll 120`）：最上面那一页往上滑这么多，看顶边的玻璃。
    static func scrollIfAsked() {
        #if DEBUG
        let away = UserDefaults.standard.double(forKey: "LTScroll")
        guard away > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            func all(_ view: UIView) -> [UIScrollView] { (view as? UIScrollView).map { [$0] } ?? view.subviews.flatMap(all) }
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            var top = windows.first?.rootViewController
            while let next = top?.presentedViewController { top = next }
            let views = top.map { all($0.view) } ?? []
            guard let view = views.filter({ $0.window != nil && $0.bounds.height > 200 }).max(by: { $0.bounds.height < $1.bounds.height }) else { return }
            view.setContentOffset(CGPoint(x: view.contentOffset.x, y: view.contentOffset.y + away), animated: false)
        }
        #endif
    }

    /// 截图用（`-LTDrawn`）：第一帧画出来以后留个记号，脚本看到了再拍。
    static func markDrawn() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-LTDrawn") else { return }
        DispatchQueue.main.async {
            FileManager.default.createFile(atPath: NSTemporaryDirectory() + "drawn", contents: nil)
        }
        #endif
    }
}

/// 根路由。CI 截图时用启动参数 `-LTScreen` 直接打开某一屏。
struct RootView: View {
    @EnvironmentObject private var app: AppModel
    /// 截图用的空闲会话，避免每次刷新 body 都新建控制器。
    @StateObject private var screenshotTranslator = TranslationController(api: nil, installId: "preview")

    private var forcedScreen: String? { LaunchScreen.name }
    /// 状态胶囊的 18 种（2026-12-25 Ralph 定稿）里，截图入口要单独摆出来的几种。
    static func notice(_ screen: String?) -> CapsuleNotice? {
        guard let screen, screen.hasPrefix("main-notice-") else { return nil }
        switch screen.dropFirst("main-notice-".count) {
        case "linking": return .connecting
        case "failed": return .failure("翻译服务启动失败\nQWEN_SESSION_REJECTED")
        case "saved": return .saved
        case "cut": return .recordingCut
        case "text": return .textCut
        case "offline": return .failure("网络不可用")
        case "timeout": return .failure("翻译连接超时，请重新说一次")
        case "unavailable": return .failure("服务暂时不可用（internal_error）")
        case "busy": return .failure("尝试太频繁，请稍后再试")
        case "unknown": return .failure("出错了，请重试")
        case "device": return .failure("已在另一台设备开始翻译")
        case "ended": return .failure("翻译已结束")
        case "denied": return .failure(TranslationController.microphoneDenied)
        case "login": return .failure("登录已过期，请重新登录")
        case "disabled": return .failure("这个账户已停用")
        case "usage80": return .usage(percent: 80)
        case "usage90": return .usage(percent: 90)
        case "usage100": return .usage(percent: 100)
        case "expired": return .failure("套餐已到期，续订后可以继续翻译")
        case "ending":
            return CapsuleNotice(text: "试用即将到期", icon: .planEnding, tone: .warning, action: .showUsage,
                                 actionTitle: "查看", explanation: "今天 21:30 到期。")
        case "cloudfull": return .cloudFull
        // 停在从菜单键分裂出来、融回去的第几帧（`NoticeStage`）。
        case let moment where moment.hasPrefix("split-") || moment.hasPrefix("melt-"): return .failure("翻译连接超时，请重新说一次")
        default: return nil
        }
    }
    private static let french = DialLanguage.all.first { $0.id == "fr" }
    /// `-LTFailure <那句话>`：`main-failed` 停在哪种失败上。
    private static var failure: String {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-LTFailure"), index + 1 < args.count else { return "" }
        return args[index + 1]
    }

    var body: some View {
        Group {
            switch forcedScreen {
            case "welcome": LaunchFlow(isLoggedIn: false)
            case let screen? where LaunchScreenshot.handles(screen): LaunchScreenshot(screen: screen, translator: screenshotTranslator)
            case "email": EmailLoginView()
            case "main": MainView(translator: screenshotTranslator)
            // `main-cards`、`main-f2f-cards`：主页带着胶囊，几张用 `-LTCards` 给。
            case "main-cards": MainView(translator: screenshotTranslator)
            case "main-f2f-cards": MainView(translator: screenshotTranslator, faceToFace: true)
            // `custom-swipe-44`：第二张左滑到 44 停住。
            case let screen? where screen == "custom" || screen.hasPrefix("custom-swipe-"): NavigationStack { CustomPage(store: app.preferences) }
            case "custom-add", "custom-full": NavigationStack { CustomPage(store: app.preferences, isAdding: forcedScreen == "custom-add") }
            case "main-arc": MainView(translator: screenshotTranslator, arc: true)
            case "main-dial": MainView(translator: screenshotTranslator, opensDial: true)
            case let screen? where screen.hasPrefix("main-switch-"):
                MainView(translator: screenshotTranslator, faceToFace: !screen.hasPrefix("main-switch-back-"),
                         switchFrames: screen.split(separator: "-").last.flatMap { Int($0) } ?? 0)
            case "main-f2f": MainView(translator: screenshotTranslator, faceToFace: true)
            case "main-f2f-arc": MainView(translator: screenshotTranslator, faceToFace: true, arc: true)
            case let screen where Self.notice(screen) != nil:
                MainView(translator: screenshotTranslator, faceToFace: true, noticePreview: Self.notice(screen))
            // 转盘展开着，胶囊跟着弧弯（画板「转盘展开 · 胶囊跟着弧弯」）。
            case "main-notice-dial":
                MainView(translator: screenshotTranslator, opensDial: true, faceToFace: true,
                         noticePreview: Self.notice("main-notice-timeout"))
            case "main-notice-arc":
                MainView(translator: screenshotTranslator, faceToFace: true, arc: true,
                         noticePreview: Self.notice("main-notice-device"))
            case "main-f2f-dial": MainView(translator: screenshotTranslator, opensDial: true, faceToFace: true)
            case "main-dial-disabled":
                MainView(translator: screenshotTranslator, opensDial: true, initialTarget: Self.french)
            case "main-f2f-dial-disabled":
                MainView(translator: screenshotTranslator, opensDial: true, faceToFace: true, initialTarget: Self.french)
            case "main-notice-connecting": NoticeScreenshot(phase: .connecting)
            case "main-notice-mic": NoticeScreenshot(phase: .failed(TranslationController.microphoneDenied))
            case "main-notice-error": NoticeScreenshot(phase: .failed("翻译服务启动失败\nQWEN_SESSION_REJECTED"))
            // 真的失败（`-LTFailure <那句话>`），不是摆出来的胶囊：点了按键会真的走下去。
            case "main-failed", "main-f2f-failed":
                NoticeScreenshot(phase: .failed(Self.failure), conversation: forcedScreen == "main-f2f-failed")
            case "main-notice-f2f":
                NoticeScreenshot(phase: .failed("翻译服务启动失败\nQWEN_SESSION_REJECTED"), conversation: true)
            // 几种状态一起来：没翻成、录音没存全、记录没存上；后一个再加上没有麦克风权限。
            case "main-notice-queue":
                NoticeScreenshot(phase: .failed("翻译连接超时，请重新说一次"), conversation: true, cutsBoth: true)
            case "main-notice-queue-mic":
                NoticeScreenshot(phase: .failed(TranslationController.microphoneDenied), conversation: true, cutsBoth: true)
            // 底栏录音键固定在录音中（20:3959），光环冻结在 t=0（100%）或 t=1.6（15%）。
            case "main-key-recording": MainView(translator: screenshotTranslator, keyPreview: .full)
            case "main-key-dim": MainView(translator: screenshotTranslator, keyPreview: .dim)
            case "main-f2f-key-recording": MainView(translator: screenshotTranslator, faceToFace: true, keyPreview: .full)
            case "account": SettingsHomeView(model: app.makeAccountCenter())
            case "side-menu": MainView(translator: screenshotTranslator, opensMenu: true)
            case let screen? where screen.hasPrefix("side-menu-"): MenuScreenshot(screen: screen)
            case "account-security": NavigationStack { AccountSecurityPage(model: app.makeAccountCenter()) }
            case "account-devices": HeldAccountCenter(app.makeAccountCenter()) { model in NavigationStack { AccountDevicesPage(model: model) } }
            case "account-usage": HeldAccountCenter(app.makeAccountCenter()) { model in NavigationStack { AccountUsagePage(model: model) } }
            // 用量统计（画布 C 版）：周、日（今天）、语言对详情周 / 日（中文 → 英语）。示例数据和画布同一个种子。
            // HeldAccountCenter 只建一次 model：RootView 重算 body 时换了 store，页面的 .task(id:) 不会重跑，截图会是空的。
            case "usage-stats": HeldAccountCenter(app.makeAccountCenter()) { model in NavigationStack { UsageStatsPage(store: model.stats) } }
            case "usage-stats-day": HeldAccountCenter(app.makeAccountCenter()) { model in NavigationStack { UsageStatsPage(store: model.stats, mode: .day) } }
            case "usage-lang", "usage-lang-day":
                HeldAccountCenter(app.makeAccountCenter()) { model in
                    NavigationStack {
                        UsageLangDetailPage(store: model.stats, pair: LangPair(source: "zh", target: "en"),
                                            mode: forcedScreen == "usage-lang" ? .week : .day,
                                            monday: model.stats.monday(of: model.stats.today), day: model.stats.today)
                    }
                }
            case "plans": PlansView(store: .preview(status: CloudSubscription(plan: .pro)))
            case "account-settings": NavigationStack { AccountSettingsPage(model: app.makeAccountCenter(), onDeleted: {}) }
            case "history": ArchiveScreen(store: app.history, onClose: {})
            case "archive-day":
                ArchiveScreen(store: app.history, initialRoute: .day(app.history.library.visibleSessions().first?.createdAt ?? Date()),
                              onClose: {})
            case "archive-record": ArchiveScreen(store: app.history, initialRoute: .record("preview-port"), onClose: {})
            // 搜索结果（21:13456），预填「港口」。
            case "archive-search": ArchiveScreen(store: app.history, initialRoute: .search("港口"), onClose: {})
            // 历史列表，底下写着同步的情况。
            case "archive-list": ArchiveScreen(store: app.history, initialRoute: .list, onClose: {})
            case "archive-year": ArchiveScreen(store: app.history, initialRoute: .year(2026), onClose: {})
            // 项目（44:14714）：列表 21:14478、项目页 21:14655、新建 21:14534、移到项目 21:8862。
            case "projects": ProjectsScreen(store: app.history, onNewTranslation: { _ in }, onClose: {})
            case "project-page":
                ProjectsScreen(store: app.history, initialProject: app.history.library.projects.first?.id,
                               onNewTranslation: { _ in }, onClose: {})
            case "project-new":
                ProjectsScreen(store: app.history, onNewTranslation: { _ in }, onClose: {})
                    .sheet(isPresented: .constant(true)) { ProjectEditorSheet(store: app.history, project: nil) { _ in } }
            case "archive-move":
                ArchiveScreen(store: app.history, initialRoute: .record("preview-port"), onClose: {})
                    .sheet(isPresented: .constant(true)) { MoveToProjectSheet(store: app.history, sessionId: "preview-port") }
            // 面对面翻译中（21:15858）：f2f-split 我方在说（和设计稿一样），f2f-split-far 对方在说。
            case "f2f-split": ConversationScreenshot(talking: .near)
            case "f2f-split-far": ConversationScreenshot(talking: .far)
            // f2f-split-live 没人在说、没在录音，按住话筒会多出一句；录音停下会存进示例存档。
            case "f2f-split-live": ConversationScreenshot(talking: .near, live: true, history: app.history)
            case let screen? where screen.hasPrefix("f2f-lines-"): BoardScreenshot(screen: screen)
            case let screen? where screen.hasPrefix("solo-lines-"): SoloScreenshot(screen: screen)
            default:
                LaunchFlow(isLoggedIn: app.isLoggedIn)
            }
        }
        .onAppear {
            LaunchScreen.markDrawn()
            LaunchScreen.scrollIfAsked()
        }
        .task { await app.refreshPlanTable() }
        // 登录后取价格和当前订阅，并开始监听续订等外部交易。
        .task(id: app.isLoggedIn) {
            #if DEBUG || PREVIEW_BYPASS
            if app.previewGuest != nil { return }
            #endif
            if app.isLoggedIn && forcedScreen == nil {
                await app.rememberOwner()
                // 换新手机登录后，菜单里的最近记录不用等打开存档才出来。
                Task { await app.history.sync() }
                Task { await app.preferences.sync() }
                await app.subscriptions.start()
            }
        }
    }
}

/// 面对面翻译中的截图：两边各说了几句的示例（设计稿 21:15858 的句子），不开会话。
private struct ConversationScreenshot: View {
    @StateObject private var translator: TranslationController

    init(talking: TranslationController.Side, live: Bool = false, history: HistoryStore? = nil) {
        _translator = StateObject(wrappedValue: TranslationController.conversationPreview(talking: talking, live: live, history: history))
    }

    var body: some View {
        MainView(translator: translator, faceToFace: true, conversation: true)
    }
}

/// 和画板逐屏对照：`f2f-lines-<几句>`，后面可以接 `at<第几句>`（两边都往回看到这一句）、`dial`（转盘展开）、
/// `long`（最新一句高过半页）、`longpast`（第 3 句高过半页）、`grow`（最新一句慢慢变长到高过半页）、
/// `near`、`far`（这一方正按着话筒）、`offer`（锁出来了）、`slide`（往锁那边滑）、`snap`（刚拉断）、`lock`（锁住了）、
/// `touch`（结束时两边刚碰上）、`melt`（正往回吸）、`rec`（录音中）、`hour`（录满 100 分钟了）、`circle`（胶囊收成圆）和一种提示的名字，例如 `f2f-lines-7-offline`、`f2f-lines-24-at11`；
/// `duo`（短频快）、`flip`（短频快、对方那半翻过来朝我）、`voice`（正在念最新一句译文）；
/// `focus`（专注界面）、`fan`（小键展开着）、`hold`（按住商标键）、`push`（推到缩放键上了），例如 `f2f-lines-7-focus-fan`。
private struct BoardScreenshot: View {
    @StateObject private var translator: TranslationController
    private let opensDial: Bool
    private let notice: CapsuleNotice?
    private let lock: TalkLock?
    private let keys: KeyStage.Still
    private let duo: DuoStage.Still?
    private let seconds: Int

    init(screen: String) {
        let parts = screen.split(separator: "-").dropFirst(2).map(String.init)
        duo = parts.contains("duo") || parts.contains("flip") ? DuoStage.Still(isDuo: true, isFlipped: parts.contains("flip"),
            talking: parts.contains("near") ? .near : parts.contains("far") ? .far : nil) : nil
        let isHolding = parts.contains("hold") || parts.contains("push")
        keys = .init(isFocused: parts.contains("focus"), isOpen: isHolding || parts.contains("fan"),
                     isHolding: isHolding, isPushed: parts.contains("push"))
        seconds = parts.contains("hour") ? 6321 : 192
        let moment = parts.compactMap(TalkLock.Moment.init(rawValue:)).first
        let isOver = moment == .touch || moment == .melt
        _translator = StateObject(wrappedValue: TranslationController.boardPreview(
            count: parts.first.flatMap { Int($0) } ?? 7,
            // 结束以后才往回融，那时已经没人在说。
            talking: isOver ? nil : parts.contains("near") ? .near : parts.contains("far") ? .far : nil,
            recording: parts.contains("rec"),
            long: parts.contains("long") ? 0 : parts.contains("longpast") ? 2 : nil,
            isThree: parts.contains("three"),
            grows: parts.contains("grow"), waits: parts.contains("wait"), voices: parts.contains("voice")))
        opensDial = parts.contains("dial")
        lock = moment.map { TalkLock(showing: parts.contains("far") ? .far : .near, at: $0) }
        notice = parts.compactMap { RootView.notice("main-notice-\($0)") }.first
    }

    var body: some View {
        MainView(translator: translator, opensDial: opensDial, faceToFace: true, conversation: true, noticePreview: notice,
                 lockPreview: lock, keysPreview: keys, clockSeconds: seconds, duoPreview: duo)
    }
}

/// 单向翻译和画板逐屏对照：`solo-lines-<几句>`，后面可以接 `at<第几句>`（往回看到这一句）、`dial`（转盘展开）、
/// `long`（最新一句很长）、`longpast`（第 3 句很长）、`grow`（最新一句慢慢变长）、`say`（麦克风开着）、
/// `wait`（开着，下一句刚开口，三个点）、`rec`（开着并在录音）、`hour`（录满 100 分钟了）、`focus`（专注界面）和一种提示的名字，例如 `solo-lines-7-rec-offline`。
private struct SoloScreenshot: View {
    @StateObject private var translator: TranslationController
    private let opensDial: Bool
    private let notice: CapsuleNotice?
    private let isFocused: Bool
    private let seconds: Int

    init(screen: String) {
        let parts = screen.split(separator: "-").dropFirst(2).map(String.init)
        _translator = StateObject(wrappedValue: TranslationController.soloPreview(
            count: parts.first.flatMap { Int($0) } ?? 7,
            talking: !Set(parts).isDisjoint(with: ["say", "wait", "rec"]),
            recording: parts.contains("rec"),
            long: parts.contains("long") ? 0 : parts.contains("longpast") ? 2 : nil,
            grows: parts.contains("grow"),
            waits: parts.contains("wait")))
        opensDial = parts.contains("dial")
        isFocused = parts.contains("focus")
        seconds = parts.contains("hour") ? 6321 : 192
        notice = parts.compactMap { RootView.notice("main-notice-\($0)") }.first
    }

    var body: some View {
        MainView(translator: translator, opensDial: opensDial, noticePreview: notice, keysPreview: .init(isFocused: isFocused),
                 clockSeconds: seconds)
    }
}

/// 侧边菜单和画板逐屏对照：`side-menu-solo`、`side-menu-face`，后面可以接 `focus`、`rec` 和一种提示的名字；
/// `side-menu-search`（搜「港口」）、`side-menu-search-none`（没有找到）。
private struct MenuScreenshot: View {
    @StateObject private var translator: TranslationController
    private let isFace: Bool
    private let isFocused: Bool
    private let menu: MenuStage.Still
    private let notice: CapsuleNotice?

    init(screen: String) {
        let parts = screen.split(separator: "-").dropFirst(2).map(String.init)
        let isFace = parts.contains("face"), isSearching = parts.contains("search"), records = parts.contains("rec")
        self.isFace = isFace
        isFocused = parts.contains("focus")
        menu = .init(isSearching: isSearching, query: !isSearching ? "" : parts.contains("none") ? "集装箱码头" : "港口")
        notice = parts.compactMap { RootView.notice("main-notice-\($0)") }.first
        _translator = StateObject(wrappedValue: isFace
            ? .boardPreview(count: 7, talking: nil, recording: records, long: nil, grows: false)
            : .soloPreview(count: isSearching ? 0 : 7, talking: !isSearching, recording: records, long: nil, grows: false, waits: false))
    }

    var body: some View {
        MainView(translator: translator, faceToFace: isFace, opensMenu: true, conversation: isFace, noticePreview: notice,
                 keysPreview: .init(isFocused: isFocused), menuPreview: menu, clockSeconds: 192)
    }
}

/// 提示胶囊的截图：会话固定停在连接中或出错。
private struct NoticeScreenshot: View {
    @EnvironmentObject private var app: AppModel
    @StateObject private var translator: TranslationController
    private let conversation: Bool
    /// 录音没存全、记录也没存上。
    private let cutsBoth: Bool

    init(phase: TranslationController.Phase, conversation: Bool = false, cutsBoth: Bool = false) {
        _translator = StateObject(wrappedValue: {
            let translator = TranslationController.preview(phase: phase, conversation: conversation)
            if cutsBoth { translator.recordingOutcome = .cut }
            return translator
        }())
        self.conversation = conversation
        self.cutsBoth = cutsBoth
    }

    var body: some View {
        MainView(translator: translator, faceToFace: conversation, conversation: conversation)
            .onAppear { if cutsBoth { app.history.saveFailed = true } }
    }
}

/// 截图路由用：AccountCenterModel 只在第一次出现时建一次，之后 body 重算也沿用同一个。
private struct HeldAccountCenter<Content: View>: View {
    @StateObject private var model: AccountCenterModel
    private let content: (AccountCenterModel) -> Content

    init(_ make: @autoclosure @escaping () -> AccountCenterModel, @ViewBuilder content: @escaping (AccountCenterModel) -> Content) {
        _model = StateObject(wrappedValue: make())
        self.content = content
    }

    var body: some View { content(model) }
}

#if DEBUG
/// 由界面测试打开时，不把系统日志抄送到标准错误输出。
/// 测试框架每比对一个元素就写一条，那头来不及读，主线程就卡着等，读一次屏要几十秒（52562921925）。
enum TestLog {
    static func quiet() {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let isTest = NSClassFromString("XCTAutomationSession") != nil
        let modes = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("OS_") || $0.key.contains("XCT") }.map { "\($0.key)=\($0.value.prefix(60))" }
        try? "测试打开 \(isTest) \(modes)\n".write(to: folder.appendingPathComponent("env.txt"), atomically: true, encoding: .utf8)
        guard isTest else { return }
        freopen(folder.appendingPathComponent("err.txt").path, "w", stderr)
    }
}
#endif

#if DEBUG && arch(x86_64)
import Darwin

/// 临时：每 5 毫秒看一次主线程停在哪儿，5 秒写一段。只在查忙闲的那份测试里，不进安装包。
enum Busy {
    static func begin() {
        let main = mach_thread_self(), me = pthread_self()
        let top = UInt(bitPattern: pthread_get_stackaddr_np(me)), size = UInt(pthread_get_stacksize_np(me))
        Thread.detachNewThread { run(main, top - size, top) }
    }

    private static func grab(_ thread: thread_t, _ stops: Bool, _ low: UInt, _ high: UInt, _ out: UnsafeMutablePointer<UInt>) -> Int {
        var state = x86_thread_state64_t()
        var count = mach_msg_type_number_t(MemoryLayout<x86_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        if stops, thread_suspend(thread) != KERN_SUCCESS { return 0 }
        let result = withUnsafeMutablePointer(to: &state) { pointer in
            thread_get_state(thread, thread_state_flavor_t(4), UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: natural_t.self), &count)
        }
        var n = 0
        if result == KERN_SUCCESS {
            out[0] = UInt(state.__rip); n = 1
            var frame = UInt(state.__rbp)
            while n < 120, frame > low, frame < high - 16, frame % 8 == 0, let at = UnsafePointer<UInt>(bitPattern: frame) {
                out[n] = at[1]; n += 1
                let next = at[0]
                if next <= frame { break }
                frame = next
            }
        }
        if stops { thread_resume(thread) }
        return n
    }

    private static func run(_ main: thread_t, _ low: UInt, _ high: UInt) {
        let buffer = UnsafeMutablePointer<UInt>.allocate(capacity: 128)
        for _ in 0..<3 { _ = grab(main, false, low, high, buffer) }
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("busy.txt")
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        guard let file = try? FileHandle(forWritingTo: url) else { return }
        file.seekToEndOfFile()
        file.write(Data("LAUNCH\n".utf8))
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss"
        clock.timeZone = TimeZone(identifier: "UTC")
        var names: [UInt: (String, Bool)] = [:]
        func name(_ address: UInt) -> (String, Bool) {
            if let known = names[address] { return known }
            var info = Dl_info()
            var result = ("?", false)
            if dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 {
                let image = info.dli_fname.map { String(cString: $0).components(separatedBy: "/").last ?? "" } ?? ""
                result = (image + " " + (info.dli_sname.map { String(cString: $0) } ?? "?"), image.hasPrefix("LiveTrans"))
            }
            names[address] = result
            return result
        }
        while true {
            var stacks: [[UInt]] = []
            let began = Date()
            while Date().timeIntervalSince(began) < 5 {
                usleep(5_000)
                let n = grab(main, true, low, high, buffer)
                if n > 0 { stacks.append(Array(UnsafeBufferPointer(start: buffer, count: n))) }
            }
            var idle = 0, ours: [String: Int] = [:], theirs: [String: Int] = [:], leaves: [String: Int] = [:]
            for stack in stacks {
                let leaf = name(stack[0]).0
                if leaf.contains("mach_msg") { idle += 1; continue }
                leaves[leaf, default: 0] += 1
                var seen: Set<String> = []
                for address in stack {
                    let (text, isOurs) = name(address)
                    guard seen.insert(text).inserted else { continue }
                    if isOurs { ours[text, default: 0] += 1 } else { theirs[text, default: 0] += 1 }
                }
            }
            let total = max(stacks.count, 1)
            var text = "\(clock.string(from: began)) 闲\(idle * 100 / total)% 共\(stacks.count)\n"
            for (title, table, most) in [("我", ours, 14), ("它", theirs, 30), ("叶", leaves, 6)] {
                for (key, value) in table.sorted(by: { $0.value > $1.value }).prefix(most) where value * 50 > total {
                    text += "  \(title) \(value * 100 / total)% \(key)\n"
                }
            }
            file.write(Data(text.utf8))
        }
    }
}
#else
enum Busy { static func begin() {} }
#endif

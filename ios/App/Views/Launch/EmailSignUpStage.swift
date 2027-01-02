import SwiftUI
import Observation
import OSLog
import LiveTransCore

/// 注册页甲走到哪、正在换哪一屏：规则在 `EmailSignUp`，这里管换屏的先后、六格依次出现、跳鼠，和向服务器要什么（小样二）。
/// 验证码和密码只在这里和请求里，不打印、不告诉跳鼠。
@MainActor @Observable final class EmailSignUpStage {
    /// 报错时记下错误码，页面上不显示。
    private static let log = Logger(subsystem: "com.livetrans.ios", category: "EmailSignUp")

    private(set) var flow = EmailSignUp()
    private(set) var password = ""
    private(set) var isShown = false
    var focused: JerboaScene.Field?

    /// 六格里露出来几位：一次填满时一格一格出现。
    private(set) var revealed = 0
    /// 第几批数字：清空重填的，每一位都重新弹出来。
    private(set) var batch = 0
    /// 正等着登录，从什么时候开始的；光照它扫。
    private(set) var waitsSince = Date.distantPast

    // MARK: 换屏

    /// 现在画的是邮箱框、六格，还是补密码那一格。换屏时比 `flow.step` 晚一点。
    enum Box { case email, cells, password }
    private(set) var box = Box.email
    /// 六格分开了；并着的时候正好拼成一个框。
    private(set) var isApart = false
    /// 用密码登录：密码框从邮箱框背后落下来了。
    private(set) var isDropped = false
    /// 正淡走、正淡回来的邮箱。
    struct Ghost: Equatable { var id: Int, isLeaving: Bool }
    private(set) var ghost: Ghost?

    let isCalm: Bool
    /// 截图用：停在这里，不等、不联网。
    let isStill: Bool
    @ObservationIgnored var pet: JerboaStage?
    /// 截图用：现在几点、分到几成。
    @ObservationIgnored private var stillNow: Date?
    private var stillOpen: Double?
    @ObservationIgnored private var round = 0
    @ObservationIgnored private var filling: Task<Void, Never>?
    /// 六格左边到页面左边、整排多宽，跳鼠要看光标在哪格。
    @ObservationIgnored private var cells = CGRect(x: 16, y: 236, width: 370, height: 60)

    init(pet: JerboaStage?) {
        self.pet = pet
        isCalm = LaunchStage.prefersCalm
        isStill = false
    }

    var now: Date { stillNow ?? Date() }
    /// 六格分开了几成：0 是并成一个框。
    var open: Double { stillOpen ?? (isApart ? 1 : 0) }
    /// 倒数从哪一刻起一秒一跳：和能重新发送的那一刻对齐。
    var ticksFrom: Date { (flow.resendAt ?? Date()).addingTimeInterval(-3600) }
    /// 密码框是红的。
    var isWrongPassword: Bool { flow.problem == .wrong && flow.step == .proof || hasWrongPassword && flow.problem != nil }
    private var hasWrongPassword = false

    private func moved(from old: EmailSignUp.Step, isWrong: Bool = false) {
        let new = flow.step
        guard new != old else { return }
        filling?.cancel()
        revealed = 0
        if new != .code {
            password = ""
            isShown = false
        }
        morph(from: old, to: new)
        switch new {
        case .email:
            focused = .name
            pet?.turn(to: .name, isNameEmpty: flow.email.isEmpty)
        case .code:
            focused = .code
            pet?.turn(to: .code, standingAt: cells.minX + CodeCells.center(4, in: cells.width), isNameEmpty: false, isWrong: isWrong)
            lookAtCell()
        case .proof:
            focused = .password
            pet?.turn(to: .password, isNameEmpty: false)
        case .password:
            let field: JerboaScene.Field = flow.email.isEmpty ? .name : .password
            focused = field
            pet?.turn(to: field, isNameEmpty: flow.email.isEmpty)
        }
    }

    /// 换屏时框不离开跳鼠脚下：邮箱框分成六格，返回时并回一个框。框换框直接换。
    private func morph(from old: EmailSignUp.Step, to new: EmailSignUp.Step) {
        round += 1
        let turn = round
        ghost = nil
        let next: Box = new == .code ? .cells : new == .proof ? .password : .email
        if new == .password { isDropped = true }
        defer { if old == .password { after(0.25, turn) { $0.isDropped = false } } }
        guard !isCalm else {
            box = next
            isApart = new == .code
            return
        }
        if new == .code {
            box = .cells
            if old == .email { ghost = Ghost(id: turn, isLeaving: true) }
            after(0.15, turn) { $0.isApart = true }
            after(0.3, turn) { $0.ghost = nil }
        } else if old == .code {
            isApart = false
            if new == .email { ghost = Ghost(id: turn, isLeaving: false) }
            after(0.34, turn) {
                $0.box = next
                $0.ghost = nil
            }
        } else {
            box = next
        }
    }

    private func after(_ seconds: Double, _ turn: Int, _ act: @escaping @MainActor (EmailSignUpStage) -> Void) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, turn == round else { return }
            act(self)
        }
    }

    // MARK: 打字

    func type(email: String) {
        let old = flow.email
        flow.type(email: email)
        guard flow.email != old else { return }
        if flow.step == .password { typed() } else { pet?.typedEmail(isEmpty: flow.email.isEmpty) }
    }

    func type(password text: String) {
        guard !flow.isBusy, flow.step == .proof || flow.step == .password, text != password else { return }
        password = text
        flow.touch()
        typed()
    }

    private func typed() { pet?.typed(isNameEmpty: flow.email.isEmpty, isPasswordEmpty: password.isEmpty) }

    /// 点了一下框：报错那行收起来。
    func touch(_ field: JerboaScene.Field) {
        guard flow.problem != nil, flow.step != .code, !flow.isBusy else { return }
        flow.touch()
        if field == .password { pet?.focus(field) }
    }

    func focus(_ field: JerboaScene.Field) {
        // 换屏带过来的焦点，跳鼠已经知道了；只有用密码登录那一屏有两格可以换。
        if flow.step == .password { pet?.focus(field) }
    }

    func takeSuggestion() {
        flow.takeSuggestion()
        pet?.corrected()
    }

    func toggleShown() {
        guard !flow.isBusy else { return }
        isShown.toggle()
        flow.touch()
        focused = .password
        pet?.show(isShown)
    }

    /// 切走 App，已经自动盖回去了。
    func cover() {
        isShown = false
        pet?.cover()
    }

    // MARK: 验证码

    func measure(cells: CGRect) { self.cells = cells }

    func enter(_ text: String, app: AppModel) {
        let old = flow.code, entry = flow.enter(text)
        guard entry != .ignored else { return }
        filling?.cancel()
        filling = nil
        pet?.typedCode()
        lookAtCell()
        let count = flow.code.count
        var from = count
        switch entry {
        case .filled(let start):
            if start == 0, !old.isEmpty { batch += 1 }
            if !isCalm { from = start }
        case .typed: if count <= old.count { batch += 1 }
        case .erased, .ignored: break
        }
        revealed = from
        guard from < count || count == EmailSignUp.length else { return }
        // 一次填进来的每格约 0.06 秒依次出现；填满了停一下再交。
        filling = Task { @MainActor [weak self] in
            for number in from..<count {
                try? await Task.sleep(for: .seconds(0.06))
                guard !Task.isCancelled else { return }
                self?.revealed = number + 1
            }
            guard count == EmailSignUp.length else { return }
            try? await Task.sleep(for: .seconds(0.22))
            guard !Task.isCancelled else { return }
            self?.submit(app: app)
        }
    }

    /// 重新发送有了结果，原来填错的那个清掉了：格子也跟着空出来。
    private func makeRoom() {
        guard flow.step == .code, revealed > flow.code.count else { return }
        filling?.cancel()
        filling = nil
        revealed = flow.code.count
        batch += 1
        pet?.typedCode()
        lookAtCell()
    }

    private func lookAtCell() {
        let index = min(EmailSignUp.length - 1, flow.code.count)
        pet?.moveCaret(CGPoint(x: cells.minX + CodeCells.center(index, in: cells.width), y: cells.minY + 30))
    }

    func resend(app: AppModel) {
        guard let address = flow.resend(at: Date()) else { return }
        filling?.cancel()
        revealed = 0
        batch += 1
        pet?.typedCode()
        lookAtCell()
        Task { await request(address, app: app) }
    }

    // MARK: 问服务器

    func send(app: AppModel) {
        let old = flow.step
        switch flow.send(at: Date()) {
        case .nothing:
            guard flow.problem != nil else { return }
            pet?.check()
            announce()
        case .turn:
            // 那个验证码错满 5 次的，回来还是红的。
            moved(from: old, isWrong: flow.isSpent)
        case .ask(let address):
            pet?.wait()
            Task { await request(address, app: app) }
        }
    }

    private func request(_ address: String, app: AppModel) async {
        let was = flow
        do {
            let ticket = try await app.sendEmailCode(to: address)
            flow.sent(to: address, resendAfter: ticket.resendAfter, lastsFor: ticket.expiresIn, at: Date())
            moved(from: was.step == .email ? .email : flow.step)
            makeRoom()
        } catch {
            Self.log.error("send: \(EmailSignUp.trace(error), privacy: .public)")
            // 上一次其实发出去了，只是回应丢在路上：人手里有验证码，带去填。
            if flow.cameAnyway(to: address, error, at: Date()) {
                moved(from: was.step == .email ? .email : flow.step)
                return makeRoom()
            }
            let old = flow
            flow.notSent(to: address, error, saying: app.loginMessage(for: error))
            makeRoom()
            guard flow.problem != nil, flow.problem != old.problem else { return }
            // 填邮箱那一屏没发出去，跳鼠只是不等了；填验证码那一屏看一眼报错。
            if flow.step == .email, flow.problem == .unfinished { pet?.check() } else { pet?.fail(isWrong: false, looking: flow.step == .code ? 1.2 : 0) }
            feelRefusal(isWrong: false)
            announce()
        }
    }

    /// 填满了、点了「重试」「继续」、按了键盘上的「继续」。
    func submit(app: AppModel) {
        guard let ask = flow.submit(password: password) else { return }
        waits()
        Task {
            await signIn(app: app) { try await app.signIn(email: ask.email, code: ask.code, password: ask.password) }
        }
    }

    /// 用密码登录。
    func signIn(app: AppModel) {
        guard let name = flow.signIn(password: password) else { return }
        waits()
        let password = password
        Task { await signIn(app: app) { try await app.login(identifier: name, password: password) } }
    }

    private func waits() {
        waitsSince = Date()
        pet?.wait()
    }

    private func signIn(app: AppModel, _ go: () async throws -> Void) async {
        let old = flow.step
        do {
            try await go()
            // 成功了：键盘收起，这一页让开（见 `LaunchFlow`）；一直是等着的样子，不跳回去。
            focused = nil
        } catch is SwitchDeclined {
            // 点了「取消」：回到填邮箱那一屏，邮箱留着。
            flow.declined()
            moved(from: old)
        } catch {
            Self.log.error("signIn: \(EmailSignUp.trace(error), privacy: .public)")
            let refusal = flow.refused(error, saying: app.loginMessage(for: error), at: Date()), isWrong = refusal == .wrong
            hasWrongPassword = isWrong && flow.step == .password
            if isWrong { isShown = false }
            if flow.step != old {
                moved(from: old, isWrong: isWrong)
            } else {
                pet?.fail(isWrong: isWrong, looking: old == .code ? 1.2 : 1.4)
            }
            guard refusal != .needsPassword else { return }
            feelRefusal(isWrong: isWrong)
            announce()
        }
    }

    /// 报错出来那一刻一下，和原来的登录页一样；在后台等到的不震，回来也不补。
    private func feelRefusal(isWrong: Bool) {
        if UIApplication.shared.applicationState != .background { Hand.play(.refused, share: isWrong ? 1 : HandFeel.softRefusal) }
    }

    /// 红字在框下面，旁白的焦点不在那儿，说一声。
    private func announce() {
        if let message { AccessibilityNotification.Announcement(message).post() }
    }

    // MARK: 点返回

    /// 该离开这几屏了回 false。
    func back() -> Bool {
        let old = flow.step
        guard flow.back() else { return false }
        moved(from: old)
        return true
    }

    func openPassword() {
        let old = flow.step
        flow.openPassword()
        moved(from: old)
    }

    // MARK: 说什么

    static let offline = "网络断开，请重试"

    var message: String? {
        switch flow.shown {
        case nil: nil
        case .unfinished: "这个邮箱不完整，检查一下"
        case .offline: Self.offline
        case .said(let text, _): text
        case .expired: "验证码已失效，请重新获取"
        case .wrong where flow.step == .proof: "密码不对"
        case .wrong: flow.isSpent ? "错了 \(EmailSignUp.limit) 次，这个验证码不能用了" : "验证码错误，请重新输入"
        }
    }

    // MARK: 截图

    /// 截图用：真的一步一步走到那一屏，不是另外摆的。
    init(pet: JerboaStage?, still screen: String) {
        self.pet = pet
        isCalm = false
        isStill = true
        pose(screen)
    }

    private func pose(_ screen: String) {
        let now = Date(), address = "anna@gmail.com"
        stillNow = now
        func fill(_ code: String) {
            _ = flow.enter("")
            _ = flow.enter(code)
            revealed = flow.code.count
        }
        func refuse(_ status: Int, _ code: String, saying text: String = "") {
            _ = flow.refused(CloudAPIError(statusCode: status, code: code), saying: text)
        }
        switch screen {
        case "signup": return
        case "signup-typo": return flow.type(email: "anna@gmial.com")
        case "signup-unfinished":
            flow.type(email: "anna@gmail")
            _ = flow.send(at: now)
            return
        default: flow.type(email: address)
        }
        if screen == "signup-email" { return }
        if screen.hasPrefix("signup-password") {
            flow.openPassword()
            isDropped = true
            password = "hello777"
            guard screen == "signup-password-wrong" else { return }
            _ = flow.signIn(password: password)
            refuse(401, "invalid_credentials", saying: "账户或密码不对")
            hasWrongPassword = true
            return
        }
        _ = flow.send(at: now)
        if screen == "signup-unsent" { return flow.notSent(to: address, URLError(.notConnectedToInternet), saying: "") }
        // 还能重新发送的那行停在 42 秒。
        flow.sent(to: address, resendAfter: 60, at: now.addingTimeInterval(-18))
        box = .cells
        // `signup-split-200`：点了发送、回来以后 200 毫秒，邮箱框正在分成六格。
        if screen.hasPrefix("signup-split-") {
            let time = (Double(screen.split(separator: "-").last ?? "") ?? 0) / 1000
            stillOpen = time < 0.15 ? 0 : UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.3, y: 1.2), endControlPoint: UnitPoint(x: 0.4, y: 1))
                .value(at: min(1, (time - 0.15) / 0.36))
            return
        }
        isApart = true
        switch screen {
        case "signup-code": fill("48")
        case "signup-wait":
            fill("481926")
            _ = flow.submit()
        case "signup-offline":
            fill("481926")
            _ = flow.submit()
            _ = flow.refused(URLError(.notConnectedToInternet), saying: "")
        case "signup-wrong", "signup-spent":
            for _ in 0..<(screen == "signup-wrong" ? 1 : EmailSignUp.limit) {
                fill("481920")
                _ = flow.submit()
                refuse(400, "invalid_email_code")
            }
        case "signup-proof", "signup-proof-wrong":
            fill("481926")
            _ = flow.submit()
            refuse(409, "password_required")
            box = .password
            isApart = false
            guard screen == "signup-proof-wrong" else { return }
            password = "hello777"
            _ = flow.submit(password: password)
            refuse(401, "invalid_credentials")
        default: break
        }
    }
}

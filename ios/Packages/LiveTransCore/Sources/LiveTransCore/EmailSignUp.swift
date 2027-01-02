import Foundation

/// 邮箱写全了没有，常见的域名有没有打错（注册页小样二，2026-12-31 Jason 定）。只在手机上看，不联网。
public enum EmailTypo {
    private static let domains = [
        "gmial.com": "gmail.com", "gmai.com": "gmail.com", "gamil.com": "gmail.com", "gmil.com": "gmail.com", "gmal.com": "gmail.com",
        "hotmial.com": "hotmail.com", "hotmai.com": "hotmail.com", "outlok.com": "outlook.com", "outloook.com": "outlook.com",
        "iclod.com": "icloud.com", "icoud.com": "icloud.com", "yaho.com": "yahoo.com",
    ]

    /// @ 前后都有字，后面有点，最后一个点后面还有字；中间没有空格。
    public static func isWhole(_ email: String) -> Bool {
        guard let (_, domain) = halves(email), let dot = domain.lastIndex(of: ".") else { return false }
        return dot != domain.startIndex && domain.index(after: dot) != domain.endIndex
    }

    /// 打错了就给改好的，没错是 nil。`.con` 先当 `.com` 看，再查域名。
    public static func fix(_ email: String) -> String? {
        guard let (name, domain) = halves(email) else { return nil }
        let typed = domain.lowercased()
        let ended = typed.hasSuffix(".con") ? String(typed.dropLast(4)) + ".com" : typed
        let right = domains[ended] ?? ended
        return right == typed ? nil : name + "@" + right
    }

    private static func halves(_ email: String) -> (name: String, domain: String)? {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty, !email.contains(where: \.isWhitespace) else { return nil }
        return (parts[0], parts[1])
    }
}

/// 用邮箱登录、注册的那几屏走到哪了（注册页甲，2026-12-30 Jason 定；样子照小样二，2026-12-31）。
///
/// 填邮箱 → 填 6 位验证码 → 进主界面；老账户的邮箱没验证过，中间多一屏补一次密码；没有邮箱的去「用密码登录」。
/// 这里只记走到哪、报什么错，不联网，也不打印任何东西。
public struct EmailSignUp: Equatable, Sendable {
    public enum Step: CaseIterable, Sendable { case email, code, proof, password }

    public enum Problem: Equatable, Sendable {
        /// 邮箱没写全。
        case unfinished
        /// 验证码不对；补密码那一屏是密码不对。
        case wrong
        /// 这个验证码再交也没有用，只能重新发送：过了有效期；或者上一次交没等到结果，再交就不行了，多半那次已经成功、用掉了。只在 `shown` 里出现。
        case expired
        /// 没网、断线。服务器一直不回的不算，那是 `said`，和没网分开说。
        case offline
        /// 别的（超时、账户停用、太频繁、服务忙），照现有的那几句写；带英文码的换成 `words`。
        case said(String, canRetry: Bool)
    }

    public static let length = 6
    /// 一个验证码最多试几次，和服务器一样。
    public static let limit = 5

    public private(set) var step = Step.email
    public private(set) var email = ""
    public private(set) var code = ""
    /// 正在等服务器。重新发送不算，那时还能接着填。
    public private(set) var isBusy = false
    public private(set) var isResending = false
    public private(set) var problem: Problem?
    /// 手上的验证码不能用了：重新发送时服务器说信没发出去，它已经把旧的作废了；或者过期了、已经用掉了（`expired`）。记着这句，直到真的发成功。
    private var voided: Problem?
    /// 该写出来的那一句。旧验证码作废以后，填验证码那屏不打字、打字、填错都还是 `voided` 那句，不能再说「已发到」。
    public var shown: Problem? {
        guard step == .code, let voided, problem == nil || problem == .wrong else { return problem }
        return voided
    }
    /// 交过、没等到结果的验证码：服务器可能已经收下、用掉了。
    private var unclear: Set<String> = []
    /// 服务器明确说过不对的。
    private var refuted: Set<String> = []
    /// 这个验证码错了几次，密码不对也算。
    public private(set) var tries = 0
    /// 验证码发到了哪。
    public private(set) var sentTo: String?
    /// 什么时候能重新发送。按钟点算，切到邮件再回来不会停。
    public private(set) var resendAt: Date?
    private var wait = 60.0
    /// 手上的验证码什么时候失效，从发到手那刻算，也按钟点。nil 是不知道。
    private var expiresAt: Date?
    /// 点了「发送验证码」，正在等的是哪个邮箱。
    private var asked: String?
    /// 每个邮箱最近一次是什么时候问的；没等到回应的那次是什么时候问的。
    private var askedAt: [String: Date] = [:]
    private var lostAt: [String: Date] = [:]

    public init() {}

    public var address: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var isSpent: Bool { tries >= Self.limit }
    /// 没交上去的那个验证码可以原样再交一次。已经作废的不行，只能重新发送。
    public var canRetry: Bool {
        guard step == .code, voided == nil, !isBusy, code.count == Self.length, !isSpent else { return false }
        switch problem {
        case .offline, .said(_, canRetry: true): return true
        default: return false
        }
    }

    // MARK: 填邮箱

    public mutating func type(email text: String) {
        guard !isBusy, step == .email || step == .password, text != email else { return }
        email = text
        problem = nil
    }

    /// 域名像是打错了：改好的那个。
    public var suggestion: String? { step == .email && !isBusy && problem == nil ? EmailTypo.fix(address) : nil }

    public mutating func takeSuggestion() {
        if let suggestion { email = suggestion }
    }

    public enum Send: Equatable, Sendable {
        /// 请服务器发到这里。
        case ask(String)
        /// 刚发过，还没到能重发的时候：不再发，直接回去填。
        case turn
        case nothing
    }

    public mutating func send(at now: Date) -> Send {
        guard step == .email, !isBusy, !address.isEmpty else { return .nothing }
        problem = nil
        guard EmailTypo.isWhole(address) else {
            problem = .unfinished
            return .nothing
        }
        if sentTo?.lowercased() == address.lowercased(), secondsLeft(at: now) > 0 {
            openCode()
            return .turn
        }
        isBusy = true
        asked = address
        askedAt[address.lowercased()] = now
        return .ask(address)
    }

    /// 发出去了。点「发送验证码」等着的就到下一屏；重新发送的留在原地，那时可能已经退回去改邮箱了，不能把人带走。
    /// `lastsFor`：服务器说的有效期，单位是秒；没说就不判断过没过期。
    public mutating func sent(to address: String, resendAfter seconds: Int, lastsFor: Int? = nil, at now: Date) {
        let isAwaited = address == asked
        guard isAwaited || address == sentTo else { return }
        lostAt[address.lowercased()] = nil
        sentTo = address
        voided = nil
        unclear = []
        refuted = []
        tries = 0
        wait = Double(max(0, seconds))
        resendAt = now.addingTimeInterval(wait)
        expiresAt = lastsFor.flatMap { $0 > 0 ? now.addingTimeInterval(Double($0)) : nil }
        // 换了邮箱的，前一个邮箱那次重新发送也不用再等：它晚到了不算，没有别的地方会收尾。
        isResending = false
        if isAwaited {
            asked = nil
            isBusy = false
            openCode()
        } else if step == .code, !isBusy, !canRetry {
            // 等的时候填了旧的、错了：格子空出来填新的。没交上去、还能「重试」的可能就是新的，留着。
            if problem != nil { dropFull() }
            problem = nil
        }
    }

    /// 没发出去。
    public mutating func notSent(to address: String, _ error: Error, saying message: String) {
        recordLoss(to: address.lowercased(), error)
        // 服务器看得更严：我们觉得写全了，它不认。
        let reason = (error as? CloudAPIError)?.statusCode == 400 ? Problem.unfinished : Self.problem(error, Self.words(for: error) ?? message)
        // 只认这一个码：没网、超时的时候服务器可能根本没收到，旧的那个也许还能用。
        if address == sentTo, (error as? CloudAPIError)?.code == "email_delivery_failed" { voided = reason }
        // 没等到结果：服务器可能已经换了新的，旧的那个时间不能再拿来算。
        if address == sentTo, Self.isUnclear(error) { expiresAt = nil }
        if address == asked {
            asked = nil
            isBusy = false
            problem = reason
        } else if address == sentTo {
            // 马上可以再点一次。
            isResending = false
            resendAt = nil
            if step == .code, !isBusy {
                if problem == .wrong { dropFull() }
                problem = reason
            }
        }
    }

    /// 服务器隔多久才肯再发一封。
    private static let pause = 60.0

    /// 上一次问没等到回应，再问，服务器说太频繁：那封其实已经发出去了。是的话当作发到了，回 true。
    /// 凭据是服务器说的还要等几秒：倒推回去，那封正好是没等到回应的那次问了以后才发的。推不出来就不算。
    public mutating func cameAnyway(to address: String, _ error: Error, at now: Date) -> Bool {
        guard let error = error as? CloudAPIError, error.statusCode == 429, let seconds = error.retryAfter,
              (1...Int(Self.pause)).contains(seconds), let lost = lostAt[address.lowercased()] else { return false }
        let sentAfter = now.addingTimeInterval(Double(seconds) - Self.pause).timeIntervalSince(lost)
        guard (0..<Self.pause).contains(sentAfter) else { return false }
        sent(to: address, resendAfter: seconds, at: now)
        return true
    }

    /// 没等到回应的记下来，连着几次记最早的；中间断网的不影响。服务器说清楚了就忘掉。
    private mutating func recordLoss(to address: String, _ error: Error) {
        let answer = error as? CloudAPIError
        if answer?.statusCode == 429 || answer?.code == "email_delivery_failed" {
            lostAt[address] = nil
        } else if Self.isUnclear(error), let asked = askedAt[address] {
            if let first = lostAt[address], asked.timeIntervalSince(first) < Self.pause { return }
            lostAt[address] = asked
        }
    }

    // MARK: 填验证码

    public enum Entry: Equatable, Sendable {
        case ignored, typed, erased
        /// 一次填进来好几位（系统从邮件里填、粘贴）：从第几格开始依次出现。
        case filled(from: Int)
    }

    /// 框里现在的字是 `text`。只认数字；格子红着、没网的时候再填，先清空。
    public mutating func enter(_ text: String) -> Entry {
        guard step == .code, !isBusy, !isSpent else { return .ignored }
        let next = text.compactMap(\.wholeNumberValue).filter { (0...9).contains($0) }.map(String.init).joined()
        let old = code
        guard next != old else { return .ignored }
        if next.count < old.count {
            code = problem == .wrong ? "" : next
            problem = nil
            return .erased
        }
        // 接在后面的是新打的；整个换掉的、一次来了 6 位的，是系统填的。
        let added = next.hasPrefix(old) ? String(next.dropFirst(old.count)) : next
        let kept = problem == nil && next.hasPrefix(old) && added.count < Self.length ? old : ""
        let filled = String((kept + added).prefix(Self.length))
        guard filled != old else { return .ignored }
        code = filled
        problem = nil
        return code.count - kept.count > 1 ? .filled(from: kept.count) : .typed
    }

    /// 「重新发送」：清空，马上从头数。
    public mutating func resend(at now: Date) -> String? {
        guard step == .code, !isBusy, !isResending, let sentTo, secondsLeft(at: now) == 0 else { return nil }
        isResending = true
        askedAt[sentTo.lowercased()] = now
        code = ""
        problem = nil
        wait = 60
        resendAt = now.addingTimeInterval(wait)
        return sentTo
    }

    public func secondsLeft(at now: Date) -> Int {
        guard let resendAt else { return 0 }
        return Int(min(wait, max(0, resendAt.timeIntervalSince(now))).rounded(.up))
    }

    /// 格子下面那一行。
    public enum Line: Equatable, Sendable { case signingIn, nothing, wait(Int), resend }

    public func line(secondsLeft: Int) -> Line {
        if isBusy { return .signingIn }
        if canRetry { return .nothing }
        return secondsLeft > 0 ? .wait(secondsLeft) : .resend
    }

    // MARK: 交上去

    public struct Ask: Equatable, Sendable {
        public let email, code: String
        public let password: String?
    }

    /// 填满了、点了「重试」、补好了密码。
    public mutating func submit(password: String? = nil) -> Ask? {
        guard !isBusy, let sentTo, code.count == Self.length, !isSpent, step == .code || step == .proof && password?.isEmpty == false else { return nil }
        isBusy = true
        problem = nil
        return Ask(email: sentTo, code: code, password: step == .proof ? password : nil)
    }

    /// 用密码登录那一屏点了「登录」。
    public mutating func signIn(password: String) -> String? {
        guard step == .password, !isBusy, !address.isEmpty, !password.isEmpty else { return nil }
        isBusy = true
        problem = nil
        return address
    }

    /// 又点进框里、又打字了：报错那行收起来。验证码那六格要等真的填了才变。
    public mutating func touch() {
        if step != .code, !isBusy { problem = nil }
    }

    public enum Refusal: Equatable, Sendable {
        /// 这个邮箱以前用密码注册过，要补一次密码。不算错。
        case needsPassword
        case wrong, other
    }

    /// `now`：什么时候等到这个回答的，用来看验证码过没过期。
    public mutating func refused(_ error: Error, saying message: String, at now: Date? = nil) -> Refusal {
        isBusy = false
        switch (error as? CloudAPIError)?.code ?? "" {
        case _ where step == .password:
            // 用密码登录那一屏照现在的那句写。
            problem = Self.problem(error, message)
            return (error as? CloudAPIError)?.isWrongPassword == true ? .wrong : .other
        case "password_required" where step == .code:
            unclear.remove(code)
            step = .proof
            return .needsPassword
        case "invalid_email_code":
            tries += 1
            problem = .wrong
            if unclear.contains(code) || isOver(at: now) {
                // 信没发出去的那次旧的肯定作废了，那句更要紧。
                if voided == nil { voided = .expired }
            } else {
                refuted.insert(code)
                if voided == .expired { voided = nil }
            }
            // 补密码的时候验证码过期了：回去重新要一个。
            if step == .proof { returnToCode() }
            return .wrong
        case "invalid_credentials" where step == .proof:
            unclear.remove(code)
            tries += 1
            problem = .wrong
            if isSpent { returnToCode() }
            return .wrong
        default:
            if Self.isUnclear(error), !refuted.contains(code) { unclear.insert(code) }
            problem = Self.problem(error, Self.words(for: error) ?? message)
            return .other
        }
    }

    /// 换账户的提示上点了「取消」：验证码已经用掉了，回到填邮箱那一屏，邮箱留着。
    public mutating func declined() {
        isBusy = false
        step = .email
        code = ""
        problem = nil
        forgetCode()
    }

    // MARK: 换屏

    /// 没有邮箱的老账户、管理员：用密码登录。
    public mutating func openPassword() {
        guard step == .email, !isBusy else { return }
        step = .password
        problem = nil
    }

    /// 点了返回。回 false 是该离开这几屏了；正在等服务器时先不能退。
    public mutating func back() -> Bool {
        guard !isBusy else { return true }
        guard step != .email else { return false }
        step = .email
        code = ""
        problem = nil
        return true
    }

    /// 过了有效期。正在重新发送时说不清交的是旧的还是新的，不算。
    private func isOver(at now: Date?) -> Bool {
        guard let now, let expiresAt, !isResending else { return false }
        return now >= expiresAt
    }

    private mutating func openCode() {
        step = .code
        code = ""
        problem = isSpent ? .wrong : nil
    }

    /// 六格都占着、这个又不能再交了：空出来。
    private mutating func dropFull() {
        if code.count == Self.length { code = "" }
    }

    private mutating func returnToCode() {
        step = .code
        code = ""
    }

    private mutating func forgetCode() {
        sentTo = nil
        voided = nil
        unclear = []
        refuted = []
        isResending = false
        resendAt = nil
        expiresAt = nil
        tries = 0
    }

    private static func problem(_ error: Error, _ message: String) -> Problem {
        if let error = error as? URLError, error.code != .timedOut { return .offline }
        guard let error = error as? CloudAPIError else { return .said(message, canRetry: true) }
        switch error.code {
        // 没开放，再交也一样。
        case closed: return .said(message, canRetry: false)
        // 建账户时和别人撞上了，服务器整个退回去，验证码没用掉：同一个可以再交。
        case "conflict": return .said(message, canRetry: true)
        default: return .said(message, canRetry: CloudAPIError.isBusyOrOffline(error))
        }
    }

    private static let closed = "email_sign_in_not_enabled"

    /// 填邮箱、填验证码、补密码这三屏自己的说法，不带英文码（2027-01-01 Ralph 定）。nil 照原来的那句。
    /// 别处还用 `CloudAPIError.userMessage`：胶囊按那句认是哪一种，不能跟着改。
    private static func words(for error: Error) -> String? {
        guard let error = error as? CloudAPIError else { return nil }
        switch error.code {
        case closed: return "邮箱注册暂未开放，请使用 Apple 账户登录"
        case "invalid_request": return "输入信息有误，请检查后重新提交"
        case "conflict": return "操作未完成，请重试"
        case "email_delivery_failed": return nil
        default: return error.statusCode >= 500 ? "服务暂时不可用，请稍后重试" : nil
        }
    }

    /// 交上去了没有、成没成，手机这边不知道。根本没连上的、服务器明确回绝的都不算。
    private static func isUnclear(_ error: Error) -> Bool {
        if let error = error as? CloudAPIError { return error.statusCode >= 500 && error.code != closed }
        guard let error = error as? URLError else { return true }
        let neverSent: Set<URLError.Code> = [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost]
        return !neverSent.contains(error.code)
    }

    /// 写进日志的那一句：只有状态和错误码，没有邮箱、验证码、密码。页面上不显示。
    public static func trace(_ error: Error) -> String {
        if let error = error as? CloudAPIError { return "\(error.statusCode) \(error.code)" }
        if let error = error as? URLError { return "URLError \(error.code.rawValue)" }
        // 这里有个自己的 `type(email:)`，不写 `Swift.` 会被它挡住。
        return String(describing: Swift.type(of: error))
    }
}

/// 六格在哪、多大（小样二的数，宽 370 时一样）。并着的时候正好拼成一个邮箱框。
public enum CodeCells {
    public static let height = 60.0, joinedHeight = 52.0

    public static func frame(_ index: Int, in width: Double, isJoined: Bool) -> (x: Double, width: Double, height: Double) {
        let count = Double(EmailSignUp.length)
        if isJoined { return (width / count * Double(index), width / count, joinedHeight) }
        let each = width * 54.2 / 370
        return ((width - each) / (count - 1) * Double(index), each, height)
    }

    public static func center(_ index: Int, in width: Double) -> Double {
        let spot = frame(index, in: width, isJoined: false)
        return spot.x + spot.width / 2
    }

    /// 等登录时光从左往右扫：1.1 秒一轮，每格晚 0.09 秒，暗的时候 0.4。
    public static func glow(_ index: Int, at time: Double) -> Double {
        let own = time - Double(index) * 0.09
        guard own >= 0 else { return 1 }
        let p = own.truncatingRemainder(dividingBy: 1.1) / 1.1
        let part = p < 0.25 ? p / 0.25 : p < 0.6 ? (0.6 - p) / 0.35 : 0
        return 0.4 + 0.6 * part * part * (3 - 2 * part)
    }
}

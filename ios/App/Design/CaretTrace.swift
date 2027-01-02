import UIKit
import LiveTransCore

#if DEBUG
/// 只给界面测试看（`-LTCaretLog YES`）：登录页的光标每次给了哪一格、从哪一格收走，第几毫秒，谁叫的。读屏元素 debug.caret，
/// 每一笔是「什么事@毫秒@哪一格@谁」；最近几次收走时的调用栈在它的名字里。框里的字一个都不记。
///
/// 什么事：接（光标到了这一格）、不接（系统没答应）、放（收走了）、不放；写有、写空（这一格把 `focused` 写成自己、写成空的，
/// 「没写」是本来就不用写）；更要、更不要（`updateUIView` 看到的变了，后面跟着它看到的是哪一格）；
/// 卡（主线程这么多毫秒没动）、全停（连一个什么都不做的后台线程也没动，是整个 App 或者整台电脑停了）；弹、落（键盘）；前台、后台、失活、回来；窗口、失窗口；
/// 钟（开始记的那一刻是 1970 年起的第几秒，好和电脑上的记录对）。
/// 谁：要光标（`takeFocus`）、更新收（`updateUIView` 里那句）、收键盘（`Keyboard.drop`）、换格（别的一格接走的）、
/// 外面（都不是，手指点的、系统自己做的；看调用栈）。
///
/// `-LTCaretStall 7`：手指每次把光标点进密码框，主线程停 7 秒，停的地方轮着来：点之前、两格之间、刚拿到、拿到后的下一拍。
/// `-LTCaretPlace 2`：不轮，只停在第几处（从 0 数，2 是刚拿到）。`-LTCaretBox 验证码,补密码`：改成管这几格，不管是谁要的光标。
@MainActor final class CaretTrace: NSObject {
    static let shared = CaretTrace()
    static let isOn = UserDefaults.standard.bool(forKey: "LTCaretLog")
    private static let stall = UserDefaults.standard.double(forKey: "LTCaretStall")
    private static let fixed = UserDefaults.standard.object(forKey: "LTCaretPlace") == nil ? nil : UserDefaults.standard.integer(forKey: "LTCaretPlace")
    private static let boxes: [String] = (UserDefaults.standard.string(forKey: "LTCaretBox") ?? "").split(separator: ",").map(String.init)
    private static let places = ["点之前", "两格之间", "刚拿到", "下一拍"]

    private let spot = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    private var beats: [String] = []
    private var stacks: [String] = []
    private var isWatching = false
    private var lastTick: TimeInterval = 0
    /// 现在是谁在要、谁在收。
    private var asker: String?
    /// 正在接光标的是哪一格：这中间别的格放手，是给它让的。
    private var taker: String?
    private var turns = 0

    // MARK: 谁叫的

    @discardableResult static func by<T>(_ who: String, _ go: () -> T) -> T {
        guard isOn else { return go() }
        let old = shared.asker
        shared.asker = who
        defer { shared.asker = old }
        return go()
    }

    static func takes(_ view: UITextField, _ go: () -> Bool) -> Bool {
        guard isOn else { return go() }
        return shared.take(view, go)
    }

    static func gives(_ view: UITextField, _ go: () -> Bool) -> Bool {
        guard isOn else { return go() }
        return shared.give(view, go)
    }

    private func take(_ view: UITextField, _ go: () -> Bool) -> Bool {
        watch()
        let box = Self.name(view), who = asker ?? "外面"
        guard !view.isFirstResponder else { return go() }
        let old = taker
        taker = box
        // 不另外写就只管手指点进密码框的那几次。
        let isOurs = Self.boxes.isEmpty ? asker == nil && box == "密码" : Self.boxes.contains(box)
        let isStalled = Self.stall > 0 && isOurs
        if isStalled { turns += 1 }
        stop(0, isStalled)
        let isTaken = go()
        taker = old
        add(isTaken ? "接" : "不接", box, who)
        stop(2, isStalled && isTaken)
        if isStalled, isTaken { DispatchQueue.main.async { self.stop(3, true) } }
        return isTaken
    }

    private func give(_ view: UITextField, _ go: () -> Bool) -> Bool {
        let box = Self.name(view), isHeld = view.isFirstResponder
        let who = asker == "更新收" || asker == "收键盘" ? asker ?? "" : taker != nil ? "换格" : "外面"
        let isGiven = go()
        guard isHeld else { return isGiven }
        add(isGiven ? "放" : "不放", box, who)
        keep("\(isGiven ? "放" : "不放") \(box) \(who)")
        if isGiven, taker == "密码" { stop(1, Self.stall > 0 && asker == nil) }
        return isGiven
    }

    /// `place`：停在哪一处。这一次轮不到就不停。
    private func stop(_ place: Int, _ isStalled: Bool) {
        guard isStalled, Self.fixed ?? ((turns - 1) % Self.places.count) == place else { return }
        add("停", Self.places[place], "测试")
        Thread.sleep(forTimeInterval: Self.stall)
        add("停完", Self.places[place], "测试")
    }

    // MARK: 记

    static func note(_ what: String, _ view: UITextField, _ who: String) {
        guard isOn else { return }
        shared.add(what, name(view), who)
    }

    static func name(_ field: JerboaScene.Field?) -> String {
        switch field {
        case nil: "空"
        case .name: "账户"
        case .password: "密码"
        case .code: "验证码"
        }
    }

    private static func name(_ view: UITextField) -> String {
        if view.accessibilityIdentifier == "signup.proof" { return "补密码" }
        if view is CodeTextField { return "验证码" }
        return view.textContentType == .password ? "密码" : "账户"
    }

    private func add(_ what: String, _ box: String, _ who: String, at time: TimeInterval = CACurrentMediaTime()) {
        watch()
        beats.append("\(what)@\(Int(time * 1000))@\(box)@\(who)")
        if spot.window == nil, let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first {
            spot.isAccessibilityElement = true
            spot.accessibilityIdentifier = "debug.caret"
            spot.isUserInteractionEnabled = false
            window.addSubview(spot)
        }
        spot.accessibilityValue = beats.joined(separator: " ")
    }

    /// 光标是从哪里被收走的：只留函数名，最近两次。
    private func keep(_ title: String) {
        let lines: [String] = Thread.callStackSymbols.dropFirst(3).prefix(28).map { line in
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).dropFirst().map(String.init)
            guard let module = parts.first, parts.count > 2 else { return String(line.prefix(90)) }
            return "\(module) \(parts.dropFirst(2).joined(separator: " ").prefix(100))"
        }
        stacks.append(title + "\n" + lines.joined(separator: "\n"))
        stacks = Array(stacks.suffix(2))
        spot.accessibilityLabel = stacks.joined(separator: "\n\n")
    }

    // MARK: 卡了多久、键盘、前后台

    private func watch() {
        guard !isWatching else { return }
        isWatching = true
        lastTick = CACurrentMediaTime()
        add("钟", "\(Int(Date().timeIntervalSince1970))", "时间")
        let timer = Timer(timeInterval: 0.1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        let thread = Thread {
            var last = CACurrentMediaTime()
            while true {
                Thread.sleep(forTimeInterval: 0.1)
                let now = CACurrentMediaTime(), gap = now - last, from = last
                last = now
                guard gap > 0.5 else { continue }
                DispatchQueue.main.async { CaretTrace.shared.add("全停", "\(Int(gap * 1000))", "电脑", at: from) }
            }
        }
        // 这个名字故意写长：太短的字程序里不单独存，查正式包里有没有这一段就查不出来。
        thread.name = "caret-watch-for-tests"
        thread.start()
        let center = NotificationCenter.default
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillHideNotification, UIApplication.willResignActiveNotification,
                     UIApplication.didBecomeActiveNotification, UIApplication.didEnterBackgroundNotification, UIApplication.willEnterForegroundNotification,
                     UIWindow.didBecomeKeyNotification, UIWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(heard), name: name, object: nil)
        }
    }

    @objc private func tick() {
        let now = CACurrentMediaTime(), gap = now - lastTick, from = lastTick
        lastTick = now
        if gap > 0.5 { add("卡", "\(Int(gap * 1000))", "主线程", at: from) }
    }

    @objc private func heard(_ notification: Notification) {
        switch notification.name {
        case UIResponder.keyboardWillShowNotification:
            let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
            add("弹", "\(Int(frame.height))", "键盘")
        case UIResponder.keyboardWillHideNotification: add("落", "0", "键盘")
        case UIApplication.willResignActiveNotification: add("失活", "App", "系统")
        case UIApplication.didBecomeActiveNotification: add("回来", "App", "系统")
        case UIApplication.didEnterBackgroundNotification: add("后台", "App", "系统")
        case UIApplication.willEnterForegroundNotification: add("前台", "App", "系统")
        case UIWindow.didBecomeKeyNotification: add("窗口", Self.kind(notification.object), "系统")
        default: add("失窗口", Self.kind(notification.object), "系统")
        }
    }

    private static func kind(_ object: Any?) -> String { object.map { String(describing: type(of: $0)) } ?? "没有" }
}
#else
/// 正式包里什么都不做。
@MainActor enum CaretTrace {
    @discardableResult @inline(__always) static func by<T>(_ who: String, _ go: () -> T) -> T { go() }
    @inline(__always) static func takes(_ view: UITextField, _ go: () -> Bool) -> Bool { go() }
    @inline(__always) static func gives(_ view: UITextField, _ go: () -> Bool) -> Bool { go() }
}
#endif

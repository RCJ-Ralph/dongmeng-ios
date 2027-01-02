import SwiftUI
import UIKit
import LiveTransCore

/// 登录页的一格。用系统的 UITextField：切换看不看密码时光标、键盘、字都不丢，还读得到光标在哪（跳鼠要看）。
struct LoginField: UIViewRepresentable {
    let field: JerboaScene.Field
    let placeholder: String
    @Binding var text: String
    @Binding var focused: JerboaScene.Field?
    /// 密码显示着。
    var isShown = false
    /// 右边留多少给看密码的键。
    var trailing: CGFloat = 18
    /// 键盘右下角那枚键、系统按什么来填；nil 照这一格原来的。
    var returnKey: UIReturnKeyType?
    var content: UITextContentType?
    /// 正在等服务器：先不能改字。
    var isLocked = false
    /// 给界面测试认的：注册页有两格密码，名字一样。
    var mark: String?
    var onReturn: () -> Void
    /// 光标在屏幕哪里。
    var onCaret: (CGPoint) -> Void
    /// 切走 App，已经自动盖回去了。
    var onCover: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> LoginTextField {
        let view = LoginTextField()
        let isPassword = field == .password
        view.isSecureTextEntry = isPassword
        view.textContentType = isPassword ? .password : .username
        view.keyboardType = isPassword ? .default : .emailAddress
        view.returnKeyType = isPassword ? .go : .next
        view.autocapitalizationType = .none
        view.autocorrectionType = .no
        view.spellCheckingType = .no
        // 密码显示着的时候也不许系统替他改字。
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.font = .systemFont(ofSize: 17)
        view.textColor = UIColor(LT.Color.text)
        view.tintColor = UIColor(LT.Color.accent)
        view.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: UIColor(LT.Color.placeholder)])
        // 打了字以后提示就没了，旁白还要知道这是哪一格。
        view.accessibilityLabel = placeholder
        view.accessibilityIdentifier = mark
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.delegate = context.coordinator
        view.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        view.onCover = { [weak coordinator = context.coordinator] in coordinator?.parent.onCover() }
        return view
    }

    func updateUIView(_ view: LoginTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        view.trailing = trailing
        view.isLocked = isLocked
        adapt(view)
        if view.text ?? "" != text { view.text = text }
        let isCovered = field == .password && view.cover(!isShown)
        let wants = focused == field
        guard wants != coordinator.wants else { return }
        coordinator.wants = wants
        #if DEBUG
        CaretTrace.note(wants ? "更要" : "更不要", view, CaretTrace.name(focused))
        #endif
        view.focusesOnArrival = false
        view.stopAsking()
        if !wants {
            if focused == nil, view.isFirstResponder { CaretKeep.shared.ends { CaretTrace.by("更新收") { view.resignFirstResponder() } } }
        } else if view.window == nil {
            view.focusesOnArrival = true
        } else if !view.isFirstResponder {
            view.takeFocus(keepsText: isCovered)
        }
    }

    /// 注册页的邮箱框换屏时留着不动，只换提示和键盘。
    private func adapt(_ view: LoginTextField) {
        if view.accessibilityLabel != placeholder {
            view.accessibilityLabel = placeholder
            view.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: UIColor(LT.Color.placeholder)])
        }
        var isNew = false
        if let returnKey, view.returnKeyType != returnKey {
            view.returnKeyType = returnKey
            isNew = true
        }
        if let content, view.textContentType != content {
            view.textContentType = content
            isNew = true
        }
        if isNew, view.isFirstResponder { view.reloadInputViews() }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LoginTextField, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 200, height: 52))
    }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: LoginField
        var wants = false

        init(_ parent: LoginField) { self.parent = parent }

        @objc func changed(_ view: UITextField) {
            let now = view.text ?? ""
            if parent.text != now { parent.text = now }
            report(view)
        }

        func textFieldDidBeginEditing(_ view: UITextField) {
            #if DEBUG
            CaretTrace.note("写有", view, parent.focused != parent.field ? "写了" : "没写")
            #endif
            if parent.focused != parent.field { parent.focused = parent.field }
            report(view)
        }

        func textFieldDidEndEditing(_ view: UITextField) {
            #if DEBUG
            CaretTrace.note("写空", view, parent.focused == parent.field ? "写了" : "没写")
            #endif
            if parent.focused == parent.field { parent.focused = nil }
        }

        func textFieldDidChangeSelection(_ view: UITextField) { report(view) }

        func textField(_ view: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            !parent.isLocked || (view as? LoginTextField)?.isKeeping == true
        }

        func textFieldShouldReturn(_ view: UITextField) -> Bool {
            parent.onReturn()
            return false
        }

        /// 字刚变时框里还没往左挪，等这一轮排完再量。
        private func report(_ view: UITextField) {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view, view.window != nil, view.isFirstResponder, let end = view.selectedTextRange?.end else { return }
                let caret = view.caretRect(for: end), x = min(max(caret.midX, 0), view.bounds.maxX)
                guard x.isFinite else { return }
                self.parent.onCaret(view.convert(CGPoint(x: x, y: view.bounds.midY), to: nil))
            }
        }
    }
}

final class LoginTextField: UITextField {
    var trailing: CGFloat = 18 { didSet { if trailing != oldValue { setNeedsLayout() } } }
    /// 刚放上屏幕就要打字。
    var focusesOnArrival = false
    var onCover: () -> Void = {}
    /// 正在等服务器，先不能改字。
    var isLocked = false
    /// 要打字，系统还没答应，隔一会儿再要一次。
    private var asking: Task<Void, Never>?
    /// 系统没答应过几次，给界面测试看。
    private(set) var refusals = 0
    /// 正在把原来的字重新放一遍，不是在打字。
    private(set) var isKeeping = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(self, selector: #selector(leavesApp), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, focusesOnArrival else { return }
        focusesOnArrival = false
        takeFocus(keepsText: false)
    }

    /// 弹键盘。系统有时候这一刻不答应（`becomeFirstResponder` 回 false）：每 0.1 秒再要一次，最多 2 秒；
    /// 途中不要了、离开屏幕了就停。
    func takeFocus(keepsText: Bool) {
        stopAsking()
        if CaretTrace.by("要光标", { becomeFirstResponder() }) {
            if keepsText { keepText() }
            return
        }
        refusals += 1
        asking = Task { @MainActor [weak self] in
            for _ in 0..<20 {
                guard (try? await Task.sleep(for: .milliseconds(100))) != nil, !Task.isCancelled, let self, self.window != nil else { return }
                if isFirstResponder { return }
                if CaretTrace.by("要光标", { self.becomeFirstResponder() }) {
                    if keepsText { keepText() }
                    return
                }
                refusals += 1
            }
        }
    }

    func stopAsking() {
        asking?.cancel()
        asking = nil
    }

    // 谁来要光标、谁把它收走，都从这两处过：测试时记一笔；刚拿到就卡住、被系统收走的那一次不放（`CaretKeep`）。
    @discardableResult override func becomeFirstResponder() -> Bool {
        CaretTrace.takes(self) { CaretKeep.shared.takes(self) { super.becomeFirstResponder() } }
    }

    @discardableResult override func resignFirstResponder() -> Bool {
        CaretTrace.gives(self) { CaretKeep.shared.gives(self) { super.resignFirstResponder() } }
    }

    private func inner(_ bounds: CGRect) -> CGRect { bounds.inset(by: UIEdgeInsets(top: 0, left: 18, bottom: 0, right: trailing)) }
    override func textRect(forBounds bounds: CGRect) -> CGRect { inner(bounds) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { inner(bounds) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { inner(bounds) }

    /// 切走 App：马上盖回去，多任务里的那张图也看不到密码（2026-12-30 Jason 定）。
    @objc private func leavesApp() {
        guard textContentType == .password, !isSecureTextEntry else { return }
        cover(true)
        onCover()
    }

    /// 盖住或者显示密码；真的换了回 true。
    @discardableResult func cover(_ covers: Bool) -> Bool {
        guard isSecureTextEntry != covers else { return false }
        let place = selectedTextRange.map { offset(from: beginningOfDocument, to: $0.end) }
        isSecureTextEntry = covers
        if covers, isFirstResponder { keepText() }
        // 换了以后光标还在原来那个字后面。
        if let place, let spot = position(from: beginningOfDocument, offset: place) { selectedTextRange = textRange(from: spot, to: spot) }
        return true
    }

    /// 系统会在盖回去以后第一次打字时把整格清空：重新放一遍，就不清了。
    func keepText() {
        guard isSecureTextEntry, let kept = text, !kept.isEmpty else { return }
        isKeeping = true
        defer { isKeeping = false }
        text = nil
        insertText(kept)
    }
}

/// 填验证码：盖在六格上面，自己不显示字和光标，格子另外画。系统从邮件里认出来的 6 位会出现在键盘上面，点一下就填进来。
struct CodeField: UIViewRepresentable {
    /// 现在认的是哪几位。
    let code: String
    @Binding var focused: JerboaScene.Field?
    /// 框里的字变了；回来的是认下的那几位。
    var onEnter: (String) -> String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> CodeTextField {
        let view = CodeTextField()
        view.textContentType = .oneTimeCode
        view.keyboardType = .numberPad
        view.autocorrectionType = .no
        view.textColor = .clear
        view.tintColor = .clear
        view.accessibilityLabel = "\(EmailSignUp.length) 位验证码"
        view.accessibilityIdentifier = "signup.code"
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.delegate = context.coordinator
        view.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return view
    }

    func updateUIView(_ view: CodeTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if view.text ?? "" != code { view.text = code }
        let wants = focused == .code
        guard wants != coordinator.wants else { return }
        coordinator.wants = wants
        if wants {
            CaretTrace.by("要光标") { view.becomeFirstResponder() }
        } else if focused == nil, view.isFirstResponder {
            CaretKeep.shared.ends { CaretTrace.by("更新收") { view.resignFirstResponder() } }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: CodeTextField, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 200, height: 60))
    }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: CodeField
        var wants = false

        init(_ parent: CodeField) { self.parent = parent }

        @objc func changed(_ view: UITextField) {
            let kept = parent.onEnter(view.text ?? "")
            if view.text ?? "" != kept { view.text = kept }
        }

        func textFieldDidBeginEditing(_ view: UITextField) {
            if parent.focused != .code { parent.focused = .code }
        }

        func textFieldDidEndEditing(_ view: UITextField) {
            if parent.focused == .code { parent.focused = nil }
        }
    }
}

final class CodeTextField: UITextField {
    /// 旁白只说填了几位，不念出来。
    override var accessibilityValue: String? {
        get { "已填 \(text?.count ?? 0) 位" }
        set {}
    }

    @discardableResult override func becomeFirstResponder() -> Bool {
        CaretTrace.takes(self) { CaretKeep.shared.takes(self) { super.becomeFirstResponder() } }
    }

    @discardableResult override func resignFirstResponder() -> Bool {
        CaretTrace.gives(self) { CaretKeep.shared.gives(self) { super.resignFirstResponder() } }
    }

    // 光标总在最后一位后面，点哪格都一样。
    override func closestPosition(to point: CGPoint) -> UITextPosition? { endOfDocument }
    override func caretRect(for position: UITextPosition) -> CGRect { .zero }
    override func selectionRects(for range: UITextRange) -> [UITextSelectionRect] { [] }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        action == #selector(UIResponderStandardEditActions.paste(_:)) && super.canPerformAction(action, withSender: sender)
    }
}

/// 看密码的小眼睛：显示着是睁开的，盖着是闭着的（小样，24 的格子画成 23）。
struct EyeShape: Shape {
    let isOpen: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        if isOpen {
            path.move(to: at(3, 12))
            path.addCurve(to: at(12, 6), control1: at(3, 12), control2: at(6.4, 6))
            path.addCurve(to: at(21, 12), control1: at(17.6, 6), control2: at(21, 12))
            path.addCurve(to: at(12, 18), control1: at(21, 12), control2: at(17.6, 18))
            path.addCurve(to: at(3, 12), control1: at(6.4, 18), control2: at(3, 12))
            path.closeSubpath()
            path.addEllipse(in: CGRect(x: 9.4, y: 9.4, width: 5.2, height: 5.2))
        } else {
            path.move(to: at(3, 10))
            path.addCurve(to: at(12, 15), control1: at(5, 13.2), control2: at(8, 15))
            path.addCurve(to: at(21, 10), control1: at(16, 15), control2: at(19, 13.2))
            for (from, to) in [(at(6.6, 13.6), at(5, 16.2)), (at(12, 15), at(12, 18.2)), (at(17.4, 13.6), at(19, 16.2))] {
                path.move(to: from)
                path.addLine(to: to)
            }
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

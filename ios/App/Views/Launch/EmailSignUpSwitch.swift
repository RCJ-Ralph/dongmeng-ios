import Foundation

/// 用邮箱验证码登录、注册的新页面（注册页甲，小样二，2026-12-31 Jason 定）。
/// 2027-01-01 打开：线上后端开了验证码登录，也能发信了。要关就把 `isReady` 改回 false，只改这一处；关着时是原来的邮箱页，什么都不会发出去。
enum EmailSignUpSwitch {
    private static let isReady = true

    /// 界面测试用 `-LTSignUp NO` 看原来的邮箱页（正式包里没有这个参数）。
    static var isOn: Bool {
        #if DEBUG || PREVIEW_BYPASS
        if UserDefaults.standard.object(forKey: "LTSignUp") != nil { return UserDefaults.standard.bool(forKey: "LTSignUp") }
        #endif
        return isReady
    }
}

import Foundation

/// 用邮箱验证码登录、注册的新页面（注册页甲，小样二，2026-12-31 Jason 定）。
/// 后端部署了验证码、配好发信邮箱以后，把 `isReady` 改成 true，只改这一处。关着时邮箱页和原来一样，什么都不会发出去。
enum EmailSignUpSwitch {
    private static let isReady = false

    /// 界面测试、截图用 `-LTSignUp YES` 打开（正式包里没有）。
    static var isOn: Bool {
        #if DEBUG || PREVIEW_BYPASS
        if UserDefaults.standard.object(forKey: "LTSignUp") != nil { return UserDefaults.standard.bool(forKey: "LTSignUp") }
        #endif
        return isReady
    }
}

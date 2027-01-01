import Foundation

// 后端错误码 → 给用户看的一句话。状态胶囊按这句认是哪一种（`CapsuleNotice.failure`）。
// 每个码最后落到哪一种，见 docs/handoff/STATUS-BACKEND-CONTRACT.md；`ServiceMessageTests` 逐个核对。

extension CloudAPIError {
    /// Cloud API（HTTP）的错误。
    public var userMessage: String {
        switch code {
        case "invalid_credentials", "unauthorized": return "账户或密码不对"
        case "invalid_apple_token": return "Apple 登录验证没通过，请重试"
        case "purchase_belongs_to_another_account": return "这个订阅已绑定在另一个账户上"
        case "app_account_token_mismatch": return "这笔购买属于另一个账户"
        case "invalid_transaction": return "这笔购买没有通过校验"
        case "app_store_not_enabled": return "服务器还没开启 App 内购买"
        case "email_in_use": return "这个邮箱已经注册过，请用邮箱登录"
        case "account_disabled": return "这个账户已停用"
        case "apple_sign_in_not_enabled": return "服务器还没开启 Apple 登录"
        case "rate_limited": return "尝试太频繁，请稍后再试"
        case "email_delivery_failed": return "验证码发送失败，请重试"
        case "session_expired", "not_logged_in", "sign_in_changed": return "登录已过期，请重新登录"
        // 后端现在只看有效期，没有权益就是到期了。
        case "no_entitlement", "no_active_entitlement", "entitlement_required":
            return "套餐已到期，续订后可以继续翻译"
        // 还没到期、这一期的用量用完了。
        case "quota_exhausted": return "当前账户没有可用时长"
        default: return "服务暂时不可用（\(code)）"
        }
    }
}

extension TranslationSessionEndReason {
    /// 翻译服务（WebSocket）结束整个会话时的提示。
    public var userMessage: String {
        switch self {
        case .replaced: return "已在另一台设备开始翻译"
        case .ended: return "翻译已结束"
        case .quotaExhausted: return "当前账户没有可用时长"
        case .accountDisabled: return "这个账户已停用"
        }
    }
}

import Foundation

/// 状态胶囊显示的内容：文字、图标、颜色、按键和点开后的说明（画板「我方状态胶囊 · 状态规范」18 种，2026-12-25 Ralph 定稿）。
/// 2026-12-26 按后端已有的情况补了三种：套餐已到期、套餐即将到期、云端历史已满。
///
/// 绿：成功。黄：还能继续，比如这一句没翻成、云端历史满了。红：会话中断，或者有东西没存好。灰：进行中。橙色只留给录音。
public struct CapsuleNotice: Equatable, Sendable {
    public enum Icon: Equatable, Sendable {
        case check, spinner
        case wifiOff, clock, power, cloudOff, hourglass, alert
        case micOff, phone, stop, key, userOff
        case recordingCut, textCut, cloudFull
        case planEnding, planEnded
        /// 用了百分之多少：外圈是进度，中间只放数字。
        case usage(Int)
        case volumeLow
        /// 连着耳机：怎么戴、哪边在出声，见 `HeadphoneCapsule`。
        case headphones(HeadphoneFace)
    }

    public enum Tone: Equatable, Sendable {
        case success, neutral, warning, danger
    }

    public enum Action: Equatable, Sendable {
        case dismiss, openSettings, restart, login, showUsage, openArchive
    }

    public var text: String
    public var icon: Icon
    public var tone: Tone
    /// 白色按键；nil 就没有按键。
    public var action: Action?
    public var actionTitle: String?
    /// 点文字后弹窗的正文；nil 就不能点。
    public var explanation: String?
    /// 几秒没人碰就收成圆；用量已用完时一直展开。
    public var collapses = true
    /// 按「知道了」以后只收成圆，不消失（账户已停用）。
    public var staysAfterDismiss = false

    public init(text: String, icon: Icon, tone: Tone, action: Action? = nil, actionTitle: String? = nil,
                explanation: String? = nil, collapses: Bool = true, staysAfterDismiss: Bool = false) {
        self.text = text
        self.icon = icon
        self.tone = tone
        self.action = action
        self.actionTitle = actionTitle
        self.explanation = explanation
        self.collapses = collapses
        self.staysAfterDismiss = staysAfterDismiss
    }

    // MARK: - 停多久

    /// 「录音已保存到本机」说完就消失，「正在连接」收成圆：不用点的只停这么久（2026-12-27 Ralph 定）。
    public static let glance: Double = 1.4

    /// 展开以后几秒没人碰就收成圆；nil 是一直开着，或者像「已保存」那样自己消失。
    /// 专注时商标键被胶囊占着，「用量已用完」也要收，不然键点不到。
    public func dwell(isFocused: Bool) -> Double? {
        if let headphones { return headphones.dwell }
        // 说一声就自己消失，不收成圆。
        if icon == .volumeLow { return nil }
        guard tone != .success, collapses || isFocused else { return nil }
        return action == nil ? Self.glance : 4
    }

    // MARK: - 固定的几种

    public static let saved = CapsuleNotice(text: "录音已保存到本机", icon: .check, tone: .success, collapses: false)
    public static let connecting = CapsuleNotice(text: "正在连接", icon: .spinner, tone: .neutral)
    /// 「只有我戴」时放给对方听的扬声器快没声了（2026-12-30 Ralph 定）。
    public static let quiet = CapsuleNotice(text: "手机音量太小", icon: .volumeLow, tone: .neutral, collapses: false)
    public static let recordingCut = CapsuleNotice(
        text: "录音未完整保存", icon: .recordingCut, tone: .danger, action: .dismiss, actionTitle: "知道了",
        explanation: "这台手机的存储空间可能不足。已录制的部分保留在存档中。")
    public static let textCut = CapsuleNotice(
        text: "部分记录未保存", icon: .textCut, tone: .danger, action: .dismiss, actionTitle: "知道了",
        explanation: "本机写入失败，存储空间可能不足。翻译不受影响。")
    public static let cloudFull = CapsuleNotice(
        text: "云端历史已满", icon: .cloudFull, tone: .warning, action: .openArchive, actionTitle: "去清理",
        explanation: "新的文字照常保存在这台手机里，只是还没同步到云端。删除一些旧记录后，会自动补上。")

    /// 用完了：翻译被服务器拒绝时回的这句，查到用量满了也用它说明。
    private static let usedUp = "当前账户没有可用时长"

    /// 用量到 80% 才提醒；90% 起变红；用完后一直展开。
    public static func usage(percent: Int) -> CapsuleNotice? {
        guard percent >= 80 else { return nil }
        let percent = min(percent, 100)
        let text = percent >= 100 ? "用量已用完" : (percent >= 90 ? "用量即将用完" : "剩余用量不多")
        return CapsuleNotice(text: text, icon: .usage(percent), tone: percent >= 90 ? .danger : .warning,
                             action: .showUsage, actionTitle: "查看",
                             explanation: percent >= 100 ? usedUp : nil, collapses: percent < 100)
    }

    // MARK: - 出错

    /// 失败文案（`TranslationController`、`AppModel.describe`、`AgentProtocol.errorText`、服务器原话）对应到哪一种。
    public static func failure(_ message: String) -> CapsuleNotice {
        let failure = FailureNotice(message: message)
        func warning(_ text: String, _ icon: Icon) -> CapsuleNotice {
            CapsuleNotice(text: text, icon: icon, tone: .warning, action: .dismiss, actionTitle: "知道了",
                          explanation: failure.explanation)
        }
        func danger(_ text: String, _ icon: Icon, _ action: Action, _ title: String) -> CapsuleNotice {
            CapsuleNotice(text: text, icon: icon, tone: .danger, action: action, actionTitle: title)
        }
        switch failure.title {
        case "网络不可用": return warning("网络连接已断开", .wifiOff)
        case "翻译连接超时": return warning("翻译响应超时", .clock)
        case "翻译服务启动失败": return warning("翻译服务启动失败", .power)
        case "服务暂时不可用": return warning("翻译服务暂不可用", .cloudOff)
        case "尝试太频繁": return warning("操作过于频繁", .hourglass)
        case "出错了": return warning("发生未知错误", .alert)
        case "麦克风权限已关闭": return danger("麦克风权限已关闭", .micOff, .openSettings, "去设置")
        case "已在另一台设备开始翻译": return danger("已转至其他设备", .phone, .restart, "在此继续")
        case "翻译已结束": return danger("翻译会话已结束", .stop, .restart, "重新开始")
        // 翻译途中没人在输密码，「账户或密码不对」就是登录凭证失效了。
        case "登录已过期", "账户或密码不对": return danger("登录已过期", .key, .login, "重新登录")
        case "这个账户已停用":
            var notice = danger("账户已停用", .userOff, .dismiss, "知道了")
            notice.staysAfterDismiss = true
            return notice
        case "套餐已到期":
            var notice = danger("套餐已到期", .planEnded, .showUsage, "查看")
            notice.explanation = failure.explanation
            notice.collapses = false
            return notice
        case usedUp: return usage(percent: 100)!
        default: return warning(failure.title, .alert)
        }
    }
}

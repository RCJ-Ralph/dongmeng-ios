import Foundation

/// 1 Credit 是多少秒翻译。服务器只记秒，页面上的 Credits 都从这里换算；数字在 `PlanTable`。
public struct CreditRate: Equatable, Sendable {
    let seconds: Int

    /// 不取整，画柱子用。
    public func exact(_ seconds: Int) -> Double { Double(max(seconds, 0)) / Double(self.seconds) }

    /// 统计里的一段、一天：四舍五入。
    public func rounded(_ seconds: Int) -> Int { Int(exact(seconds).rounded()) }

    /// 累计和本期已用：往下取整，没用到的不算用了。
    public func whole(_ seconds: Int) -> Int { Int(exact(seconds)) }
}

/// Credits 的写法和柱状图的刻度。
public enum Credits {
    /// 「2,138」。
    public static func number(_ credits: Int) -> String { credits.formatted(.number.locale(Locale(identifier: "en_US"))) }

    /// 「Credits」，正好 1 个是「Credit」。
    public static func unit(_ credits: Int) -> String { credits == 1 ? "Credit" : "Credits" }

    /// 「62 Credits」。
    public static func text(_ credits: Int) -> String { number(credits) + " " + unit(credits) }

    /// 一周柱状图顶端刻度：90 以上按 60 进，否则按 30，最少 30。
    public static func weekTop(_ most: Int) -> Int { most > 90 ? top(Double(most), by: 60) : top(Double(most), by: 30) }

    /// 24 小时图顶端刻度：按 10 进，最少 10。
    public static func hourTop(_ most: Double) -> Int { top(most, by: 10) }

    /// 一种语言那天的 24 小时图：按 30 进，最少 30。
    public static func languageHourTop(_ most: Int) -> Int { top(Double(most), by: 30) }

    private static func top(_ most: Double, by step: Int) -> Int { max(step, Int((most / Double(step)).rounded(.up)) * step) }
}

/// 用量页「本期用量」要写的数。
public enum PlanUsage: Equatable, Sendable {
    /// 有上限。`percent` 和提示胶囊是同一个数。
    case limited(used: Int, total: Int, percent: Int)
    /// 没有上限，只有用了多少。
    case unlimited(used: Int)

    /// 到了胶囊变黄、变红的那两条线没有。
    public var tone: CapsuleNotice.Tone? {
        guard case .limited(_, _, let percent) = self else { return nil }
        return CapsuleNotice.usage(percent: percent)?.tone
    }

    public var isUsedUp: Bool {
        if case .limited(_, _, 100) = self { return true }
        return false
    }

    /// 「126 / 300 Credits」「本期已用 412 Credits」。
    public var text: String {
        switch self {
        case .limited(let used, let total, _): Credits.number(used) + " / " + Credits.text(total)
        case .unlimited(let used): "本期已用 " + Credits.text(used)
        }
    }

    /// 旁白读的：斜杠不好听。
    public var spoken: String {
        switch self {
        case .limited(let used, let total, _): "共 \(Credits.text(total))，用了 \(Credits.number(used))"
        case .unlimited: text
        }
    }
}

extension AccountQuota {
    /// 服务器没给用了多少时是 nil。
    public func usage(at rate: CreditRate) -> PlanUsage? {
        guard let used = period.used else { return nil }
        guard let total = period.total, total > 0, let percent = usedPercent else { return .unlimited(used: rate.whole(used)) }
        let all = rate.whole(total)
        // 没真的用完，不写成 300 / 300。
        return .limited(used: used >= total ? all : min(rate.whole(used), max(0, all - 1)), total: all, percent: percent)
    }
}

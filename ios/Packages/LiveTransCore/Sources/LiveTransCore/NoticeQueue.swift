import Foundation

/// 同时有几种状态时，胶囊先说哪一个（画板「状态胶囊 · 几个一起来」，2026-12-26 Ralph 定）。
///
/// 一次只显示一个，最要紧的先出：红、黄、灰、绿。红的点掉一个，下一个才出来；黄的收成圆就算看过，让后面的先出来，
/// 后面的都看过了再变回圆。每次都按现在还没好的那几种重新排，自己好了的不再出来。
public struct NoticeQueue: Equatable, Sendable {
    /// 同一类只留最新的一个：连着几句没翻成，只说最后一句。
    enum Kind: Equatable, Hashable, Sendable {
        case line, microphone, session, account, usage, plan, recording, text, cloud, connecting, volume, saved, headphones
    }

    private struct Entry: Equatable {
        var notice: CapsuleNotice
        var isSeen: Bool
    }

    /// 正显示的那一个。
    public struct Front: Equatable, Sendable {
        public var notice: CapsuleNotice
        /// 收成圆了。
        public var isCircle: Bool
        /// 每次换一个、或者同一个重新弹出来就加一，停留时间从头算。
        public var turn: Int

        /// 要不要震一下提醒：出问题了、而且是自己冒出来的。点掉一个、排在后面的接着出来，不震；收成圆的也不震。
        public func alerts(after previous: Front?) -> Bool {
            guard !isCircle, notice.tone == .danger || notice.tone == .warning,
                  notice.kind != previous?.notice.kind || notice.text != previous?.notice.text else { return false }
            return previous.map { notice.urgency < $0.notice.urgency } ?? true
        }
    }

    public private(set) var front: Front?
    private var entries: [Entry] = []
    private var turn = 0
    private var comesAgain = false
    /// 有别的要看时「已保存」不说，这一次就算过了。
    private var skipsSaved = false
    /// 看过的用量和套餐提醒：中途不显示一阵再回来，还是圆，不重新弹。
    private var known: [Kind: String] = [:]

    public init(_ active: [CapsuleNotice] = []) { update(active) }

    /// 现在还没好的有哪些。
    public mutating func update(_ active: [CapsuleNotice]) {
        var current: [CapsuleNotice] = []
        for notice in active where !current.contains(where: { $0.kind == notice.kind }) { current.append(notice) }
        entries.removeAll { entry in !current.contains { $0.kind == entry.notice.kind } }
        if !current.contains(where: { $0.kind == .saved }) { skipsSaved = false }
        // 要紧的先进来，后来的才知道该不该让。
        for notice in current.sorted(by: { $0.rank < $1.rank }) {
            if let index = place(of: notice.kind), entries[index].notice.text == notice.text {
                // 还是那一种，只是数字变了。
                entries[index].notice = notice
            } else {
                arrive(notice)
            }
        }
        settle()
    }

    private mutating func arrive(_ notice: CapsuleNotice) {
        // 已经收成圆的、正被更要紧的顶掉的黄色和灰色，都算看过了，回来时只是一个圆。
        if let front, let index = place(of: front.notice.kind), front.notice.kind != .saved,
           front.isCircle || (front.notice.tone != .danger && notice.urgency < front.notice.urgency) {
            entries[index].isSeen = true
        }
        if notice.kind == .saved {
            guard !skipsSaved else { return }
            guard !entries.contains(where: { !$0.isSeen }) else {
                skipsSaved = true
                return
            }
        } else if let index = place(of: .saved) {
            entries.remove(at: index)
            skipsSaved = true
        }
        if front?.notice.kind == notice.kind { comesAgain = true }
        entries.removeAll { $0.notice.kind == notice.kind }
        entries.append(Entry(notice: notice, isSeen: known[notice.kind] == notice.text))
    }

    /// 没人碰、点了别处、或者按了点不掉的那几种上面的键：收成圆。红的没点掉，后面的还不出来。
    public mutating func fold() {
        guard let front, let index = place(of: front.notice.kind) else { return }
        self.front?.isCircle = true
        if front.notice.tone != .danger || front.notice.staysAfterAction { see(index) }
        settle()
    }

    /// 点圆，再看一眼。
    public mutating func open() {
        guard let front, front.isCircle else { return }
        bring(front.notice.kind)
    }

    /// 没给权限又按了话筒：不管正显示什么，把原因重新展开。
    public mutating func remindMicrophone() { bring(.microphone) }

    /// 按了点不掉的那几种上面的键。点到的也可能是正往回收的那一个，一样算看过了。
    public mutating func acknowledge(_ notice: CapsuleNotice) {
        guard front?.notice.kind != notice.kind else { return fold() }
        guard let index = place(of: notice.kind) else { return }
        see(index)
        settle()
    }

    private mutating func bring(_ kind: Kind) {
        guard let index = place(of: kind) else { return }
        entries[index].isSeen = false
        front = Front(notice: entries[index].notice, isCircle: false, turn: turn)
        comesAgain = true
        settle()
    }

    private mutating func see(_ index: Int) {
        entries[index].isSeen = true
        let notice = entries[index].notice
        if notice.kind == .usage || notice.kind == .plan { known[notice.kind] = notice.text }
    }

    private func place(of kind: Kind) -> Int? { entries.firstIndex { $0.notice.kind == kind } }

    /// 没看过的在前，再看颜色；同样要紧的，正显示的不让位。
    private mutating func settle() {
        defer { comesAgain = false }
        let shown = front?.notice.kind
        func order(_ entry: Entry) -> [Int] {
            [entry.isSeen ? 1 : 0, entry.notice.urgency, entry.notice.kind == shown ? 0 : 1, entry.notice.rank]
        }
        guard let first = entries.min(by: { order($0).lexicographicallyPrecedes(order($1)) }) else {
            front = nil
            return
        }
        if comesAgain || front?.notice.kind != first.notice.kind {
            turn += 1
            front = Front(notice: first.notice, isCircle: first.isSeen, turn: turn)
        } else {
            front?.notice = first.notice
        }
    }
}

extension CapsuleNotice {
    /// 按了上面的键也不算解决，只收成圆，提醒还在：没权限、账户停用、用量、套餐。
    public var staysAfterAction: Bool { staysAfterDismiss || action == .openSettings || action == .showUsage }

    var kind: NoticeQueue.Kind {
        switch icon {
        case .check: .saved
        case .spinner: .connecting
        case .volumeLow: .volume
        case .wifiOff, .clock, .power, .cloudOff, .hourglass, .alert: .line
        case .micOff: .microphone
        case .phone, .stop: .session
        case .key, .userOff: .account
        case .recordingCut: .recording
        case .textCut: .text
        case .cloudFull: .cloud
        case .planEnding, .planEnded: .plan
        case .usage: .usage
        // 不进这个队，见 `HeadphoneCapsule`。
        case .headphones: .headphones
        }
    }

    /// 红、黄、灰、绿。
    var urgency: Int {
        switch tone {
        case .danger: 0
        case .warning: 1
        case .neutral: 2
        case .success: 3
        }
    }

    /// 同一种颜色里谁先：越根本的越先，解决了它后面的可能就好了。
    var rank: Int {
        switch icon {
        case .userOff: 0
        case .key: 1
        case .micOff: 2
        case .usage(let percent): percent >= 100 ? 3 : percent >= 90 ? 10 : 12
        case .planEnded: 4
        case .phone: 5
        case .stop: 6
        case .recordingCut: 7
        case .textCut: 8
        case .cloudFull: 9
        case .wifiOff, .clock, .power, .cloudOff, .hourglass, .alert: 11
        case .planEnding: 13
        case .spinner: 14
        case .volumeLow: 15
        case .check: 16
        case .headphones: 17
        }
    }
}

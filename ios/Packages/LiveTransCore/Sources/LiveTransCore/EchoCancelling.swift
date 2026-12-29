import Foundation

/// 面对面收音时要不要开 iPhone 自带的回声消除（2026-12-29 Ralph 定要做）。
public enum EchoCancelling {
    /// 只有手机自己外放时才要。戴着耳机话筒听不到译文，而且开了以后两只耳朵可能分不开，
    /// 「译文只进对方那只耳朵」就没了。
    public static func isNeeded(headphones: Bool) -> Bool { !headphones }

    /// 插上、拔掉耳机以后，正开着的收音要不要换一种重开。`isOn`：现在是照外放开的。
    public static func needsRestart(isOn: Bool, headphones: Bool) -> Bool {
        isOn != isNeeded(headphones: headphones)
    }

    /// 只数最近这么多秒里停的。
    public static let window = 10.0

    /// 开着回声消除时引擎一直停，就不消了：先保证话筒收得到声音。`stops`：最近 `window` 秒里停了几次。
    public static func givesUp(stops: Int) -> Bool { stops > 5 }
}

/// 正出声的引擎自己停了，没念完的要不要接着念。
public enum SpeechResume {
    /// 念一段的途中最多接几次；一直停就不念了，免得来回重开停不下来。
    public static let limit = 3

    /// 刚拔掉耳机不能接着念：会突然从喇叭里出来。刚插上也不接，和一直以来一样。
    public static func isAllowed(resumes: Int, headphonesBefore: Bool, headphonesNow: Bool) -> Bool {
        resumes < limit && headphonesBefore == headphonesNow
    }
}

/// 排着还没念完的译文。换一个地方接着放时，从正在念的那一小块起重新排。
public struct SpeechBacklog: Sendable {
    public struct Item: Equatable, Sendable {
        public let id: Int
        public let samples: [Int16]
        public let speaker: SubtitleTranscript.Side?
        /// 念的是屏幕上哪一句。
        public var line: UUID?
        /// 是哪一轮说的。
        public var turn: UUID?
    }

    public private(set) var items: [Item] = []
    private var lastID = 0

    public init() {}

    public var isEmpty: Bool { items.isEmpty }

    /// 现在正念着哪一句。
    public var voiced: UUID? { items.first?.line }

    /// 现在正念着哪一轮。
    public var playing: UUID? { items.first?.turn }

    /// 排着的都是哪几轮的。
    public var turns: Set<UUID> { Set(items.compactMap(\.turn)) }

    public mutating func add(_ samples: [Int16], speaker: SubtitleTranscript.Side?, line: UUID? = nil, turn: UUID? = nil) -> Item {
        lastID += 1
        let item = Item(id: lastID, samples: samples, speaker: speaker, line: line, turn: turn)
        items.append(item)
        return item
    }

    /// 这一块放完了。返回 true 是全放完了；早就不算数的那些（停过、换过地方）什么都不做。
    public mutating func finish(_ id: Int) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        items.remove(at: index)
        return items.isEmpty
    }

    /// 换地方：剩下的都换新号，原来那边再来的「放完了」不算数。
    public mutating func renew() -> [Item] {
        let rest = items
        items = []
        return rest.map { add($0.samples, speaker: $0.speaker, line: $0.line, turn: $0.turn) }
    }

    /// 正念着的那一轮不念了，后面几轮留下，都换新号。返回要重新排的。
    public mutating func skip() -> [Item] {
        let turn = playing
        items.removeAll { $0.turn == turn }
        return renew()
    }

    public mutating func clear() { items = [] }
}

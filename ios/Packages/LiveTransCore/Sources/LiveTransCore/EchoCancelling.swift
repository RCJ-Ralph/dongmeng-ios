import Foundation

/// 面对面收音时要不要开 iPhone 自带的回声消除（2026-12-29 Ralph 定要做）。
public enum EchoCancelling {
    /// 手机自己外放时要。有线耳机「只有我戴」时，我的译文也从手机扬声器出来，要（2026-12-30 Ralph 定）；
    /// 「一人一只」扬声器不出声，不开，开了两只耳朵可能分不开。
    /// 蓝牙的先不开，免得变成电话音质：真机确认音质没变差再开。
    /// `sharesSpeaker`：连着耳机，扬声器也会出声。
    public static func isNeeded(on output: SpeechOutput, sharesSpeaker: Bool) -> Bool {
        switch output {
        case .phone: true
        case .wired: sharesSpeaker
        case .bluetooth: false
        }
    }

    /// 只数最近这么多秒里停的。
    public static let window = 10.0

    /// 开着回声消除时引擎一直停，就不消了：先保证话筒收得到声音。`stops`：最近 `window` 秒里停了几次。
    public static func givesUp(stops: Int) -> Bool { stops > 5 }

    /// 外放又没有回声消除：有人按着话筒时不念，新到的等松手再按顺序念，不然念出来的会被话筒收进去再翻一遍。
    /// 讨论、短频快一样（2026-12-30 Ralph 定）。
    public static func mustYield(isCancelling: Bool, headphones: @autoclosure () -> Bool) -> Bool {
        !isCancelling && !headphones()
    }
}

/// 手机现在接着什么出声。
public enum SpeechOutput: Equatable, Sendable { case phone, wired, bluetooth }

/// 当音箱用的蓝牙设备。系统分不出蓝牙音箱和蓝牙耳机，让用户自己说；按设备记住，只存在这台手机里（2026-12-30 Ralph 定）。
public enum LoudDevices {
    public static let key = "loudDevices"

    /// 同一台设备放音乐和打电话是两个编号，只差最后一段。
    static func name(_ id: String) -> String {
        guard let dash = id.lastIndex(of: "-"), ["tacl", "tsco"].contains(id[id.index(after: dash)...].lowercased()) else { return id }
        return String(id[..<dash])
    }

    public static func contains(_ id: String, in defaults: UserDefaults = .standard) -> Bool {
        (defaults.stringArray(forKey: key) ?? []).contains(name(id))
    }

    public static func set(_ id: String, isLoud: Bool, in defaults: UserDefaults = .standard) {
        let rest = (defaults.stringArray(forKey: key) ?? []).filter { $0 != name(id) }
        defaults.set(isLoud ? rest + [name(id)] : rest, forKey: key)
    }
}

/// 「只有我戴」时我的译文从手机扬声器放给对方听，音量太小对方听不见。
public enum SpeakerVolume {
    /// 低于两成才提醒，每次连接最多一次（2026-12-30 Ralph 定）。
    public static func isTooLow(_ volume: Float) -> Bool { volume < 0.2 }
}

/// 正出声的引擎自己停了，没念完的要不要接着念。
public enum SpeechResume {
    /// 念一段的途中最多接几次；一直停就不念了，免得来回重开停不下来。
    public static let limit = 3

    /// 刚拔掉耳机不能接着念：会突然从喇叭里出来。刚插上也不接，和一直以来一样。
    public static func isAllowed(resumes: Int, headphonesBefore: Bool, headphonesNow: Bool) -> Bool {
        resumes < limit && headphonesBefore == headphonesNow
    }

    /// 单向翻译的译文正从耳机里念，耳机拔掉了：这一句不念了。耳机和喇叭的声道、采样率一样时系统不停引擎，不能等它停。
    public static func isCut(isSolo: Bool, headphonesBefore: Bool, headphonesNow: Bool) -> Bool {
        isSolo && headphonesBefore && !headphonesNow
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
        items = items.map { old in
            lastID += 1
            return Item(id: lastID, samples: old.samples, speaker: old.speaker, line: old.line, turn: old.turn)
        }
        return items
    }

    /// 正念着的那一轮不念了，也不补念；后面几轮留下，都换新号。返回要重新排的。
    /// 同一轮里已经排着的后几句分不出从哪一块开始，留下会冒出半句，一起不要。
    public mutating func skip() -> [Item] {
        let turn = playing
        items.removeAll { $0.turn == turn }
        return renew()
    }

    public mutating func clear() { items = [] }
}

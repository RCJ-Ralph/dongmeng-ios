import Foundation

/// 面对面连着耳机时怎么戴（2026-12-30 Ralph 看过小样定的）。
public enum HeadphoneUse: String, CaseIterable, Sendable {
    /// 两只都是我戴：对方说的，译文进我的耳机；我说的，译文从手机扬声器放给对方听。
    case onlyMe
    /// 一人一只：左耳我、右耳对方，各听各的译文，扬声器不出声。可以左右对调，见 `isSwapped`。
    case oneEach

    public static let key = "headphoneUse"

    /// 设置里选的：每次连上先用哪种。没选过是「只有我戴」。
    public static func usual(in defaults: UserDefaults = .standard) -> HeadphoneUse {
        defaults.string(forKey: key).flatMap(HeadphoneUse.init) ?? .onlyMe
    }

    public static let swapKey = "headphoneSwapped"

    /// 设置里的「左右对调」：左耳给对方、右耳给我。默认关，记住上次的选择（2026-12-30 Ralph 定）。
    public static func isSwapped(in defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: swapKey) }

    public func makeUsual(in defaults: UserDefaults = .standard) { defaults.set(rawValue, forKey: Self.key) }
}

/// 耳机连没连、这一次怎么戴。每次连上都从设置里选的那种开始；一分钟内断开又连回来，接着用刚才选的。
public struct HeadphoneLink: Equatable, Sendable {
    /// 断开多久以内连回来算同一次。
    public static let grace: TimeInterval = 60
    /// 断开以后，本来要进耳机的新译文先等这么久，没连回来再走扬声器。
    public static let wait: TimeInterval = 2

    /// 耳机有几个声道；没连是 nil。
    public private(set) var channels: Int?
    /// 这一次选的。
    public private(set) var chosen: HeadphoneUse
    private var leftAt: TimeInterval?
    /// 断开前有几个声道：等它连回来的几秒里，还要知道本来该从哪里出。
    private var lastChannels = 0

    public init(usual: HeadphoneUse) { chosen = usual }

    public var isOn: Bool { channels != nil }

    /// 单声道的分不了左右，按「只有我戴」放。
    public var canSplit: Bool { (channels ?? lastChannels) >= 2 }
    public var use: HeadphoneUse { canSplit ? chosen : .onlyMe }

    /// 连上了。返回 true 是新的一次，要问；false 是刚断开又连回来，或者本来就连着。
    @discardableResult
    public mutating func connect(channels: Int, usual: HeadphoneUse, at now: TimeInterval) -> Bool {
        let wasOn = isOn
        self.channels = channels
        guard !wasOn else { return false }
        let isBack = leftAt.map { now - $0 < Self.grace } == true
        leftAt = nil
        if !isBack { chosen = usual }
        return !isBack
    }

    public mutating func disconnect(at now: TimeInterval) {
        guard let channels else { return }
        lastChannels = channels
        self.channels = nil
        leftAt = now
    }

    /// 只管这一次连接，不改设置里的。
    public mutating func choose(_ use: HeadphoneUse) { chosen = use }

    /// 刚断开：本来要进耳机的新译文还要再等几秒；不用等是 nil。
    public func waits(at now: TimeInterval) -> TimeInterval? {
        guard !isOn, let leftAt else { return nil }
        let left = Self.wait - (now - leftAt)
        return left > 0 ? left : nil
    }
}

/// 一句译文从哪里出。
public enum SpeechPlace: Equatable, Sendable {
    case speaker, bothEars, leftEar, rightEar

    /// 手机放出来的，话筒收得到。
    public var isAloud: Bool { self == .speaker }
    public var exit: SpeechExit { isAloud ? .speaker : .ears }

    public func frame(_ sample: Int16) -> (left: Float, right: Float) {
        let value = Float(sample) / 32_768
        switch self {
        case .speaker, .bothEars: return (value, value)
        case .leftEar: return (value, 0)
        case .rightEar: return (0, value)
        }
    }
}

/// 声音实际从哪边出去。手机一次只能从一边出，换一次要等系统答应，蓝牙耳机可能要一两秒。
public enum SpeechExit: Equatable, Sendable { case speaker, ears }

/// 在耳机和扬声器之间换：没换好时译文等着，换好从第一个字念；一直换不成，就从现在能出声的地方念。
public struct SpeechSwitch: Equatable, Sendable {
    /// 最多等这么久。
    public static let patience: TimeInterval = 3

    public private(set) var exit: SpeechExit
    /// 正在换去哪边。
    public private(set) var next: SpeechExit?
    private var askedAt: TimeInterval = 0
    /// 试过、换不过去的那一边；重新连上耳机以后再试。
    private var refused: SpeechExit?

    public init(exit: SpeechExit) { self.exit = exit }

    /// 要从这边出声。返回 true 是现在就去叫系统换。
    public mutating func want(_ wanted: SpeechExit, at now: TimeInterval) -> Bool {
        guard refused != wanted, (next ?? exit) != wanted else { return false }
        // 换到一半又要换回去：系统可能已经换了，照样叫一次。
        next = wanted
        askedAt = now
        return true
    }

    /// 系统说现在从这边出声。
    public mutating func arrived(_ now: SpeechExit) {
        exit = now
        if next == now { next = nil }
    }

    /// 等太久了：就留在现在这边，以后也不再试。返回 true 是刚放弃。
    public mutating func giveUp(at now: TimeInterval) -> Bool {
        guard let wanted = next, now - askedAt >= Self.patience else { return false }
        refused = wanted
        next = nil
        return true
    }

    /// 从这边出声的现在能念了没有。换不过去的，从现在这边念。
    public func canSpeak(_ wanted: SpeechExit) -> Bool {
        guard next == nil else { return false }
        return exit == wanted || refused == wanted
    }

    /// 该进耳机的换不过去，只能从扬声器放：话筒收得到。
    public var isStuckAloud: Bool { next == nil && exit == .speaker && refused == .ears }
}

/// 连着耳机时，还没念完的译文：我听的排一队，对方听的排一队。
/// 「一人一只」两队同时念，互不等；「只有我戴」要在耳机和扬声器之间换，先来的先念。
public struct EarQueue: Sendable {
    /// 谁在听。
    public enum Listener: Int, CaseIterable, Sendable {
        case me, partner
        /// 对方说的给我听，我说的给对方听。
        public init(hearing speaker: SubtitleTranscript.Side) { self = speaker == .near ? .partner : .me }
        /// 这一方自己。
        init(_ side: SubtitleTranscript.Side) { self = side == .near ? .me : .partner }
    }

    public struct Piece: Equatable, Sendable {
        public let item: SpeechBacklog.Item
        public let listener: Listener
        public let place: SpeechPlace
    }

    public enum Step: Equatable, Sendable {
        case rest
        case play([Piece])
        /// 先换一边出声，换好再来问。
        case move(to: SpeechExit)
    }

    /// 正在念的这一轮从哪里出，念完才换。
    private struct Spot: Sendable {
        var turn: UUID?
        var place: SpeechPlace
    }

    private struct Lane: Sendable {
        var items: [SpeechBacklog.Item] = []
        /// 已经交出去放的。
        var given: Set<Int> = []
        var spot: Spot?
    }

    /// 换了戴法：正在念的照原样念完，下一轮才换。
    public var use: HeadphoneUse
    /// 左右对调。和换戴法一样，正在念的照原样念完，下一轮才换。
    public var isSwapped = false
    /// 选好「一人一只」后只念给对方听的那一句是哪一轮，见 `greet`。
    private var greeting: UUID?
    /// 有没有在消回声：没有的话，有人按着话筒时扬声器不出声。
    public var isCancelling = false
    public private(set) var talking: SubtitleTranscript.Side?
    /// 换不回耳机，进耳机的也从扬声器出来了，见 `SpeechSwitch.isStuckAloud`。
    private var isStuckAloud = false
    private var lanes = [Lane(), Lane()]
    private var lastID = 0

    public init(use: HeadphoneUse) { self.use = use }

    public var isEmpty: Bool { lanes.allSatisfy(\.items.isEmpty) }
    public var isSounding: Bool { lanes.contains { !$0.given.isEmpty } }
    /// 哪几边正在出声。
    public var places: [SpeechPlace] { lanes.compactMap { $0.given.isEmpty ? nil : $0.spot?.place } }
    /// 念到屏幕上哪几句了。
    public var voiced: Set<UUID> {
        Set(lanes.compactMap { lane in lane.items.first { lane.given.contains($0.id) }?.line })
    }

    public func place(for listener: Listener) -> SpeechPlace {
        switch (listener, use) {
        case (.me, .onlyMe): return .bothEars
        case (.partner, .onlyMe): return .speaker
        case (.me, .oneEach): return isSwapped ? .rightEar : .leftEar
        case (.partner, .oneEach): return isSwapped ? .leftEar : .rightEar
        }
    }

    public mutating func add(_ samples: [Int16], speaker: SubtitleTranscript.Side, line: UUID? = nil, turn: UUID? = nil) {
        lastID += 1
        lanes[Listener(hearing: speaker).rawValue].items
            .append(SpeechBacklog.Item(id: lastID, samples: samples, speaker: speaker, line: line, turn: turn))
    }

    /// 选好「一人一只」：在对方那只里念一句「译文会从这里念给您听」，我这只不响（2026-12-30 Ralph 定）。
    /// 有译文要念、有人按着话筒就不念，返回 nil；声音一块块来，用 `greet(_:in:)` 交。
    public mutating func greet() -> UUID? {
        guard use == .oneEach, isEmpty, talking == nil else { return nil }
        greeting = UUID()
        return greeting
    }

    public var isGreeting: Bool { greeting != nil }

    /// 返回 false：已经停了，剩下的不用再交。
    public mutating func greet(_ samples: [Int16], in id: UUID) -> Bool {
        guard greeting == id else { return false }
        add(samples, speaker: .near, turn: id)
        return true
    }

    /// 有译文要念、有人按话筒、换了戴法：那一句不念了。返回 true 是正念着，要把那边停掉。
    public mutating func endGreeting() -> Bool {
        guard let id = greeting else { return false }
        greeting = nil
        let index = Listener.partner.rawValue
        guard lanes[index].items.contains(where: { $0.turn == id }) else { return false }
        lanes[index] = Lane()
        return true
    }

    /// 下一步放什么。交出去的记着，不会再给第二遍。
    public mutating func next(_ road: SpeechSwitch) -> Step {
        isStuckAloud = road.isStuckAloud
        var pieces: [Piece] = []
        for listener in Listener.allCases where !lanes[listener.rawValue].given.isEmpty { pieces += give(listener) }
        var exit = places.first?.exit
        let waiting = Listener.allCases
            .filter { lanes[$0.rawValue].given.isEmpty && !lanes[$0.rawValue].items.isEmpty && !isHeld($0) }
            .sorted { lanes[$0.rawValue].items[0].id < lanes[$1.rawValue].items[0].id }
        for listener in waiting {
            let wanted = coming(listener).exit
            if let exit {
                // 另一边正在念：同一边出声的一起念，要换一边的等它念完。
                guard exit == wanted else { continue }
            } else {
                guard road.canSpeak(wanted) else { return .move(to: wanted) }
                exit = wanted
            }
            pieces += give(listener)
        }
        return pieces.isEmpty ? .rest : .play(pieces)
    }

    private mutating func give(_ listener: Listener) -> [Piece] {
        let index = listener.rawValue
        guard let first = lanes[index].items.first else { return [] }
        let spot = Spot(turn: first.turn, place: coming(listener))
        lanes[index].spot = spot
        let fresh = lanes[index].items.prefix { $0.turn == first.turn }.filter { !lanes[index].given.contains($0.id) }
        lanes[index].given.formUnion(fresh.map(\.id))
        return fresh.map { Piece(item: $0, listener: listener, place: spot.place) }
    }

    /// 这一队接下来那一轮从哪里出：已经开始念的不换。
    private func coming(_ listener: Listener) -> SpeechPlace {
        let lane = lanes[listener.rawValue]
        if let spot = lane.spot, let first = lane.items.first, spot.turn == first.turn { return spot.place }
        return place(for: listener)
    }

    /// 有人按着话筒：他自己在听的那边先不念；扬声器放出来又没有消回声的，会被话筒收进去再翻一遍，也先不念。
    private func isHeld(_ listener: Listener) -> Bool {
        guard let talking else { return false }
        return listener == Listener(talking) || ((coming(listener).isAloud || isStuckAloud) && !isCancelling)
    }

    /// 念到一半：正在出声，或者引擎停了、换了地方，剩下的等着接上。
    private func isBegun(_ listener: Listener) -> Bool {
        let lane = lanes[listener.rawValue]
        if !lane.given.isEmpty { return true }
        guard let spot = lane.spot, let first = lane.items.first else { return false }
        return spot.turn == first.turn
    }

    /// 按下、换人、松开。该停的那一轮马上断掉、不补念，返回是哪几轮；排着的等松手再念。
    public mutating func talk(_ side: SubtitleTranscript.Side?) -> (stopped: [Listener], turns: Set<UUID>) {
        talking = side
        var stopped: [Listener] = [], turns: Set<UUID> = []
        for listener in Listener.allCases where isBegun(listener) && isHeld(listener) {
            let index = listener.rawValue, turn = lanes[index].spot?.turn
            lanes[index].items.removeAll { $0.turn == turn }
            lanes[index].given = []
            lanes[index].spot = nil
            stopped.append(listener)
            if let turn { turns.insert(turn) }
        }
        return (stopped, turns)
    }

    /// 趁有人说话先换好，译文来了不用等：「只有我戴」时我按下就换到扬声器，对方按下就换回耳机。不用换是 nil。
    public var early: SpeechExit? {
        guard let talking, use == .onlyMe, !isSounding else { return nil }
        return talking == .near ? .speaker : .ears
    }

    /// 这一块放完了。早就不算数的那些什么都不做。
    public mutating func finish(_ id: Int) {
        for index in lanes.indices where lanes[index].given.remove(id) != nil { lanes[index].items.removeAll { $0.id == id } }
    }

    /// 引擎停了：交出去还没放完的重新给一遍，原来那边再来的「放完了」不算数。
    public mutating func renew() {
        // 先来的还排在前面。
        for old in lanes.flatMap(\.items).sorted(by: { $0.id < $1.id }) {
            lastID += 1
            for index in lanes.indices {
                guard let place = lanes[index].items.firstIndex(where: { $0.id == old.id }) else { continue }
                lanes[index].items[place] = SpeechBacklog.Item(id: lastID, samples: old.samples, speaker: old.speaker,
                                                               line: old.line, turn: old.turn)
            }
        }
        for index in lanes.indices { lanes[index].given = [] }
    }

    /// 还没念完的都是哪几轮的。
    public var turns: Set<UUID> { Set(lanes.flatMap(\.items).compactMap(\.turn)) }

    /// 耳机断开：没念完的、排着要进耳机的都不要了，返回是哪几轮；正从扬声器念的、排着要从扬声器出的留下。
    public mutating func unplug() -> (turns: Set<UUID>, rest: [SpeechBacklog.Item]) {
        var turns: Set<UUID> = [], rest: [SpeechBacklog.Item] = []
        for listener in Listener.allCases {
            let lane = lanes[listener.rawValue]
            for item in lane.items {
                let place = lane.spot.flatMap { $0.turn == item.turn ? $0.place : nil } ?? place(for: listener)
                if place.isAloud { rest.append(item) } else if let turn = item.turn { turns.insert(turn) }
            }
        }
        clear()
        return (turns, rest.sorted { $0.id < $1.id })
    }

    /// 都拿走，按先后：没等到耳机连回来，改从扬声器念。
    public mutating func drain() -> [SpeechBacklog.Item] {
        defer { clear() }
        return lanes.flatMap(\.items).sorted { $0.id < $1.id }
    }

    public mutating func clear() {
        lanes = [Lane(), Lane()]
        greeting = nil
    }
}

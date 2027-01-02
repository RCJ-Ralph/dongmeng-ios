import Foundation
import Observation

// 设置里的「自定义」：打开 App 进哪种模式、常用哪几对语言（画板「自定义」，2026-12-27 Ralph 定）。
// 字段名对照 livetrans-backend 的 cloud-api（internal/http/preferences.go）。

/// 一张翻译卡：一对语言。顺序反过来的算同一张。
public struct CardPair: Codable, Hashable, Sendable {
    public var sourceLanguage: String
    public var targetLanguage: String

    public init(_ source: String, _ target: String) {
        sourceLanguage = source
        targetLanguage = target
    }

    /// 反过来的那一对也是同一个值，用来认是不是同一张。
    public var key: String {
        [sourceLanguage.lowercased(), targetLanguage.lowercased()].sorted().joined(separator: "|")
    }

    public var isValid: Bool {
        !sourceLanguage.isEmpty && !targetLanguage.isEmpty && sourceLanguage.lowercased() != targetLanguage.lowercased()
    }

    public func matches(_ other: CardPair) -> Bool { key == other.key }
}

/// 第一张卡就是默认：打开 App 用它。至少一张，最多 12 张，没有重复的。
public struct TranslationPreferences: Codable, Equatable, Sendable {
    public enum StartMode: String, Codable, Sendable {
        case solo
        case faceToFace = "face_to_face"
    }

    public static let limit = 12
    public static let standard = TranslationPreferences(startMode: .solo, languagePairs: [CardPair("zh", "en")])

    public var startMode: StartMode
    public private(set) var languagePairs: [CardPair]

    public init(startMode: StartMode = .solo, languagePairs: [CardPair]) {
        self.startMode = startMode
        self.languagePairs = Self.cleaned(languagePairs)
    }

    /// 以后的版本可能多出别的模式：不认识的当单向，不让整份读不出来。
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let mode = (try? fields.decode(String.self, forKey: .startMode)).flatMap(StartMode.init(rawValue:))
        self.init(startMode: mode ?? .solo, languagePairs: try fields.decode([CardPair].self, forKey: .languagePairs))
    }

    private enum CodingKeys: String, CodingKey { case startMode, languagePairs }

    private static func cleaned(_ pairs: [CardPair]) -> [CardPair] {
        var seen = Set<String>()
        let kept = pairs.filter { $0.isValid && seen.insert($0.key).inserted }
        return kept.isEmpty ? [CardPair("zh", "en")] : Array(kept.prefix(limit))
    }

    public var isFull: Bool { languagePairs.count >= Self.limit }

    public func index(of pair: CardPair) -> Int? { languagePairs.firstIndex { $0.matches(pair) } }
    public func contains(_ pair: CardPair) -> Bool { index(of: pair) != nil }

    /// 加在最后。满了、已经有了、两边一样，都不加。
    @discardableResult
    public mutating func add(_ pair: CardPair) -> Bool {
        guard pair.isValid, !isFull, !contains(pair) else { return false }
        languagePairs.append(pair)
        return true
    }

    /// 最后一张删不掉。
    @discardableResult
    public mutating func remove(_ pair: CardPair) -> Bool {
        guard languagePairs.count > 1, let index = index(of: pair) else { return false }
        languagePairs.remove(at: index)
        return true
    }

    /// 按这个顺序排。没提到的（这一版不认识的语言）留在原来的位置上。
    public mutating func arrange(_ order: [CardPair]) {
        let slots = languagePairs.indices.filter { slot in order.contains { $0.matches(languagePairs[slot]) } }
        let sorted = order.compactMap { pair in languagePairs.first { $0.matches(pair) } }
        guard slots.count == sorted.count else { return }
        for (slot, pair) in zip(slots, sorted) { languagePairs[slot] = pair }
    }

    /// 两台手机都改过：从 `base` 开始，这台做的改动加到另一台存好的上面。
    /// 两边合起来超过上限时，先存到云端的留下，这台新加的不加（2026-12-27 Ralph 定）。
    public static func merge(base: TranslationPreferences, mine: TranslationPreferences, theirs: TranslationPreferences) -> TranslationPreferences {
        let old = Set(base.languagePairs.map(\.key)), kept = Set(mine.languagePairs.map(\.key))
        var pairs = theirs.languagePairs.filter { !old.contains($0.key) || kept.contains($0.key) }
        // 删掉又反着加回来的：用这台现在的方向。
        for (index, pair) in pairs.enumerated() {
            guard let own = mine.languagePairs.first(where: { $0.matches(pair) }), !base.languagePairs.contains(own) else { continue }
            pairs[index] = own
        }
        for pair in mine.languagePairs where !old.contains(pair.key) && !pairs.contains(where: { $0.matches(pair) }) && pairs.count < limit { pairs.append(pair) }
        if pairs.isEmpty { pairs = mine.languagePairs }
        // 这台换过顺序、换过默认：听这台的，另一台新加的排在后面。
        let wasOrder = base.languagePairs.map(\.key).filter(kept.contains)
        let isOrder = mine.languagePairs.map(\.key).filter(old.contains)
        if wasOrder != isOrder {
            let own = mine.languagePairs.compactMap { pair in pairs.first { $0.matches(pair) } }
            pairs = own + pairs.filter { pair in !own.contains { $0.matches(pair) } }
        }
        return TranslationPreferences(startMode: mine.startMode != base.startMode ? mine.startMode : theirs.startMode, languagePairs: pairs)
    }
}

/// 云端存着的那一份。`updatedAt` 原样留着：服务器按微秒比，换成日期再写回去会差一点，变成「别处改过」。
public struct SavedPreferences: Codable, Equatable, Sendable {
    public var preferences: TranslationPreferences
    public var updatedAt: String

    public init(_ preferences: TranslationPreferences, updatedAt: String) {
        self.preferences = preferences
        self.updatedAt = updatedAt
    }
}

public enum CloudPreferences: Equatable, Sendable {
    /// 服务器还没有这个接口：只存在这台手机上。
    case unavailable
    /// 这个账户还没存过。
    case empty
    case saved(SavedPreferences)
}

/// 这台手机上的一份，和上次跟云端对上时的样子。
public struct PreferencesSync: Codable, Equatable, Sendable {
    public private(set) var current: TranslationPreferences
    private var synced: TranslationPreferences?
    public private(set) var stamp: String?

    public init(_ current: TranslationPreferences = .standard) { self.current = current }

    private var base: TranslationPreferences { synced ?? .standard }
    /// 有改动还没存到云端。从来没改过、云端也没有，就不用存。
    public var needsUpload: Bool { current != base }

    public mutating func edit(_ change: (inout TranslationPreferences) -> Void) { change(&current) }

    /// 读到了云端现在的样子；这台还没存上去的改动加在上面。返回因为满了没加上的那几张。
    @discardableResult
    public mutating func receive(_ saved: SavedPreferences?) -> [CardPair] {
        guard let saved else {
            synced = nil
            stamp = nil
            return []
        }
        let mine = current, before = base
        current = .merge(base: before, mine: mine, theirs: saved.preferences)
        synced = saved.preferences
        stamp = saved.updatedAt
        return mine.languagePairs.filter { !before.contains($0) && !current.contains($0) }
    }

    /// 存好了。存的途中又改过的，留着下次存。
    public mutating func didSave(_ sent: TranslationPreferences, as saved: SavedPreferences) {
        if current == sent { current = saved.preferences }
        synced = saved.preferences
        stamp = saved.updatedAt
    }
}

/// 读写云端的那两个请求，测试里换成假的。
public protocol PreferencesCloud: Sendable {
    func loadPreferences() async throws -> CloudPreferences
    /// `base` 是上次读到的 `updatedAt`；别的手机改过就回 409。
    func savePreferences(_ preferences: TranslationPreferences, base: String?) async throws -> SavedPreferences
    /// 对一次之前拿一份，这一趟都用它。`owner`：这台手机上的卡是谁的；登录着的是另一个人时是 nil，不能对。
    func preferences(ownedBy owner: String?) async -> PreferencesCloud?
}

extension PreferencesCloud {
    public func preferences(ownedBy owner: String?) async -> PreferencesCloud? { self }
}

/// 只替一次登录收发的翻译卡，从 `CloudAPIClient.preferences(ownedBy:)` 拿。中途换了人，再用它都抛 `CloudAPIError.signInChanged`。
struct SignedInPreferences: PreferencesCloud {
    let api: CloudAPIClient
    let signIn: Int

    func loadPreferences() async throws -> CloudPreferences { try await api.loadPreferences(during: signIn) }

    func savePreferences(_ preferences: TranslationPreferences, base: String?) async throws -> SavedPreferences {
        try await api.savePreferences(preferences, base: base, during: signIn)
    }
}

/// 「自定义」里的选择：先存在这台手机上，马上生效；有网时再和账户里的对上。
@MainActor @Observable
public final class PreferencesStore {
    public private(set) var current: TranslationPreferences
    /// 两台手机同时加卡、合起来满了，这台没加上的那几张。主页正用着的话，语言不换。
    @ObservationIgnored private var crowdedOut: [CardPair] = []
    @ObservationIgnored private var state: PreferencesSync
    @ObservationIgnored private let cloud: PreferencesCloud?
    @ObservationIgnored private let persist: (Data?) -> Void
    @ObservationIgnored private let pause: Duration
    /// 这台手机上的卡是谁的。
    @ObservationIgnored private let owner: () -> String?
    /// 换了人、退出登录就加一：还在路上的请求回来时不再算数。
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var exchange: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// 服务器没有这个接口，这次打开 App 不再问。
    @ObservationIgnored public private(set) var isUnavailable = false
    /// 服务器说这份不对（比如还没开通的语言）：不改就不再发同样的。
    @ObservationIgnored private var refused: TranslationPreferences?

    /// `data`：上次存在这台手机上的。`pause`：连着改时等多久才存到云端。`owner`：这台手机上的卡是谁的，不知道是 nil。
    public init(owner: @escaping () -> String? = { nil }, data: Data? = nil, cloud: PreferencesCloud? = nil, pause: Duration = .seconds(1),
                persist: @escaping (Data?) -> Void = { _ in }) {
        let state = data.flatMap { try? JSONDecoder().decode(PreferencesSync.self, from: $0) } ?? PreferencesSync()
        self.state = state
        current = state.current
        self.cloud = cloud
        self.pause = pause
        self.owner = owner
        self.persist = persist
    }

    /// 固定的一份，不存盘、不联网：预览访客、截图用。
    public init(fixed preferences: TranslationPreferences) {
        state = PreferencesSync(preferences)
        current = preferences
        cloud = nil
        pause = .zero
        owner = { nil }
        persist = { _ in }
    }

    public func edit(_ change: (inout TranslationPreferences) -> Void) {
        state.edit(change)
        guard state.current != current else { return }
        publish()
        guard cloud != nil, !isUnavailable else { return }
        waiting?.cancel()
        waiting = Task { [weak self, pause] in
            guard (try? await Task.sleep(for: pause)) != nil else { return }
            await self?.sync(readsFirst: false)
        }
    }

    /// 看一次就清掉。
    public func takeCrowdedOut() -> [CardPair] {
        defer { crowdedOut = [] }
        return crowdedOut
    }

    /// 打开 App、回到前台时和云端对一次。没网、出错都不出声，下次再来。
    public func sync() async { await sync(readsFirst: true) }

    /// 退出登录、换了账户：这台手机上的清掉，回到最初的一张卡。
    public func reset() {
        generation += 1
        waiting?.cancel()
        exchange?.cancel()
        waiting = nil
        exchange = nil
        refused = nil
        isUnavailable = false
        crowdedOut = []
        state = PreferencesSync()
        if current != state.current { current = state.current }
        persist(nil)
    }

    /// 退出登录、换人登录：这个账户的卡收在这台手机里，等它再登录时拿回来，别的账户看不到；眼前的清掉。
    /// 服务器没有存卡的接口、或者还没来得及存上去时，不这样做就全丢了。
    public func leave(owner: String?, shelf: UserDefaults) {
        if let owner {
            shelf.set(state == PreferencesSync() ? nil : try? JSONEncoder().encode(state), forKey: Self.shelfKey(owner))
        }
        reset()
    }

    /// 登录进来：这台手机上收着这个账户的卡就拿回来，之后照常和云端对。
    public func enter(owner: String, shelf: UserDefaults) {
        let key = Self.shelfKey(owner)
        guard let data = shelf.data(forKey: key) else { return }
        shelf.removeObject(forKey: key)
        // 眼前已经有改动的（一直没登出）听眼前的。
        guard state == PreferencesSync(), let saved = try? JSONDecoder().decode(PreferencesSync.self, from: data) else { return }
        state = saved
        publish()
    }

    private static func shelfKey(_ owner: String) -> String { "lt.translation.preferences.of." + owner }

    private func publish() {
        if current != state.current { current = state.current }
        persist(try? JSONEncoder().encode(state))
    }

    private func sync(readsFirst: Bool) async {
        guard let cloud, !isUnavailable else { return }
        // 同一时间只有一趟在路上；后来的等它走完再走自己的。
        while let exchange { await exchange.value }
        guard !isUnavailable, readsFirst || state.needsUpload else { return }
        let run = generation
        let task = Task { [weak self] in
            await self?.talk(to: cloud, readsFirst: readsFirst, run: run)
            guard let self, run == generation else { return }
            exchange = nil
        }
        exchange = task
        await task.value
    }

    private func talk(to everyone: PreferencesCloud, readsFirst: Bool, run: Int) async {
        guard let cloud = await everyone.preferences(ownedBy: owner()), run == generation else { return }
        // 从没对上过的先读一次，免得盖掉账户里已有的卡。
        var reads = readsFirst || state.stamp == nil
        // 别的手机一直在改时也不无休止地试。
        for _ in 0..<5 {
            do {
                if reads {
                    let found = try await cloud.loadPreferences()
                    guard run == generation else { return }
                    switch found {
                    case .unavailable:
                        isUnavailable = true
                        return
                    case .empty: state.receive(nil)
                    case .saved(let saved):
                        crowdedOut = state.receive(saved)
                    }
                    publish()
                    reads = false
                }
                guard state.needsUpload, state.current != refused else { return }
                let sent = state.current
                do {
                    let saved = try await cloud.savePreferences(sent, base: state.stamp)
                    guard run == generation else { return }
                    state.didSave(sent, as: saved)
                    publish()
                } catch let error as CloudAPIError where error.statusCode == 409 {
                    guard run == generation else { return }
                    reads = true
                } catch let error as CloudAPIError where error.statusCode == 400 {
                    guard run == generation else { return }
                    refused = sent
                    return
                }
            } catch {
                return
            }
        }
    }
}

extension CloudAPIClient: PreferencesCloud {
    private struct PreferencesBody: Encodable {
        let startMode: TranslationPreferences.StartMode
        let languagePairs: [CardPair]
        let baseUpdatedAt: String?
    }

    private struct PreferencesReply: Decodable {
        struct Saved: Decodable {
            let updatedAt: String
        }
        let preferences: TranslationPreferences?
        let saved: Saved?

        private enum CodingKeys: String, CodingKey { case preferences }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            preferences = try fields.decodeIfPresent(TranslationPreferences.self, forKey: .preferences)
            saved = try fields.decodeIfPresent(Saved.self, forKey: .preferences)
        }

        var value: SavedPreferences? {
            guard let preferences, let saved else { return nil }
            return SavedPreferences(preferences, updatedAt: saved.updatedAt)
        }
    }

    public func loadPreferences() async throws -> CloudPreferences { try await loadPreferences(during: nil) }

    public func savePreferences(_ preferences: TranslationPreferences, base: String?) async throws -> SavedPreferences {
        try await savePreferences(preferences, base: base, during: nil)
    }

    func loadPreferences(during signIn: Int?) async throws -> CloudPreferences {
        do {
            let reply: PreferencesReply = try await send("account/preferences", method: "GET", body: Optional<String>.none, during: signIn)
            return reply.value.map(CloudPreferences.saved) ?? .empty
        } catch let error as CloudAPIError where error.statusCode == 404 {
            return .unavailable
        }
    }

    func savePreferences(_ preferences: TranslationPreferences, base: String?, during signIn: Int?) async throws -> SavedPreferences {
        let reply: PreferencesReply = try await send("account/preferences", method: "PUT",
                                                     body: PreferencesBody(startMode: preferences.startMode, languagePairs: preferences.languagePairs,
                                                                           baseUpdatedAt: base), during: signIn)
        guard let saved = reply.value else { throw CloudAPIError(statusCode: 200, code: "invalid_response") }
        return saved
    }
}

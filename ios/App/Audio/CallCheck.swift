#if DEBUG || PREVIEW_BYPASS
import AVFoundation
import LiveTransCore

/// 只会给翻译授权的假服务器，不联网。
final class GrantServer: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var values = (asked: 0, delay: 0.0, life: 300.0, refuses: false)

    /// 申请过几次。
    var asked: Int { lock.withLock { values.asked } }
    /// 过几秒才回。
    var delay: Double { get { lock.withLock { values.delay } } set { lock.withLock { values.delay = newValue } } }
    /// 给的授权还能用几秒。
    var life: Double { get { lock.withLock { values.life } } set { lock.withLock { values.life = newValue } } }
    var refuses: Bool { get { lock.withLock { values.refuses } } set { lock.withLock { values.refuses = newValue } } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // 结束会话、报用量也走这里：照收，不算申请。
        guard request.url!.path.hasSuffix("/translation-sessions") else {
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!)
        }
        let (number, delay, life, refuses) = lock.withLock {
            values.asked += 1
            return values
        }
        if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
        let until = ISO8601DateFormatter().string(from: Date().addingTimeInterval(life))
        let body = refuses ? #"{"code":"quota_exhausted","message":"test"}"#
            : #"{"session_id":"s\#(number)","user_id":"u","install_id":"test","token":"t","expires_at":"\#(until)"}"#
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: refuses ? 403 : 201, httpVersion: nil, headerFields: nil)!)
    }
}

/// 测试用（`-LTEchoCheck YES -LTEchoCall face|solo`，正式包里没有）：念到一半来电话，看恢复以后念了哪几块。
/// 话筒、播放引擎、来电处理都是真的，只有文字和译音是编的、来电是自己发的通知，不连服务器。
/// `-LTEchoCall duo`：按着话筒时念不念。消着回声：讨论只停正在念的，短频快不停；加 `-LTEchoNever YES` 是没有回声消除：都等松手。
/// `-LTEchoCall ears`：连着耳机，两种戴法各从哪边出、谁按话筒停谁、换戴法、拔掉又连回来。
/// `-LTEchoCall talk|talksolo`：自己说到一半来电话，已经说的送没送去翻、念没念。
/// `-LTEchoCall quiet`：按着话筒不说话，松手以后三个点收不收、后面那句念不念得出来。
/// `-LTEchoCall slide`：短频快按着不放、不说话，在两边来回滑；松手以后马上说一句。
/// `-LTEchoCall links`：短频快滑过去以后，什么时候才去连翻译服务。授权由假服务器给，连接只记下来，不真的连。
/// `-LTEchoCall move`：说到一半换网络（Wi-Fi 换到蜂窝）。授权和连接同上，通了、断了由这里说。
/// 每句 10 块、一共 2 秒；第 3 句第 5 块的编号是 34，报告里写的就是交出去放的编号。
@MainActor @Observable
final class CallCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private let isSolo: Bool
    @ObservationIgnored private let isDuo: Bool
    @ObservationIgnored private let isTalk: Bool
    @ObservationIgnored private let isEars: Bool
    @ObservationIgnored private let isQuiet: Bool
    @ObservationIgnored private let isSlide: Bool
    @ObservationIgnored private let isLinks: Bool
    @ObservationIgnored private let isMove: Bool
    @ObservationIgnored private let grants = GrantServer()
    /// 和 `queued` 一一对应：从哪里出的。
    @ObservationIgnored private var places: [SpeechPlace] = []
    @ObservationIgnored private var player = TTSPlayer()
    @ObservationIgnored private var session: FaceToFaceSession?
    @ObservationIgnored private var solo: TranslationController?
    @ObservationIgnored private var turns: [Int: UUID] = [:]
    @ObservationIgnored private var queued: [Int] = []
    @ObservationIgnored private var lines: [String] = []

    init?(kind: String) {
        guard ["face", "solo", "duo", "ears", "quiet", "slide", "links", "move", "talk", "talksolo"].contains(kind) else { return nil }
        isSolo = kind.hasSuffix("solo")
        isDuo = kind == "duo"
        isTalk = kind.hasPrefix("talk")
        isEars = kind == "ears"
        isQuiet = kind == "quiet"
        isSlide = kind == "slide"
        isLinks = kind == "links"
        isMove = kind == "move"
    }

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        if isEars { AudioSessionSetup.pretendsHeadphones = true }
        let address = URL(string: "http://127.0.0.1:9")!, countsLinks = isSlide || isLinks || isMove
        let api = countsLinks ? CloudAPIClient(baseURL: address, tokens: InMemoryTokenStore(TestServer.tokens), transport: grants)
            : CloudAPIClient(baseURL: address, tokens: InMemoryTokenStore())
        if isSolo {
            let solo = TranslationController(api: api, installId: "test")
            self.solo = solo
            player = await solo.listenForTest()
            guard solo.phase == .listening else { report = "没查成：单向没开起来"; return }
        } else {
            let session = FaceToFaceSession(api: api, installId: "test", history: nil, player: player, recorder: AudioRecorder()) { _ in nil }
            self.session = session
            session.openForTest(countsLinks: countsLinks)
            guard await wait(10, until: { EchoFix.neverCancels || self.isEars ? session.hearsSpeakerForTest : self.player.isOnMicrophone }) else { report = "没查成：话筒没开起来"; return }
        }
        player.onSchedule = { [weak self] item in
            self?.queued.append(Int(item.samples.first ?? 0))
            self?.places.append(.speaker)
        }
        player.onEar = { [weak self] piece in
            self?.queued.append(Int(piece.item.samples.first ?? 0))
            self?.places.append(piece.place)
        }
        await pause(2.5)
        if isEars, let session { return await ears(session) }
        if isQuiet, let session { return await quiet(session) }
        if isSlide, let session { return await slide(session) }
        if isLinks, let session { return await links(session) }
        if isMove, let session { return await move(session) }
        if isDuo, let session { return EchoFix.neverCancels ? await talk(session) : await talkThrough(session) }
        if isTalk {
            if let session { await cut(session) } else if let solo { await cut(solo) }
            return
        }

        // 断的时候第 3 句只到了前 4 块；停着时又到 3 块，恢复以后才到最后 3 块。
        for (name, seconds) in [("很快恢复", 2.0), ("很久才恢复", 11)] {
            say(1, 0...9)
            say(2, 0...9)
            say(3, 0...3)
            await pause(3)
            note("\(name)：先在念", player.isPlaying ? [] : [1], [])
            interrupt(.began)
            await pause(0.3)
            let since = queued.count
            note("\(name)：打断就停", player.isPlaying ? [1] : [], [])
            say(3, 4...6)
            await pause(seconds)
            interrupt(.ended)
            await pause(1.5)
            say(3, 7...9)
            await pause(0.5)
            note("\(name)：耽搁的都不念", Array(queued[since...]), [])
            finish()
            await fresh(4, name)
        }

        // 排着的那一句，文字和声音停着的时候才到。
        say(1, 0...9)
        await pause(0.5)
        interrupt(.began)
        await pause(0.3)
        var since = queued.count
        say(2, 0...9)
        interrupt(.ended)
        await pause(1.5)
        interrupt(.began)
        await pause(0.5)
        say(2, 8...9)
        interrupt(.ended)
        await pause(1.5)
        say(2, 8...9)
        await pause(0.5)
        note("断两次：耽搁的都不念", Array(queued[since...]), [])
        finish()
        await fresh(5, "断两次")

        // 系统没说恢复，只是回到主屏把话筒重新开了。
        say(1, 0...4)
        await pause(0.5)
        player.lineEngine.stop()
        interrupt(.began)
        await pause(0.5)
        since = queued.count
        solo?.setConversationInputVisible(true)
        session?.setInputVisible(false)
        session?.setInputVisible(true)
        await pause(3)
        say(1, 5...9)
        await pause(0.5)
        note("没说恢复：耽搁的都不念", Array(queued[since...]), [])
        finish()
        await fresh(6, "没说恢复")

        // 来电话时本来就没在念。
        interrupt(.began)
        await pause(1)
        interrupt(.ended)
        await pause(1.5)
        await fresh(7, "没在念")

        solo?.stop()
        session?.stop()
        report = "查完了；" + lines.joined(separator: "；")
    }

    // MARK: - 按着话筒不说话

    /// 话筒、按下、滑过去、松手都是真的，收到的声音换成定好的：一点声音没有，或者很响。
    private func quiet(_ session: FaceToFaceSession) async {
        var shown: [SubtitleTranscript.Line] = []
        session.onLines = { shown = $0 }
        var speaks = false
        session.soundForTest = { samples in samples.indices.map { speaks ? ($0 / 20 % 2 == 0 ? 6_000 : -6_000) : 0 } }

        /// 说完的字幕照旧留在屏幕上：只看这一段新出来的。
        var old: Set<UUID> = []
        var fresh: [SubtitleTranscript.Line] { shown.filter { !old.contains($0.id) } }
        func next() async {
            await rest(session)
            old = Set(shown.map(\.id))
        }

        // 连按四次都没说话。
        var ids: [UUID] = []
        for _ in 1...4 {
            session.press(.near, source: "zh", target: "en", isDuo: true)
            await pause(0.8)
            check("按着时先占一句", shown.count == 1 && shown[0].source.isEmpty)
            guard let id = session.recordingForTest else { report = "没查成：没在收音"; return }
            ids.append(id)
            session.release(.near)
            await pause(0.6)
            check("没声音：松手就收掉", shown.isEmpty)
        }
        check("没声音：照样送去翻", ids.allSatisfy { session.isSealedForTest($0) } && session.hasPending)

        // 说得很轻、没听出来：晚到的字照样出来，按说的先后。
        session.textForTest("第三句", id: ids[2])
        session.textForTest("第二句", id: ids[1])
        check("晚到的字按先后显示", shown.map(\.source) == ["第二句", "第三句"])
        await next()

        // 前面那轮没声音，后面那句照念；前面的晚到，等后面的念完。
        session.press(.near, source: "zh", target: "en", isDuo: true)
        await pause(0.8)
        guard let first = session.recordingForTest else { report = "没查成：没在收音"; return }
        session.release(.near)
        await pause(0.6)
        let second = session.turnForTest(.far)
        let since = queued.count
        session.textForTest("后一句", id: second)
        voice(second, 20...24, session)
        await pause(0.3)
        note("没声音的不挡后面", Array(queued[since...]), Array(20...24))
        session.textForTest("前一句", id: first)
        voice(first, 10...14, session)
        voice(second, 25...29, session)
        session.completeForTest(second)
        await pause(0.3)
        note("晚到的等念完再念", Array(queued[since...]), Array(20...29) + Array(10...14))
        await next()

        // 有声音的照旧占着等。
        speaks = true
        session.press(.near, source: "zh", target: "en", isDuo: true)
        await pause(0.8)
        session.release(.near)
        await pause(0.6)
        check("有声音：照旧占着", fresh.count == 1 && fresh[0].source.isEmpty && fresh[0].isOpen)
        await next()

        // 滑到另一边：前一轮没声音，只收前一轮的。前一轮的尾巴最多晚 0.35 秒到，过了再出声。
        speaks = false
        session.press(.near, source: "zh", target: "en", isDuo: true)
        await pause(0.8)
        session.turn(to: .far, source: "zh", target: "en")
        await pause(0.6)
        speaks = true
        await pause(0.8)
        check("滑过去：只收没声音的", fresh.map(\.side) == [.far])
        session.release(.far)
        await pause(0.6)
        check("滑过去：后一轮照旧占着", fresh.map(\.side) == [.far])
        await next()

        // 反过来：前一轮说了，滑过去没说。
        session.press(.near, source: "zh", target: "en", isDuo: true)
        await pause(0.8)
        session.turn(to: .far, source: "zh", target: "en")
        speaks = false
        await pause(0.8)
        session.release(.far)
        await pause(0.6)
        check("滑过去没说：只留前一轮", fresh.map(\.side) == [.near])
        await next()

        session.stop()
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func voice(_ id: UUID, _ pieces: ClosedRange<Int>, _ session: FaceToFaceSession) {
        for piece in pieces { session.voiceForTest(PCMPacketizer.encode([Int16](repeating: Int16(piece), count: 3_200)), id: id) }
    }

    /// 2026-12-31 Ralph 真机上的操作：短频快里按着不放、不说话，在两个说话键之间来回滑。
    private func slide(_ session: FaceToFaceSession) async {
        var shown: [SubtitleTranscript.Line] = []
        session.onLines = { shown = $0 }
        var speaks = false
        session.soundForTest = { samples in samples.indices.map { speaks ? ($0 / 20 % 2 == 0 ? 6_000 : -6_000) : 0 } }

        var side = SubtitleTranscript.Side.near, ids: [UUID] = [], slowest = 0.0
        session.press(side, source: "zh", target: "en", isDuo: true)
        await pause(0.5)
        // 每边停 0.3、0.4、0.5、0.6 秒，一共滑 10 次。
        for turn in 0..<10 {
            guard let id = session.recordingForTest else { report = "没查成：没在收音"; return }
            ids.append(id)
            side = side == .near ? .far : .near
            let start = Date()
            session.turn(to: side, source: "zh", target: "en")
            // 尾巴没等到时 0.35 秒兜底，见 `finishInput`。
            let isGone = await wait(0.4, until: { shown.allSatisfy { $0.side == side } })
            slowest = max(slowest, Date().timeIntervalSince(start))
            check("滑走的马上收掉", isGone)
            await pause(max(0, 0.3 + Double(turn % 4) * 0.1 - Date().timeIntervalSince(start)))
            check("最多只有按着的这一方", shown.count <= 1 && shown.allSatisfy { $0.side == side })
        }
        guard let last = session.recordingForTest else { report = "没查成：没在收音"; return }
        ids.append(last)
        lines.append("最慢 \(Int(slowest * 1_000)) 毫秒收掉")
        session.release(side)
        await pause(0.4)
        check("松手一句不留", shown.isEmpty)
        check("滑过去的直接结束", Set(ids).count == 11 && ids.dropFirst().allSatisfy { session.isGoneForTest($0) })
        check("按下的那轮照样送", session.isSealedForTest(ids[0]))
        check("滑了十次一条没连", session.linksForTest.map { $0.id } == [ids[0]])

        // 马上说一句：按下的那轮还没收完。
        speaks = true
        session.press(.near, source: "zh", target: "en", isDuo: true)
        await pause(0.8)
        guard let said = session.recordingForTest else { report = "没查成：没在收音"; return }
        session.release(.near)
        await pause(0.4)
        check("说的这句占着等", shown.count == 1 && shown[0].id == said && shown[0].source.isEmpty)
        let since = queued.count
        session.textForTest("说的这句", id: said)
        voice(said, 20...29, session)
        await pause(0.3)
        check("说的这句出字", shown.map(\.source) == ["说的这句"])
        note("说的这句马上念", Array(queued[since...]), Array(20...29))
        check("念的时候空的还没收完", session.isSealedForTest(ids[0]))
        check("说的这句连上了", session.linksForTest.map { $0.id } == [ids[0], said])
        await rest(session)
        check("最后只有说的这句", shown.map(\.source) == ["说的这句"])

        session.stop()
        report = "查完了；" + lines.joined(separator: "；")
    }

    /// 短频快滑过去：听到有人说话、或者录满 0.8 秒才去连（`TalkTurn.linkAfter`）。按下的第一句照旧马上连。
    private func links(_ session: FaceToFaceSession) async {
        var shown: [SubtitleTranscript.Line] = [], messages: [String] = [], waits = 0
        session.onLines = { shown = $0 }
        session.onError = { messages.append($0) }
        session.onWaiting = { if $0 { waits += 1 } }
        var speaks = false
        session.soundForTest = { samples in samples.indices.map { speaks ? ($0 / 20 % 2 == 0 ? 6_000 : -6_000) : 0 } }

        /// 说完的字幕照旧留在屏幕上：只看这一段新出来的。
        var old: Set<UUID> = []
        var fresh: [SubtitleTranscript.Line] { shown.filter { !old.contains($0.id) } }
        func next() async {
            await rest(session)
            old = Set(shown.map(\.id))
        }

        func press(_ target: String = "en") async -> UUID? {
            speaks = false
            session.press(.near, source: "zh", target: target, isDuo: true)
            await pause(0.5)
            return session.recordingForTest
        }
        /// 滑到对面，返回这一轮。
        func slide(_ side: SubtitleTranscript.Side = .far, _ target: String = "en") -> UUID? {
            session.turn(to: side, source: "zh", target: target)
            return session.recordingForTest
        }
        func count(_ id: UUID) -> Int { session.linksForTest.filter { $0.id == id }.count }
        /// 收到的一个采样都不少地排着，而且确实有说话的声音。
        func isWhole(_ id: UUID) -> Bool {
            let sounds = session.soundsForTest[id] ?? []
            return sounds.contains { $0 != 0 } && session.packetsForTest(id).starts(with: PCMPacketizer.encode(sounds))
        }
        func delay(_ id: UUID, since start: Date) -> Int {
            session.linksForTest.first { $0.id == id }.map { Int($0.at.timeIntervalSince(start) * 1_000) } ?? -1
        }

        // 滑过去马上说。量三次开口到开始连隔了多久。
        for turn in 1...3 {
            guard let first = await press() else { report = "没查成：没在收音"; return }
            check("按下的第一句马上连", count(first) == 1)
            speaks = true
            let start = Date()
            guard let id = slide() else { report = "没查成：没在收音"; return }
            check("滑过去那一下还没连", count(id) == 0)
            await pause(0.9)
            session.release(.far)
            await pause(0.5)
            let late = delay(id, since: start)
            lines.append("第 \(turn) 次开口到开始连 \(late) 毫秒")
            check("马上说：只连一条", count(id) == 1)
            check("马上说：半秒内就连", late >= 0 && late < 500)
            check("马上说：开头不丢", isWhole(id) && session.soundsForTest[id]?.first != 0)
            check("马上说：照样送去翻", session.isSealedForTest(id))
            await next()
        }

        // 停一会儿才开口：半秒是听到了才连，0.8 秒是差不多录满了。
        for (name, quiet) in [("停半秒才说", 0.5), ("停 0.8 秒才说", 0.8)] {
            guard await press() != nil, let id = slide() else { report = "没查成：没在收音"; return }
            await pause(quiet)
            let before = count(id)
            speaks = true
            await pause(0.7)
            session.release(.far)
            await pause(0.5)
            if quiet < TalkTurn.linkAfter - 0.2 { check("\(name)：开口以前没连", before == 0) }
            check("\(name)：只连一条", count(id) == 1)
            check("\(name)：开头不丢", isWhole(id) && session.isSealedForTest(id))
            session.textForTest("对面说的", id: id)
            check("\(name)：照样出字", fresh.map(\.source) == ["对面说的"])
            await next()
        }

        // 刚开口就滑走：最后一小段声音里才听到，也算说了。
        guard await press() != nil, let short = slide() else { report = "没查成：没在收音"; return }
        await pause(0.3)
        speaks = true
        await pause(0.15)
        _ = slide(.near)
        await pause(0.5)
        session.release(.near)
        await pause(0.5)
        check("刚开口就滑走：照样连", count(short) == 1 && isWhole(short) && session.isSealedForTest(short))
        await next()

        // 没听到人说话，但录满了：照样连、照样送，占的位置松手就收，出了字再显示。
        guard await press() != nil, let full = slide() else { report = "没查成：没在收音"; return }
        await pause(1.3)
        check("录满：照样连", count(full) == 1)
        session.release(.far)
        await pause(0.5)
        check("录满：照样送", session.isSealedForTest(full) && fresh.isEmpty)
        let sounds = session.soundsForTest[full] ?? []
        check("录满：声音都在", sounds.count >= Int(TalkTurn.linkAfter * 16_000)
              && session.packetsForTest(full).count >= sounds.count * 2)
        session.textForTest("很轻的一句", id: full)
        check("录满：出了字再显示", fresh.map(\.source) == ["很轻的一句"])
        await next()
        check("有授权时没报正在连", waits == 0 && messages.isEmpty)

        // 授权在滑的途中才回来（换了语言，要重新申请）：没开口的那几轮不连，按下的第一句照连。
        grants.delay = 0.9
        var asked = grants.asked
        guard let early = await press("ja") else { report = "没查成：没在收音"; return }
        check("途中回来：按下就申请", grants.asked == asked + 1 && count(early) == 0)
        var ids: [UUID] = [], side = SubtitleTranscript.Side.near
        for _ in 0..<4 {
            side = side == .near ? .far : .near
            guard let id = slide(side, "ja") else { report = "没查成：没在收音"; return }
            ids.append(id)
            await pause(0.4)
        }
        check("途中回来：第一句连上", count(early) == 1)
        check("途中回来：没开口的不连", ids.allSatisfy { count($0) == 0 })
        speaks = true
        await pause(0.5)
        session.release(side)
        await pause(0.5)
        check("途中回来：开了口的连", ids.dropLast().allSatisfy { count($0) == 0 } && count(ids[3]) == 1 && isWhole(ids[3]))
        check("途中回来：只申请一次", grants.asked == asked + 1)
        await rest(session)

        // 授权快到期：滑过去就申请，不等开口；申请回来还没开口的也不连。
        grants.delay = 0
        grants.life = 46
        guard await press("ko") != nil else { report = "没查成：没在收音"; return }
        await pause(1.5)
        grants.life = 300
        asked = grants.asked
        guard let next = slide(.far, "ko") else { report = "没查成：没在收音"; return }
        await pause(0.4)
        check("快到期：滑过去就申请", grants.asked == asked + 1)
        check("快到期：没开口不连", count(next) == 0)
        session.release(.far)
        await pause(0.5)
        check("快到期：没说就结束", session.isGoneForTest(next) && count(next) == 0)
        await rest(session)

        // 申请不到：还没开口的不算连不上，不提示；开了口还不行才提示。
        grants.life = 46
        guard await press("fr") != nil else { report = "没查成：没在收音"; return }
        await pause(1.5)
        grants.refuses = true
        messages = []
        waits = 0
        guard let failed = slide(.far, "fr") else { report = "没查成：没在收音"; return }
        await pause(0.4)
        check("申请不到：没开口不提示", messages.isEmpty && waits == 0 && session.recordingForTest == failed)
        speaks = true
        await pause(0.6)
        check("申请不到：开了口才提示", messages.count == 1 && count(failed) == 0)
        grants.refuses = false
        await rest(session)

        session.stop()
        report = "查完了；" + lines.joined(separator: "；")
    }

    /// 说到一半换网络：旧的断了，新的还没接上，系统说没有网。声音都在，接着等，接上了从头翻。
    private func move(_ session: FaceToFaceSession) async {
        var shown: [SubtitleTranscript.Line] = [], messages: [String] = []
        session.onLines = { shown = $0 }
        session.onError = { messages.append($0) }
        session.soundForTest = { samples in samples.indices.map { $0 / 20 % 2 == 0 ? 6_000 : -6_000 } }
        func count(_ id: UUID) -> Int { session.linksForTest.filter { $0.id == id }.count }
        var waits: [Bool] = []
        session.onWaiting = { if waits.last != $0 { waits.append($0) } }
        /// 每次去连都报 `code`（不写就一直没有回音），直到过了 `seconds` 秒、或者这一轮没了。返回一共过了几秒。
        func refuse(_ id: UUID, _ code: URLError.Code?, since began: Date, for seconds: Double = 16) async -> Double {
            var seen = count(id)
            while Date().timeIntervalSince(began) < seconds, !session.isGoneForTest(id) {
                if let code, count(id) > seen {
                    seen = count(id)
                    session.failForTest(id, code)
                }
                await pause(0.05)
            }
            return Date().timeIntervalSince(began)
        }
        /// 说一句，连上了，松手。
        func speakOnce() async -> UUID? {
            session.press(.near, source: "zh", target: "en")
            await pause(1)
            guard let id = session.recordingForTest else { return nil }
            session.readyForTest(id)
            session.release(.near)
            await pause(0.5)
            return id
        }

        // 按着说到一半。
        session.press(.near, source: "zh", target: "en")
        await pause(1)
        guard let said = session.recordingForTest else { report = "没查成：没在收音"; return }
        session.readyForTest(said)
        session.failForTest(said, .networkConnectionLost)
        await pause(0.8)
        check("断了：马上重接", count(said) == 2)
        session.failForTest(said, .notConnectedToInternet)
        await pause(0.8)
        check("还没接上：接着试", count(said) == 3)
        check("还没接上：话筒不停", session.recordingForTest == said && messages.isEmpty)
        session.failForTest(said, .notConnectedToInternet)
        session.release(.near)
        // 第二次起大约隔 1 秒。
        await pause(1.8)
        check("松手以后：接着试", count(said) == 4 && messages.isEmpty)
        let sounds = session.soundsForTest[said] ?? []
        check("接上了：声音一个不少", !sounds.isEmpty && session.packetsForTest(said).starts(with: PCMPacketizer.encode(sounds)))
        session.readyForTest(said)
        await pause(9)
        check("接上以后等译文不算在内", !session.isGoneForTest(said) && messages.isEmpty)
        session.textForTest("换网前后说的", id: said)
        check("接上了：出字", shown.map(\.source).contains("换网前后说的"))
        await rest(session)

        // 锁着长谈，前面已经翻出过句子：接着说的是新的一段。
        session.press(.near, source: "zh", target: "en")
        session.lock(.near)
        await pause(1)
        guard let first = session.recordingForTest else { report = "没查成：第二次没在收音"; return }
        session.readyForTest(first)
        session.textForTest("前面说的", id: first)
        let cutAt = Date()
        session.failForTest(first, .networkConnectionLost)
        await pause(0.5)
        guard let next = session.recordingForTest, next != first else { report = "没查成：没接着收音"; return }
        session.failForTest(next, .notConnectedToInternet)
        await pause(0.8)
        check("长谈：接着收、接着试", session.recordingForTest == next && count(next) == 2 && messages.isEmpty)
        session.release(.near)
        let took = await refuse(next, nil, since: cutAt)
        check("长谈：从断的那一刻算 10 秒", (9.8...12).contains(took) && messages.count == 1)
        messages = []
        await rest(session)

        // 从头就没有网：照旧马上提示。
        session.press(.near, source: "zh", target: "en")
        await pause(1)
        guard let none = session.recordingForTest else { report = "没查成：第三次没在收音"; return }
        session.failForTest(none, .notConnectedToInternet)
        check("从头没网：马上提示", messages.count == 1 && session.recordingForTest == nil && count(none) == 1)
        await rest(session)

        // 连上过，后来一直没网。
        messages = []
        guard let offline = await speakOnce() else { report = "没查成：第四次没在收音"; return }
        waits = []
        var began = Date()
        session.failForTest(offline, .networkConnectionLost)
        var spent = await refuse(offline, .notConnectedToInternet, since: began)
        check("一直没网：10 秒到点就停", (8.9...12).contains(spent) && session.isGoneForTest(offline))
        check("一直没网：大约每秒一次", (9...13).contains(count(offline)))
        check("一直写着正在连接", waits == [false, true, false] || waits == [true, false])
        lines.append("一共连了 \(count(offline)) 次，\(Int(spent * 10)) 个 0.1 秒停下，显示 \(waits)")
        var isToldOnce = messages.count == 1
        await rest(session)

        // 前一句断着、还在接着试，另一边接着说：网是断的，不是从头就没有，两句都不丢。
        messages = []
        guard let mine = await speakOnce() else { report = "没查成：换人说没在收音"; return }
        session.failForTest(mine, .networkConnectionLost)
        session.press(.far, source: "zh", target: "en")
        await pause(1)
        guard let theirs = session.recordingForTest, theirs != mine else { report = "没查成：对方没在收音"; return }
        session.failForTest(theirs, .notConnectedToInternet)
        await pause(0.8)
        check("断着时换人说：接着收、接着试", session.recordingForTest == theirs && count(theirs) == 2 && messages.isEmpty)
        session.release(.far)
        await pause(0.5)
        for (id, text) in [(mine, "断网前说的"), (theirs, "断网时说的")] {
            session.readyForTest(id)
            session.textForTest(text, id: id)
        }
        check("断着时换人说：接上了两句都在", ["断网前说的", "断网时说的"].allSatisfy { shown.map(\.source).contains($0) } && messages.isEmpty)
        await rest(session)

        // 短频快滑过去说也一样；一直没接上，两句一起停，只提示一次。
        messages = []
        session.press(.near, source: "zh", target: "en", isDuo: true)
        await pause(1)
        guard let before = session.recordingForTest else { report = "没查成：滑之前没在收音"; return }
        session.readyForTest(before)
        began = Date()
        session.failForTest(before, .networkConnectionLost)
        session.turn(to: .far, source: "zh", target: "en")
        await pause(1.5)
        guard let after = session.recordingForTest, after != before else { report = "没查成：滑过去没在收音"; return }
        session.failForTest(after, .notConnectedToInternet)
        await pause(0.8)
        check("断着时滑过去说：接着收、接着试", session.recordingForTest == after && count(after) == 2 && messages.isEmpty)
        session.release(.far)
        spent = await refuse(before, nil, since: began)
        await pause(1)
        check("断着时滑过去说：一起停、只提示一次", (9.8...12).contains(spent) && session.isGoneForTest(after) && messages.count == 1)
        await rest(session)

        // 再去连的那一次一直没有回音。
        messages = []
        guard let stuck = await speakOnce() else { report = "没查成：第五次没在收音"; return }
        began = Date()
        session.failForTest(stuck, .networkConnectionLost)
        spent = await refuse(stuck, nil, since: began)
        check("卡在握手里：10 秒到点就停", (9.8...12).contains(spent) && count(stuck) == 2)
        isToldOnce = isToldOnce && messages.count == 1
        await rest(session)

        // 授权不认了，再申请的那一次一直没有回音。
        messages = []
        guard let asking = await speakOnce() else { report = "没查成：第六次没在收音"; return }
        grants.delay = 30
        began = Date()
        session.errorForTest(asking, AgentProtocol.invalidAuthorization)
        spent = await refuse(asking, nil, since: began)
        check("卡在申请会话里：10 秒到点就停", (9.8...12).contains(spent) && count(asking) == 1)
        await pause(2)
        check("到点只提示一次", isToldOnce && messages.count == 1)
        grants.delay = 0
        await rest(session)

        // 服务说它正在重启：照旧最多 20 秒。
        messages = []
        guard let restarting = await speakOnce() else { report = "没查成：第七次没在收音"; return }
        began = Date()
        session.errorForTest(restarting, AgentProtocol.serviceRestarting)
        _ = await refuse(restarting, .badServerResponse, since: began, for: 11.5)
        check("服务重启：过了 10 秒还在等", !session.isGoneForTest(restarting) && messages.isEmpty)
        let tries = count(restarting)
        while count(restarting) == tries, !session.isGoneForTest(restarting), Date().timeIntervalSince(began) < 22 { await pause(0.05) }
        session.readyForTest(restarting)
        session.textForTest("重启前说的", id: restarting)
        check("服务重启：起来了接着翻", shown.map(\.source).contains("重启前说的") && messages.isEmpty)
        await rest(session)

        session.stop()
        report = "查完了；" + lines.joined(separator: "；")
    }

    // MARK: - 自己说到一半

    private func cut(_ session: FaceToFaceSession) async {
        var messages: [String] = []
        session.onError = { messages.append($0) }

        // 锁着说到一半，电话没接：已经说的照样翻、照样存、不念；接着说的是新的一段，照常念。
        session.press(.near, source: "zh", target: "en")
        session.lock(.near)
        await pause(1.5)
        guard let half = session.recordingForTest else { report = "没查成：没在收音"; return }
        interrupt(.began)
        await pause(0.8)
        check("没接：已经说的送去翻", session.isSealedForTest(half))
        turns[1] = half
        say(1, 0...4)
        interrupt(.ended)
        await pause(1.5)
        var since = queued.count
        say(1, 5...9)
        await pause(0.5)
        note("没接：只出字不念", Array(queued[since...]), [])
        check("没接：存得下来", session.unsavedCount == 1)
        guard let rest = session.recordingForTest, rest != half else { report = "没查成：没接着收音"; return }
        session.release(.near)
        turns[2] = rest
        since = queued.count
        say(2, 0...9)
        await pause(0.5)
        note("没接：接着说的照常念", Array(queued[since...]), (0...9).map { 20 + $0 })
        check("没接：没有提示", messages.isEmpty)
        await self.rest(session)

        // 接了电话，话筒开不了：前面说过的不丢，也不请人再说一次。
        session.press(.near, source: "zh", target: "en")
        await pause(1.5)
        guard let said = session.recordingForTest else { report = "没查成：第二次没在收音"; return }
        interrupt(.began)
        session.takeMicrophoneForTest()
        await pause(0.8)
        check("接了：已经说的送去翻", session.isSealedForTest(said))
        check("接了：不请人再说", messages.isEmpty && session.recordingForTest == nil)
        interrupt(.ended)
        await pause(1.5)
        await self.rest(session)

        // 刚按下、一点声音都没收到：照旧请人再说一次。
        session.press(.near, source: "zh", target: "en")
        session.takeMicrophoneForTest()
        check("没收到声音：请人再说", messages.count == 1)
        session.stop()
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func cut(_ solo: TranslationController) async {
        solo.halfForTest("说到一半")
        let before = solo.queuedForTest
        interrupt(.began)
        await pause(0.5)
        check("半句收尾", solo.queuedForTest - before >= 15)
        solo.textForTest("第1句")
        check("字照出", solo.lines.count == 1 && solo.lines[0].completedAt != nil)
        interrupt(.ended)
        await pause(1.5)
        var since = queued.count
        say(1, 1...9)
        await pause(0.5)
        note("只出字不念", Array(queued[since...]), [])
        since = queued.count
        say(2, 0...9)
        await pause(0.5)
        note("新的照常念", Array(queued[since...]), (0...9).map { 20 + $0 })

        // 没在说的时候来电话：不用补。
        let quiet = solo.queuedForTest
        interrupt(.began)
        await pause(0.5)
        check("没在说就不补", solo.queuedForTest == quiet)
        interrupt(.ended)
        await pause(1)
        solo.stop()
        report = "查完了；" + lines.joined(separator: "；")
    }

    // MARK: - 按着话筒时

    /// 消着回声。
    private func talkThrough(_ session: FaceToFaceSession) async {
        let third = (0...9).map { 30 + $0 }
        func speak() async {
            for n in 1...3 { say(n, 0...9) }
            await pause(3)
        }

        // 短频快：边听边念，正在念的不停，新到的也照念。断过才会重排，所以一块都不多交。第 4 句是按下之前说的。
        await speak()
        turns[4] = session.turnForTest(.far)
        var since = queued.count
        session.press(.near, source: "zh", target: "en", isDuo: true)
        await pause(0.4)
        note("短频快：按下不停", Array(queued[since...]) + (player.isPlaying ? [] : [-1]), [])
        say(4, 0...9)
        await pause(0.3)
        note("短频快：按着照念新的", Array(queued[since...]), (0...9).map { 40 + $0 })
        check("短频快：都念完", await wait(12, until: { !self.player.isPlaying }) && session.recordingForTest != nil)
        session.release(.near)
        await rest(session)

        // 讨论：只停正在念的那句，后面排着的接着念。
        await speak()
        since = queued.count
        session.press(.near, source: "zh", target: "en")
        await pause(1)
        note("讨论：排着的接着念", Array(queued[since...]) + (player.isPlaying ? [] : [-1]), third)
        session.release(.near)
        await rest(session)

        // 同一个人一口气说了两句：断掉的那句后来的声音不念，之后新出的那句照念。
        say(1, 0...4)
        await pause(0.5)
        since = queued.count
        session.press(.far, source: "zh", target: "en")
        say(1, 5...9)
        await pause(0.5)
        note("讨论：断掉的不冒半句", Array(queued[since...]) + (player.isPlaying ? [-1] : []), [])
        if let id = turns[1] {
            session.textForTest("同一轮的第二句", id: id)
            for piece in 0...4 { session.voiceForTest(PCMPacketizer.encode([Int16](repeating: Int16(50 + piece), count: 3_200)), id: id) }
        }
        await pause(0.3)
        note("讨论：同一轮新的一句照念", Array(queued[since...]), Array(50...54))
        session.release(.far)
        await rest(session)

        session.stop()
        report = "查完了；" + lines.joined(separator: "；")
    }

    /// 没有回声消除：讨论、短频快一样。
    private func talk(_ session: FaceToFaceSession) async {
        func press(isDuo: Bool = true) { session.press(.near, source: "zh", target: "en", isDuo: isDuo) }
        /// 念到第 2 句的一半。
        func speak() async {
            for n in 1...3 { say(n, 0...9) }
            await pause(3)
        }
        let third = (0...9).map { 30 + $0 }

        // 念到一半的第 2 句不要了，第 3 句和按着时新到的第 4 句等松手，按顺序念。
        var since = 0
        for (name, isDuo) in [("短频快", true), ("讨论", false)] {
            await speak()
            turns[4] = session.turnForTest(.far)
            since = queued.count
            press(isDuo: isDuo)
            await pause(0.5)
            say(4, 0...9)
            await pause(1)
            note("\(name)：说话时没有声音", Array(queued[since...]) + (player.ownEngine.isRunning ? [-1] : []), [])
            since = queued.count
            session.release(.near)
            await pause(0.5)
            note("\(name)：松手按顺序念", Array(queued[since...]), Array(30...49))
            await rest(session)
        }

        // 念到一半按下，那句剩下的声音按着的时候才到：松手也不冒半句。
        say(1, 0...4)
        await pause(0.5)
        press()
        since = queued.count
        say(1, 5...9)
        await pause(0.5)
        session.release(.near)
        await pause(0.5)
        note("断掉的不冒半句", Array(queued[since...]), [])
        await rest(session)

        // 滑到另一边以后，前面说的两句译音才到。
        turns[1] = session.turnForTest(.near)
        turns[2] = session.turnForTest(.far)
        press()
        await pause(0.8)
        session.turn(to: .far, source: "zh", target: "en")
        since = queued.count
        for n in 1...2 { say(n, 0...9) }
        await pause(1.5)
        note("滑过去还停着", Array(queued[since...]) + (player.ownEngine.isRunning ? [-1] : []), [])
        since = queued.count
        session.release(.far)
        await pause(0.5)
        note("滑过去松手都念", Array(queued[since...]), Array(10...29))
        await rest(session)

        // 按下时话筒还关着：已经知道不消回声，马上就停，不用等开好了再断第二句。
        session.setInputVisible(false)
        await pause(1)
        await speak()
        session.setInputVisible(true)
        since = queued.count
        press()
        note("话筒还关着也马上停", player.yields && !player.ownEngine.isRunning ? [] : [-1], [])
        _ = await wait(10, until: { session.hearsSpeakerForTest })
        await pause(0.5)
        note("话筒开好还停着", Array(queued[since...]) + (player.ownEngine.isRunning ? [-1] : []), [])
        since = queued.count
        session.release(.near)
        await pause(0.5)
        note("话筒开好：松手念后面的", Array(queued[since...]), third)
        await rest(session)

        // 说着话来电话：耽搁的不念，松手也不补念。
        await speak()
        press()
        await pause(0.5)
        since = queued.count
        interrupt(.began)
        await pause(1.5)
        interrupt(.ended)
        await pause(1.5)
        session.release(.near)
        await pause(0.5)
        note("说话时来电话：耽搁的都不念", Array(queued[since...]), [])
        await rest(session)
        await fresh(4, "说话时来电话")

        // 戴着耳机，讨论、短频快一样：我按下，我耳机里那句马上停、不补念；我说的要从手机出，也等松手（2026-12-30 Ralph 定）。
        AudioSessionSetup.pretendsHeadphones = true
        for (name, isDuo) in [("短频快", true), ("讨论", false)] {
            player.choose(.onlyMe)
            say(2, 0...9)
            await pause(0.8)
            say(3, 0...9)
            finish()
            since = queued.count
            press(isDuo: isDuo)
            await pause(1)
            note("戴着耳机：\(name)按下就停", Array(queued[since...]) + (player.voicesForTest.isEmpty ? [] : [-1]), [])
            session.release(.near)
            await pause(1.5)
            note("戴着耳机：\(name)松手念后面的", Array(queued[since...]), third)
            await rest(session)
        }
        AudioSessionSetup.pretendsHeadphones = nil

        session.stop()
        report = "查完了；" + lines.joined(separator: "；")
    }

    /// 连着耳机。单数句是我说的，双数句是对方说的。模拟器插不了耳机，连没连、换哪边出声是编的，念法是真的。
    private func ears(_ session: FaceToFaceSession) async {
        func press(_ side: SubtitleTranscript.Side = .near) { session.press(side, source: "zh", target: "en", isDuo: true) }
        func pieces(_ n: Int) -> [Int] { (0...9).map { n * 10 + $0 } }
        /// 这一句都从哪里出的。
        func from(_ n: Int, since: Int) -> [SpeechPlace] {
            zip(queued[since...], places[since...]).filter { $0.0 / 10 == n }.map { $0.1 }
        }
        func all(_ found: [SpeechPlace], _ place: SpeechPlace) -> Bool { !found.isEmpty && found.allSatisfy { $0 == place } }
        func plug(_ isOn: Bool) {
            AudioSessionSetup.pretendsHeadphones = isOn
            AudioSessionSetup.pretendedExit = isOn ? .ears : .speaker
            let reason: AVAudioSession.RouteChangeReason = isOn ? .newDeviceAvailable : .oldDeviceUnavailable
            NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(),
                                            userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
        }
        var asked: [Bool] = []
        player.onLink = { asked.append($0) }

        // 只有我戴：对方说的进耳机；我说的换到手机放，换好以前不出声，换好从第一个字念。
        check("默认只有我戴", player.link.isOn && player.link.use == .onlyMe)
        AudioSessionSetup.exitDelay = 2
        var since = queued.count
        say(2, 0...9)
        await pause(0.3)
        note("只有我戴：对方说的", Array(queued[since...]), pieces(2))
        check("只有我戴：进两只耳机", all(from(2, since: since), .bothEars))
        since = queued.count
        say(3, 0...9)
        finish()
        await pause(2)
        note("只有我戴：没换好不念", Array(queued[since...]), [])
        _ = await wait(6, until: { self.queued.count > since })
        await pause(0.2)
        note("只有我戴：换好从头念", Array(queued[since...]), pieces(3))
        check("只有我戴：从手机出", all(from(3, since: since), .speaker) && AudioSessionSetup.exit == .speaker)
        await rest(session)

        // 没在念时，谁一按下就先换好。
        AudioSessionSetup.exitDelay = 0.2
        press(.far)
        check("对方按下：先换回耳机", await wait(3, until: { AudioSessionSetup.exit == .ears }))
        session.release(.far)
        await rest(session)
        press()
        check("我按下：先换到手机", await wait(3, until: { AudioSessionSetup.exit == .speaker }))
        session.release(.near)
        await rest(session)

        // 正从手机念我说的，对方按下：停手机的，不补念。
        say(3, 0...9)
        finish()
        await pause(0.5)
        since = queued.count
        press(.far)
        await pause(0.5)
        note("只有我戴：对方按下停手机的", Array(queued[since...]) + (player.voicesForTest.isEmpty ? [] : [-1]), [])
        session.release(.far)
        await pause(1)
        note("只有我戴：停掉的不补念", Array(queued[since...]), [])
        await rest(session)

        // 一直换不成：等 3 秒，从现在能出声的地方念。
        say(2, 0...0)
        _ = await wait(4, until: { AudioSessionSetup.exit == .ears })
        await rest(session)
        AudioSessionSetup.exitDelay = -1
        since = queued.count
        say(3, 0...9)
        await pause(2)
        note("换不成：先等", Array(queued[since...]), [])
        _ = await wait(6, until: { self.queued.count > since })
        await pause(0.2)
        note("换不成：3 秒后照念", Array(queued[since...]), pieces(3))
        await rest(session)
        AudioSessionSetup.exitDelay = 0.2
        plug(false)
        await pause(0.3)
        plug(true)
        _ = await wait(10, until: { session.hearsSpeakerForTest })
        await pause(1)

        // 一人一只：两边同时念。我按下只停我那只，对方那只照念；新到的等松手。
        player.choose(.oneEach)
        since = queued.count
        say(2, 0...9)
        say(3, 0...9)
        await pause(0.5)
        check("一人一只：对方说的进左耳", all(from(2, since: since), .leftEar))
        check("一人一只：我说的进右耳", all(from(3, since: since), .rightEar))
        check("一人一只：两边同时念", player.voicesForTest.count == 2)
        press()
        await pause(0.3)
        check("一人一只：我按下只停我的", player.voicesForTest == [.rightEar])
        since = queued.count
        say(4, 0...9)
        await pause(2.5)
        note("一人一只：我按着，我那只安静", Array(queued[since...]), [])
        session.release(.near)
        await pause(0.4)
        note("一人一只：松手再念", Array(queued[since...]), pieces(4))
        await rest(session)
        say(2, 0...9)
        say(3, 0...9)
        await pause(0.5)
        press(.far)
        await pause(0.3)
        check("一人一只：对方按下只停对方的", player.voicesForTest == [.leftEar])
        session.release(.far)
        await rest(session)

        // 左右对调：我说的进左耳给对方。
        player.swap(true)
        since = queued.count
        say(3, 0...9)
        await pause(0.4)
        check("左右对调：我说的进左耳", all(from(3, since: since), .leftEar))
        await rest(session)
        player.swap(HeadphoneUse.isSwapped())

        // 我那句还没翻完，对方后说的先翻好：不等。
        let mine = session.turnForTest(.near), theirs = session.turnForTest(.far)
        session.textForTest("还没翻完", id: mine)
        session.textForTest("先翻好了", id: theirs)
        since = queued.count
        session.voiceForTest(PCMPacketizer.encode([Int16](repeating: 60, count: 3_200)), id: theirs)
        await pause(0.3)
        note("一人一只：不等对方那句", Array(queued[since...]), [60])
        session.completeForTest(mine)
        session.completeForTest(theirs)
        await rest(session)

        // 念到一半换戴法：这一句照原样念完，下一句才换。
        say(2, 0...4)
        await pause(0.3)
        player.choose(.onlyMe)
        since = queued.count
        say(2, 5...9)
        await pause(0.3)
        check("念到一半换戴法：这句不变", all(from(2, since: since), .leftEar) && queued.count == since + 5)
        say(4, 0...9)
        _ = await wait(6, until: { !from(4, since: since).isEmpty })
        await pause(0.2)
        check("念到一半换戴法：下一句才换", all(from(4, since: since), .bothEars))
        await rest(session)

        // 突然拔掉：耳机里没念完的、后面才到的旧声音都不念；新的一句等 2 秒，没连回来从手机出。
        player.choose(.oneEach)
        say(2, 0...4)
        await pause(0.3)
        since = queued.count
        plug(false)
        await pause(0.2)
        check("拔掉：马上停", !player.isPlaying)
        say(2, 5...9)
        await pause(0.2)
        note("拔掉：断掉的不冒半句", Array(queued[since...]), [])
        say(4, 0...9)
        finish()
        await pause(0.6)
        note("拔掉：新的先等", Array(queued[since...]), [])
        _ = await wait(6, until: { self.queued.count > since })
        await pause(0.3)
        note("拔掉：没连回来从手机念", Array(queued[since...]), pieces(4))
        check("拔掉：从手机出", all(from(4, since: since), .speaker))
        await rest(session)

        // 一分钟内连回来：接着用刚才选的，不再问。2 秒内连回来的，等着的那句进耳机。
        asked = []
        plug(true)
        _ = await wait(10, until: { session.hearsSpeakerForTest })
        await pause(1)
        check("连回来：接着用刚才选的", player.link.isOn && player.link.use == .oneEach && !asked.contains(true))
        plug(false)
        since = queued.count
        say(4, 0...9)
        finish()
        await pause(0.4)
        plug(true)
        await pause(0.6)
        note("马上连回来：等着的照念", Array(queued[since...]), pieces(4))
        check("马上连回来：进耳机", all(from(4, since: since), .leftEar))
        await rest(session)

        // 拔掉时正从手机念：这句念完。
        player.choose(.onlyMe)
        say(3, 0...9)
        finish()
        _ = await wait(6, until: { self.player.voicesForTest == [.speaker] })
        await pause(0.6)
        since = queued.count
        plug(false)
        check("拔掉时正从手机念：念完", await wait(10, until: { !self.player.isPlaying }) && queued.last == 39 && queued.dropFirst(since).first.map { $0 > 30 } == true)

        await wiredEars(session, plug: plug)
        player.onLink = nil
        AudioSessionSetup.pretendedOutput = .bluetooth
        AudioSessionSetup.pretendsHeadphones = nil
        session.stop()
        report = "查完了；" + lines.joined(separator: "；")
    }

    /// 有线耳机：「只有我戴」时扬声器也出声，消着回声，我按着话筒照念；「一人一只」不消。当音箱用的蓝牙设备不算耳机。
    private func wiredEars(_ session: FaceToFaceSession, plug: (Bool) -> Void) async {
        func press() { session.press(.near, source: "zh", target: "en", isDuo: true) }
        AudioSessionSetup.pretendedOutput = .wired
        AudioSessionSetup.exitDelay = 0.2
        plug(true)
        player.choose(.onlyMe)
        await rest(session)
        press()
        check("有线：只有我戴消回声", await wait(10, until: { session.cancelsEchoForTest }))
        session.release(.near)
        await rest(session)
        let since = queued.count
        say(3, 0...9)
        finish()
        _ = await wait(6, until: { self.player.voicesForTest == [.speaker] })
        press()
        await pause(0.4)
        check("有线：我按着，扬声器照念", player.voicesForTest == [.speaker])
        check("有线：念完", await wait(10, until: { !self.player.isPlaying }) && Set(queued[since...]) == Set((0...9).map { 30 + $0 }))
        session.release(.near)
        await rest(session)
        player.choose(.oneEach)
        press()
        check("有线：一人一只不消", await wait(10, until: { session.hearsSpeakerForTest }))
        session.release(.near)
        await rest(session)
        plug(false)

        // 当音箱用：不算连着耳机，从扬声器那一路放。
        AudioSessionSetup.pretendedOutput = .bluetooth
        plug(true)
        if let device = AudioSessionSetup.device {
            player.setLoud(true, device: device)
            check("当音箱用：不算耳机", !player.link.isOn && !AudioSessionSetup.usesHeadphones)
            player.setLoud(false, device: device)
            check("不当音箱用：又算耳机", player.link.isOn)
        }
        plug(false)
    }

    /// 换下一项：剩下的都停掉，等引擎歇下来。
    private func rest(_ session: FaceToFaceSession) async {
        finish()
        session.dropTalksForTest()
        player.stop()
        await pause(1.5)
    }

    /// 恢复以后新的一句：一块不少、从头念完。
    private func fresh(_ n: Int, _ name: String) async {
        let since = queued.count
        say(n, 0...9)
        finish()
        await pause(0.3)
        note("\(name)：新的照常念", Array(queued[since...]), (0...9).map { n * 10 + $0 })
        note("\(name)：念完了", await wait(8, until: { !self.player.isPlaying }) ? [] : [1], [])
        await pause(1.5)
    }

    // MARK: - 编的译文

    /// 第一块前面先来这一句的译文，和服务器的先后一样。
    private func say(_ n: Int, _ pieces: ClosedRange<Int>) {
        let isNew = pieces.lowerBound == 0
        for piece in pieces {
            let data = PCMPacketizer.encode([Int16](repeating: Int16(n * 10 + piece), count: 3_200))
            if let solo {
                if isNew, piece == 0 { solo.textForTest("第\(n)句") }
                solo.voiceForTest(data)
            } else if let session {
                // 一句一轮，前面的先说完。
                if isNew, piece == 0 { finish(before: n) }
                let id = turns[n] ?? session.turnForTest(n % 2 == 0 ? .far : .near)
                turns[n] = id
                if isNew, piece == 0 { session.textForTest("第\(n)句", id: id) }
                session.voiceForTest(data, id: id)
            }
        }
    }

    /// 还开着的那几轮都说完了。
    private func finish(before end: Int = .max) {
        for n in turns.keys.sorted() where n < end { if let id = turns.removeValue(forKey: n) { session?.completeForTest(id) } }
    }

    private func interrupt(_ type: AVAudioSession.InterruptionType) {
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
                                        userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue])
    }

    /// 换到话筒的引擎上时，没念完的会再排一次：那几块必须正好是末尾的一截。
    private func note(_ name: String, _ got: [Int], _ want: [Int]) {
        var left = got.starts(with: want) ? Array(got.dropFirst(want.count)) : [-1]
        while let first = left.first, let place = want.firstIndex(of: first), left.starts(with: want[place...]) {
            left.removeFirst(want.count - place)
        }
        lines.append("\(name) \(left.isEmpty ? "对" : "错")[\(got.map(String.init).joined(separator: " "))]")
    }

    private func check(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private func wait(_ seconds: Double, until done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if done() { return true }
            await pause(0.05)
        }
        return done()
    }
}
#endif

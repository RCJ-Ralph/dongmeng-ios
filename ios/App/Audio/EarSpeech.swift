import AVFoundation
import LiveTransCore

/// 面对面连着耳机时念译文：我听的、对方听的各一条，「一人一只」时两只同时念（2026-12-30 Ralph 定）。
/// 谁听哪边、谁按着话筒要停谁，都在 `EarQueue`；这里只管出声、和系统要扬声器还是耳机。都在主线程上用。
final class EarSpeech {
    /// 有译文要念时才接线，见 `TTSPlayer.own`。
    private let own = EarLine(engine: AVAudioEngine())
    /// 现在从哪条线出声。话筒开着消回声时是话筒那条。
    private lazy var line = own
    /// 话筒那个引擎正在重开：等它开好再接着念；等不到就回自己的引擎念。
    private var holding: DispatchWorkItem?
    private var queue: EarQueue
    /// 话筒说它在消回声。
    private var cancels = false
    private(set) var link: HeadphoneLink
    /// 选好「一人一只」后只念给对方听的那一句。
    private let greeting = EarGreeting()
    /// 现在从耳机还是扬声器出，正不正在换。
    private var road = SpeechSwitch(exit: .ears)
    /// 最后一块交出去以后的收尾；又有新的来就作废。
    private var tail: DispatchWorkItem?
    /// 刚断开，等耳机连回来。
    private var waiting: DispatchWorkItem?
    /// 念着的时候引擎停下又接着放了几次。
    private var resumes = 0
    /// 电话占着：蓝牙会换一条线路，不算拔掉。
    var isBlocked = false {
        didSet { if oldValue, !isBlocked { readRoute() } }
    }

    /// 念到哪几句、哪几边在出声变了。
    var onVoice: (() -> Void)?
    /// 连上、断开、换了戴法。`isNew`：新的一次连接，要问怎么戴；1 分钟内连回来的不算。
    var onLink: ((_ isNew: Bool) -> Void)?
    /// 这几轮不念了，后面才传来的旧声音也不要。
    var onCut: ((Set<UUID>) -> Void)?
    /// 耳机不在了：这些改从扬声器念。
    var onSpeaker: (([SpeechBacklog.Item]) -> Void)?
    /// 念完、引擎停下了。
    var onRest: (() -> Void)?

    init() {
        let usual = HeadphoneUse.usual()
        link = HeadphoneLink(usual: usual)
        queue = EarQueue(use: usual)
        queue.isSwapped = HeadphoneUse.isSwapped()
        // 换从哪边出声、话筒开关都可能让引擎停下，没放完的不会再回调。
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: own.engine, queue: .main) { [weak self] _ in
            self?.engineStopped()
        }
    }

    var isEmpty: Bool { queue.isEmpty }
    var isResting: Bool { queue.isEmpty && tail == nil && !own.engine.isRunning }
    var voiced: Set<UUID> { queue.voiced }
    /// 正从哪几边出声。
    var places: [SpeechPlace] { queue.places }

    /// 这一句归这里念：连着耳机；或者刚断开，本来要进耳机的先等几秒。
    func takes(_ speaker: SubtitleTranscript.Side) -> Bool {
        if link.isOn { return true }
        return link.waits(at: Self.now) != nil && !queue.place(for: EarQueue.Listener(hearing: speaker)).isAloud
    }

    func add(_ samples: [Int16], speaker: SubtitleTranscript.Side, line: UUID?, turn: UUID?) {
        endGreeting()
        queue.add(samples, speaker: speaker, line: line, turn: turn)
        if link.isOn { feed() } else { waitForReturn() }
    }

    /// 只管这一次连接。正在念的照原样念完，下一轮才换。
    /// `partner`：对方的语言。他自己选了「一人一只」时给，在对方那只里念一句从这里听。
    func choose(_ use: HeadphoneUse, partner: String? = nil) {
        endGreeting()
        link.choose(use)
        queue.use = link.use
        onLink?(false)
        feed()
        greet(in: partner)
    }

    /// 左右对调。正在念的照原样念完，下一轮才换。
    func swap(_ isSwapped: Bool) {
        endGreeting()
        queue.isSwapped = isSwapped
    }

    private func greet(in language: String?) {
        guard link.isOn, !isBlocked, let line = HeadphoneGreeting.line(for: language), let id = queue.greet() else { return }
        greeting.read(line) { [weak self] samples in
            guard let self, queue.greet(samples, in: id) else { return }
            feed()
        }
    }

    private func endGreeting() {
        guard queue.isGreeting else { return }
        greeting.stop()
        guard queue.endGreeting() else { return }
        if line.isWired { line.nodes[EarQueue.Listener.partner.rawValue].stop() }
        onVoice?()
        if queue.isEmpty { finishTail() }
    }

    /// 有人按下、松开话筒。该停的马上停、不补念，返回是哪几轮；排着的等松手。
    /// `isCancelling`：话筒消着回声，扬声器不用让。
    func listen(to side: SubtitleTranscript.Side?, isCancelling: Bool) -> Set<UUID> {
        readRoute()
        if side != nil { endGreeting() }
        cancels = isCancelling
        heed()
        let (stopped, turns) = queue.talk(side)
        for listener in stopped where line.isWired { line.nodes[listener.rawValue].stop() }
        if !stopped.isEmpty { onVoice?() }
        guard link.isOn else { return turns }
        if let exit = queue.early { change(to: exit) }
        if !stopped.isEmpty, queue.isEmpty { finishTail() }
        feed()
        return turns
    }

    /// 从话筒那个引擎出声，系统才消得掉。换回自己的引擎就不算消着：
    /// 说话途中连上耳机、话筒重开的那一下，扬声器也不能出声。
    private func heed() { queue.isCancelling = cancels && line !== own }

    /// 看一眼连没连耳机、现在从哪边出。插拔、系统换好了哪边出声、按话筒时都要看。
    func readRoute() {
        guard !isBlocked else { return }
        guard let channels = AudioSessionSetup.headphoneChannels else { return unplugged() }
        let wasOn = link.isOn, before = link.use
        let isNew = link.connect(channels: channels, usual: .usual(), at: Self.now)
        queue.use = link.use
        if !wasOn {
            waiting?.cancel()
            waiting = nil
            road = SpeechSwitch(exit: AudioSessionSetup.exit)
        }
        if road.next != nil || !queue.isSounding { road.arrived(AudioSessionSetup.exit) }
        if road.exit == .ears { AudioSessionSetup.settled() }
        if !wasOn || before != link.use { onLink?(isNew) }
        feed()
    }

    /// 耳机里没念完的、排着要进耳机的都不念，不会突然外放；扬声器那句接着念完。
    private func unplugged() {
        guard link.isOn else { return }
        endGreeting()
        link.disconnect(at: Self.now)
        let (turns, rest) = queue.unplug()
        halt()
        onVoice?()
        onLink?(false)
        if !turns.isEmpty { onCut?(turns) }
        if rest.isEmpty { onRest?() } else { onSpeaker?(rest) }
    }

    private func waitForReturn() {
        guard waiting == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            waiting = nil
            guard !link.isOn else { return }
            onSpeaker?(queue.drain())
        }
        waiting = item
        DispatchQueue.main.asyncAfter(deadline: .now() + (link.waits(at: Self.now) ?? 0), execute: item)
    }

    /// 能念的交出去；要换一边出声的，先去换。
    private func feed() {
        guard link.isOn, !isBlocked, holding == nil else { return }
        // 话筒那个引擎正好停了，不归这里开：先回到自己的引擎上。
        if line !== own, !line.engine.isRunning { move(to: own) }
        switch queue.next(road) {
        case .rest: break
        case .move(let exit): change(to: exit)
        case .play(let pieces):
            guard run() else { return giveUp() }
            tail?.cancel()
            tail = nil
            pieces.forEach(schedule)
            for listener in Set(pieces.map(\.listener)) where !line.nodes[listener.rawValue].isPlaying {
                line.nodes[listener.rawValue].play()
            }
            onVoice?()
        }
    }

    private func run() -> Bool {
        if line.engine.isRunning { return true }
        line = own
        heed()
        own.wire()
        let engine = own.engine
        // 从耳机换到扬声器，声道、采样率会变，要照新的接。
        let out = engine.outputNode.outputFormat(forBus: 0)
        if out.sampleRate > 0, out.channelCount > 0, engine.mainMixerNode.outputFormat(forBus: 0) != out {
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: out)
        }
        return (try? engine.start()) != nil
    }

    /// 换一条线。没念完的重新给一遍，正在念的那一小块从头念。
    private func move(to next: EarLine) {
        holding?.cancel()
        holding = nil
        let old = line
        line = next
        heed()
        // 只剩最后一点尾巴的，留给 `finishTail` 收。
        guard old !== next, !queue.isEmpty else { return }
        queue.renew()
        old.hush()
        if old === own, own.isWired { own.engine.stop() }
    }

    /// 话筒开着回声消除：之后从它的引擎出声，系统才知道扬声器在放什么。
    func join(_ next: EarLine) {
        guard next.engine.isRunning else { return }
        move(to: next)
        feed()
    }

    /// 话筒要关了，或者停了马上重开（`waits`）：没念完的都留着，拔没拔耳机由 `readRoute` 管。
    func leave(_ engine: AVAudioEngine, waits: Bool) {
        guard line !== own, line.engine === engine else { return }
        move(to: own)
        guard waits, !queue.isEmpty else { return feed() }
        let item = DispatchWorkItem { [weak self] in
            guard let self, holding != nil else { return }
            holding = nil
            feed()
        }
        holding = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: item)
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 交出去放的每一块。
    var onSchedule: ((EarQueue.Piece) -> Void)?
    #endif

    private func schedule(_ piece: EarQueue.Piece) {
        let samples = piece.item.samples
        guard let buffer = AVAudioPCMBuffer(pcmFormat: SpeechLine.format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData else { return queue.finish(piece.item.id) }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (index, sample) in samples.enumerated() {
            let frame = piece.place.frame(sample)
            channel[0][index] = frame.left
            channel[1][index] = frame.right
        }
        #if DEBUG || PREVIEW_BYPASS
        onSchedule?(piece)
        #endif
        let engine = line.engine
        line.nodes[piece.listener.rawValue].scheduleBuffer(buffer) { [weak self] in
            DispatchQueue.main.async {
                // 引擎停下、这一边被停掉时，还没放的也会报「放完了」：那些已经不在队里，不算数。
                guard let self, engine.isRunning else { return }
                self.queue.finish(piece.item.id)
                self.onVoice?()
                if self.queue.isEmpty { self.finishTail() } else { self.feed() }
            }
        }
    }

    /// 换一边出声。先把引擎停下，免得换的那一下漏出半个字。
    private func change(to exit: SpeechExit) {
        guard !queue.isSounding, road.want(exit, at: Self.now) else { return }
        // 前面最后一点声音还在路上。
        let wait = line.engine.isRunning ? 0.1 + AVAudioSession.sharedInstance().outputLatency : 0
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, road.next == exit else { return }
            stopEngine()
            AudioSessionSetup.route(to: exit) { [weak self] in self?.readRoute() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait + SpeechSwitch.patience + 0.05) { [weak self] in
            guard let self, road.giveUp(at: Self.now) else { return }
            // 换不回耳机，就是已经不在了。
            if exit == .ears { AudioSessionSetup.unplugged() }
            readRoute()
        }
    }

    private func engineStopped() {
        guard !isBlocked, line === own, queue.isSounding, !own.engine.isRunning else { return }
        // 拔掉也会先停引擎。
        guard AudioSessionSetup.headphoneChannels != nil else { return unplugged() }
        guard resumes < SpeechResume.limit else { return giveUp() }
        resumes += 1
        own.hush()
        queue.renew()
        readRoute()
    }

    /// 放不出来：排着的都不要了，不能一直算在播报。
    private func giveUp() {
        let turns = queue.turns
        stop()
        onCut?(turns)
        onRest?()
    }

    /// 回调时最后一块只是交出去了，还没放完：等一秒再停引擎，下一句来了再开。
    private func finishTail() {
        let item = DispatchWorkItem { [weak self] in
            guard let self, queue.isEmpty else { return }
            halt()
            onRest?()
        }
        tail?.cancel()
        tail = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1 + AVAudioSession.sharedInstance().outputLatency, execute: item)
    }

    func stop() {
        if queue.isGreeting { greeting.stop() }
        queue.clear()
        waiting?.cancel()
        waiting = nil
        halt()
        onVoice?()
    }

    private func halt() {
        tail?.cancel()
        tail = nil
        resumes = 0
        holding?.cancel()
        holding = nil
        // 没用过就不问系统：单向翻译每次停也会走到这里。
        if own.isWired || line !== own || road.next != nil { road = SpeechSwitch(exit: AudioSessionSetup.exit) }
        stopEngine()
    }

    private func stopEngine() {
        line.hush()
        // 话筒那个引擎还在收音，不停它。
        guard own.isWired else { return }
        own.hush()
        own.engine.stop()
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
}

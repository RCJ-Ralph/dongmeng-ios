import AVFoundation
import LiveTransCore
import os

/// 麦克风收音：把硬件格式转换成 16 kHz 单声道 PCM16 交给回调。
final class AudioCapture {
    let engine = AVAudioEngine()
    private enum CaptureError: Error { case unavailable }
    private var tapped = false
    private var makeTap: ((AVAudioConverter) -> AVAudioNodeTapBlock)?
    /// 系统的回声消除开着。只在 `AudioSessionSetup.queue` 上改。
    private(set) var cancelsEcho = false
    /// 开着回声消除时，译文接到这条线上放。
    private(set) var line: SpeechLine?
    /// 同上，连着有线耳机时用的两条。
    private(set) var ears: EarLine?
    private let target = AVAudioFormat(commonFormat: .pcmFormatInt16,
                                       sampleRate: Double(AudioFormat.sampleRate),
                                       channels: 1, interleaved: true)!

    /// 只有按住说话的那几段送去翻译；录音开着时，整条麦克风的声音都交给 `recorder`。
    /// `cancelsEcho`：把手机喇叭里正在念的译文从收到的声音里去掉。
    func start(turns: MicrophoneTurns, recorder: AudioRecorder, cancelsEcho: Bool,
               onAudio: @escaping (UUID, [Int16], Bool) -> Void) throws {
        if cancelsEcho { cancelEcho() }
        try start { [weak self, target] converter in
            var previous: UUID?
            // 翻译那条每换一轮都要重置，录音用自己的转换器才不断。
            let whole = AVAudioConverter(from: converter.inputFormat, to: target)
            if self?.cancelsEcho == true, converter.inputFormat.channelCount > 1 { whole?.channelMap = [0] }
            return { buffer, time in
                guard let self else { return }
                if recorder.isOn, let whole { recorder.append(self.convert(buffer, using: whole)) }
                let rate = buffer.format.sampleRate
                let count = Int(buffer.frameLength)
                let start = time.isHostTimeValid ? AVAudioTime.seconds(forHostTime: time.hostTime)
                    : Self.now - Double(count) / rate
                for slice in turns.take(start: start, frameCount: count, sampleRate: rate) {
                    if previous != slice.id {
                        converter.reset()
                        previous = slice.id
                    }
                    let samples = Self.trim(buffer, to: slice.frames).map { self.convert($0, using: converter) } ?? []
                    if !samples.isEmpty || slice.isLast { onAudio(slice.id, samples, slice.isLast) }
                }
            }
        }
    }

    /// 引擎开起来之前打开系统的回声消除，并把放译文的线接到同一个引擎上。这台手机开不了就照常收音。
    private func cancelEcho() {
        let input = engine.inputNode
        do { try input.setVoiceProcessingEnabled(true) } catch { return }
        cancelsEcho = true
        // 只要消回声。自动调音量会改变「有没有人在说话」的判断，不开。
        input.isVoiceProcessingAGCEnabled = false
        // 换线的那一下，译文可能还在另一个引擎上放，尽量不要被压低。
        input.voiceProcessingOtherAudioDuckingConfiguration =
            AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
        let line = SpeechLine(engine: engine)
        line.wire()
        self.line = line
        let ears = EarLine(engine: engine)
        ears.wire()
        self.ears = ears
    }

    static var now: TimeInterval { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }

    /// 只在按下和松开的边界裁掉未按住的采样，整块属于同一轮时直接复用。
    private static func trim(_ buffer: AVAudioPCMBuffer, to range: Range<Int>) -> AVAudioPCMBuffer? {
        guard !range.isEmpty else { return nil }
        if range.count == Int(buffer.frameLength) { return buffer }
        let format = buffer.format
        guard let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(range.count)) else { return nil }
        result.frameLength = result.frameCapacity
        let stride = Int(format.streamDescription.pointee.mBytesPerFrame)
        let source = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let destination = UnsafeMutableAudioBufferListPointer(result.mutableAudioBufferList)
        for (input, output) in zip(source, destination) {
            guard let src = input.mData, let dst = output.mData else { return nil }
            dst.copyMemory(from: src.advanced(by: range.lowerBound * stride), byteCount: range.count * stride)
        }
        return result
    }

    private func start(tap: @escaping (AVAudioConverter) -> AVAudioNodeTapBlock) throws {
        makeTap = tap
        try open(tap: tap)
    }

    /// 系统换了喇叭、话筒的样子，把引擎停了：就在这个引擎上按新的格式接着开。
    /// 换一个新引擎要再打开一次回声消除，那一下系统又会停它一次，来回停不下来（52544501587）。
    func resume() throws {
        guard let makeTap, !engine.isRunning else { return }
        if tapped {
            tapped = false
            engine.inputNode.removeTap(onBus: 0)
        }
        if line != nil {
            let out = engine.outputNode.outputFormat(forBus: 0)
            if out.sampleRate > 0, out.channelCount > 0, engine.mainMixerNode.outputFormat(forBus: 0) != out {
                engine.connect(engine.mainMixerNode, to: engine.outputNode, format: out)
            }
        }
        try open(tap: makeTap)
    }

    private func open(tap: (AVAudioConverter) -> AVAudioNodeTapBlock) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0,
              let converter = AVAudioConverter(from: format, to: target) else {
            throw CaptureError.unavailable
        }
        // 开了回声消除，有的机型会多给几个声道，第一个是处理好的人声。
        if cancelsEcho, format.channelCount > 1 { converter.channelMap = [0] }
        input.installTap(onBus: 0, bufferSize: 1_024, format: format, block: tap(converter))
        tapped = true
        engine.prepare()
        try engine.start()
    }

    func stop() {
        guard tapped else { return }
        tapped = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func convert(_ buffer: AVAudioPCMBuffer, using converter: AVAudioConverter) -> [Int16] {
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return [] }
        var supplied = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let channel = output.int16ChannelData, output.frameLength > 0 else { return [] }
        return Array(UnsafeBufferPointer(start: channel[0], count: Int(output.frameLength)))
    }
}

/// 对话期间只预热一次。硬件启停和系统音频配置串行执行，按压只更新采样区间。
@MainActor
final class ConversationMicrophone {
    private let turns = MicrophoneTurns()
    private var capture: AudioCapture?
    private var startup: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private let recorder: AudioRecorder
    private let player: TTSPlayer
    /// 开着回声消除时话筒没开成：这段对话不再用，照原来的办法收。
    private var avoidsEchoCancelling = false
    /// 这段对话里开成过；后来再开不成，多半是暂时的，照平时那样过一会儿再试。
    private var hasCancelledEcho = false
    /// 电话、闹钟正占着麦克风。
    private(set) var isInterrupted = false {
        didSet {
            guard isInterrupted != oldValue else { return }
            if EchoFix.dropsLateSpeech { player.isBlocked = isInterrupted }
            onInterruption?()
        }
    }
    /// 被占了，或者又还回来了。
    var onInterruption: (() -> Void)?
    private var interruption: NSObjectProtocol?
    private var restart: (() -> Void)?
    private var reroute: (() -> Void)?
    /// 单向翻译关了「念出译文」就不出声，没有回声要消，照平时那样收。
    var speaks = true {
        didSet { if speaks != oldValue { reroute?() } }
    }
    /// 面对面连着耳机「只有我戴」：我的译文从手机扬声器出来，有线的要消回声。
    var sharesSpeaker = false {
        didSet { if sharesSpeaker != oldValue { reroute?() } }
    }
    private var isStopped = false
    /// 正在原来的引擎上接着开。
    private var isReopening = false
    /// 开着回声消除时，引擎最近几次是什么时候停的。
    private var stops: [Double] = []
    /// 这一段对话里开成过：后来再开不成，多半是暂时的。
    private(set) var hasOpened = false
    /// 开着时有没有在消回声；关着、还没开好是 nil。
    private(set) var isCancelling: Bool?
    /// 外放的译文会被收进去。还没开好时看这段对话是不是已经不消回声了：是的话一按下就不念，不用等开好才断。
    var hearsSpeaker: Bool {
        if let isCancelling { return !isCancelling }
        return avoidsEchoCancelling || EchoFix.neverCancels || !AudioSessionSetup.needsEchoCancelling(sharesSpeaker: sharesSpeaker)
    }
    var onOpen: (() -> Void)?
    #if DEBUG || PREVIEW_BYPASS
    /// 已经去开了，不一定开好了。
    var hasStartedForTest: Bool { capture != nil }
    #endif

    init(recorder: AudioRecorder, player: TTSPlayer) {
        self.recorder = recorder
        self.player = player
        // 收音关着时也要听，回来才知道是不是还在通话。
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                              object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isInterrupted = raw == AVAudioSession.InterruptionType.began.rawValue
                // 没念完的译文不会再有「念完了」的回调：不清掉就一直算在念，挂断以后还会突然接着念。和单向翻译一样停掉。
                if self.isInterrupted, EchoFix.stopsForCalls { self.player.stop() }
                // 来电话、闹钟响会打断收音，结束后接着收。
                if !self.isInterrupted { self.restart?() }
            }
        }
    }

    /// 已经开着时什么都不做；开着却停了（来电话之后）就重开。
    func start(onAudio: @escaping @MainActor (UUID, [Int16], Bool) -> Void,
               onFailure: @escaping @MainActor (Error) -> Void) {
        if let capture {
            restartIfStopped(capture, onAudio: onAudio, onFailure: onFailure)
            return
        }
        let capture = AudioCapture()
        let turns = self.turns
        let recorder = self.recorder
        let mayCancel = speaks && !avoidsEchoCancelling && !EchoFix.neverCancels
        let sharesSpeaker = self.sharesSpeaker
        self.capture = capture
        let receive: @Sendable (UUID, [Int16], Bool) -> Void = { id, samples, last in
            DispatchQueue.main.async { onAudio(id, samples, last) }
        }
        #if PERF_PANEL
        let steps = MicTiming.Steps()
        #endif
        let start = DispatchWorkItem { @Sendable [weak self] in
            #if PERF_PANEL
            steps.began = MicTiming.now
            #endif
            do {
                // 还是照外放消回声开着的：原样接着用。换回平时的模式再换过来，路线要变两次，刚开的引擎又会被停。
                var cancels = mayCancel && EchoFix.keepsMode && AudioSessionSetup.isReadyForEcho(sharesSpeaker: sharesSpeaker)
                if !cancels {
                    try AudioSessionSetup.configure()
                    // 路线要等音频会话打开才看得准。
                    cancels = mayCancel && AudioSessionSetup.needsEchoCancelling(sharesSpeaker: sharesSpeaker)
                    if cancels { AudioSessionSetup.beginEchoCancelling() }
                }
                #if PERF_PANEL
                steps.ready = MicTiming.now
                #endif
                try capture.start(turns: turns, recorder: recorder, cancelsEcho: cancels, onAudio: receive)
                #if PERF_PANEL
                steps.opened = MicTiming.now
                #endif
                DispatchQueue.main.async {
                    guard let self, self.capture === capture else { return }
                    self.hasOpened = true
                    #if PERF_PANEL
                    MicTiming.opened(steps)
                    #endif
                    self.isInterrupted = false
                    self.isCancelling = capture.line != nil
                    if capture.line != nil {
                        self.hasCancelledEcho = true
                        self.join(capture)
                    }
                    self.onOpen?()
                }
            } catch {
                capture.stop()
                let cancelled = capture.cancelsEcho, isTaken = AudioSessionSetup.isTaken(error)
                DispatchQueue.main.async {
                    guard let self, self.capture === capture else { return }
                    // 不能因为消回声就用不了面对面：不开它再试一次。
                    if cancelled, !self.hasCancelledEcho, !isTaken, !self.isInterrupted {
                        self.avoidsEchoCancelling = true
                        self.suspend()
                        self.start(onAudio: onAudio, onFailure: onFailure)
                        return
                    }
                    onFailure(error)
                }
            }
        }
        startup = start
        AudioSessionSetup.queue.async(execute: start)

        // 切换耳机等情况会使系统停止引擎，需要使用新的输入格式重装 tap。
        observers = [
            NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                   object: capture.engine, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.restartIfStopped(capture, onAudio: onAudio, onFailure: onFailure) }
            },
            // 插上耳机就关掉回声消除，拔掉再打开。只看插拔：换模式也会报路线变了，跟着它重开会停不下来。
            NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification,
                                                   object: nil, queue: .main) { [weak self] note in
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                    .flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
                guard reason == .newDeviceAvailable || reason == .oldDeviceUnavailable else { return }
                MainActor.assumeIsolated { self?.restartIfRouteChanged(capture, onAudio: onAudio, onFailure: onFailure) }
            },
        ]
        restart = { [weak self] in self?.restartIfStopped(capture, onAudio: onAudio, onFailure: onFailure) }
        reroute = { [weak self] in self?.restartIfRouteChanged(capture, onAudio: onAudio, onFailure: onFailure) }
    }

    /// 和启动排在同一条队列上，不会把正在启动的当成停了。
    private func restartIfStopped(_ capture: AudioCapture, onAudio: @escaping @MainActor (UUID, [Int16], Bool) -> Void,
                                  onFailure: @escaping @MainActor (Error) -> Void) {
        let sharesSpeaker = self.sharesSpeaker
        AudioSessionSetup.queue.async { [weak self] in
            guard !capture.engine.isRunning else { return }
            let headphones = AudioSessionSetup.usesHeadphones, hasSwitched = AudioSessionSetup.hasJustSwitched
            let stays = EchoFix.keepsEngine && capture.cancelsEcho && AudioSessionSetup.isReadyForEcho(sharesSpeaker: sharesSpeaker)
            DispatchQueue.main.async {
                guard let self, self.capture === capture, !self.isReopening else { return }
                // 和播放引擎自己停下时一样：耳机没插拔就接着念，不然不念了，免得刚拔掉耳机就从喇叭里出来。
                let keepsSpeech = self.player.resumes(on: capture.engine, headphones: headphones)
                // 连着耳机时，是我们自己在耳机和扬声器之间换才停的，不算。
                if EchoFix.keepsEngine, capture.cancelsEcho, !hasSwitched {
                    let now = ProcessInfo.processInfo.systemUptime
                    self.stops = self.stops.filter { now - $0 < EchoCancelling.window } + [now]
                    // 一直停，话筒就一直收不到声音：这段对话不消回声了，照原来的办法收。
                    if EchoCancelling.givesUp(stops: self.stops.count) {
                        self.avoidsEchoCancelling = true
                        self.suspend(keepsSpeech: keepsSpeech)
                        self.start(onAudio: onAudio, onFailure: onFailure)
                        return
                    }
                }
                if stays { return self.reopen(capture, keepsSpeech: keepsSpeech, onAudio: onAudio, onFailure: onFailure) }
                self.suspend(keepsSpeech: keepsSpeech, reopens: true)
                self.start(onAudio: onAudio, onFailure: onFailure)
            }
        }
    }

    private func join(_ capture: AudioCapture) {
        if let line = capture.line, let ears = capture.ears { player.join(line, ears: ears) }
    }

    /// 在原来的引擎上接着开；开不起来再换新的。
    private func reopen(_ capture: AudioCapture, keepsSpeech: Bool, onAudio: @escaping @MainActor (UUID, [Int16], Bool) -> Void,
                        onFailure: @escaping @MainActor (Error) -> Void) {
        isReopening = true
        player.leave(capture.engine, keepsSpeech: keepsSpeech, waits: true)
        AudioSessionSetup.queue.async { [weak self] in
            let isOpen = (try? capture.resume()) != nil
            DispatchQueue.main.async {
                guard let self, self.capture === capture else { return }
                self.isReopening = false
                guard isOpen else {
                    self.suspend(reopens: true)
                    self.start(onAudio: onAudio, onFailure: onFailure)
                    return
                }
                self.isInterrupted = false
                self.isCancelling = capture.line != nil
                self.join(capture)
                self.onOpen?()
            }
        }
    }

    private func restartIfRouteChanged(_ capture: AudioCapture, onAudio: @escaping @MainActor (UUID, [Int16], Bool) -> Void,
                                       onFailure: @escaping @MainActor (Error) -> Void) {
        guard !avoidsEchoCancelling else { return }
        let speaks = self.speaks, sharesSpeaker = self.sharesSpeaker
        AudioSessionSetup.queue.async { [weak self] in
            // 不出声时话筒听不到译文，不用消。
            guard capture.cancelsEcho != (speaks && AudioSessionSetup.needsEchoCancelling(sharesSpeaker: sharesSpeaker)) else { return }
            DispatchQueue.main.async {
                guard let self, self.capture === capture else { return }
                self.suspend(keepsSpeech: false)
                self.start(onAudio: onAudio, onFailure: onFailure)
            }
        }
    }

    /// 上次没开成，再开一次。已经关掉不用了就什么都不做。
    func retry() { restart?() }

    func begin(_ id: UUID) { turns.begin(id, at: AudioCapture.now) }
    func end(_ id: UUID) { turns.end(id, at: AudioCapture.now) }
    func cancel(_ id: UUID) { turns.cancel(id) }
    /// 从这一刻起算下一段，中间不漏一帧。
    func hand(_ id: UUID, to next: UUID) {
        let now = AudioCapture.now
        turns.end(id, at: now)
        turns.begin(next, at: now)
    }

    /// `keepsSpeech`：正在念的译文换到播放自己的引擎接着念。`reopens`：马上又要开，音频模式别动，译文等它开了再接着念。
    func suspend(keepsSpeech: Bool = true, reopens: Bool = false) {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        restart = nil
        reroute = nil
        isReopening = false
        startup?.cancel()
        startup = nil
        isCancelling = nil
        if let capture {
            // 先让译文离开这个引擎，再关它。
            player.leave(capture.engine, keepsSpeech: keepsSpeech, waits: reopens && EchoFix.holdsSpeech)
            let isQuiet = !player.isPlaying && !(reopens && EchoFix.keepsMode)
            AudioSessionSetup.queue.async {
                capture.stop()
                // 还在念就先不换模式，换了会断一下。
                if capture.cancelsEcho, isQuiet { AudioSessionSetup.endEchoCancelling() }
            }
        }
        capture = nil
    }

    /// 在后台又没有声音了：把音频会话还给系统，别的 App 可以接着放。再 `start` 时会重新打开。
    func rest() {
        // 电话占着时系统已经关掉了。
        guard !isStopped, !isInterrupted else { return }
        suspend()
        AudioSessionSetup.queue.async {
            // 存档正在放录音的话，这个会话是它的。
            guard AVAudioSession.sharedInstance().category == .playAndRecord else { return }
            AudioSessionSetup.deactivateOnQueue()
        }
    }

    /// 只停一次：下一段对话可能已经在用同一个音频会话。
    func stop() {
        guard !isStopped else { return }
        isStopped = true
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        isInterrupted = false
        suspend(keepsSpeech: false)
        AudioSessionSetup.queue.async { AudioSessionSetup.deactivateOnQueue() }
    }
}

/// 播报译文：翻译服务推来的二进制帧是 16 kHz 单声道 PCM16。
final class TTSPlayer {
    /// 播放自己的引擎。接线时要等系统的音频服务答话，30 秒没等到系统会直接让 App 退出；
    /// 所以打开 App 时不接，第一句译文要出声时才接。
    private let own = SpeechLine(engine: AVAudioEngine())
    /// 现在从哪条线出声。面对面外放、话筒开着时是话筒那条，见 `SpeechLine`。
    private lazy var line = own
    private var backlog = SpeechBacklog()
    /// 念着的时候引擎停下又接着放了几次。开话筒时可能连停两次；一直停就不念了。
    private var resumes = 0
    /// 念着的时候话筒那个引擎停了几次。
    private var microphoneStops = 0
    /// 上次开播时戴没戴耳机。
    private var startedOnHeadphones = false
    /// 单向翻译的译文正在出声，念完最后一块还多算一小会儿。
    private var isSounding = false
    /// 现在戴着耳机、能出几个声道。译音一秒来好几包，不每包都问系统：开播放引擎时看一次，插拔时再看。
    private var headphones = false
    private var outputChannels = 1
    /// 最后一块交出去以后的收尾；又有新的来就作废。
    private var tail: DispatchWorkItem?
    /// 话筒那个引擎正在重开：没念完的先留着，开好了从那里接着念；等不到就回自己的引擎念。
    private var held: DispatchWorkItem?
    /// 面对面连着耳机时由它念，这里只管单向翻译的、和从手机扬声器念的。
    private let ears = EarSpeech()
    /// 外放又没有回声消除，有人正按着话筒：还没念的、这时传来的都先留着，松手再念，见 `EchoCancelling.mustYield`。
    private(set) var yields = false
    /// 电话、闹钟占着：正在念的停掉，这时传来的不收，恢复以后也不补念。
    var isBlocked = false {
        didSet {
            if isBlocked, !oldValue { stop() }
            ears.isBlocked = isBlocked
        }
    }
    /// 面对面念完、播放引擎停下以后回调（主线程）。
    var onRest: (() -> Void)?
    /// 念着的时候插拔了耳机、引擎停了没法接着念：排着的是这几轮，单向翻译的是空的（主线程）。后面才传来的旧声音也不念。
    var onCut: ((Set<UUID>) -> Void)?
    /// 念到屏幕上哪几句了（主线程）。「一人一只」时两边可以同时在念。单向翻译的不带句子。
    var onVoice: ((Set<UUID>) -> Void)?
    private var voiced: Set<UUID> = []
    /// 面对面：连上、断开、换了戴法（主线程）。改从扬声器念之前先叫，好看要不要让着话筒。
    var onHeadphones: (() -> Void)?
    /// 同上，给胶囊用。`isNew`：新的一次连接。
    var onLink: ((_ isNew: Bool) -> Void)?
    /// 插拔了什么、换了从哪边出声（主线程）。
    var onRoute: (() -> Void)?
    /// 连着耳机时正从哪几边出声变了（主线程）。
    var onPlaces: (([SpeechPlace]) -> Void)?
    private var places: [SpeechPlace] = []

    private func reportVoice() {
        // 单向翻译的译文，两只都给我。
        let sounding = ears.places + (isSounding && headphones ? [.bothEars] : [])
        if places != sounding {
            places = sounding
            onPlaces?(places)
        }
        var now = ears.voiced
        if !yields, let line = backlog.voiced { now.insert(line) }
        guard voiced != now else { return }
        voiced = now
        onVoice?(voiced)
    }

    init() {
        // 插拔耳机、来电话会让播放引擎停下，没播完的不会再回调；不清掉的话收音一直以为还在播报。
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: own.engine, queue: .main) { [weak self] _ in
            guard let self, !self.yields, self.line === self.own, !self.backlog.isEmpty, !self.own.engine.isRunning else { return }
            // 面对面开话筒会换音频模式，播放引擎可能跟着停一下：耳机没插拔就接着念。
            if !self.isSounding, SpeechResume.isAllowed(resumes: self.resumes, headphonesBefore: self.startedOnHeadphones,
                                                        headphonesNow: AudioSessionSetup.usesHeadphones) {
                self.resumes += 1
                self.move(to: self.own)
            } else {
                self.cut()
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            if reason == .oldDeviceUnavailable, !isBlocked { AudioSessionSetup.unplugged() }
            lookForHeadphones()
        }
        ears.onVoice = { [weak self] in self?.reportVoice() }
        ears.onCut = { [weak self] in self?.onCut?($0) }
        ears.onRest = { [weak self] in
            guard let self, backlog.isEmpty else { return }
            onRest?()
        }
        ears.onLink = { [weak self] isNew in
            self?.onHeadphones?()
            self?.onLink?(isNew)
        }
        ears.onSpeaker = { [weak self] items in
            for item in items { self?.speak(item.samples, speaker: item.speaker, line: item.line, turn: item.turn) }
        }
    }

    /// 连没连耳机、这一次怎么戴。
    var link: HeadphoneLink { ears.link }

    /// 正在念的、排着的都不念了。
    private func cut() {
        let turns = backlog.turns
        stopLine()
        // 同一句后面的声音还在一包包传来，不拦的话会冒出半句，拔了耳机还是从喇叭里出来。
        onCut?(turns)
        // 切到后台以后停的：没有「念完了」来收尾，音频会话要在这里还给系统。
        onRest?()
    }

    /// 刚打开 App：看一眼本来连没连着。插拔的时候也看。
    func lookForHeadphones() {
        let before = headphones
        readRoute()
        // 话筒马上要为了消回声重开，没念完的会跟着换过去、从喇叭里接着念：先停掉。
        if SpeechResume.isCut(isSolo: isSounding, headphonesBefore: before, headphonesNow: headphones) { cut() }
        ears.readRoute()
        onRoute?()
    }

    /// 设置里把这台蓝牙设备当音箱用，或者不当了：和拔掉、插上一样。
    func setLoud(_ isLoud: Bool, device: AudioSessionSetup.Device) {
        LoudDevices.set(device.id, isLoud: isLoud)
        if isLoud { AudioSessionSetup.unplugged() }
        lookForHeadphones()
    }

    /// 换戴法，只管这一次连接。`partner`：他自己选的「一人一只」，用对方的语言在那只里念一句。
    func choose(_ use: HeadphoneUse, partner: String? = nil) { ears.choose(use, partner: partner) }

    /// 左右对调。
    func swap(_ isSwapped: Bool) { ears.swap(isSwapped) }

    /// 面对面有人按下、松开话筒。连着耳机时他正在听的那边马上停、不补念，返回是哪几轮。
    func listen(to side: SubtitleTranscript.Side?, isCancelling: Bool = false) -> Set<UUID> { ears.listen(to: side, isCancelling: isCancelling) }

    #if DEBUG || PREVIEW_BYPASS
    var ownEngine: AVAudioEngine { own.engine }
    var lineEngine: AVAudioEngine { line.engine }
    /// 没念完先留着几次。
    private(set) var holds = 0
    #endif
    var isPlaying: Bool { !backlog.isEmpty || !ears.isEmpty }
    /// 最后一点尾巴也放完了，播放引擎停着。
    var isResting: Bool { backlog.isEmpty && tail == nil && !own.engine.isRunning && ears.isResting }
    /// 正从话筒那个引擎出声。
    var isOnMicrophone: Bool { line !== own }
    /// 正在外放，话筒会把译文收回去：这时的声音不送去翻译（2026-12-27 Ralph 定）。
    /// 从话筒那个引擎出声时，系统把译文从收到的声音里去掉了，照样听、照样翻（2026-12-30 Ralph 定）。
    var echoes: Bool { isSounding && !isOnMicrophone && TTSPlaybackRoute.echoes(speaker: nil, headphones: headphones) }

    private func readRoute() {
        headphones = AudioSessionSetup.usesHeadphones
        outputChannels = AVAudioSession.sharedInstance().outputNumberOfChannels
    }

    /// 正念着哪一轮说的话；单向翻译的、没在念是 nil。
    var playing: UUID? { backlog.playing }

    func enqueue(_ data: Data, speaker: SubtitleTranscript.Side?, line sentence: UUID? = nil, turn: UUID? = nil) {
        // 设置里关了「单向翻译念出译文」：收到也不放，播放引擎不用开，也就不会停下收音。
        guard SoloVoice.plays(speaker: speaker, isOn: SoloVoice.isOn()) else { return }
        let samples = PCMPacketizer.decode(data)
        guard !samples.isEmpty, !isBlocked else { return }
        if let speaker {
            // 都停着的时候再看一眼：打开 App 以前就连着的，没有通知。
            if !isPlaying { ears.readRoute() }
            if ears.takes(speaker) { return ears.add(samples, speaker: speaker, line: sentence, turn: turn) }
        }
        speak(samples, speaker: speaker, line: sentence, turn: turn)
    }

    /// 单向翻译的，和面对面从手机扬声器念的。
    private func speak(_ samples: [Int16], speaker: SubtitleTranscript.Side?, line sentence: UUID?, turn: UUID?) {
        if held != nil || yields {
            _ = backlog.add(samples, speaker: speaker, line: sentence, turn: turn)
            return
        }
        // 话筒那个引擎正好停了：先回到自己的引擎上。
        if line !== own, !line.engine.isRunning { move(to: own) }
        // 排着的也放不出来了，不能一直算在播报。
        guard run() else { return stopLine() }
        tail?.cancel()
        tail = nil
        isSounding = speaker == nil
        schedule(backlog.add(samples, speaker: speaker, line: sentence, turn: turn))
        reportVoice()
        play()
    }

    /// 引擎没开就开起来。话筒那个引擎不归这里开。
    private func run() -> Bool {
        if line.engine.isRunning { return true }
        guard line === own else { return false }
        readRoute()
        startedOnHeadphones = headphones
        own.wire()
        do { try own.engine.start() } catch { return false }
        return true
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 交出去放的每一块。
    var onSchedule: ((SpeechBacklog.Item) -> Void)?
    /// 连着耳机时正从哪几边出声。
    var voicesForTest: [SpeechPlace] { ears.places }
    /// 连着耳机时交出去的每一块。
    var onEar: ((EarQueue.Piece) -> Void)? {
        get { ears.onSchedule }
        set { ears.onSchedule = newValue }
    }
    #endif

    private func schedule(_ item: SpeechBacklog.Item) {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: SpeechLine.format, frameCapacity: AVAudioFrameCount(item.samples.count)),
              let channel = buffer.floatChannelData else {
            _ = backlog.finish(item.id)
            return
        }
        let route = TTSPlaybackRoute(speaker: item.speaker, headphones: headphones, outputChannels: outputChannels)
        buffer.frameLength = AVAudioFrameCount(item.samples.count)
        for (index, sample) in item.samples.enumerated() {
            let frame = route.frame(sample)
            channel[0][index] = frame.left
            channel[1][index] = frame.right
        }
        #if DEBUG || PREVIEW_BYPASS
        onSchedule?(item)
        #endif
        let engine = line.engine
        line.node.scheduleBuffer(buffer) { [weak self] in
            DispatchQueue.main.async {
                // 引擎被系统停下时，还没放的也会报「放完了」，不算数。
                guard let self, engine.isRunning else { return }
                let isLast = self.backlog.finish(item.id)
                self.reportVoice()
                guard isLast else { return }
                self.finishTail(isSolo: item.speaker == nil)
            }
        }
    }

    /// 话筒开着回声消除：之后的译文从它的引擎出声，正在念的也换过去。
    func join(_ next: SpeechLine, ears line: EarLine) {
        ears.join(line)
        join(next)
    }

    private func join(_ next: SpeechLine) {
        // 刚开又停了：先不换，等它再开好。这时换过去放不出来，没念完的就丢了。
        guard line !== next, next.engine.isRunning else { return }
        move(to: next)
    }

    /// 话筒那个引擎自己停了，正从它出声的译文要不要接着念。只有外放时才从它出声，见 `EchoCancelling`。
    func resumes(on engine: AVAudioEngine, headphones: Bool) -> Bool {
        guard line !== own, line.engine === engine, !backlog.isEmpty,
              SpeechResume.isAllowed(resumes: microphoneStops, headphonesBefore: false, headphonesNow: headphones) else { return false }
        microphoneStops += 1
        return true
    }

    /// 话筒要关了：不再用它的引擎。用的不是它就什么都不做。`waits`：它马上又开，先别换到自己的引擎上念。
    func leave(_ engine: AVAudioEngine, keepsSpeech: Bool, waits: Bool = false) {
        ears.leave(engine, waits: waits)
        guard line !== own, line.engine === engine else { return }
        if !keepsSpeech {
            let turns = backlog.turns, wasPlaying = !backlog.isEmpty
            stopLine()
            if wasPlaying { onCut?(turns) }
        }
        if waits, !backlog.isEmpty { hold() } else { move(to: own) }
    }

    private func hold() {
        #if DEBUG || PREVIEW_BYPASS
        holds += 1
        #endif
        // 换了新号，那边再来的「放完了」不算数。
        _ = backlog.renew()
        line.node.stop()
        line = own
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.held != nil else { return }
            self.move(to: self.own)
        }
        held = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: item)
    }

    /// 换一条线，没念完的接着念，正在念的那一小块（零点几秒）从头念。
    private func move(to next: SpeechLine) {
        held?.cancel()
        held = nil
        // 有人在说话：只记下从哪条线出声，松手再念。
        guard !yields else { return line = next }
        let rest = backlog.renew()
        let old = line
        line = next
        // 只剩最后一点尾巴的，留给 `finishTail` 收。
        guard !rest.isEmpty else { return }
        if old.isWired { old.node.stop() }
        if old === own, next !== own { own.engine.stop() }
        // 换过去的这一小会儿，话筒的引擎又被系统停了：没念完的先留着，等它再开好。
        guard run() else { return line === own ? stopLine() : hold() }
        rest.forEach(schedule)
        guard !backlog.isEmpty else { return stopLine() }
        play()
    }

    /// 引擎停着时不能叫它放，App 会退出。
    private func play() {
        guard line.engine.isRunning else { return line === own ? stopLine() : hold() }
        if !line.node.isPlaying { line.node.play() }
    }

    /// 回调时最后一块只是交出去了，还没放完。单向翻译等声音真的停了再接着收音，引擎留着；
    /// 面对面等一秒把引擎停掉，下一句来了再开。
    private func finishTail(isSolo: Bool) {
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.backlog.isEmpty else { return }
            if isSolo {
                self.isSounding = false
                self.reportVoice()
            } else {
                self.stopLine()
                self.onRest?()
            }
        }
        tail?.cancel()
        tail = item
        let wait = (isSolo ? 0.3 : 1) + AVAudioSession.sharedInstance().outputLatency
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: item)
    }

    /// 有人按下话筒：正在念的那一轮马上停，排在后面、还没开始念的接着念。
    func skip() {
        guard !backlog.isEmpty else { return }
        let rest = backlog.skip()
        // 本来就停着：这一轮不要了，后面排着的照样等。
        guard !yields else { return reportVoice() }
        // 话筒的引擎正在重开：开好了从剩下的念起。
        if held != nil, !rest.isEmpty { return reportVoice() }
        guard !rest.isEmpty, run() else { return stopLine() }
        line.node.stop()
        rest.forEach(schedule)
        guard !backlog.isEmpty else { return stopLine() }
        reportVoice()
        play()
    }

    /// 有人按着话筒，先不念：念到一半的不要了，后面排着的、这时新到的等松手再按顺序念。
    func yield(_ wanted: Bool) {
        guard yields != wanted, !EchoFix.talksOver else { return }
        yields = wanted
        if wanted { halt() } else if link.isOn { handToEars() } else { speakOn() }
    }

    /// 等松手的时候连上了耳机：排着的交给耳机那边，按现在的戴法念。留在这里念的话，换到扬声器时会跟着外放。
    private func handToEars() {
        let rest = backlog.items
        guard !rest.isEmpty else { return speakOn() }
        stopLine()
        for item in rest { if let speaker = item.speaker { ears.add(item.samples, speaker: speaker, line: item.line, turn: item.turn) } }
    }

    private func halt() {
        tail?.cancel()
        tail = nil
        held?.cancel()
        held = nil
        isSounding = false
        // 都换了新号，再来的「放完了」不算数。
        _ = backlog.skip()
        if line.isWired { line.node.stop() }
        line = own
        if own.isWired { own.engine.stop() }
        reportVoice()
    }

    private func speakOn() {
        guard !backlog.isEmpty else {
            stopLine()
            onRest?()
            return
        }
        // 话筒的引擎又停了就用自己的。
        if !line.engine.isRunning { line = own }
        guard run() else { return stopLine() }
        backlog.renew().forEach(schedule)
        guard !backlog.isEmpty else { return stopLine() }
        reportVoice()
        play()
    }

    /// 正念着单向翻译的译文就停下；面对面念的不动。
    func hushSolo() {
        if isSounding { stopLine() }
    }

    func stop() {
        ears.stop()
        stopLine()
    }

    private func stopLine() {
        yields = false
        tail?.cancel()
        tail = nil
        held?.cancel()
        held = nil
        isSounding = false
        resumes = 0
        microphoneStops = 0
        // 停下也会触发旧缓冲区的完成回调；清空以后它们不算数。
        backlog.clear()
        reportVoice()
        // 话筒那个引擎还在收音，只停声音，不停引擎。
        if line !== own { line.node.stop() }
        guard own.isWired else { return }
        own.node.stop()
        own.engine.stop()
    }
}

/// 话筒引擎停了重开时的几处改法。测试用 `-LTEchoFix 0`～`2` 换回原来的做法，好在同一次测试里比。
enum EchoFix {
    #if DEBUG
    private static let level = UserDefaults.standard.object(forKey: "LTEchoFix") == nil ? 3 : UserDefaults.standard.integer(forKey: "LTEchoFix")
    static let keepsMode = level > 0
    static let holdsSpeech = level > 1
    static let keepsEngine = level > 2
    static let stopsForCalls = !UserDefaults.standard.bool(forKey: "LTCallKeeps")
    /// 以前只清掉排着的，断掉那句剩下的声音恢复以后才到，会冒出半句。
    static let dropsLateSpeech = stopsForCalls && !UserDefaults.standard.bool(forKey: "LTCallLate")
    /// 当作回声消除停太多次、已经不用了；`talksOver` 是以前的做法：那时译文照念。
    static let neverCancels = UserDefaults.standard.bool(forKey: "LTEchoNever")
    static let talksOver = UserDefaults.standard.bool(forKey: "LTEchoTalksOver")
    #else
    static let keepsMode = true
    static let holdsSpeech = true
    static let keepsEngine = true
    static let stopsForCalls = true
    static let dropsLateSpeech = true
    static let neverCancels = false
    static let talksOver = false
    #endif
}

enum AudioSessionSetup {
    static let queue = DispatchQueue(label: "com.livetrans.ios.audio-session", qos: .userInitiated)

    /// 收音 + 播报同时进行；允许蓝牙耳机播报（A2DP），默认用手机麦克风收音。
    static func activate() throws {
        try queue.sync { try configure() }
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 模拟器插不了耳机：测试时当作戴着、没戴。
    nonisolated(unsafe) static var pretendsHeadphones: Bool?
    nonisolated(unsafe) static var pretendedChannels = 2
    nonisolated(unsafe) static var pretendedOutput = SpeechOutput.bluetooth
    nonisolated(unsafe) static var pretendedVolume: Float?
    #endif

    /// 接着的耳机或音箱。
    struct Device: Equatable, Sendable {
        var id: String
        var name: String
        var output: SpeechOutput
        var channels: Int
        /// 用户说了当音箱用。只有蓝牙的要问，见 `LoudDevices`。
        var isLoud = false
    }

    /// 「只有我戴」为了放给对方听，临时切到了扬声器：耳机还连着，记着是哪一台。
    private struct Forced {
        var device: Device?
        var toSpeaker = false
        /// 最近一次叫系统换是什么时候。
        var askedAt = -Double.infinity
    }

    private static let forced = OSAllocatedUnfairLock(initialState: Forced())

    /// 连着耳机。临时切到扬声器时也算，见 `route(to:)`。蓝牙音箱和蓝牙耳机在系统里是同一种，分不出来，都算耳机，除非用户在设置里说了当音箱用。
    static var usesHeadphones: Bool { headphoneChannels != nil }

    /// 连着的耳机有几个声道；没连、当音箱用是 nil。
    static var headphoneChannels: Int? { device.flatMap { $0.isLoud ? nil : $0.channels } }

    /// 接着的那一台，当音箱用的也算；没接是 nil。
    static var device: Device? {
        guard var device = plugged else { return nil }
        device.isLoud = device.output == .bluetooth && LoudDevices.contains(device.id)
        return device
    }

    private static var plugged: Device? {
        #if DEBUG || PREVIEW_BYPASS
        if let pretendsHeadphones {
            return pretendsHeadphones ? Device(id: "pretend", name: "测试设备", output: pretendedOutput, channels: pretendedChannels) : nil
        }
        #endif
        if let port = earPort {
            return Device(id: port.uid, name: port.portName, output: port.portType == .headphones ? .wired : .bluetooth,
                          channels: max(1, AVAudioSession.sharedInstance().outputNumberOfChannels))
        }
        return forced.withLock { $0.device }
    }

    /// 声音现在真的只进耳机：是哪一个口。
    private static var earPort: AVAudioSessionPortDescription? {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        guard outputs.count == 1, [AVAudioSession.Port.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
            .contains(outputs[0].portType) else { return nil }
        return outputs[0]
    }

    /// 面对面收音要不要消回声。
    static func needsEchoCancelling(sharesSpeaker: Bool) -> Bool {
        EchoCancelling.isNeeded(on: device?.output ?? .phone, sharesSpeaker: sharesSpeaker)
    }

    /// 刚叫系统换过从哪边出声：引擎跟着停一下是正常的。
    static var hasJustSwitched: Bool { ProcessInfo.processInfo.systemUptime - forced.withLock { $0.askedAt } < 1.5 }

    /// 现在从哪边出，就是那边的音量，0～1。
    static var volume: Float {
        #if DEBUG || PREVIEW_BYPASS
        if let pretendedVolume { return pretendedVolume }
        #endif
        return AVAudioSession.sharedInstance().outputVolume
    }

    /// 声音现在实际从哪边出去。
    static var exit: SpeechExit {
        #if DEBUG || PREVIEW_BYPASS
        if pretendsHeadphones != nil { return pretendedExit }
        #endif
        return earPort == nil ? .speaker : .ears
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 当作戴着耳机时，换到了哪边；`exitDelay`：换一次要几秒，负的是一直换不成。
    nonisolated(unsafe) static var pretendedExit = SpeechExit.ears
    nonisolated(unsafe) static var exitDelay = 0.0
    #endif

    /// 连着耳机时换从哪边出声。系统换好了会报路线变了；有的耳机当场就换好，不一定再报一次，所以叫完也看一眼（`done`，主线程）。
    static func route(to exit: SpeechExit, done: @escaping @Sendable () -> Void) {
        #if DEBUG || PREVIEW_BYPASS
        if pretendsHeadphones != nil {
            guard exitDelay >= 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + exitDelay) {
                pretendedExit = exit
                done()
            }
            return
        }
        #endif
        queue.async {
            let device = self.device
            forced.withLock { $0 = Forced(device: device, toSpeaker: exit == .speaker, askedAt: ProcessInfo.processInfo.systemUptime) }
            try? AVAudioSession.sharedInstance().overrideOutputAudioPort(exit == .speaker ? .speaker : .none)
            DispatchQueue.main.async(execute: done)
        }
    }

    /// 已经从耳机出声了：接下来看系统报的就行，不用再记着。
    static func settled() {
        forced.withLock { if !$0.toSpeaker { $0 = Forced(askedAt: $0.askedAt) } }
    }

    /// 不再记着；返回刚才是不是切在扬声器上。
    private static func forget() -> Bool {
        forced.withLock { state -> Bool in
            let was = state.toSpeaker
            state = Forced()
            return was
        }
    }

    /// 耳机拔掉了：不用再记着。
    static func unplugged() {
        guard forget() else { return }
        queue.async { try? AVAudioSession.sharedInstance().overrideOutputAudioPort(.none) }
    }

    /// 回声消除要用通话模式。先换好再开引擎：让系统自己换的话，引擎刚开就会被停一次。
    /// 通话模式会允许蓝牙通话设备，话筒固定用手机的，和平时一样。
    static func beginEchoCancelling() {
        let session = AVAudioSession.sharedInstance()
        // 没换成也接着开，打开回声消除时系统还会自己换。
        try? session.setMode(.voiceChat)
        if let phone = session.availableInputs?.first(where: { $0.portType == .builtInMic }) { try? session.setPreferredInput(phone) }
        keepSpeaker()
    }

    /// 重新设一遍类别、模式，会把「切到扬声器」冲掉。
    private static func keepSpeaker() {
        if forced.withLock({ $0.toSpeaker }) { try? AVAudioSession.sharedInstance().overrideOutputAudioPort(.speaker) }
    }

    /// 已经是消着回声开着的，现在也还要消：接着用就行。
    static func isReadyForEcho(sharesSpeaker: Bool) -> Bool {
        let session = AVAudioSession.sharedInstance()
        return session.category == .playAndRecord && session.mode == .voiceChat && needsEchoCancelling(sharesSpeaker: sharesSpeaker) && (try? session.setActive(true)) != nil
    }

    /// 话筒关了就换回平时的模式，不然之后放出来的声音会偏小。
    static func endEchoCancelling() {
        let session = AVAudioSession.sharedInstance()
        guard session.category == .playAndRecord, session.mode == .voiceChat else { return }
        try? session.setPreferredInput(nil)
        try? session.setMode(.default)
        keepSpeaker()
    }

    static func configure() throws {
        let session = AVAudioSession.sharedInstance()
        if session.preferredInput != nil { try? session.setPreferredInput(nil) }
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker])
        // 不开的话，收音时系统把所有震动都关掉：翻译途中按停止、录音、菜单都没手感，出错也不震。
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
        keepSpeaker()
    }

    /// 回放录音：静音开关开着也出声，耳机、蓝牙照常。收音那边每次开始都会自己再设一遍。
    @MainActor static func beginPlayback() -> Bool {
        queue.sync {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.playback, mode: .spokenAudio)
                try session.setActive(true)
                return true
            } catch { return false }
        }
    }

    /// 录音不放了，把手机的声音还回去。排到队里轮到时再看：前面排着开话筒的话，会话已经是它的了，不能关。
    static func endPlayback() { end(.playback) }

    /// 存档搜索的语音输入：只收音。
    @MainActor static func beginDictation() -> Bool {
        queue.sync {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.record, mode: .measurement, options: .duckOthers)
                try session.setActive(true, options: .notifyOthersOnDeactivation)
                return true
            } catch { return false }
        }
    }

    /// 语音输入停了，和录音回放一样还回去。
    static func endDictation() { end(.record) }

    private static func end(_ category: AVAudioSession.Category) {
        queue.async {
            guard AVAudioSession.sharedInstance().category == category else { return }
            deactivateOnQueue()
        }
    }

    /// 打不开是因为电话、Siri 这类更优先的正占着。
    static func isTaken(_ error: Error) -> Bool {
        let taken: [AVAudioSession.ErrorCode] = [.insufficientPriority, .cannotInterruptOthers, .siriIsRecording]
        return taken.contains { $0.rawValue == (error as NSError).code }
    }

    /// 关掉要几十毫秒，不在主线程上等；和打开排在同一条队列上，先后不会乱。
    static func deactivate() {
        queue.async { deactivateOnQueue() }
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 关掉过几次，每次关的时候是在放还是在收。
    nonisolated(unsafe) static var closedForTest: [AVAudioSession.Category] = []
    #endif

    static func deactivateOnQueue() {
        #if DEBUG || PREVIEW_BYPASS
        closedForTest.append(AVAudioSession.sharedInstance().category)
        #endif
        if forget() { try? AVAudioSession.sharedInstance().overrideOutputAudioPort(.none) }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// 用户关掉了麦克风权限；还没问过不算。
    static var isMicrophoneDenied: Bool { AVAudioApplication.shared.recordPermission == .denied }

    /// 早就给过权限了，不用再问。
    static var isMicrophoneAllowed: Bool { AVAudioApplication.shared.recordPermission == .granted }

    static func requestMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}

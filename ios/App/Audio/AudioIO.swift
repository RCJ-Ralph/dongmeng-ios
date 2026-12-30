import AVFoundation
import LiveTransCore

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
    private let target = AVAudioFormat(commonFormat: .pcmFormatInt16,
                                       sampleRate: Double(AudioFormat.sampleRate),
                                       channels: 1, interleaved: true)!
    /// 在音频线程上回调。
    var onSamples: (([Int16]) -> Void)?

    func start() throws {
        try start { [weak self, onSamples] converter in
            { buffer, _ in
                if let samples = self?.convert(buffer, using: converter) { onSamples?(samples) }
            }
        }
    }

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
    private(set) var isInterrupted = false
    private var interruption: NSObjectProtocol?
    private var restart: (() -> Void)?
    private var isStopped = false
    /// 正在原来的引擎上接着开。
    private var isReopening = false
    /// 开着回声消除时，引擎最近几次是什么时候停的。
    private var stops: [Double] = []
    /// 这一段对话里开成过：后来再开不成，多半是暂时的。
    private(set) var hasOpened = false
    var onOpen: (() -> Void)?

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
        let mayCancel = !avoidsEchoCancelling
        self.capture = capture
        let receive: @Sendable (UUID, [Int16], Bool) -> Void = { id, samples, last in
            DispatchQueue.main.async { onAudio(id, samples, last) }
        }
        let start = DispatchWorkItem { @Sendable [weak self] in
            do {
                // 还是照外放消回声开着的：原样接着用。换回平时的模式再换过来，路线要变两次，刚开的引擎又会被停。
                var cancels = mayCancel && EchoFix.keepsMode && AudioSessionSetup.isReadyForEcho()
                if !cancels {
                    try AudioSessionSetup.configure()
                    // 路线要等音频会话打开才看得准。
                    cancels = mayCancel && EchoCancelling.isNeeded(headphones: AudioSessionSetup.usesHeadphones)
                    if cancels { AudioSessionSetup.beginEchoCancelling() }
                }
                try capture.start(turns: turns, recorder: recorder, cancelsEcho: cancels, onAudio: receive)
                DispatchQueue.main.async {
                    guard let self, self.capture === capture else { return }
                    self.hasOpened = true
                    self.isInterrupted = false
                    if let line = capture.line {
                        self.hasCancelledEcho = true
                        self.player.join(line)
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
    }

    /// 和启动排在同一条队列上，不会把正在启动的当成停了。
    private func restartIfStopped(_ capture: AudioCapture, onAudio: @escaping @MainActor (UUID, [Int16], Bool) -> Void,
                                  onFailure: @escaping @MainActor (Error) -> Void) {
        AudioSessionSetup.queue.async { [weak self] in
            guard !capture.engine.isRunning else { return }
            let headphones = AudioSessionSetup.usesHeadphones
            let stays = EchoFix.keepsEngine && capture.cancelsEcho && AudioSessionSetup.isReadyForEcho()
            DispatchQueue.main.async {
                guard let self, self.capture === capture, !self.isReopening else { return }
                // 和播放引擎自己停下时一样：耳机没插拔就接着念，不然不念了，免得刚拔掉耳机就从喇叭里出来。
                let keepsSpeech = self.player.resumes(on: capture.engine, headphones: headphones)
                if EchoFix.keepsEngine, capture.cancelsEcho, !headphones {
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
                if let line = capture.line { self.player.join(line) }
                self.onOpen?()
            }
        }
    }

    private func restartIfRouteChanged(_ capture: AudioCapture, onAudio: @escaping @MainActor (UUID, [Int16], Bool) -> Void,
                                       onFailure: @escaping @MainActor (Error) -> Void) {
        guard !avoidsEchoCancelling else { return }
        AudioSessionSetup.queue.async { [weak self] in
            guard EchoCancelling.needsRestart(isOn: capture.cancelsEcho, headphones: AudioSessionSetup.usesHeadphones) else { return }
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
        isReopening = false
        startup?.cancel()
        startup = nil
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
    /// 面对面念完、播放引擎停下以后回调（主线程）。
    var onRest: (() -> Void)?
    /// 念着的时候拔掉了耳机，停了：排着的是这几轮（主线程）。
    var onUnplugged: ((Set<UUID>) -> Void)?
    /// 念到屏幕上哪一句了；没在念是 nil（主线程）。单向翻译的不带句子。
    var onVoice: ((UUID?) -> Void)?
    private var voiced: UUID?

    private func reportVoice() {
        guard voiced != backlog.voiced else { return }
        voiced = backlog.voiced
        onVoice?(voiced)
    }

    init() {
        // 插拔耳机、来电话会让播放引擎停下，没播完的不会再回调；不清掉的话收音一直以为还在播报。
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: own.engine, queue: .main) { [weak self] _ in
            guard let self, self.line === self.own, !self.backlog.isEmpty, !self.own.engine.isRunning else { return }
            // 面对面开话筒会换音频模式，播放引擎可能跟着停一下：耳机没插拔就接着念。
            if !self.isSounding, SpeechResume.isAllowed(resumes: self.resumes, headphonesBefore: self.startedOnHeadphones,
                                                        headphonesNow: AudioSessionSetup.usesHeadphones) {
                self.resumes += 1
                self.move(to: self.own)
            } else {
                let turns = self.backlog.turns
                let isUnplugged = self.startedOnHeadphones && !AudioSessionSetup.usesHeadphones
                self.stop()
                // 同一句后面的声音还在一包包传来，不拦的话会从喇叭里接着念。
                if isUnplugged { self.onUnplugged?(turns) }
                // 切到后台以后停的：没有「念完了」来收尾，音频会话要在这里还给系统。
                self.onRest?()
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.readRoute()
        }
    }

    #if DEBUG || PREVIEW_BYPASS
    var ownEngine: AVAudioEngine { own.engine }
    var lineEngine: AVAudioEngine { line.engine }
    /// 没念完先留着几次。
    private(set) var holds = 0
    #endif
    var isPlaying: Bool { !backlog.isEmpty }
    /// 最后一点尾巴也放完了，播放引擎停着。
    var isResting: Bool { backlog.isEmpty && tail == nil && !own.engine.isRunning }
    /// 正从话筒那个引擎出声。
    var isOnMicrophone: Bool { line !== own }
    /// 正在外放，话筒会把译文收回去：这时的声音不送去翻译（2026-12-27 Ralph 定）。
    var echoes: Bool { isSounding && TTSPlaybackRoute.echoes(speaker: nil, headphones: headphones) }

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
        guard !samples.isEmpty else { return }
        if held != nil {
            _ = backlog.add(samples, speaker: speaker, line: sentence, turn: turn)
            return
        }
        // 话筒那个引擎正好停了：先回到自己的引擎上。
        if line !== own, !line.engine.isRunning { move(to: own) }
        // 排着的也放不出来了，不能一直算在播报。
        guard run() else { return stop() }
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
    func join(_ next: SpeechLine) {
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
        guard line !== own, line.engine === engine else { return }
        if !keepsSpeech { stop() }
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
        let rest = backlog.renew()
        let old = line
        line = next
        // 只剩最后一点尾巴的，留给 `finishTail` 收。
        guard !rest.isEmpty else { return }
        if old.isWired { old.node.stop() }
        if old === own, next !== own { own.engine.stop() }
        // 换过去的这一小会儿，话筒的引擎又被系统停了：没念完的先留着，等它再开好。
        guard run() else { return line === own ? stop() : hold() }
        rest.forEach(schedule)
        guard !backlog.isEmpty else { return stop() }
        play()
    }

    /// 引擎停着时不能叫它放，App 会退出。
    private func play() {
        guard line.engine.isRunning else { return line === own ? stop() : hold() }
        if !line.node.isPlaying { line.node.play() }
    }

    /// 回调时最后一块只是交出去了，还没放完。单向翻译等声音真的停了再接着收音，引擎留着；
    /// 面对面等一秒把引擎停掉，下一句来了再开。
    private func finishTail(isSolo: Bool) {
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.backlog.isEmpty else { return }
            if isSolo {
                self.isSounding = false
            } else {
                self.stop()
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
        let rest = backlog.skip()
        // 话筒的引擎正在重开：开好了从剩下的念起。
        if held != nil, !rest.isEmpty { return reportVoice() }
        guard !rest.isEmpty, run() else { return stop() }
        line.node.stop()
        rest.forEach(schedule)
        guard !backlog.isEmpty else { return stop() }
        reportVoice()
        play()
    }

    /// 正念着单向翻译的译文就停下；面对面念的不动。
    func hushSolo() {
        if isSounding { stop() }
    }

    func stop() {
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
    #else
    static let keepsMode = true
    static let holdsSpeech = true
    static let keepsEngine = true
    static let stopsForCalls = true
    #endif
}

enum AudioSessionSetup {
    static let queue = DispatchQueue(label: "com.livetrans.ios.audio-session", qos: .userInitiated)

    /// 收音 + 播报同时进行；允许蓝牙耳机播报（A2DP），默认用手机麦克风收音。
    static func activate() throws {
        try queue.sync { try configure() }
    }

    /// 声音只进耳机。蓝牙音箱和蓝牙耳机在系统里是同一种，分不出来，都算耳机。
    static var usesHeadphones: Bool {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        return outputs.count == 1 && [AVAudioSession.Port.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
            .contains(outputs[0].portType)
    }

    /// 回声消除要用通话模式。先换好再开引擎：让系统自己换的话，引擎刚开就会被停一次。
    /// 通话模式会允许蓝牙通话设备，话筒固定用手机的，和平时一样。
    static func beginEchoCancelling() {
        let session = AVAudioSession.sharedInstance()
        // 没换成也接着开，打开回声消除时系统还会自己换。
        try? session.setMode(.voiceChat)
        if let phone = session.availableInputs?.first(where: { $0.portType == .builtInMic }) { try? session.setPreferredInput(phone) }
    }

    /// 已经是照外放消回声开着的，耳机也没插：接着用就行。
    static func isReadyForEcho() -> Bool {
        let session = AVAudioSession.sharedInstance()
        return session.category == .playAndRecord && session.mode == .voiceChat && !usesHeadphones && (try? session.setActive(true)) != nil
    }

    /// 话筒关了就换回平时的模式，不然之后放出来的声音会偏小。
    static func endEchoCancelling() {
        let session = AVAudioSession.sharedInstance()
        guard session.category == .playAndRecord, session.mode == .voiceChat else { return }
        try? session.setPreferredInput(nil)
        try? session.setMode(.default)
    }

    static func configure() throws {
        let session = AVAudioSession.sharedInstance()
        if session.preferredInput != nil { try? session.setPreferredInput(nil) }
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker])
        // 不开的话，收音时系统把所有震动都关掉：翻译途中按停止、录音、菜单都没手感，出错也不震。
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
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

    /// 打不开是因为电话、Siri 这类更优先的正占着。
    static func isTaken(_ error: Error) -> Bool {
        let taken: [AVAudioSession.ErrorCode] = [.insufficientPriority, .cannotInterruptOthers, .siriIsRecording]
        return taken.contains { $0.rawValue == (error as NSError).code }
    }

    /// 关掉要几十毫秒，不在主线程上等；和打开排在同一条队列上，先后不会乱。
    static func deactivate() {
        queue.async { deactivateOnQueue() }
    }

    static func deactivateOnQueue() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// 用户关掉了麦克风权限；还没问过不算。
    static var isMicrophoneDenied: Bool { AVAudioApplication.shared.recordPermission == .denied }

    static func requestMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}

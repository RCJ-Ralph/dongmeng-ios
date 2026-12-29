import AVFoundation
import LiveTransCore

/// 麦克风收音：把硬件格式转换成 16 kHz 单声道 PCM16 交给回调。
final class AudioCapture {
    let engine = AVAudioEngine()
    private enum CaptureError: Error { case unavailable }
    private var tapped = false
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
    func start(turns: MicrophoneTurns, recorder: AudioRecorder, onAudio: @escaping (UUID, [Int16], Bool) -> Void) throws {
        try start { [weak self, target] converter in
            var previous: UUID?
            // 翻译那条每换一轮都要重置，录音用自己的转换器才不断。
            let whole = AVAudioConverter(from: converter.inputFormat, to: target)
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

    private func start(tap: (AVAudioConverter) -> AVAudioNodeTapBlock) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0,
              let converter = AVAudioConverter(from: format, to: target) else {
            throw CaptureError.unavailable
        }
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
    /// 电话、闹钟正占着麦克风。
    private(set) var isInterrupted = false
    private var interruption: NSObjectProtocol?
    private var restart: (() -> Void)?
    private var isStopped = false
    /// 这一段对话里开成过：后来再开不成，多半是暂时的。
    private(set) var hasOpened = false
    var onOpen: (() -> Void)?

    init(recorder: AudioRecorder) {
        self.recorder = recorder
        // 收音关着时也要听，回来才知道是不是还在通话。
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                              object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isInterrupted = raw == AVAudioSession.InterruptionType.began.rawValue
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
        self.capture = capture
        let receive: @Sendable (UUID, [Int16], Bool) -> Void = { id, samples, last in
            DispatchQueue.main.async { onAudio(id, samples, last) }
        }
        let start = DispatchWorkItem { @Sendable [weak self] in
            do {
                try AudioSessionSetup.configure()
                try capture.start(turns: turns, recorder: recorder, onAudio: receive)
                DispatchQueue.main.async {
                    guard let self, self.capture === capture else { return }
                    self.hasOpened = true
                    self.onOpen?()
                }
            } catch {
                capture.stop()
                DispatchQueue.main.async {
                    guard self?.capture === capture else { return }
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
        ]
        restart = { [weak self] in self?.restartIfStopped(capture, onAudio: onAudio, onFailure: onFailure) }
    }

    /// 和启动排在同一条队列上，不会把正在启动的当成停了。
    private func restartIfStopped(_ capture: AudioCapture, onAudio: @escaping @MainActor (UUID, [Int16], Bool) -> Void,
                                  onFailure: @escaping @MainActor (Error) -> Void) {
        AudioSessionSetup.queue.async { [weak self] in
            guard !capture.engine.isRunning else { return }
            DispatchQueue.main.async {
                guard let self, self.capture === capture else { return }
                self.suspend()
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

    func suspend() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        restart = nil
        startup?.cancel()
        startup = nil
        if let capture { AudioSessionSetup.queue.async { capture.stop() } }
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
        suspend()
        AudioSessionSetup.queue.async { AudioSessionSetup.deactivateOnQueue() }
    }
}

/// 播报译文：翻译服务推来的二进制帧是 16 kHz 单声道 PCM16。
final class TTSPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: Double(AudioFormat.sampleRate), channels: 2)!
    /// 播放引擎接好了没有。接的时候要等系统的音频服务答话，30 秒没等到系统会直接让 App 退出；
    /// 所以打开 App 时不接，第一句译文要出声时才接。
    private var isWired = false
    private var pending = 0
    private var generation = 0
    /// 单向翻译的译文正在出声，念完最后一块还多算一小会儿。
    private var isSounding = false
    /// 现在戴着耳机、能出几个声道。译音一秒来好几包，不每包都问系统：开播放引擎时看一次，插拔时再看。
    private var headphones = false
    private var outputChannels = 1
    /// 最后一块交出去以后的收尾；又有新的来就作废。
    private var tail: DispatchWorkItem?
    /// 面对面念完、播放引擎停下以后回调（主线程）。
    var onRest: (() -> Void)?

    init() {
        // 插拔耳机、来电话会让播放引擎停下，没播完的不会再回调；不清掉的话收音一直以为还在播报。
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, self.pending > 0, !self.engine.isRunning else { return }
            self.stop()
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.readRoute()
        }
    }

    var isPlaying: Bool { pending > 0 }
    /// 最后一点尾巴也放完了，引擎停着。
    var isResting: Bool { !engine.isRunning }
    /// 正在外放，话筒会把译文收回去：这时的声音不送去翻译（2026-12-27 Ralph 定）。
    var echoes: Bool { isSounding && TTSPlaybackRoute.echoes(speaker: nil, headphones: headphones) }

    /// 声音只进耳机。蓝牙音箱和蓝牙耳机在系统里是同一种，分不出来，都算耳机。
    private static var usesHeadphones: Bool {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        return outputs.count == 1 && [AVAudioSession.Port.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
            .contains(outputs[0].portType)
    }

    private func readRoute() {
        headphones = Self.usesHeadphones
        outputChannels = AVAudioSession.sharedInstance().outputNumberOfChannels
    }

    func enqueue(_ data: Data, speaker: SubtitleTranscript.Side?) {
        // 设置里关了「单向翻译念出译文」：收到也不放，播放引擎不用开，也就不会停下收音。
        guard SoloVoice.plays(speaker: speaker, isOn: SoloVoice.isOn()) else { return }
        let samples = PCMPacketizer.decode(data)
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData else { return }
        if !engine.isRunning { readRoute() }
        let route = TTSPlaybackRoute(speaker: speaker, headphones: headphones, outputChannels: outputChannels)
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (index, sample) in samples.enumerated() {
            let frame = route.frame(sample)
            channel[0][index] = frame.left
            channel[1][index] = frame.right
        }
        if !engine.isRunning {
            wire()
            do { try engine.start() } catch {
                // 排着的也放不出来了，不能一直算在播报。
                stop()
                return
            }
        }
        tail?.cancel()
        tail = nil
        isSounding = speaker == nil
        pending += 1
        node.scheduleBuffer(buffer) { [weak self, generation] in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                self.pending -= 1
                if self.pending == 0 { self.finishTail(isSolo: speaker == nil) }
            }
        }
        if !node.isPlaying { node.play() }
    }

    private func wire() {
        guard !isWired else { return }
        isWired = true
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    /// 回调时最后一块只是交出去了，还没放完。单向翻译等声音真的停了再接着收音，引擎留着；
    /// 面对面等一秒把引擎停掉，下一句来了再开。
    private func finishTail(isSolo: Bool) {
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.pending == 0 else { return }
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

    /// 正念着单向翻译的译文就停下；面对面念的不动。
    func hushSolo() {
        if isSounding { stop() }
    }

    func stop() {
        tail?.cancel()
        tail = nil
        isSounding = false
        // stop 也会触发旧缓冲区的完成回调，不能让它扣掉下一轮的待播数量。
        generation &+= 1
        pending = 0
        guard isWired else { return }
        node.stop()
        engine.stop()
    }
}

enum AudioSessionSetup {
    static let queue = DispatchQueue(label: "com.livetrans.ios.audio-session", qos: .userInitiated)

    /// 收音 + 播报同时进行；允许蓝牙耳机播报（A2DP），默认用手机麦克风收音。
    static func activate() throws {
        try queue.sync { try configure() }
    }

    static func configure() throws {
        let session = AVAudioSession.sharedInstance()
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

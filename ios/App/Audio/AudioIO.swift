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
                try AudioSessionSetup.configure(forConversation: true)
                try capture.start(turns: turns, recorder: recorder, onAudio: receive)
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
    private var pending = 0
    private var generation = 0
    /// 播放队列清空时回调（主线程），用来恢复收音，避免把自己的播报录回去。
    var onDrained: (() -> Void)?

    init() {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        // 插拔耳机、来电话会让播放引擎停下，没播完的不会再回调；不清掉的话收音一直以为还在播报。
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, self.pending > 0, !self.engine.isRunning else { return }
            self.stop()
            self.onDrained?()
        }
    }

    var isPlaying: Bool { pending > 0 }

    func enqueue(_ data: Data, speaker: SubtitleTranscript.Side?) {
        let samples = PCMPacketizer.decode(data)
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData else { return }
        let session = AVAudioSession.sharedInstance()
        let outputs = session.currentRoute.outputs
        let headphones = outputs.count == 1 && [AVAudioSession.Port.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
            .contains(outputs[0].portType)
        let route = TTSPlaybackRoute(speaker: speaker, headphones: headphones, outputChannels: session.outputNumberOfChannels)
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (index, sample) in samples.enumerated() {
            let frame = route.frame(sample)
            channel[0][index] = frame.left
            channel[1][index] = frame.right
        }
        if !engine.isRunning {
            do { try engine.start() } catch {
                if pending == 0 { onDrained?() }
                return
            }
        }
        pending += 1
        node.scheduleBuffer(buffer) { [weak self, generation] in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                self.pending -= 1
                if self.pending == 0 { self.onDrained?() }
            }
        }
        if !node.isPlaying { node.play() }
    }

    func stop() {
        // stop 也会触发旧缓冲区的完成回调，不能让它扣掉下一轮的待播数量。
        generation &+= 1
        node.stop()
        engine.stop()
        pending = 0
    }
}

enum AudioSessionSetup {
    static let queue = DispatchQueue(label: "com.livetrans.ios.audio-session", qos: .userInitiated)

    /// 收音 + 播报同时进行；允许蓝牙耳机播报（A2DP），默认用手机麦克风收音。
    static func activate() throws {
        try queue.sync { try configure(forConversation: false) }
    }

    static func configure(forConversation: Bool) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker])
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(forConversation)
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

    static func deactivate() {
        queue.sync { deactivateOnQueue() }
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

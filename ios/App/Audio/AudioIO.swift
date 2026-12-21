import AVFoundation
import LiveTransCore

/// 麦克风收音：把硬件格式转换成 16 kHz 单声道 PCM16 交给回调。
final class AudioCapture {
    private let engine = AVAudioEngine()
    private enum CaptureError: Error { case unavailable }
    private var tapped = false
    private let target = AVAudioFormat(commonFormat: .pcmFormatInt16,
                                       sampleRate: Double(AudioFormat.sampleRate),
                                       channels: 1, interleaved: true)!
    /// 在音频线程上回调。
    var onSamples: (([Int16]) -> Void)?

    func start() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0,
              let converter = AVAudioConverter(from: format, to: target) else {
            throw CaptureError.unavailable
        }
        // 固定本轮的转换器和收音回调，上一轮的尾帧不能交给新话筒。
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { [weak self, onSamples] buffer, _ in
            self?.convert(buffer, using: converter, onSamples: onSamples)
        }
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

    private func convert(_ buffer: AVAudioPCMBuffer, using converter: AVAudioConverter, onSamples: (([Int16]) -> Void)?) {
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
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
        guard error == nil, let channel = output.int16ChannelData, output.frameLength > 0 else { return }
        onSamples?(Array(UnsafeBufferPointer(start: channel[0], count: Int(output.frameLength))))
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
    /// 收音 + 播报同时进行；允许蓝牙耳机播报（A2DP），默认用手机麦克风收音。
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker])
        try session.setActive(true)
    }

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    static func requestMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}

import AVFoundation
import LiveTransCore

/// 念译文用的一条线：放声音的那个点，接在哪个引擎上。
/// 平时用播放自己的引擎；面对面外放时接到话筒那个引擎上，系统才知道喇叭在放什么，从收到的声音里去掉。
final class SpeechLine {
    static let format = AVAudioFormat(standardFormatWithSampleRate: Double(AudioFormat.sampleRate), channels: 2)!
    let engine: AVAudioEngine
    let node = AVAudioPlayerNode()
    private(set) var isWired = false

    init(engine: AVAudioEngine) { self.engine = engine }

    /// 引擎开起来之前接好。
    func wire() {
        guard !isWired else { return }
        isWired = true
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: Self.format)
    }
}

/// 连着耳机时念译文用的：我听的、对方听的各一个点，接在同一个引擎上。
/// 平时用自己的引擎；有线耳机「只有我戴」时扬声器也出声，接到话筒那个引擎上消回声，见 `EchoCancelling`。
final class EarLine {
    let engine: AVAudioEngine
    let nodes = EarQueue.Listener.allCases.map { _ in AVAudioPlayerNode() }
    private(set) var isWired = false

    init(engine: AVAudioEngine) { self.engine = engine }

    func wire() {
        guard !isWired else { return }
        isWired = true
        for node in nodes {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: SpeechLine.format)
        }
    }

    /// 引擎没接过线就碰它，会去等系统的音频服务。
    func hush() {
        if isWired { nodes.forEach { $0.stop() } }
    }
}

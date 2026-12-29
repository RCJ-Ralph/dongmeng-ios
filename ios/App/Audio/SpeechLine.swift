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

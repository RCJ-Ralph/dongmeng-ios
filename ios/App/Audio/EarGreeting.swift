import AVFoundation
import LiveTransCore

/// 用手机自带的声音把一句话读成一块块声音，不直接放出来：放到哪只耳机由 `EarSpeech` 管。不联网、不花钱。
/// 手机里没有这种语言的声音就不读，也不报错。
final class EarGreeting: @unchecked Sendable {
    /// 第一次问手机有哪些声音可能要等一下，不在主线程上等。下面两样只在这条队列上碰。
    private let queue = DispatchQueue(label: "com.livetrans.ios.ear-greeting", qos: .userInitiated)
    private var synthesizer: AVSpeechSynthesizer?

    /// `onAudio` 在主线程上叫，一块一次。
    func read(_ line: HeadphoneGreeting, onAudio: @escaping ([Int16]) -> Void) {
        queue.async { [self] in
            synthesizer?.stopSpeaking(at: .immediate)
            synthesizer = nil
            guard let voice = Self.voice(for: line.voice) else { return }
            let utterance = AVSpeechUtterance(string: line.text)
            utterance.voice = voice
            let reader = AVSpeechSynthesizer(), pieces = Pieces()
            synthesizer = reader
            reader.write(utterance) { buffer in
                guard let buffer = buffer as? AVAudioPCMBuffer, let samples = pieces.convert(buffer) else { return }
                DispatchQueue.main.async { onAudio(samples) }
            }
        }
    }

    func stop() {
        queue.async { [self] in
            synthesizer?.stopSpeaking(at: .immediate)
            synthesizer = nil
        }
    }

    /// 没有这种语言的声音时，不拿别的语言凑。
    private static func voice(for language: String) -> AVSpeechSynthesisVoice? {
        guard let voice = AVSpeechSynthesisVoice(language: language),
              HeadphoneGreeting.code(voice.language) == HeadphoneGreeting.code(language) else { return nil }
        return voice
    }

    /// 换成和译文一样的格式。
    private final class Pieces: @unchecked Sendable {
        private var converter: AVAudioConverter?

        func convert(_ buffer: AVAudioPCMBuffer) -> [Int16]? {
            guard buffer.frameLength > 0,
                  let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(AudioFormat.sampleRate), channels: 1, interleaved: true)
            else { return nil }
            if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
            let room = Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate
            guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(room) + 64) else { return nil }
            var isGiven = false
            converter.convert(to: out, error: nil) { _, status in
                status.pointee = isGiven ? .noDataNow : .haveData
                defer { isGiven = true }
                return isGiven ? nil : buffer
            }
            guard out.frameLength > 0, let samples = out.int16ChannelData?[0] else { return nil }
            return Array(UnsafeBufferPointer(start: samples, count: Int(out.frameLength)))
        }
    }
}

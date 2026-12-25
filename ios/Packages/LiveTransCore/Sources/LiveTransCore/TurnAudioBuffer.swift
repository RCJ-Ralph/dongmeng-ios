import Foundation

/// 一轮话筒的待发音频。连接前和连接后的采样共用同一个打包器和发送顺序。
public struct TurnAudioBuffer: Sendable {
    public enum BufferError: Error { case overflow }

    private var capacity = 20 * AudioFormat.sampleRate
    private var packetizer = PCMPacketizer()
    private var packets: [Data] = []
    /// 已经交出去的，断线重连时从头再发。一句最长 25 秒，约 800 KB。
    private var sent: [Data] = []
    private var queuedSamples = 0
    private var sealed = false
    public private(set) var hasAudio = false

    public init() {}

    public var pendingCount: Int { packets.count }
    public var isDrained: Bool { sealed && packets.isEmpty }

    public mutating func append(_ samples: [Int16]) throws {
        guard !sealed, !samples.isEmpty else { return }
        // 包括尚未凑满 80 ms 的尾音。超限整批拒收，不覆盖已经录下的开头。
        guard samples.count <= capacity - queuedSamples else { throw BufferError.overflow }
        hasAudio = true
        queuedSamples += samples.count
        packets.append(contentsOf: packetizer.append(samples))
    }

    public mutating func seal() {
        guard !sealed else { return }
        sealed = true
        if let tail = packetizer.flush() { packets.append(tail) }
    }

    public mutating func nextPacket() -> Data? {
        guard !packets.isEmpty else { return nil }
        queuedSamples = max(0, queuedSamples - AudioFormat.samplesPerPacket)
        let packet = packets.removeFirst()
        sent.append(packet)
        return packet
    }

    /// 换一条新连接：这一句从头再发一遍。重发的部分另算，不占没发出去的声音的位置。
    public mutating func rewind() {
        let samples = sent.count * AudioFormat.samplesPerPacket
        capacity += samples
        queuedSamples += samples
        packets = sent + packets
        sent = []
    }
}

import Foundation

/// 一轮话筒的待发音频。连接前和连接后的采样共用同一个打包器和发送顺序。
public struct TurnAudioBuffer: Sendable {
    public enum BufferError: Error { case overflow }

    private static let capacity = 20 * AudioFormat.sampleRate
    private var packetizer = PCMPacketizer()
    private var packets: [Data] = []
    private var queuedSamples = 0
    private var sealed = false
    public private(set) var hasAudio = false

    public init() {}

    public var pendingCount: Int { packets.count }
    public var isDrained: Bool { sealed && packets.isEmpty }

    public mutating func append(_ samples: [Int16]) throws {
        guard !sealed, !samples.isEmpty else { return }
        // 包括尚未凑满 80 ms 的尾音。超限整批拒收，不覆盖已经录下的开头。
        guard samples.count <= Self.capacity - queuedSamples else { throw BufferError.overflow }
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
        return packets.removeFirst()
    }
}

import Foundation

/// 单向播报一直在说，没有「一句」的边界：发出去的声音先留着，直到它那句译文定稿。
/// 断线后从还没译完的地方重发，不丢正在说的那句。
public struct LiveAudioBuffer: Sendable {
    public enum BufferError: Error { case overflow }

    /// 发过的最多留 30 秒：没人说话时不会有定稿，不能一直攒。
    static let keptPackets = 30 * AudioFormat.sampleRate / AudioFormat.samplesPerPacket
    /// 没发出去的最多存 90 秒。
    static let queuedPackets = 90 * AudioFormat.sampleRate / AudioFormat.samplesPerPacket
    /// 原文定稿比说完晚一点，往回留半秒多，免得切掉下一句的开头。
    static let margin = 7

    private struct Cut {
        let line: UUID
        /// 这一句到第几包为止（从头数）。
        let end: Int
        var isDone: Bool
    }

    private var packetizer = PCMPacketizer()
    private var queued: [Data] = []
    private var sent: [Data] = []
    /// `sent` 的第一包是第几包。
    private var firstSent = 0
    private var cuts: [Cut] = []
    private var finished: Set<UUID> = []

    public init() {}

    public var queuedCount: Int { queued.count }

    public mutating func append(_ samples: [Int16]) throws {
        guard queued.count < Self.queuedPackets else { throw BufferError.overflow }
        queued.append(contentsOf: packetizer.append(samples))
    }

    /// 停麦克风时把不满一包的尾巴也排进去。
    public mutating func flush() {
        if let tail = packetizer.flush() { queued.append(tail) }
    }

    public mutating func nextPacket() -> Data? {
        guard !queued.isEmpty else { return nil }
        let packet = queued.removeFirst()
        sent.append(packet)
        if sent.count > Self.keptPackets { drop(through: firstSent + sent.count - Self.keptPackets) }
        return packet
    }

    /// 一句的原文定稿了，译文还没到。
    public mutating func heard(_ line: UUID) {
        guard !finished.contains(line), !cuts.contains(where: { $0.line == line }) else { return }
        cuts.append(Cut(line: line, end: max(firstSent, firstSent + sent.count - Self.margin), isDone: false))
    }

    /// 一句的译文定稿了：这句和它前面的声音不用再留。前面还有没译完的就先等着。
    public mutating func completed(_ line: UUID) {
        guard !finished.contains(line) else { return }
        heard(line)
        finished.insert(line)
        if let index = cuts.firstIndex(where: { $0.line == line }) { cuts[index].isDone = true }
        while let first = cuts.first, first.isDone {
            drop(through: first.end)
            cuts.removeFirst()
        }
    }

    /// 换一条新连接：留着的排回最前面重发。旧连接上没译完的句子作废，会重新来一遍。
    public mutating func rewind() {
        queued = sent + queued
        sent = []
        cuts = []
    }

    private mutating func drop(through end: Int) {
        let count = min(max(0, end - firstSent), sent.count)
        sent.removeFirst(count)
        firstSent += count
    }
}

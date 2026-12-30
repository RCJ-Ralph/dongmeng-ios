import XCTest
@testable import LiveTransCore

final class LiveAudioBufferTests: XCTestCase {
    private func packet(_ value: Int16) -> [Int16] { Array(repeating: value, count: AudioFormat.samplesPerPacket) }

    private func values(_ buffer: inout LiveAudioBuffer) -> [Int16] {
        var out: [Int16] = []
        while let data = buffer.nextPacket() { out.append(AudioPacketValue.first(data)) }
        return out
    }

    private enum AudioPacketValue {
        static func first(_ data: Data) -> Int16 { PCMPacketizer.decode(data).first ?? -1 }
    }

    private func buffer(sending range: ClosedRange<Int16>) throws -> LiveAudioBuffer {
        var buffer = LiveAudioBuffer()
        for value in range { try buffer.append(packet(value)) }
        _ = values(&buffer)
        return buffer
    }

    func testRewindResendsOnlyWhatIsNotTranslatedYet() throws {
        var buffer = try buffer(sending: 1...20)
        let line = UUID()
        buffer.heard(line)
        for value in Int16(21)...25 { try buffer.append(packet(value)) }
        _ = values(&buffer)
        buffer.completed(line)
        try buffer.append(packet(26))
        buffer.rewind()
        XCTAssertEqual(values(&buffer), Array(14...26))
    }

    func testAnEarlierUnfinishedLineKeepsItsAudio() throws {
        var buffer = try buffer(sending: 1...20)
        let first = UUID(), second = UUID()
        buffer.heard(first)
        for value in Int16(21)...40 { try buffer.append(packet(value)) }
        _ = values(&buffer)
        buffer.completed(second)
        buffer.rewind()
        XCTAssertEqual(values(&buffer), Array(1...40))
    }

    func testARevisedLineDoesNotDropTheNextOne() throws {
        var buffer = try buffer(sending: 1...20)
        let line = UUID()
        buffer.completed(line)
        for value in Int16(21)...40 { try buffer.append(packet(value)) }
        _ = values(&buffer)
        buffer.completed(line)
        buffer.rewind()
        XCTAssertEqual(values(&buffer), Array(14...40))
    }

    func testARepeatedDropResendsAgain() throws {
        var buffer = try buffer(sending: 1...3)
        buffer.rewind()
        XCTAssertEqual(values(&buffer), [1, 2, 3])
        buffer.rewind()
        XCTAssertEqual(values(&buffer), [1, 2, 3])
    }

    func testSilenceKeepsOnlyTheLastThirtySeconds() throws {
        var buffer = LiveAudioBuffer()
        for _ in 0..<(LiveAudioBuffer.keptPackets + 50) {
            try buffer.append(packet(0))
            _ = buffer.nextPacket()
        }
        buffer.rewind()
        XCTAssertEqual(buffer.queuedCount, LiveAudioBuffer.keptPackets)
    }

    func testTooMuchUnsentAudioIsAnError() throws {
        var buffer = LiveAudioBuffer()
        for _ in 0..<LiveAudioBuffer.queuedPackets { try buffer.append(packet(0)) }
        XCTAssertThrowsError(try buffer.append(packet(0)))
    }

    /// 录音时断网很久：只留最近 90 秒，不出错；丢掉的那些没翻过，用量里要扣掉。
    func testALongOutageKeepsTheLatestNinetySeconds() {
        var buffer = LiveAudioBuffer()
        let limit = LiveAudioBuffer.queuedPackets
        var skipped = 0
        for value in 1...(limit + 40) { skipped += buffer.appendLatest(packet(Int16(value))) }
        XCTAssertEqual(skipped, 40)
        XCTAssertTrue(buffer.hasGap)
        XCTAssertEqual(values(&buffer), (41...(limit + 40)).map { Int16($0) })
    }

    /// 断之前收的已经算进断掉的那次会话了，丢掉它们不能再扣一遍。
    func testOnlySoundAfterTheCutCountsAsSkipped() throws {
        var buffer = try buffer(sending: 1...30)
        buffer.rewind()
        XCTAssertFalse(buffer.hasGap)
        let limit = LiveAudioBuffer.queuedPackets
        var skipped = 0
        for value in 31...(limit + 30) { skipped += buffer.appendLatest(packet(Int16(value))) }
        XCTAssertEqual(skipped, 0)
        XCTAssertTrue(buffer.hasGap)
        for value in (limit + 31)...(limit + 35) { skipped += buffer.appendLatest(packet(Int16(value))) }
        XCTAssertEqual(skipped, 5)
        XCTAssertEqual(buffer.queuedCount, limit)
    }

    /// 接上又断：重新排过的都算过了，缺口也从头算。
    func testASecondCutStartsOver() {
        var buffer = LiveAudioBuffer()
        let limit = LiveAudioBuffer.queuedPackets
        for value in 1...(limit + 3) { _ = buffer.appendLatest(packet(Int16(value))) }
        for _ in 0..<10 { _ = buffer.nextPacket() }
        buffer.rewind()
        XCTAssertFalse(buffer.hasGap)
        XCTAssertEqual(buffer.queuedCount, limit)
        XCTAssertEqual(buffer.appendLatest(packet(0)), 0)
        XCTAssertEqual(buffer.nextPacket().map(AudioPacketValue.first), 5)
    }

    func testFlushSendsTheTail() throws {
        var buffer = LiveAudioBuffer()
        try buffer.append([5, 5])
        XCTAssertNil(buffer.nextPacket())
        buffer.flush()
        XCTAssertEqual(values(&buffer), [5])
    }
}

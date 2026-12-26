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

    func testFlushSendsTheTail() throws {
        var buffer = LiveAudioBuffer()
        try buffer.append([5, 5])
        XCTAssertNil(buffer.nextPacket())
        buffer.flush()
        XCTAssertEqual(values(&buffer), [5])
    }
}

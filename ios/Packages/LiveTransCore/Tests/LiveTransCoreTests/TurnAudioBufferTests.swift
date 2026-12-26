import XCTest
@testable import LiveTransCore

final class TurnAudioBufferTests: XCTestCase {
    private let frame = AudioFormat.samplesPerPacket

    func testLiveAudioFollowsBufferedAudioWhileCatchingUp() throws {
        var buffer = TurnAudioBuffer()
        // 连接耗时 5.08 秒，最后半包要和实时录音衔接。
        for index in 0..<126 {
            try buffer.append(Array(repeating: Int16(index), count: frame / 2))
        }
        try buffer.append(Array(repeating: 126, count: frame / 2))
        XCTAssertEqual(buffer.pendingCount, 63)
        for index in 0..<64 {
            if index == 10 { try buffer.append(Array(repeating: 127, count: frame / 2)) }
            let data = try XCTUnwrap(buffer.nextPacket())
            XCTAssertEqual(data.count, AudioFormat.bytesPerPacket)
            let samples = PCMPacketizer.decode(data)
            XCTAssertEqual(samples.first, Int16(index * 2))
            XCTAssertEqual(samples.last, Int16(index * 2 + 1))
        }
        XCTAssertNil(buffer.nextPacket())
        XCTAssertTrue(buffer.hasAudio)
        XCTAssertFalse(buffer.isDrained)
        buffer.seal()
        XCTAssertTrue(buffer.isDrained)
    }

    func testSwitchKeepsTailsSeparateAndRejectsLateSamples() throws {
        var left = TurnAudioBuffer()
        var right = TurnAudioBuffer()
        try left.append([1, 2])
        XCTAssertTrue(left.hasAudio)
        XCTAssertNil(left.nextPacket())
        left.seal()
        try right.append([7])
        try left.append([3])
        left.seal()
        right.seal()
        XCTAssertEqual(left.pendingCount, 1)
        XCTAssertFalse(left.isDrained)
        let first = try XCTUnwrap(left.nextPacket())
        let second = try XCTUnwrap(right.nextPacket())
        XCTAssertEqual(PCMPacketizer.decode(first), [1, 2] + Array(repeating: 0, count: frame - 2))
        XCTAssertEqual(PCMPacketizer.decode(second), [7] + Array(repeating: 0, count: frame - 1))
        XCTAssertTrue(left.isDrained)
        XCTAssertTrue(right.isDrained)
    }

    func testLimitIncludesPartialPacketAndFreesSpaceAsPacketsLeave() throws {
        var buffer = TurnAudioBuffer()
        let limit = 20 * AudioFormat.sampleRate
        try buffer.append(Array(repeating: 5, count: limit - 1))
        XCTAssertThrowsError(try buffer.append([6, 6]))
        try buffer.append([7])
        XCTAssertThrowsError(try buffer.append([8]))
        XCTAssertEqual(buffer.pendingCount, limit / frame)
        XCTAssertEqual(PCMPacketizer.decode(try XCTUnwrap(buffer.nextPacket())), Array(repeating: 5, count: frame))
        try buffer.append(Array(repeating: 9, count: frame))
        buffer.seal()
        while buffer.pendingCount > 2 { _ = buffer.nextPacket() }
        XCTAssertEqual(PCMPacketizer.decode(try XCTUnwrap(buffer.nextPacket())).last, 7)
        XCTAssertEqual(PCMPacketizer.decode(try XCTUnwrap(buffer.nextPacket())).first, 9)
        XCTAssertTrue(buffer.isDrained)
    }

    func testRewindSendsTheWholeTurnAgainInOrder() throws {
        var buffer = TurnAudioBuffer()
        let limit = 20 * AudioFormat.sampleRate
        for index in 0..<4 { try buffer.append(Array(repeating: Int16(index), count: frame)) }
        for _ in 0..<3 { _ = buffer.nextPacket() }
        buffer.rewind()
        XCTAssertEqual(buffer.pendingCount, 4)
        // 重发的 3 包不占位置：没发出去的仍能存满 20 秒。
        try buffer.append(Array(repeating: 9, count: limit - frame))
        XCTAssertThrowsError(try buffer.append([9]))
        buffer.seal()
        let order = (0..<5).compactMap { _ in buffer.nextPacket().flatMap { PCMPacketizer.decode($0).first } }
        XCTAssertEqual(order, [0, 1, 2, 3, 9])
        while buffer.nextPacket() != nil {}
        XCTAssertTrue(buffer.isDrained)
        // 说完、发完之后才断线，也能整句重发。
        buffer.rewind()
        XCTAssertFalse(buffer.isDrained)
        XCTAssertEqual(PCMPacketizer.decode(try XCTUnwrap(buffer.nextPacket())).first, 0)
    }

    func testEmptyTurnDoesNotGenerateSilence() throws {
        var buffer = TurnAudioBuffer()
        try buffer.append([])
        buffer.seal()
        XCTAssertTrue(buffer.isDrained)
        XCTAssertFalse(buffer.hasAudio)
        XCTAssertNil(buffer.nextPacket())
    }
}

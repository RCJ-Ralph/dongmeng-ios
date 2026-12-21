import XCTest
@testable import LiveTransCore

final class TTSPlaybackRouteTests: XCTestCase {
    func testTranslationGoesOnlyToTheOppositeEar() {
        let pcm = PCMPacketizer.encode([.min, 0, 16_384, .max])
        let samples = PCMPacketizer.decode(pcm)
        let signal: [Float] = [-1, 0, 0.5, 32_767 / 32_768]
        let silence = [Float](repeating: 0, count: signal.count)
        let near = TTSPlaybackRoute(speaker: .near, headphones: true, outputChannels: 2)
        let far = TTSPlaybackRoute(speaker: .far, headphones: true, outputChannels: 2)
        XCTAssertEqual(samples.map { near.frame($0).left }, silence)
        XCTAssertEqual(samples.map { near.frame($0).right }, signal)
        XCTAssertEqual(samples.map { far.frame($0).left }, signal)
        XCTAssertEqual(samples.map { far.frame($0).right }, silence)
    }

    func testBroadcastSpeakerAndMonoPlaybackKeepFullSignal() {
        for route in [
            TTSPlaybackRoute(speaker: nil, headphones: true, outputChannels: 2),
            TTSPlaybackRoute(speaker: .near, headphones: false, outputChannels: 2),
            TTSPlaybackRoute(speaker: .far, headphones: true, outputChannels: 1),
            TTSPlaybackRoute(speaker: .near, headphones: true, outputChannels: 0),
        ] {
            XCTAssertEqual(route.frame(-16_384).left, -0.5)
            XCTAssertEqual(route.frame(-16_384).right, -0.5)
        }
    }
}

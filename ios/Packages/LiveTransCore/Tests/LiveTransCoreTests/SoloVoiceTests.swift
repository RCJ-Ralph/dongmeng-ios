import XCTest
@testable import LiveTransCore

final class SoloVoiceTests: XCTestCase {
    func testOnUntilChosenAndThenRemembered() throws {
        let name = "SoloVoiceTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(SoloVoice.isOn(in: defaults), "没选过就念")
        defaults.set(false, forKey: SoloVoice.key)
        XCTAssertFalse(SoloVoice.isOn(in: try XCTUnwrap(UserDefaults(suiteName: name))), "关掉要记住")
        defaults.set(true, forKey: SoloVoice.key)
        XCTAssertTrue(SoloVoice.isOn(in: defaults))
    }

    func testOnlySoloGoesQuiet() {
        XCTAssertTrue(SoloVoice.plays(speaker: nil, isOn: true))
        XCTAssertFalse(SoloVoice.plays(speaker: nil, isOn: false))
        for side in [SubtitleTranscript.Side.near, .far] {
            XCTAssertTrue(SoloVoice.plays(speaker: side, isOn: true))
            XCTAssertTrue(SoloVoice.plays(speaker: side, isOn: false), "面对面不受影响")
        }
    }
}

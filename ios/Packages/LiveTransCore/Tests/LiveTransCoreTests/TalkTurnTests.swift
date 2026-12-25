import XCTest
@testable import LiveTransCore

final class TalkTurnTests: XCTestCase {
    func testEdgeShrinksEvenlyOverTheWarning() {
        XCTAssertEqual(TalkTurn.gone(after: -1), 0)
        XCTAssertEqual(TalkTurn.gone(after: 0), 0)
        XCTAssertEqual(TalkTurn.gone(after: TalkTurn.warning / 2), 0.5, accuracy: 0.0001)
        XCTAssertEqual(TalkTurn.gone(after: TalkTurn.warning), 1)
        XCTAssertEqual(TalkTurn.gone(after: 60), 1)
        XCTAssertEqual(TalkTurn.gone(after: .nan), 0)
    }

    func testWarningFitsInsideOneTurn() {
        XCTAssertLessThan(TalkTurn.minimum, TalkTurn.limit - TalkTurn.warning)
    }
}

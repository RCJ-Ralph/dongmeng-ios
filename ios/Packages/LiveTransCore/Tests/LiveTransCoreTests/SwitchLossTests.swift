import XCTest
@testable import LiveTransCore

final class SwitchLossTests: XCTestCase {
    private func loss(_ owner: String? = "a", _ user: String = "b", turns: Int = 0, recordings: Bool = false, changes: Bool = false) -> SwitchLoss? {
        SwitchLoss(owner: owner, user: user, turns: turns, hasRecordings: recordings, hasChanges: changes)
    }

    func testAsksOnlyWhenSomeoneElseWouldLoseSomething() {
        XCTAssertNil(loss("A-1", "a-1", turns: 126, recordings: true, changes: true), "同一个人，大小写不算")
        XCTAssertNil(loss(nil, turns: 126, recordings: true), "本来就没有主人：不会删，归新登录的人")
        XCTAssertNil(loss(), "都同步了，也没有录音")
        XCTAssertNotNil(loss(turns: 1))
        XCTAssertNotNil(loss(recordings: true))
        XCTAssertNotNil(loss(changes: true))
    }

    /// 前两种是画板上的原话。
    func testWords() {
        let both = loss(turns: 126, recordings: true, changes: true)
        XCTAssertEqual(both?.title, "126 句翻译尚未同步")
        XCTAssertEqual(both?.message, "换账户登录将永久删除上一个账户的这些翻译和录音。")
        let audio = loss(recordings: true, changes: true)
        XCTAssertEqual(audio?.title, "录音只存在这台手机里")
        XCTAssertEqual(audio?.message, "换账户登录将永久删除上一个账户的录音。")
        XCTAssertEqual(loss(turns: 2)?.message, "换账户登录将永久删除上一个账户的这些翻译。", "没有录音就不提录音")
        let changes = loss(changes: true)
        XCTAssertEqual(changes?.title, "有改动尚未同步")
        XCTAssertEqual(changes?.message, "换账户登录将永久删除上一个账户的这些改动。")
    }
}

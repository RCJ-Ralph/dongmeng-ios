import XCTest
@testable import LiveTransCore

final class NoticeBellTests: XCTestCase {
    private let offline = CapsuleNotice.failure("网络不可用")
    private let denied = CapsuleNotice.failure("麦克风权限已关闭")
    private let login = CapsuleNotice.failure("登录已过期")

    /// 依次走一遍，返回每一步震没震。
    private func ring(_ steps: [([CapsuleNotice], Bool)]) -> [Bool] {
        var queue = NoticeQueue(), bell = NoticeBell()
        return steps.map { active, isHidden in
            queue.update(active)
            return bell.rings(queue.front, isHidden: isHidden)
        }
    }

    /// 没被盖着：冒出来就震，数字没变、还是那一条时不再震。
    func testRingsWhenItAppears() {
        XCTAssertEqual(ring([([], false), ([offline], false), ([offline], false)]), [false, true, false])
    }

    /// 菜单盖着时来的：先不震，菜单关上露出来震一次；再开关菜单不重复震。
    func testWaitsUntilItIsSeen() {
        XCTAssertEqual(ring([([], true), ([offline], true), ([offline], false), ([offline], true), ([offline], false)]),
                       [false, false, true, false, false])
    }

    /// 已经震过的，被盖住再露出来不震。
    func testCoveringDoesNotRingAgain() {
        XCTAssertEqual(ring([([offline], false), ([offline], true), ([offline], false)]), [true, false, false])
    }

    /// 没露出来就好了，不震。
    func testGoneBeforeSeen() {
        XCTAssertEqual(ring([([offline], true), ([], true), ([], false)]), [false, false, false])
    }

    /// 盖着的时候好了又坏：是新的一条，露出来要震。
    func testBreaksAgainWhileCovered() {
        XCTAssertEqual(ring([([offline], false), ([offline], true), ([], true), ([offline], true), ([offline], false)]),
                       [true, false, false, false, true])
    }

    /// 盖着的时候来了两条：露出来只震一次。
    func testTwoWhileCovered() {
        XCTAssertEqual(ring([([denied], true), ([denied, login], true), ([denied, login], false)]), [false, false, true])
    }

    /// 绿的、灰的不震。
    func testQuietOnes() {
        XCTAssertEqual(ring([([.saved], false), ([], false), ([.connecting], true), ([.connecting], false)]), [false, false, false, false])
    }

    /// 正在收音时冒出来的只显示；收完音它还在，也不补震。收完音以后新来的照常震。
    func testSilentWhileListening() {
        var queue = NoticeQueue(), bell = NoticeBell()
        queue.update([offline])
        XCTAssertFalse(bell.rings(queue.front, isHidden: false, isListening: true))
        XCTAssertFalse(bell.rings(queue.front, isHidden: false, isListening: false))
        queue.update([])
        XCTAssertFalse(bell.rings(queue.front, isHidden: false))
        queue.update([login])
        XCTAssertTrue(bell.rings(queue.front, isHidden: false))
    }
}

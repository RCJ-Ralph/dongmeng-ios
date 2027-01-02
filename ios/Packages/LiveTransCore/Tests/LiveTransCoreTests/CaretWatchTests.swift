import XCTest
@testable import LiveTransCore

final class CaretWatchTests: XCTestCase {
    /// 第 100 秒拿到光标，`looks` 是每一眼实际看到的时刻。
    private func stalled(_ looks: [Double] = []) -> CaretWatch {
        var watch = CaretWatch()
        watch.take(at: 100)
        looks.forEach { _ = watch.look(at: $0) }
        return watch
    }

    /// 53260974278 那三次：刚拿到就卡 7 秒，缓过来 0.3 秒左右被收走。
    func testATakeRightBeforeAStallIsKept() {
        for after in [0.27, 0.32, 0.45] {
            var watch = stalled([107.01])
            XCTAssertTrue(watch.keeps(at: 107 + after, touched: nil))
        }
    }

    /// 缓过来以后，收光标的先到、还没轮到看那一眼：照样算卡过。
    func testTheDropMayComeBeforeTheLook() {
        var watch = stalled()
        XCTAssertTrue(watch.keeps(at: 107, touched: nil))
    }

    /// 准时的几眼以后才卡，也算；五眼都准时，以后再卡就不管了。
    func testOnlyTheFirstSecondIsWatched() {
        var late = stalled([100.2, 100.4, 107.6])
        XCTAssertTrue(late.keeps(at: 107.8, touched: nil))
        var done = stalled([100.2, 100.4, 100.6, 100.8, 101])
        XCTAssertFalse(done.look(at: 101.2), "五眼就停，不一直看")
        XCTAssertFalse(done.keeps(at: 109, touched: nil))
    }

    /// 没卡过的收走都不拦：平时收键盘和原来一样。
    func testWithoutAStallNothingIsKept() {
        var early = stalled([100.2, 100.4])
        XCTAssertFalse(early.keeps(at: 100.5, touched: nil))
        var slow = stalled([100.9])
        XCTAssertFalse(slow.keeps(at: 101, touched: nil), "晚不到 1 秒不算卡")
        var none = CaretWatch()
        XCTAssertFalse(none.keeps(at: 100, touched: nil), "光标没到过")
    }

    /// 缓过来很久以后才收的，不是卡出来的。
    func testALaterDropIsNotOurs() {
        var watch = stalled([107])
        XCTAssertFalse(watch.keeps(at: 109.5, touched: nil))
    }

    /// 拿到以后手指碰过别处：听人的。拿到之前那一下（就是点进来的那一下）不算。
    func testAHandElsewhereWins() {
        var touched = stalled([107])
        XCTAssertFalse(touched.keeps(at: 107.3, touched: 103))
        var before = stalled([107])
        XCTAssertTrue(before.keeps(at: 107.3, touched: 99.9))
        XCTAssertFalse(before.keeps(at: 107.4, touched: 107.35), "拦下来以后人碰了，也听人的")
    }

    /// 切走 App、离开这一页、我们自己收的。
    func testLeavingEndsIt() {
        var watch = stalled([107])
        watch.leave()
        XCTAssertFalse(watch.keeps(at: 107.3, touched: nil))
        XCTAssertFalse(watch.look(at: 107.4))
    }

    /// 一次拿到只拦一次；同一次里系统连着叫几下都算这一次。再点进来是新的一次。
    func testOnlyOnce() {
        var watch = stalled([107])
        XCTAssertTrue(watch.keeps(at: 107.3, touched: nil))
        XCTAssertTrue(watch.keeps(at: 107.5, touched: nil))
        XCTAssertFalse(watch.keeps(at: 107.9, touched: nil))
        XCTAssertFalse(watch.keeps(at: 108, touched: nil))
        watch.take(at: 110)
        _ = watch.look(at: 117)
        XCTAssertTrue(watch.keeps(at: 117.2, touched: nil))
    }
}

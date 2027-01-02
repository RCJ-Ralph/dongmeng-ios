import XCTest
@testable import LiveTransCore

final class SlideCatchUpTests: XCTestCase {
    private func at(_ time: Double, _ y: Double) -> TouchRest.Sample { .init(time: time, place: CGPoint(x: 196, y: y)) }

    /// 53037974075 没翻的那一下：手指走完了 120 点，系统才认出在滑，一点都没算。
    func testEverythingArrivedAtOnce() {
        var slide = SlideCatchUp()
        slide.press(at: CGPoint(x: 196, y: 204.3), fingers: 1)
        slide.move([at(-0.472, 208.3), at(-0.455, 212.6), at(-0.438, 217.3), at(-0.355, 243.6), at(-0.255, 278.0)])
        slide.move([at(-0.189, 299.6)])
        slide.move([at(-0.138, 314.0)])
        slide.move([at(-0.106, 321.6), at(-0.072, 324.3)])
        XCTAssertEqual(slide.missed(counted: 0), 110, accuracy: 0.01)
    }

    /// 平时的那几下：走了 13 点，系统算进 3 点。
    func testUsualStartIsLeftAlone() {
        var slide = SlideCatchUp()
        slide.press(at: CGPoint(x: 196, y: 204.3), fingers: 1)
        slide.move([at(0.072, 217.3)])
        XCTAssertEqual(slide.missed(counted: 3), 0)
    }

    /// 平时飞快一甩，一帧就走很远：认得不晚，就不补。
    func testQuickFlickIsLeftAlone() {
        var slide = SlideCatchUp()
        slide.press(at: CGPoint(x: 196, y: 600), fingers: 1)
        slide.move([at(0.016, 560)])
        slide.move([at(0.033, 510)])
        XCTAssertEqual(slide.missed(counted: 0), 0)
    }

    /// 往上拖也一样；系统算进去一部分，只补剩下的；重新按下就从头来。
    func testUpwardsPartlyCountedAndPressedAgain() {
        var slide = SlideCatchUp()
        slide.press(at: CGPoint(x: 196, y: 600), fingers: 1)
        slide.move([at(0.05, 588), at(0.3, 500)])
        var most = slide
        XCTAssertEqual(slide.missed(counted: -40), -50, accuracy: 0.01)
        XCTAssertEqual(most.missed(counted: -90), 0)
        slide.press(at: CGPoint(x: 196, y: 500), fingers: 1)
        XCTAssertEqual(slide.missed(counted: 0), 0)
    }

    /// 第一根按着没动，第二根碰一下又抬起，第一根再慢慢拖：两根手指之间的距离不是漏掉的，不能补。
    func testSecondFingerIsNotTakenForAMissedDrag() {
        var slide = SlideCatchUp()
        slide.press(at: CGPoint(x: 196, y: 600), fingers: 1)
        slide.press(at: CGPoint(x: 100, y: 500), fingers: 2)
        slide.move([at(1, 599)])
        slide.move([at(1.1, 595)])
        slide.move([at(1.2, 589)])
        XCTAssertEqual(slide.missed(counted: -1), 0)
        // 第二根先碰到、第一根早就漏了一大截，也整下不补。
        slide.press(at: CGPoint(x: 196, y: 600), fingers: 1)
        slide.move([at(2, 580), at(2.2, 500)])
        slide.press(at: CGPoint(x: 100, y: 300), fingers: 2)
        slide.move([at(2.3, 480)])
        XCTAssertEqual(slide.missed(counted: 0), 0)
        // 全抬起、重新按下，照常。
        slide.press(at: CGPoint(x: 196, y: 600), fingers: 1)
        slide.move([at(3, 580), at(3.2, 500)])
        XCTAssertEqual(slide.missed(counted: 0), -90, accuracy: 0.01)
    }

    /// 被系统收走的、已经问过的，都不留到下一下，哪怕下一下的按下没送到。
    func testNothingIsLeftForTheNextDrag() {
        var slide = SlideCatchUp()
        slide.press(at: CGPoint(x: 196, y: 600), fingers: 1)
        slide.move([at(1, 580), at(1.2, 500)])
        var cancelled = slide
        cancelled.forget()
        XCTAssertEqual(cancelled.missed(counted: 0), 0)
        cancelled.move([at(2, 400), at(2.2, 300)])
        XCTAssertEqual(cancelled.missed(counted: 0), 0)
        XCTAssertEqual(slide.missed(counted: 0), -90, accuracy: 0.01)
        XCTAssertEqual(slide.missed(counted: 0), 0, "问过一次就没了")
    }
}

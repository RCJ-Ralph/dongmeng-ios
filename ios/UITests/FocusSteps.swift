import XCTest

/// 面对面进出专注（2026-12-31 起没有缩放键）：往上推字幕，底栏收下去；点底下空处，它回来。位置按 393×852 画布写。
extension XCUIApplication {
    func board(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { coordinate(withNormalizedOffset: CGVector(dx: x / 393, dy: y / 852)) }

    /// 在我方字幕上慢慢推 `dy`（画布上的，往上是负），停半秒再抬手。
    func slideNear(from y: CGFloat, by dy: CGFloat) {
        board(157, y).press(forDuration: 0.05, thenDragTo: board(157, y + dy), withVelocity: 200, thenHoldForDuration: 0.5)
    }

    func slideIntoFocus() { slideNear(from: 640, by: -170) }
    func tapToRaise() { board(170, 799).tap() }

    /// 单向：往下拉字幕看旧的，底栏跟着收；拉 `dy`（画布上的），停半秒再抬手。
    func pullSolo(from y: CGFloat = 300, by dy: CGFloat = 170) {
        board(157, y).press(forDuration: 0.05, thenDragTo: board(157, y + dy), withVelocity: 200, thenHoldForDuration: 0.5)
    }
}

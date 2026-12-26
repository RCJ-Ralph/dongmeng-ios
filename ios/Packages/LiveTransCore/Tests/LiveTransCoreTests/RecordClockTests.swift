import XCTest
@testable import LiveTransCore

/// 录音时间放在底下。数字是照画板 F2FFocus / SoloFocus 的脚本算出来的。
final class RecordClockTests: XCTestCase {
    private func check(_ clock: inout RecordClock, to goal: RecordClock.Goal, _ expected: [Int: (CGFloat, CGFloat, CGFloat)],
                       _ name: String, line: UInt = #line) {
        for frame in 1...24 {
            _ = clock.step(1.0 / 60, to: goal)
            guard let (shown, carry, width) = expected[frame] else { continue }
            XCTAssertEqual(clock.shown, shown, accuracy: 0.002, "\(name) \(frame)", line: line)
            XCTAssertEqual(clock.carry, carry, accuracy: 0.002, "\(name) \(frame)", line: line)
            XCTAssertEqual(clock.width, width, accuracy: 0.02, "\(name) \(frame)", line: line)
        }
    }

    func testFaceMatchesBoard() {
        var clock = RecordClock()
        check(&clock, to: .init(isRecording: true, isCarried: true, isFace: true),
              [4: (0.2476, 0.2683, 52), 8: (0.5568, 0.624, 52), 14: (0.8298, 0.9185, 52), 24: (0.9705, 1.0078, 52)], "开始")
        // 胶囊展开了：时间让位。
        check(&clock, to: .init(isRecording: true, isCarried: false, isFace: true),
              [4: (0.9857, 0.6049, 52), 8: (0.9931, 0.2567, 52), 14: (0.9977, 0.0601, 52), 24: (0.9996, 0.0048, 52)], "让位")
    }

    func testSoloMatchesBoard() {
        var clock = RecordClock()
        for (goal, carries) in [(RecordClock.Goal(isRecording: true), [4: 0.2683, 8: 0.624, 14: 0.9185, 24: 1.0078]),
                                (RecordClock.Goal(), [4: 0.7588, 8: 0.4471, 14: 0.1717, 24: 0.0297])] as [(RecordClock.Goal, [Int: CGFloat])] {
            for frame in 1...24 {
                _ = clock.step(1.0 / 60, to: goal)
                if let carry = carries[frame] { XCTAssertEqual(clock.carry, carry, accuracy: 0.002, "\(goal.isRecording) \(frame)") }
            }
        }
    }

    /// 满 100 分钟时键慢慢变宽，不是一下跳宽。
    func testHundredMinutesGrowsSlowly() {
        var clock = RecordClock(settled: .init(isRecording: true, isCarried: true, isFace: true))
        check(&clock, to: .init(isRecording: true, isCarried: true, isWide: true, isFace: true),
              [4: (1, 1, 54.2286), 8: (1, 1, 57.0113), 14: (1, 1, 59.4681), 24: (1, 1, 60.7348)], "变宽")
        XCTAssertEqual(NoticeRow.height + 61, 105)
    }

    func testStopsExactly() {
        let goals: [RecordClock.Goal] = [.init(isRecording: true, isCarried: true, isFace: true), .init(isRecording: true, isFace: true),
                                         .init(isFace: true), .init(isRecording: true), .init()]
        for isCalm in [false, true] {
            var clock = RecordClock()
            for goal in goals {
                var frames = 0
                while clock.step(1.0 / 60, to: goal, isCalm: isCalm) {
                    frames += 1
                    XCTAssertGreaterThanOrEqual(clock.carry, 0)
                    if isCalm { XCTAssertLessThanOrEqual(clock.carry, 1) }
                    guard frames < 240 else { return XCTFail("停不下来 \(goal)") }
                }
                XCTAssertEqual(clock, RecordClock(settled: goal))
            }
        }
    }

    /// 时间只在一个地方看得清：进出专注的途中，面板里的先淡掉，键里的才出来。
    func testNeverShownTwice() {
        let solo = RecordClock(settled: .init(isRecording: true))
        let face = RecordClock(settled: .init(isRecording: true, isCarried: true, isFace: true))
        for step in 0...100 {
            let focus = CGFloat(step) / 100
            let panel = solo.panelOpacity(focus: focus, dial: 0)
            XCTAssertLessThan(panel * solo.recordKey(focus: focus).opacity, 0.02, "单向 \(focus)")
            XCTAssertLessThan(panel * face.brandKey(focus: focus, merge: 0, out: 0, hasNotice: false, fan: 0).time, 0.02, "面对面 \(focus)")
        }
        XCTAssertEqual(solo.panelOpacity(focus: 0, dial: 0), 1)
        XCTAssertEqual(solo.recordKey(focus: 1).opacity, 1)
        XCTAssertEqual(solo.recordKey(focus: 1).stretch, 52)
        XCTAssertEqual(face.pill(focus: 1), 52)
        XCTAssertEqual(face.pill(focus: 0), 0)
    }

    /// 转盘展开、收回时，时间在两处之间换：挪的那一刻看不见。
    func testMovesWhileHidden() {
        let clock = RecordClock(settled: .init(isRecording: true))
        XCTAssertEqual(RecordClock.panelY(dial: 0), 735.5)
        XCTAssertEqual(RecordClock.panelY(dial: 1), 799)
        XCTAssertEqual(clock.panelOpacity(focus: 0, dial: 0.44), 0)
        XCTAssertEqual(clock.panelOpacity(focus: 0, dial: 0.46), 0)
        XCTAssertEqual(clock.panelOpacity(focus: 0, dial: 1), 1)
    }

    /// 胶囊压着、小键开着时，键里的时间和橙边都让开；小键收回一半以后才回来。
    func testGivesWay() {
        let clock = RecordClock(settled: .init(isRecording: true, isCarried: true, isFace: true))
        let free = clock.brandKey(focus: 1, merge: 0, out: 1, hasNotice: true, fan: 0)
        XCTAssertEqual(free.time, 1)
        XCTAssertEqual(free.rim, 1)
        let covered = clock.brandKey(focus: 1, merge: 1, out: 1, hasNotice: true, fan: 0)
        XCTAssertEqual(covered.time, 0)
        XCTAssertEqual(covered.rim, 0)
        XCTAssertEqual(clock.brandKey(focus: 1, merge: 0, out: 0, hasNotice: false, fan: 0.6).time, 0)
    }

    /// 胶囊收成圆以后排在时间右边，隔 12；录音小键拉长到和话筒一样大。
    func testCircleSitsBesideTheTime() {
        let row = NoticeRow(bend: PanelBend(0), ring: 0, size: CGSize(width: 393, height: 852), unit: 1, inset: 16, focus: 1)
        let circle = row.capsule(length: 200, isCircle: true, pill: 52)
        XCTAssertEqual(row.spot(row.key).point.x, 38, accuracy: 0.01)
        XCTAssertEqual(row.spot(circle.lowerBound).point.x, 16 + 96 + 12, accuracy: 0.01)
        let fan = KeyFan(settled: .init(isOpen: true, isFocused: true))
        let pose = KeyFanPose(fan, isOpen: true, time: 52) { _ in row }
        let record = pose.keys.first { $0.petal == .record }
        XCTAssertEqual(record?.tail ?? 0, 52, accuracy: 0.01)
        XCTAssertEqual(record?.ring ?? 0, 1, accuracy: 0.01)
        XCTAssertEqual((record?.center.x ?? 0) - 38, 112, accuracy: 0.01)
    }
}

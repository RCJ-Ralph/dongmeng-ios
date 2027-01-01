import XCTest
@testable import LiveTransCore

/// 单向字幕能停在哪。位置从最新一句的底边往旧的量；一屏能放 757 − 130 = 627 点。
final class SoloStopsTests: XCTestCase {
    private func rows(_ count: Int, height: Double = 60, gap: Double = 12) -> [SoloStops.Row] {
        (0..<count).map { SoloStops.Row(y: Double($0) * (height + gap), height: height) }
    }

    func testNothingToDoWithoutSentences() {
        let stops = SoloStops(rows: [])
        XCTAssertTrue(stops.fits)
        XCTAssertTrue(stops.stops.isEmpty)
        XCTAssertEqual(stops.place(at: 30).index, 0)
    }

    /// 一屏放得下：拉到哪都算在看最新一句，松手回到原处。
    func testFewSentencesAllRestInPlace() {
        let stops = SoloStops(rows: rows(8))
        XCTAssertEqual(stops.room, 0, "8 句一共 564，放得下")
        XCTAssertTrue(stops.fits)
        XCTAssertEqual(stops.stops, Array(repeating: 0, count: 8))
        XCTAssertEqual(stops.place(at: 30).index, 0)
        XCTAssertEqual(stops.place(at: 30).fraction, 0)
    }

    /// 翻到头，最旧那句的顶边正好在 130。
    func testOldestStopsUnderTheMenu() throws {
        let all = rows(30), stops = SoloStops(rows: all)
        let oldest = try XCTUnwrap(all.last), end = try XCTUnwrap(stops.stops.last)
        XCTAssertEqual(SoloStops.line - (oldest.y + oldest.height - end), SoloStops.top, accuracy: 0.001)
        XCTAssertEqual(stops.room, end)
    }

    /// 离头还远的，每句照旧停在最底下。
    func testFarFromTheEndNothingChanges() {
        let all = rows(30), stops = SoloStops(rows: all)
        let plain = stops.room - SoloStops.blend
        for index in all.indices where all[index].y < plain {
            XCTAssertEqual(stops.stops[index], all[index].y, accuracy: 0.01, "第 \(index) 句")
        }
        XCTAssertGreaterThan(all.filter { $0.y < plain }.count, 10)
    }

    /// 从新到旧一句比一句远，没有两句停在同一处，也不会倒着走。
    func testStopsNeverTurnBack() {
        for count in [10, 12, 16, 30, 60] {
            let stops = SoloStops(rows: rows(count)).stops
            for (one, two) in zip(stops, stops.dropFirst()) { XCTAssertGreaterThan(two, one, "\(count) 句") }
        }
    }

    /// 停在第几句，量出来就是第几句，没有差一点。
    func testEveryStopReadsAsItself() {
        for count in [10, 16, 30] {
            let stops = SoloStops(rows: rows(count))
            for (index, y) in stops.stops.enumerated() {
                let place = stops.place(at: y)
                XCTAssertEqual(place.index, index, "\(count) 句里的第 \(index) 句")
                XCTAssertEqual(place.fraction, 0, accuracy: 0.05)
            }
        }
    }

    /// 一直往旧翻，亮着的那句只往旧走，不会跳两句，也不会倒回来。
    func testReadingMovesOneWay() {
        let stops = SoloStops(rows: rows(20))
        var last = 0.0
        for step in 0...Int(stops.room) {
            let place = stops.place(at: Double(step)), now = Double(place.index) + place.fraction
            XCTAssertGreaterThanOrEqual(now, last - 1e-9, "翻到 \(step)")
            XCTAssertLessThan(now - last, 0.5, "翻到 \(step)")
            last = now
        }
        XCTAssertEqual(last, 19, accuracy: 0.05)
    }

    /// 最新一句的位置不受影响：停在 0。
    func testLatestStaysWhereItWas() {
        for count in [1, 5, 12, 40] { XCTAssertEqual(SoloStops(rows: rows(count)).stops.first, 0) }
    }

    /// 中间一句高过一屏：开头和句尾都停得到，中间算一直在看它。
    func testLongSentenceInTheMiddle() {
        var rows = [SoloStops.Row(y: 0, height: 60), SoloStops.Row(y: 72, height: 900, overflow: 280)]
        rows += (0..<12).map { SoloStops.Row(y: 984 + Double($0) * 72, height: 60) }
        let stops = SoloStops(rows: rows)
        XCTAssertEqual(stops.stops[1], 72, accuracy: 0.01)
        XCTAssertEqual(stops.ends[1], 352, accuracy: 0.01)
        let place = stops.place(at: 200)
        XCTAssertEqual(place.index, 1)
        XCTAssertEqual(place.fraction, 0)
    }

    /// 最旧那句高过一屏：句尾照常停在底下，再往上翻到它的开头，开头在 130。
    func testLongOldestSentence() throws {
        let rows = [SoloStops.Row(y: 0, height: 60), SoloStops.Row(y: 72, height: 60), SoloStops.Row(y: 144, height: 900, overflow: 280)]
        let stops = SoloStops(rows: rows)
        XCTAssertEqual(stops.stops, [0, 72, 144])
        let head = try XCTUnwrap(stops.ends.last)
        XCTAssertEqual(SoloStops.line - (1044 - head), SoloStops.top, accuracy: 0.001)
    }

    /// 只有一句、又很长，也翻得到开头。
    func testOnlyOneLongSentence() {
        let stops = SoloStops(rows: [SoloStops.Row(y: 0, height: 900, overflow: 280)])
        XCTAssertEqual(stops.stops, [0])
        XCTAssertEqual(stops.ends, [273])
        XCTAssertFalse(stops.fits)
    }

    /// 最旧那句还没排出来：不知道头在哪，先照常停。
    func testHeadIsUnknownUntilEverythingIsLaidOut() {
        let all = rows(30)
        XCTAssertEqual(SoloStops(rows: all, isWhole: false).stops, all.map(\.y))
    }

    /// 大屏上整幅画面一起放大，停的地方也一起放大。
    func testScalesWithTheScreen() {
        let small = SoloStops(rows: rows(20)), scale = 1.1
        let big = SoloStops(rows: rows(20).map { SoloStops.Row(y: $0.y * scale, height: $0.height * scale) }, unit: scale)
        for (one, two) in zip(small.stops, big.stops) { XCTAssertEqual(two, one * scale, accuracy: 0.01) }
    }
}

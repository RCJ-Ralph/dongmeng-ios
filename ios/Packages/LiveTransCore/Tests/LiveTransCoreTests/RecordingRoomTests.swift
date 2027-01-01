import XCTest
@testable import LiveTransCore

/// 手机空间快满时录音：留得出压缩和存档要用的地方。
final class RecordingRoomTests: XCTestCase {
    private var folder = FileManager.default.temporaryDirectory

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private var files: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }

    /// 压好的声音每秒 4 KB，多留两成，再加上存档要用的。
    func testCoversTheCompressedFile() {
        for seconds in [1, 60, 3_600, 6 * 3_600] {
            let recorded = seconds * AudioFormat.sampleRate * 2
            XCTAssertGreaterThanOrEqual(RecordingRoom.size(recorded: recorded), seconds * 4_800 + 4_000_000, "\(seconds) 秒")
        }
    }

    func testGrowsWithTheRecording() throws {
        let room = RecordingRoom()
        try room.open(in: folder)
        for recorded in [0, 1_000_000, 30_000_000] {
            try room.hold(recorded: recorded)
            let size = RecordingRoom.size(recorded: recorded)
            XCTAssertGreaterThanOrEqual(room.held, size)
            XCTAssertLessThan(room.held, size + RecordingRoom.block)
        }
    }

    /// App 录到一半被关掉，也不留下占地方的文件。
    func testLeavesNothingBehind() throws {
        let room = RecordingRoom()
        try room.open(in: folder)
        try room.hold(recorded: 0)
        XCTAssertEqual(files, [])
        room.release()
        XCTAssertEqual(room.held, 0)
        try room.hold(recorded: 1_000_000)
        XCTAssertEqual(room.held, 0, "还回去以后不再占")
        XCTAssertEqual(files, [])
    }

    func testSaysSoWhenThereIsNoRoom() {
        let room = RecordingRoom()
        XCTAssertThrowsError(try room.open(in: folder.appendingPathComponent("没有这个文件夹")))
        XCTAssertEqual(room.held, 0)
    }
}

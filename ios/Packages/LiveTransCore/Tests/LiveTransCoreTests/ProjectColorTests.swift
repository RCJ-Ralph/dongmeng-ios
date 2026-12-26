import XCTest
@testable import LiveTransCore

/// 项目颜色：12 种系统色，旧项目按画板「项目颜色」的对应关系换着显示。
final class ProjectColorTests: XCTestCase {
    func testFormerColorsFollowTheBoard() {
        let new = [0xFF4245, 0xFF9230, 0xFFD600, 0x30D158, 0x00DAC3, 0x00D2E0, 0x3CD3FE, 0x0091FF, 0x6D7CFF, 0xDB34F2, 0xFF375F, 0xB78A66]
        let old = [0xC77A6B, 0xD08A5E, 0xBFB063, 0x9AA86E, 0x86A57C, 0x6FA89A, 0x7FA8B5, 0x7F95BA, 0x8C86C0, 0xA88DB5, 0xC27E9C, 0xC99A5B]
        XCTAssertEqual(ProjectColor.allCases.map(\.rawValue), new)
        XCTAssertEqual(ProjectColor.allCases.map(\.former), old)
        for (index, color) in ProjectColor.allCases.enumerated() {
            XCTAssertEqual(ProjectColor(stored: new[index]), color)
            XCTAssertEqual(ProjectColor(stored: old[index]), color)
        }
        XCTAssertEqual(Set(ProjectColor.allCases.map(\.name)).count, 12)
    }

    func testOtherColorsStayAsTheyAre() {
        XCTAssertNil(ProjectColor(stored: 0x123456))
    }

    /// 旧数值从云端来、再传回去都不变。
    func testStoredValueIsKept() {
        let project = HistoryProject(id: "p", name: "海防港", color: 0xC99A5B)
        XCTAssertEqual(HistoryProject(id: "p", document: project.document())?.color, 0xC99A5B)
        XCTAssertEqual(ProjectColor(stored: project.color), .brown)
    }

    func testSuggestsTheFirstUnusedColor() {
        XCTAssertEqual(ProjectColor.suggested(used: []), .red)
        XCTAssertEqual(ProjectColor.suggested(used: [0xC77A6B, 0xFF9230]), .yellow)
        XCTAssertEqual(ProjectColor.suggested(used: [0x123456]), .red)
        XCTAssertEqual(ProjectColor.suggested(used: ProjectColor.allCases.map(\.rawValue)), .red)
    }
}

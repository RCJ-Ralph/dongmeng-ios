import CoreGraphics
import Foundation
import ImageIO
import XCTest

/// App 里的图片都能完整打开。2026-12-29 有两张卡背图在推送时被当成文字转换行，各少一个字节，装到手机上是空白的，当时没有测试看得出来。
final class PictureFilesTests: XCTestCase {
    private static let languages = ["zh", "en", "ar", "pl", "de", "ru", "fr", "fil", "km", "ko", "nl", "cs", "lo", "ms", "my", "pt", "ja", "sv", "th", "tr", "uk",
                                    "es", "el", "it", "hi", "id", "vi"]
    /// 从这个文件往上五层是仓库根。
    private static let app = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }.appendingPathComponent("App")

    /// 27 种语言，每种 4 张卡图，都在，都完整。
    func testEveryCardPictureOpens() throws {
        var count = 0
        for language in Self.languages {
            for kind in ["card", "card-blank", "card-mini", "card-back"] {
                let name = "\(kind)-\(language).webp"
                let data = try Data(contentsOf: Self.app.appendingPathComponent("CardArt/\(name)"))
                XCTAssertNil(Self.flaw(webp: data), name)
                XCTAssertNil(Self.flaw(picture: data), name)
                count += 1
            }
        }
        XCTAssertEqual(count, 108)
        let found = try FileManager.default.contentsOfDirectory(atPath: Self.app.appendingPathComponent("CardArt").path).filter { $0.hasSuffix(".webp") }
        XCTAssertEqual(found.count, 108, "多了或少了图，名单要跟着改")
    }

    /// 别的图片也都打得开。
    func testOtherPicturesOpen() throws {
        let all = try XCTUnwrap(FileManager.default.enumerator(at: Self.app, includingPropertiesForKeys: nil))
        var count = 0
        for case let url as URL in all where ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased()) {
            XCTAssertNil(Self.flaw(picture: try Data(contentsOf: url)), url.lastPathComponent)
            count += 1
        }
        XCTAssertGreaterThan(count, 0)
    }

    /// 这个检查本身认得出坏图：把好图里的一个换行按出错时那样去掉，要能发现。
    func testTheCheckCatchesALostByte() throws {
        let good = try Data(contentsOf: Self.app.appendingPathComponent("CardArt/card-back-ja.webp"))
        let spot = try XCTUnwrap(good.range(of: Data([13, 10])), "这张图里本来有一处 0D 0A")
        var bad = good
        bad.remove(at: spot.lowerBound)
        XCTAssertNil(Self.flaw(webp: good))
        XCTAssertNotNil(Self.flaw(webp: bad))
        XCTAssertNotNil(Self.flaw(webp: good.dropLast(100)))
    }

    /// WebP 开头写着自己多长，差一个字节都不对。
    private static func flaw(webp data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count > 12, Array(bytes[0..<4]) == Array("RIFF".utf8), Array(bytes[8..<12]) == Array("WEBP".utf8) else { return "开头不对" }
        let size = (0..<4).reduce(0) { $0 | Int(bytes[4 + $1]) << (8 * $1) } + 8
        return size == bytes.count ? nil : "应该 \(size) 字节，实际 \(bytes.count)"
    }

    /// 真解一遍，画得出来才算。
    private static func flaw(picture data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { return "认不出是图片" }
        guard CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return "不完整" }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              image.width > 0, image.height > 0, image.dataProvider?.data != nil else { return "解不开" }
        return nil
    }
}

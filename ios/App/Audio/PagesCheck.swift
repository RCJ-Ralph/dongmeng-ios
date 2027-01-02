#if DEBUG || PREVIEW_BYPASS
import SwiftUI
import LiveTransCore

/// 「我是谁」一直没回音，别的马上回。
private final class HalfServer: HTTPTransport, @unchecked Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path
        if path.hasSuffix("users/me") {
            try await Task.sleep(for: .seconds(60))
            throw URLError(.timedOut)
        }
        let isOverview = path.hasSuffix("account/overview")
        let body = isOverview ? #"{"username":"tester","usage":{"audio_seconds":0,"session_count":0},"entitlement":{"kind":"trial","active":true,"remaining_seconds":3600}}"#
            : #"{"error":"not_found"}"#
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: isOverview ? 200 : 404, httpVersion: nil, headerFields: nil)!)
    }
}

/// 登录设备的名单。名单是问的那一刻的，可以晚一点才回。
private final class DeviceServer: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var ids = ["d1", "d2", "d3"]
    private var delay = 0.0

    func answer(after seconds: Double) { lock.withLock { delay = seconds } }
    func remove(_ id: String) { lock.withLock { ids.removeAll { $0 == id } } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        func reply(_ status: Int, _ body: String) -> (Data, HTTPURLResponse) {
            (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        if request.httpMethod == "DELETE" {
            remove(url.lastPathComponent)
            return reply(204, "")
        }
        guard url.path.hasSuffix("users/me/devices") else { return reply(404, #"{"error":"not_found"}"#) }
        let (list, seconds) = lock.withLock { (ids, delay) }
        if seconds > 0 { try await Task.sleep(for: .seconds(seconds)) }
        let rows = list.map { #"{"id":"\#($0)","install_id":"\#($0)","last_seen_at":"2026-12-01T08:00:00Z","created_at":"2026-11-01T08:00:00Z"}"# }
        return reply(200, #"{"devices":["# + rows.joined(separator: ",") + "]}")
    }
}

/// 摆一张翻译卡，可以换语言、换成默认。
@MainActor @Observable
private final class CardStand {
    var pair: CardPair
    var isDefault = false

    init(_ pair: CardPair) { self.pair = pair }
}

private struct StoodCard: View {
    let stand: CardStand

    var body: some View { PairCard(pair: stand.pair, isDefault: stand.isDefault).environment(\.settingsUnit, 1) }
}

/// 测试用（`-LTEchoCheck YES -LTEchoCall pages`，正式包里没有）：
/// 账户那份数据，一个接口卡住时别的照样出来；上次没写完的半截录音文件，打开 App 时清掉，别的录音不动。
/// 退出的设备不被晚到的名单放回来；翻译卡的海报跟着语言走，也不会用着用着没了。
@MainActor @Observable
final class PagesCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []

    func run() async {
        let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore(TestServer.tokens), transport: HalfServer())
        let account = AccountCenterModel(api: api, installId: "test")
        let asking = Task { await account.refresh() }
        await pause(3)
        note("一个卡住，套餐照样出来", account.overview.value?.username == "tester")
        note("用量也照样出来", account.quota.value != nil)
        asking.cancel()

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard let files = RecordingFiles(folder: folder) else { report = "没查成：建不了文件夹"; return }
        let half = files.audio("one.joined.part"), whole = files.audio("one.joined"), take = files.audio("one.1")
        for url in [half, whole, take] { try? Data("x".utf8).write(to: url) }
        let history = HistoryStore(api: nil, fileURL: nil, recordingsFolder: folder)
        await pause(1)
        func isThere(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        note("半截的清掉了", !isThere(half))
        note("别的录音都在", isThere(whole) && isThere(take) && history.recordings != nil)
        await devices()
        await cards()
        report = "查完了；" + lines.joined(separator: "；")
    }

    /// 名单还在路上，这时退出了一台：名单是退出以前的，里面还有它。
    private func devices() async {
        let server = DeviceServer()
        let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore(TestServer.tokens), transport: server)
        let account = AccountCenterModel(api: api, installId: "d1")
        func shown() -> [String] { (account.devices.value ?? []).map(\.id) }
        await account.loadDevices()
        guard let second = account.devices.value?.first(where: { $0.id == "d2" }) else { return lines.append("没查成：没有设备") }
        server.answer(after: 2)
        let late = Task { await account.loadDevices() }
        await pause(0.5)
        server.answer(after: 0)
        let failure = await account.signOutDevice(second)
        note("退出的设备马上不见", failure == nil && shown() == ["d1", "d3"])
        await late.value
        note("晚到的名单不把它放回来", shown() == ["d1", "d3"])

        // 先问的后到：后问的那份更新。
        server.answer(after: 2)
        let early = Task { await account.loadDevices() }
        await pause(0.5)
        server.answer(after: 0)
        server.remove("d3")
        await account.loadDevices()
        await early.value
        note("先问后到的名单不要", shown() == ["d1"])
    }

    /// 卡片右下那一块：没有海报时全是底色，有海报时有字有图案。
    private func cards() async {
        let scenes = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard let window = scenes.first else { return lines.append("没查成：没有窗口") }

        // 图早就解好了才打开的页：之后系统清了缓存，再重画一次。
        _ = CardArt.full("ja")
        let kept = CardStand(CardPair("zh", "ja")), first = stand(kept, in: window)
        await pause(1)
        let before = drawn(first.view, "ja")
        CardArt.forgetForTest()
        kept.isDefault = true
        await pause(2)
        let after = drawn(first.view, "ja")
        first.view.removeFromSuperview()
        note("海报出来了", before > 0.2)
        note("清了缓存再成为默认，海报还在", after > 0.2)

        // 同一张卡换了方向（别的手机上改的）：海报跟着换。
        CardArt.forgetForTest()
        let turned = CardStand(CardPair("ko", "ja")), second = stand(turned, in: window)
        await pause(1)
        _ = CardArt.full("ko")
        turned.pair = CardPair("ja", "ko")
        await pause(1)
        let paper = 1 - drawn(second.view, "ko")
        second.view.removeFromSuperview()
        // 全是底色（海报没了）也不算。
        note("换了方向，海报跟着换", (0.2..<0.95).contains(paper))
        lines.append(String(format: "海报 %.2f %.2f 底色 %.2f", before, after, paper))
    }

    private func stand(_ card: CardStand, in window: UIWindow) -> UIHostingController<StoodCard> {
        let host = UIHostingController(rootView: StoodCard(stand: card))
        host.view.frame = CGRect(origin: CGPoint(x: 0, y: 120), size: PairCard.size)
        host.view.backgroundColor = .clear
        window.addSubview(host.view)
        return host
    }

    /// 右下那一块里，不是底色的占多少。
    private func drawn(_ view: UIView, _ language: String) -> Double {
        let size = PairCard.size, width = Int(size.width), height = Int(size.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
        }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let picture = image.cgImage,
              let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
        context.draw(picture, in: CGRect(origin: .zero, size: size))
        let paper = CardArt.palette(language).paper
        let want = [Int(paper >> 16 & 0xFF), Int(paper >> 8 & 0xFF), Int(paper & 0xFF)]
        var all = 0, other = 0
        for y in height / 2 ..< height * 9 / 10 {
            for x in width / 3 ..< width * 9 / 10 {
                let start = (y * width + x) * 4
                all += 1
                if (0..<3).contains(where: { abs(Int(bytes[start + $0]) - want[$0]) > 24 }) { other += 1 }
            }
        }
        return Double(other) / Double(max(1, all))
    }

    private func note(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

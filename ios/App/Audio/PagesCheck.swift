#if DEBUG || PREVIEW_BYPASS
import Foundation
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

/// 测试用（`-LTEchoCheck YES -LTEchoCall pages`，正式包里没有）：
/// 账户那份数据，一个接口卡住时别的照样出来；上次没写完的半截录音文件，打开 App 时清掉，别的录音不动。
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
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func note(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

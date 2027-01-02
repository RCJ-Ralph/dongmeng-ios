#if DEBUG || PREVIEW_BYPASS
import Foundation
import LiveTransCore

/// 记下交上来的购买。乙的令牌一律收下；甲的可以先换成乙登录，再说登录过期。
private final class PlansServer: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var bearers: [String] = []
    /// 甲那次回答之前做什么；做了就回登录过期。
    private var step: (@Sendable () async -> Void)?

    var asked: [String] { lock.withLock { bearers } }
    func beforeAnswering(_ work: (@Sendable () async -> Void)?) { lock.withLock { step = work } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let bearer = (request.value(forHTTPHeaderField: "Authorization") ?? "").replacingOccurrences(of: "Bearer ", with: "")
        lock.withLock { bearers.append(bearer) }
        var status = 200, body = #"{"subscription":{"plan":"pro"},"applied":1,"skipped":0}"#
        if bearer == PlansCheck.old.accessToken, let step = lock.withLock({ step }) {
            await step()
            status = 401
            body = #"{"error":"unauthorized"}"#
        }
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

/// App Store 过几秒才给、给几笔，按顺序一次用一个。
private final class SlowStore: @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [(Double, [String])]
    init(_ answers: [(Double, [String])]) { self.answers = answers }

    func next() async throws -> [String] {
        let (wait, signed) = lock.withLock { answers.removeFirst() }
        try await Task.sleep(for: .seconds(wait))
        return signed
    }
}

/// 测试用（`-LTEchoCheck YES -LTEchoCall plans`，正式包里没有）：甲点了「恢复购买」，还没好就换成乙登录。
/// 甲的购买不能交到乙的名下，乙的屏幕上不能冒出甲的提示，乙的键马上能点。App Store 和服务器都是假的。
@MainActor @Observable
final class PlansCheck {
    nonisolated static let old = token("jia"), new = token("yi")
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []

    private nonisolated static func token(_ user: String) -> AuthTokens {
        let claims = Data(#"{"sub":"\#(user)"}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return AuthTokens(accessToken: "h.\(claims).s", refreshToken: user)
    }

    private func open(_ answers: [(Double, [String])]) -> (SubscriptionStore, CloudAPIClient, PlansServer) {
        let server = PlansServer(), slow = SlowStore(answers)
        let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore(Self.old), transport: server)
        return (SubscriptionStore(api: api, collect: { try await slow.next() }), api, server)
    }

    func run() async {
        // 没换人：照旧。
        let (same, _, _) = open([(0.2, ["one"])])
        await same.restore()
        note("没换人照旧恢复", same.message == "已恢复 Pro 订阅" && same.status.plan == .pro && !same.busy)

        // 还在等 App Store 时换了人。
        let (waiting, api, server) = open([(1, ["one"]), (5, ["two"])])
        let first = Task { await waiting.restore() }
        await pause(0.3)
        await api.keep(Self.new)
        waiting.reset()
        note("换人后键马上能点", !waiting.busy)
        let second = Task { await waiting.restore() }
        await first.value
        note("甲的购买没有交给乙", server.asked.isEmpty)
        note("等 App Store 时换人，没有提示", waiting.message == nil)
        note("甲的收尾不动乙的", waiting.busy)
        await second.value
        note("乙自己恢复照旧", waiting.message == "已恢复 Pro 订阅" && server.asked == [Self.new.accessToken] && !waiting.busy)

        // 一笔都没有的，也不跟乙说。
        let (empty, other, _) = open([(0.6, [])])
        let none = Task { await empty.restore() }
        await pause(0.3)
        await other.keep(Self.new)
        empty.reset()
        await none.value
        note("甲没买过也不跟乙说", empty.message == nil)

        // 已经交上去了，服务器还没回答时换了人。
        let (sent, last, late) = open([(0.1, ["one"])])
        late.beforeAnswering { [sent] in
            await last.keep(Self.new)
            await sent.reset()
        }
        await sent.restore()
        note("等服务器时换人，没有替乙交", late.asked == [Self.old.accessToken])
        note("等服务器时换人，没有提示", sent.message == nil)
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func note(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

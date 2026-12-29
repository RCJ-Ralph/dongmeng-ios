import Foundation
import LiveTransCore

/// 一轮说话独占连接和音频缓存。授权前也可以录音，收到 ready 后才开始发送。
@MainActor
final class ConversationSocket {
    private let onEvent: (AgentEvent) -> Void
    private let onAudio: (Data) -> Void
    private let onFailure: (Error) -> Void
    private var buffer: TurnAudioBuffer
    private var socket: URLSessionWebSocketTask?
    private var receiver: Task<Void, Never>?
    private var sender: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var ready = false
    private var closed = false

    /// `buffer`：重连时接着用上一条连接录下的声音。
    init(buffer: TurnAudioBuffer = TurnAudioBuffer(),
         onEvent: @escaping (AgentEvent) -> Void, onAudio: @escaping (Data) -> Void,
         onFailure: @escaping (Error) -> Void) {
        self.buffer = buffer
        self.onEvent = onEvent
        self.onAudio = onAudio
        self.onFailure = onFailure
    }

    func append(_ samples: [Int16]) {
        guard !closed else { return }
        do {
            try buffer.append(samples)
            sendPending()
        } catch {
            fail(error)
        }
    }

    func seal() {
        guard !closed else { return }
        buffer.seal()
        sendPending()
    }

    func connect(request: URLRequest, start: StartMessage) {
        guard !closed, socket == nil else { return }
        let socket = URLSession.shared.webSocketTask(with: request)
        self.socket = socket
        socket.resume()
        startTimeout()
        receiver = Task { [weak self] in
            do {
                try Task.checkCancellation()
                try await socket.send(.string(start.jsonString()))
                while !Task.isCancelled {
                    let message = try await socket.receive()
                    guard let self, !self.closed else { return }
                    switch message {
                    case .data(let data):
                        self.onAudio(data)
                    case .string(let text):
                        guard let event = try? AgentProtocol.parse(text) else { continue }
                        self.handle(event)
                    @unknown default:
                        continue
                    }
                }
            } catch {
                self?.fail(error)
            }
        }
    }

    private func handle(_ event: AgentEvent) {
        switch event {
        case .ready:
            guard !ready else { return }
            timeout?.cancel()
            ready = true
            sendPending()
        case .error:
            // 录下的声音先留着：上游自己断开的，要拿它重连再翻一次。
            close()
        case .finished, .sessionTerminated:
            cancel()
        default:
            break
        }
        onEvent(event)
    }

    private func sendPending() {
        guard ready, !closed, sender == nil, let socket,
              buffer.pendingCount > 0 || buffer.isDrained else { return }
        sender = Task { [weak self] in
            do {
                // 每包 80 ms，按约四倍速度追赶，避免一次灌满网关的 50 包队列。
                while !Task.isCancelled, let packet = self?.buffer.nextPacket() {
                    try await socket.send(.data(packet))
                    try await Task.sleep(for: .milliseconds(20))
                }
                guard let self, !self.closed else { return }
                guard self.buffer.isDrained else {
                    self.sender = nil
                    return
                }
                // 保留 sender，防止重复 seal 或迟到的录音回调再次发送 finish。
                self.startTimeout()
                try await socket.send(.string(AgentProtocol.finishMessage))
            } catch {
                self?.fail(error)
            }
        }
    }

    private func startTimeout() {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.fail(URLError(.timedOut))
        }
    }

    private func fail(_ error: Error) {
        guard !closed else { return }
        close()
        onFailure(error)
    }

    /// 断线以后，这一句录下的声音，排好从头再发。
    func recording() -> TurnAudioBuffer {
        var copy = buffer
        copy.rewind()
        return copy
    }

    func cancel() {
        close()
        buffer = TurnAudioBuffer()
    }

    private func close() {
        guard !closed else { return }
        closed = true
        timeout?.cancel()
        sender?.cancel()
        receiver?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
    }

    deinit {
        timeout?.cancel()
        sender?.cancel()
        receiver?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
    }
}

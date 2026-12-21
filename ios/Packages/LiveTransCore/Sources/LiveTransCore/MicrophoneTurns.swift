import Foundation

/// 主线程记录按压时间，音频线程按采样时间取出每一轮的帧。锁内不做音频转换或回调。
public final class MicrophoneTurns: @unchecked Sendable {
    public struct Slice: Equatable, Sendable {
        public let id: UUID
        public let frames: Range<Int>
        public let isLast: Bool
    }

    private struct Window {
        let id: UUID
        let start: TimeInterval
        var end: TimeInterval?
    }

    private let lock = NSLock()
    private var windows: [Window] = []

    public init() {}

    public func begin(_ id: UUID, at time: TimeInterval) {
        lock.withLock {
            guard windows.last?.end != nil || windows.isEmpty else { return }
            windows.append(Window(id: id, start: time))
        }
    }

    public func end(_ id: UUID, at time: TimeInterval) {
        lock.withLock {
            guard let last = windows.last, last.id == id, last.end == nil else { return }
            windows[windows.count - 1].end = max(last.start, time)
        }
    }

    public func cancel(_ id: UUID) {
        lock.withLock { windows.removeAll { $0.id == id } }
    }

    /// 即使最后一帧之后出现采样间断，也要通知对应的连接结束输入。
    public func take(start: TimeInterval, frameCount: Int, sampleRate: Double) -> [Slice] {
        lock.withLock {
            guard !windows.isEmpty, frameCount > 0, sampleRate > 0 else { return [] }
            let end = start + Double(frameCount) / sampleRate
            func frame(_ time: TimeInterval) -> Int {
                Int(min(Double(frameCount), max(0, (time - start) * sampleRate)).rounded(.up))
            }
            var result: [Slice] = []
            while let window = windows.first, window.start < end {
                let isLast = window.end.map { $0 <= end } ?? false
                let lower = frame(window.start)
                let upper = window.end.map(frame) ?? frameCount
                if lower < upper || isLast {
                    result.append(Slice(id: window.id, frames: lower..<upper, isLast: isLast))
                }
                guard isLast else { break }
                windows.removeFirst()
            }
            return result
        }
    }
}

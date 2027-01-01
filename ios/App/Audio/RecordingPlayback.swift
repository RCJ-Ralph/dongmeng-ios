import AVFoundation
import Combine

/// 存档里回放一段录音。
@MainActor
final class RecordingPlayback: NSObject, ObservableObject {
    @Published private(set) var isPlaying = false
    /// 播到第几秒。
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0

    /// 放到头以后还有没有下一段：有就先不把手机的声音还回去，中间不会漏进别的 App 的音乐。
    var hasNext: (() -> Bool)?
    /// 自己放到头了；按暂停、来电话不算。
    var onFinish: (() -> Void)?

    private var player: AVAudioPlayer?
    private var url: URL?
    private var ticking: Task<Void, Never>?
    private var observers: Set<AnyCancellable> = []

    override init() {
        super.init()
        let center = NotificationCenter.default
        // 来电、别的 App 出声：停在当前位置，由用户自己再点播放。
        center.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
                MainActor.assumeIsolated { self?.pause() }
            }
            .store(in: &observers)
        // 拔掉耳机：停下，不改从扬声器外放。
        center.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
                MainActor.assumeIsolated { self?.pause() }
            }
            .store(in: &observers)
    }

    /// 换成这个文件；同一个文件不重来。
    func load(_ url: URL?) {
        guard url != self.url else { return }
        stop()
        self.url = url
        player = url.flatMap { try? AVAudioPlayer(contentsOf: $0) }
        player?.delegate = self
        player?.prepareToPlay()
        duration = player?.duration ?? 0
    }

    /// 同一个名字的文件换成了新的（「更新整段」，前面的还是原来那些）：接着现在的位置，正在放就不停。
    func reload() {
        guard let url, let old = player, let fresh = try? AVAudioPlayer(contentsOf: url) else { return }
        let wasPlaying = isPlaying, place = old.isPlaying ? old.currentTime : position
        old.stop()
        player = fresh
        fresh.delegate = self
        fresh.prepareToPlay()
        duration = fresh.duration
        position = min(place, duration)
        fresh.currentTime = min(position, max(0, duration - 0.02))
        if wasPlaying, !fresh.play() { finish() }
    }

    var isReady: Bool { player != nil }

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        guard let player, !isPlaying else { return }
        // 播到头了再点，从头来。
        if player.currentTime >= player.duration - 0.05 || position >= duration { player.currentTime = 0 }
        guard AudioSessionSetup.beginPlayback(), player.play() else { return }
        isPlaying = true
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.isPlaying else { return }
                self.position = self.player?.currentTime ?? 0
                try? await Task.sleep(for: .seconds(0.1))
            }
        }
    }

    func playFromStart() {
        player?.currentTime = 0
        position = 0
        play()
    }

    func pause() {
        guard isPlaying else { return }
        player?.pause()
        position = player?.currentTime ?? position
        finish()
    }

    /// 离开这一页。
    func stop() {
        pause()
        player?.stop()
        player = nil
        url = nil
        position = 0
        duration = 0
    }

    func seek(to seconds: Double) {
        guard let player else { return }
        let target = min(max(0, seconds), duration)
        player.currentTime = min(target, max(0, duration - 0.02))
        position = target
        // 拖到最右边就是播完了。
        if target >= duration { pause(); position = duration }
    }

    func skip(_ seconds: Double) { seek(to: (isPlaying ? player?.currentTime ?? position : position) + seconds) }

    private func finish(releases: Bool = true) {
        isPlaying = false
        ticking?.cancel()
        ticking = nil
        if releases { release() }
    }

    /// 不放了，把手机的声音还回去。
    func release() {
        guard !isPlaying else { return }
        // 收音已经把音频会话拿走了，就不能再关。
        if AVAudioSession.sharedInstance().category == .playback { AudioSessionSetup.deactivate() }
    }
}

extension RecordingPlayback: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard player === self.player, self.isPlaying else { return }
            self.finish(releases: self.hasNext?() != true)
            self.position = self.duration
            self.onFinish?()
        }
    }
}

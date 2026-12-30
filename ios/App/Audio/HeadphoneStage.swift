import AVFoundation
import LiveTransCore
import Observation

/// 连没连耳机、这一次怎么戴、正从哪几边出声。胶囊看这里；声音怎么放在 `TTSPlayer`。
@MainActor @Observable final class HeadphoneStage {
    private(set) var isOn = false
    /// 分得了左右；单声道的分不了。
    private(set) var canSplit = true
    /// 这一次连接选的，不是设置里的默认。
    private(set) var use = HeadphoneUse.usual()
    /// 设置里的「左右对调」。
    private(set) var isSwapped = HeadphoneUse.isSwapped()
    private(set) var places: [SpeechPlace] = []
    /// 连上过几次。
    private(set) var connection = 0
    /// 这次是一分钟内断开又连回来的：不再问。
    private(set) var isBack = false
    /// 接着的蓝牙设备，设置里问它是不是音箱；没接、有线的是 nil。
    private(set) var device: AudioSessionSetup.Device?
    /// 「只有我戴」时扬声器正在放给对方听，音量却太小：说一声。
    private(set) var isQuiet = false
    /// 这次连接说过了。
    @ObservationIgnored private var hasWarned = false
    @ObservationIgnored private let player: TTSPlayer
    @ObservationIgnored private var hasBegun = false

    init(player: TTSPlayer) {
        self.player = player
        player.onLink = { [weak self] isNew in MainActor.assumeIsolated { self?.changed(isNew: isNew) } }
        player.onPlaces = { [weak self] places in MainActor.assumeIsolated { self?.sounds(from: places) } }
        player.onRoute = { [weak self] in MainActor.assumeIsolated { self?.readDevice() } }
    }

    /// 看一眼现在连没连。第一次问系统可能要等音频服务答话，不在主线程上等。
    func begin() {
        guard !hasBegun else { return }
        hasBegun = true
        #if DEBUG || PREVIEW_BYPASS
        pretend()
        #endif
        AudioSessionSetup.queue.async {
            _ = AudioSessionSetup.headphoneChannels
            DispatchQueue.main.async { [weak self] in self?.player.lookForHeadphones() }
        }
    }

    /// 只管这一次连接：正在念的这句照原样念完，下一句才换。
    /// `partner`：对方的语言。选了「一人一只」，在对方那只里念一句从这里听；没有把握的语言、手机没有那种声音就不念。
    func choose(_ next: HeadphoneUse, partner: String) { player.choose(next, partner: partner) }

    /// 新建翻译、点旧记录接着翻：回到设置里选的那种，免得换了人还是一人一只。不重新问，小圆的图标换掉（2026-12-30 Ralph 定）。
    func startOver() {
        let usual = HeadphoneUse.usual()
        if player.link.chosen != usual { player.choose(usual) }
    }

    func swap(_ isSwapped: Bool) {
        self.isSwapped = isSwapped
        UserDefaults.standard.set(isSwapped, forKey: HeadphoneUse.swapKey)
        player.swap(isSwapped)
    }

    /// 这台蓝牙设备当音箱用：不弹胶囊，译文按扬声器放。按设备记住。
    func setLoud(_ isLoud: Bool) {
        guard let device else { return }
        player.setLoud(isLoud, device: device)
    }

    /// 「手机音量太小」说完了。
    func quietDone() { isQuiet = false }

    private func readDevice() {
        let found = AudioSessionSetup.device.flatMap { $0.output == .bluetooth ? $0 : nil }
        if device != found { device = found }
    }

    private func sounds(from next: [SpeechPlace]) {
        let starts = next.contains(.speaker) && !places.contains(.speaker)
        places = next
        guard starts, isOn, use == .onlyMe, !hasWarned else { return }
        // 刚换到扬声器时，系统报的可能还是耳机的音量。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, isOn, !hasWarned, places.contains(.speaker), SpeakerVolume.isTooLow(AudioSessionSetup.volume) else { return }
            hasWarned = true
            isQuiet = true
        }
    }

    private func changed(isNew: Bool) {
        let link = player.link
        if use != link.use { use = link.use }
        if canSplit != link.canSplit { canSplit = link.canSplit }
        if isQuiet, !link.isOn || link.use != .onlyMe { isQuiet = false }
        guard isOn != link.isOn else { return }
        if link.isOn {
            isBack = !isNew
            if isNew { hasWarned = false }
            connection += 1
        }
        isOn = link.isOn
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 模拟器插不了耳机：`-LTEars YES` 一直连着，`-LTEars 3` 是 3 秒后连上，`-LTEars 3,9` 是第 9 秒再拔掉，后面接着算插上、拔掉。
    /// `-LTEarsMono YES`：单声道的。`-LTEarsFresh YES`：当作从没连过。`-LTEarSound near|far`：当作正在念我说的、对方说的。
    /// `-LTEarsWired YES`：有线的。`-LTEarsQuiet YES`：扬声器音量只有一成，3 秒后当作开始放给对方听。
    private func pretend() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "LTEarsFresh") { defaults.removeObject(forKey: HeadphoneUse.key) }
        guard let ears = defaults.string(forKey: "LTEars") else { return }
        if defaults.bool(forKey: "LTEarsMono") { AudioSessionSetup.pretendedChannels = 1 }
        if defaults.bool(forKey: "LTEarsWired") { AudioSessionSetup.pretendedOutput = .wired }
        let times = ears.split(separator: ",").compactMap { Double($0) }
        AudioSessionSetup.pretendsHeadphones = times.isEmpty
        for (index, seconds) in times.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                let isIn = index % 2 == 0
                AudioSessionSetup.pretendsHeadphones = isIn
                let reason: AVAudioSession.RouteChangeReason = isIn ? .newDeviceAvailable : .oldDeviceUnavailable
                NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(),
                                                userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
            }
        }
        if defaults.bool(forKey: "LTEarsQuiet") {
            AudioSessionSetup.pretendedVolume = 0.1
            DispatchQueue.main.asyncAfter(deadline: .now() + (times.first ?? 0) + 3) { [weak self] in self?.sounds(from: [.speaker]) }
        }
        if let side = defaults.string(forKey: "LTEarSound") { places = side == "near" ? [.rightEar] : [.leftEar] }
    }
    #endif
}

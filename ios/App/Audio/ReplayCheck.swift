#if DEBUG || PREVIEW_BYPASS
import AVFoundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall replay`，正式包里没有）：
/// 存档里放录音，来电话、拔耳机、拖到头以后对不对；放着录音回到面对面，刚开的话筒不能跟着关掉；同一条连点两下删除，还撤得回来。
@MainActor @Observable
final class ReplayCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        let sound = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: sound) }
        do { try Self.write(sound) } catch { report = "没查成：写不了声音 \(error)"; return }
        let playback = RecordingPlayback()
        await plays(playback, sound)
        guard await goesBack(playback, sound) else { return }
        guard await searches() else { return }
        await deletes()
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func plays(_ playback: RecordingPlayback, _ sound: URL) async {
        let center = NotificationCenter.default, phone = AVAudioSession.sharedInstance()
        playback.load(sound)
        playback.play()
        await pause(1.5)
        note("放得出来", playback.isPlaying && playback.position > 0.3)
        center.post(name: AVAudioSession.interruptionNotification, object: phone,
                    userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        await pause(0.5)
        let place = playback.position
        note("来电话就停在原处", !playback.isPlaying && place > 0.3)
        playback.toggle()
        await pause(1)
        note("再点接着放", playback.isPlaying && playback.position > place)
        center.post(name: AVAudioSession.routeChangeNotification, object: phone,
                    userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        await pause(0.5)
        note("拔耳机就停", !playback.isPlaying)
        playback.seek(to: playback.duration)
        note("拖到最右停在头上", !playback.isPlaying && playback.position == playback.duration)
        playback.play()
        await pause(0.5)
        note("到头了再点从头来", playback.isPlaying && playback.position < 5)
        await pause(0.5)
        AudioSessionSetup.closedForTest = []
        playback.stop()
        await pause(1)
        note("停下就把声音还回去", AudioSessionSetup.closedForTest == [.playback])
    }

    /// 面对面开着，去存档放录音，放着就回来：主屏先去开话筒，存档那一页收完了才停下录音。
    /// 开话筒在排队（手机忙、系统慢）时，停下录音不能把它一起关掉。
    private func goesBack(_ playback: RecordingPlayback, _ sound: URL) async -> Bool {
        let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore(TestServer.tokens), transport: GrantServer())
        let session = FaceToFaceSession(api: api, installId: "test", history: nil, player: TTSPlayer(), recorder: AudioRecorder()) { _ in nil }
        session.unlinkForTest()
        session.prepare(source: "zh", target: "en")
        await pause(2)
        session.setInputVisible(false)
        await pause(1)
        playback.load(sound)
        playback.play()
        await pause(1)
        guard playback.isPlaying else { report = "没查成：录音没放起来"; return false }
        AudioSessionSetup.closedForTest = []
        AudioSessionSetup.queue.async { @Sendable in Thread.sleep(forTimeInterval: 0.8) }
        session.setInputVisible(true)
        playback.stop()
        await pause(3)
        note("放着录音回来，话筒没被关掉", !AudioSessionSetup.closedForTest.contains(.playAndRecord))
        session.press(.near, source: "zh", target: "en")
        let isHeard = await hears(session)
        note("回来按下收到声音", isHeard)
        session.release(.near)
        await pause(1)
        session.dropTalksForTest()
        session.stop()
        return true
    }

    /// 面对面开着，去存档里用说的搜，还在听就关掉存档：主屏先开了话筒，存档那一页收完才停下语音输入。
    private func searches() async -> Bool {
        let dictation = SearchDictation()
        AudioSessionSetup.closedForTest = []
        guard dictation.openForTest() else { report = "没查成：语音输入没开起来"; return false }
        await pause(0.5)
        dictation.stop()
        await pause(1)
        note("说完搜索词就把声音还回去", AudioSessionSetup.closedForTest == [.record])

        let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore(TestServer.tokens), transport: GrantServer())
        let session = FaceToFaceSession(api: api, installId: "test", history: nil, player: TTSPlayer(), recorder: AudioRecorder()) { _ in nil }
        session.unlinkForTest()
        session.prepare(source: "zh", target: "en")
        await pause(2)
        session.setInputVisible(false)
        await pause(1)
        guard dictation.openForTest() else { report = "没查成：语音输入第二次没开起来"; return false }
        await pause(0.5)
        AudioSessionSetup.closedForTest = []
        session.setInputVisible(true)
        await pause(1.5)
        dictation.stop()
        await pause(1.5)
        note("说着搜索词回来，话筒没被关掉", !AudioSessionSetup.closedForTest.contains(.playAndRecord))
        session.press(.near, source: "zh", target: "en")
        let isHeard = await hears(session)
        note("说着搜索词回来，按下收到声音", isHeard)
        session.release(.near)
        await pause(1)
        session.dropTalksForTest()
        session.stop()
        return true
    }

    private func deletes() async {
        let history = HistoryStore(api: nil, fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"),
                                   recordingsFolder: nil)
        for id in ["one", "two"] {
            history.record(HistoryTurnRecord(sourceLanguage: "zh", targetLanguage: "en", sourceText: id, translatedText: id, completedAt: Date()),
                           sessionId: id, kind: .solo, startedAt: Date())
        }
        guard let one = history.library.session("one"), let two = history.library.session("two") else { return note("存进去两条", false) }
        history.scheduleDeletion(one, after: 3)
        history.scheduleDeletion(one, after: 3)
        note("连点两下删除：还没真删", history.pendingDeletion?.id == "one" && history.library.session("one") != nil)
        history.undoDeletion()
        await pause(4)
        note("撤销以后还在", history.library.session("one") != nil)
        history.scheduleDeletion(one, after: 3)
        history.scheduleDeletion(two, after: 3)
        note("接着删别的：上一条当场删掉", history.library.session("one") == nil && history.library.session("two") != nil)
        await pause(4)
        note("不撤销就真删", history.library.session("two") == nil && history.pendingDeletion == nil)
    }

    private func hears(_ session: FaceToFaceSession) async -> Bool {
        let until = Date().addingTimeInterval(15)
        while Date() < until {
            if let id = session.recordingForTest, session.soundsForTest[id]?.isEmpty == false { return true }
            await pause(0.02)
        }
        return false
    }

    /// 30 秒很轻的一个音。
    private nonisolated static func write(_ url: URL) throws {
        let rate = 16_000.0, count = AVAudioFrameCount(rate * 30)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count), let samples = buffer.floatChannelData?[0] else {
            throw CocoaError(.fileWriteUnknown)
        }
        buffer.frameLength = count
        for index in 0..<Int(count) { samples[index] = 0.02 * Float(sin(2 * Double.pi * 440 * Double(index) / rate)) }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }

    private func note(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

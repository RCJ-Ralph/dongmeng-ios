#if DEBUG || PREVIEW_BYPASS
import AVFoundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall through`，正式包里没有）：单向翻译外放译文的时候，还在不在听。
/// 话筒、播放和回声消除都是真的，只有译音是编的、不连服务器。消得干不干净只能在真手机上听。
/// 加 `-LTEchoNever YES`：没有回声消除，和以前一样念的时候不送。
@MainActor @Observable
final class ThroughCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        AudioSessionSetup.pretendsHeadphones = false
        let solo = TranslationController(api: CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore()),
                                         installId: "test")
        let player = await solo.listenForTest()
        guard solo.phase == .listening else { report = "没查成：单向没开起来"; return }
        // 刚开时系统会把引擎停一次，等它开稳。
        await pause(3)
        let cancels = !EchoFix.neverCancels
        check(cancels ? "消着回声" : "没有回声消除", player.isOnMicrophone == cancels)
        check("没念时在听", await hears(solo))

        solo.textForTest("第一句")
        speak(solo, seconds: 4)
        await pause(0.5)
        check("外放时在念", player.isPlaying)
        let during = await hears(solo)
        check(cancels ? "外放时照样听" : "外放时不送", during == cancels && solo.isDeafForTest != cancels && player.isPlaying)
        await pause(5)
        check("念完在听", !player.isPlaying && !solo.isDeafForTest)
        check("念完声音还在来", await hears(solo))

        if cancels {
            // 念到一半系统把话筒的引擎停了：自己重开，接着听。
            speak(solo, seconds: 4)
            await pause(0.5)
            let engine = player.lineEngine
            engine.stop()
            NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
            await pause(3)
            check("引擎停了自己重开", await hears(solo))
            check("还是这一段", solo.phase == .listening && !solo.isPaused)
            await pause(3)

            // 关了「念出译文」：不出声，不用消回声；再打开又消上。
            solo.soloVoiceChanged(speaks: false)
            await pause(3)
            check("关了念译文：平时那样收", !player.isOnMicrophone)
            check("关了念译文：在听", await hears(solo))
            solo.soloVoiceChanged(speaks: true)
            await pause(3)
            check("再打开：又消上", player.isOnMicrophone)
        }

        // 插上耳机：不用消回声，念的时候照样听；拔掉再消上。
        plug(true)
        await pause(3)
        speak(solo, seconds: 3)
        await pause(0.5)
        check("戴耳机：不消回声", !player.isOnMicrophone && player.isPlaying)
        check("戴耳机：念时照样听", await hears(solo))
        await pause(4)
        plug(false)
        await pause(3)
        check("拔掉耳机", player.isOnMicrophone == cancels)
        check("拔掉耳机：在听", await hears(solo))

        // 念到一半插上耳机：断掉的那句不补念，剩下的声音晚到也不念；新的一句照念。
        if cancels {
            solo.textForTest("第二句")
            speak(solo, seconds: 2)
            await pause(0.5)
            let wasPlaying = player.isPlaying
            plug(true)
            await pause(3)
            speak(solo, seconds: 1)
            check("念到一半插耳机：不冒半句", wasPlaying && !player.isPlaying)
            solo.textForTest("第三句")
            speak(solo, seconds: 1)
            check("念到一半插耳机：新的照念", player.isPlaying)
            await pause(2.5)
        }

        // 念到一半拔掉耳机：不管系统停没停播放引擎，都马上停，剩下的声音晚到也不从喇叭里出来；新的一句照念。
        // 这里只报插拔，播放引擎没人去停。
        plug(true)
        await pause(3)
        solo.textForTest("第四句")
        speak(solo, seconds: 6)
        await pause(0.5)
        let inEars = player.isPlaying
        plug(false)
        await pause(0.2)
        check("念到一半拔耳机：马上停", inEars && !player.isPlaying)
        await pause(3)
        speak(solo, seconds: 1)
        check("念到一半拔耳机：不冒半句", inEars && !player.isPlaying)
        solo.textForTest("第五句")
        speak(solo, seconds: 1)
        check("念到一半拔耳机：新的照念", player.isPlaying)
        await pause(2.5)
        solo.stop()
        check("停下", !solo.isActive && !player.isPlaying)
        report = "查完了；" + lines.joined(separator: "；")
    }

    /// 半秒里有没有声音送去翻译。
    private func hears(_ solo: TranslationController) async -> Bool {
        let before = solo.heardForTest
        await pause(0.6)
        return solo.heardForTest > before
    }

    private func speak(_ solo: TranslationController, seconds: Double) {
        let tone = RecordingFiles.sampleTone(seconds: seconds)
        for start in stride(from: 0, to: tone.count, by: 3_200) {
            solo.voiceForTest(PCMPacketizer.encode(Array(tone[start..<min(start + 3_200, tone.count)])))
        }
    }

    private func plug(_ isIn: Bool) {
        AudioSessionSetup.pretendsHeadphones = isIn
        let reason: AVAudioSession.RouteChangeReason = isIn ? .newDeviceAvailable : .oldDeviceUnavailable
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(),
                                        userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
    }

    private func check(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

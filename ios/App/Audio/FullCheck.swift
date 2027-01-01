#if DEBUG || PREVIEW_BYPASS
import AVFoundation
import LiveTransCore

/// 测试用（`-LTEchoCheck YES -LTEchoCall full`，正式包里没有）：录到手机一点空间都不剩，已录的放不放得了，后面说的存不存得下。
/// 存档和录音放在一个很小的盘里，由跑测试的脚本先挂好；话筒、录音、压缩和存档都是真的，不连服务器。
@MainActor @Observable
final class FullCheck {
    private(set) var report = "正在查"
    @ObservationIgnored private var lines: [String] = []
    @ObservationIgnored private let disk = URL(fileURLWithPath: "/tmp/LTFull", isDirectory: true)

    func run() async {
        guard await AudioSessionSetup.requestMicrophone() else { report = "没查成：没有话筒权限"; return }
        let size = (try? FileManager.default.attributesOfFileSystem(forPath: disk.path)[.systemSize] as? Int) ?? 0
        let folder = disk.appendingPathComponent(UUID().uuidString)
        guard (1_000_000...64_000_000).contains(size),
              (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else {
            report = "没查成：小盘没挂好（\(size)）"
            return
        }
        let history = store(in: folder)
        let api = CloudAPIClient(baseURL: URL(string: "http://127.0.0.1:9")!, tokens: InMemoryTokenStore())
        let solo = TranslationController(api: api, installId: "test", history: history)
        solo.setLanguages(source: "zh", target: "en")
        _ = await solo.listenForTest()
        solo.startRecording(.solo)
        guard solo.recordingSince != nil else { report = "没查成：没在录音"; return }
        solo.sentenceForTest("满之前")
        // 每次塞 10 秒的声音进去，不用真的等几分钟。
        let tone = RecordingFiles.sampleTone(seconds: 10)
        for _ in 0..<400 where solo.recordingSince != nil {
            solo.recordForTest(tone)
            await pause(0.03)
        }
        check("写不下就停，说一声", solo.recordingSince == nil && solo.recordingOutcome == .cut)
        solo.sentenceForTest("满以后")
        for _ in 0..<100 where !history.processing.isEmpty { await pause(0.2) }
        let take = history.library.sessions.first?.recordings.first
        var heard = 0.0
        if let take, let url = history.audio(take.fileName), let length = seconds(url) { heard = length }
        lines.append("录了 \(Int(take?.seconds ?? 0)) 秒，能放 \(Int(heard)) 秒")
        check("已录的都能放", heard > 10 && abs(heard - (take?.seconds ?? 0)) < 1)
        solo.closeSolo()
        await pause(2)
        check("存档写得下", !history.saveFailed)
        check("重新打开，满以后说的还在", store(in: folder).library.sessions.map { $0.turns.map(\.translatedText) } == [["满之前", "满以后"]])
        report = "查完了；" + lines.joined(separator: "；")
    }

    private func store(in folder: URL) -> HistoryStore {
        HistoryStore(api: nil, fileURL: folder.appendingPathComponent("history.json"),
                     recordingsFolder: folder.appendingPathComponent("recordings"))
    }

    private func seconds(_ url: URL) -> Double? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    private func check(_ name: String, _ isRight: Bool) { lines.append("\(name) \(isRight ? "对" : "错")") }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
#endif

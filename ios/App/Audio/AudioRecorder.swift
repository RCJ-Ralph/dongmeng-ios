import AVFoundation
import LiveTransCore

/// 录音文件。默认只存在这台手机的 App 文件夹里，不上传（2026-12-25 Ralph 定）。
///
/// 录的时候先写没压缩的 `.pcm`（16 kHz 单声道，一小时约 115 MB）：随写随存，App 中途被关掉也不丢已经录到的。
/// 停下以后压成 `<会话编号>.<开始时间>.m4a`（一小时约 14 MB），压好并确认能读才删掉 `.pcm`。一条记录可以有好几段。
struct RecordingFiles: Sendable {
    let folder: URL

    init?(folder: URL?) {
        guard let folder else { return nil }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [
                .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
            ])
        } catch { return nil }
        self.folder = folder
    }

    static var defaultFolder: URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Recordings", isDirectory: true)
    }

    /// `fileName`：`RecordingTake.fileName`，或者 `RecordingName.joined`。
    func audio(_ fileName: String) -> URL { folder.appendingPathComponent(fileName + ".m4a") }
    func raw(_ name: RecordingName) -> URL { folder.appendingPathComponent(name.text + ".pcm") }

    func hasAudio(_ fileName: String) -> Bool {
        FileManager.default.fileExists(atPath: audio(fileName).path)
    }

    func removeAudio(_ fileName: String) { try? FileManager.default.removeItem(at: audio(fileName)) }

    private var contents: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    /// 还没压好的录音：刚停下，或者上次录到一半、压到一半 App 就关了。
    func unfinished() -> [RecordingName] {
        contents.filter { $0.pathExtension == "pcm" }.compactMap { RecordingName(text: $0.deletingPathExtension().lastPathComponent) }
    }

    func seconds(ofRaw name: RecordingName) -> Double {
        let size = (try? FileManager.default.attributesOfItem(atPath: raw(name).path)[.size] as? Int) ?? 0
        return Double(size / 2) / Double(AudioFormat.sampleRate)
    }

    /// 每个文件名都以会话编号开头，后面是点。
    func delete(where matches: (String) -> Bool) {
        for url in contents where matches(String(url.lastPathComponent.prefix { $0 != "." })) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// 这一段换到另一条记录名下。正在写的也能换：写的还是那个文件，只是名字变了。没换成返回 false。
    @discardableResult
    func rename(_ name: RecordingName, to other: RecordingName) -> Bool {
        (try? FileManager.default.moveItem(at: raw(name), to: raw(other))) != nil
    }

    /// 只丢掉这一段没压的声音，已经存好的不动。
    func discard(_ name: RecordingName) { try? FileManager.default.removeItem(at: raw(name)) }

    func delete(_ sessionId: String) { delete { $0 == sessionId } }
    func deleteAll() { delete { _ in true } }

    /// 截图和界面测试没有麦克风，用一段轻轻起伏的单音代替。
    static func sampleTone(seconds: Double) -> [Int16] {
        let rate = Double(AudioFormat.sampleRate)
        return (0..<Int(seconds * rate)).map { index in
            let time = Double(index) / rate
            let swell = 0.5 - 0.5 * cos(2 * Double.pi * time)
            return Int16(2_400 * swell * sin(2 * Double.pi * 440 * time))
        }
    }

    private static let half = ".part.m4a"

    /// 上次压到一半、拼到一半 App 就关了，留下的半截文件：没有别处会用它，原来的声音都还在。
    func removeHalves() {
        for url in contents where url.lastPathComponent.hasSuffix(Self.half) { try? FileManager.default.removeItem(at: url) }
    }

    private enum EncodeError: Error { case unreadable }

    /// 压成 m4a。失败时 `.pcm` 原样留着，下次打开 App 再压。
    func encode(_ name: RecordingName) throws {
        try replace(name.take) { try Self.write(raw(name), to: $0) }
        try? FileManager.default.removeItem(at: raw(name))
    }

    /// 几段按先后拼成一整段，返回有多长（秒）。有一段读不了就整个不要，原来的分段一个字节都不动。
    func join(_ takes: [String], as fileName: String) throws -> Double {
        var frames: AVAudioFramePosition = 0
        try replace(fileName) { frames = try Self.write(takes.map(audio), to: $0) }
        return Double(frames) / Double(AudioFormat.sampleRate)
    }

    /// 先写到旁边，确认能读再换上：中途出错，原来的文件还在。
    private func replace(_ fileName: String, by write: (URL) throws -> Void) throws {
        let part = folder.appendingPathComponent(fileName + Self.half)
        try? FileManager.default.removeItem(at: part)
        do {
            try write(part)
            guard try AVAudioFile(forReading: part).length > 0 else { throw EncodeError.unreadable }
        } catch {
            try? FileManager.default.removeItem(at: part)
            throw error
        }
        let output = audio(fileName)
        try? FileManager.default.removeItem(at: output)
        try FileManager.default.moveItem(at: part, to: output)
    }

    private static let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: Double(AudioFormat.sampleRate),
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 32_000,
    ]

    /// 返回写了多少帧。同样单独一个函数：返回时文件才算写完。
    private static func write(_ takes: [URL], to output: URL) throws -> AVAudioFramePosition {
        let file = try AVAudioFile(forWriting: output, settings: settings)
        var written: AVAudioFramePosition = 0
        for url in takes {
            let input = try AVAudioFile(forReading: url)
            guard input.processingFormat == file.processingFormat,
                  let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 32_768) else { throw EncodeError.unreadable }
            while input.framePosition < input.length {
                try input.read(into: buffer)
                guard buffer.frameLength > 0 else { break }
                try file.write(from: buffer)
                written += AVAudioFramePosition(buffer.frameLength)
            }
        }
        return written
    }

    /// 单独一个函数：返回时 `AVAudioFile` 释放，文件才算写完。
    private static func write(_ raw: URL, to output: URL) throws {
        let input = try FileHandle(forReadingFrom: raw)
        defer { try? input.close() }
        let file = try AVAudioFile(forWriting: output, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        var done = false
        while !done {
            try autoreleasepool {
                guard let data = try input.read(upToCount: 65_536), data.count >= 2 else {
                    done = true
                    return
                }
                let frames = data.count / 2
                guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(frames)),
                      let channel = buffer.int16ChannelData else { throw EncodeError.unreadable }
                buffer.frameLength = AVAudioFrameCount(frames)
                _ = data.copyBytes(to: UnsafeMutableBufferPointer(start: channel[0], count: frames))
                try file.write(from: buffer)
            }
        }
    }
}

/// 把麦克风的声音写进文件。`append` 在音频线程上调，其余在主线程调。
final class AudioRecorder: @unchecked Sendable {
    struct Result {
        var name: RecordingName
        var seconds: Double
        /// 中途写不进去了（多半是手机空间满了），只有前面一段。
        var isCut: Bool
    }

    private let queue = DispatchQueue(label: "com.livetrans.ios.recorder", qos: .userInitiated)
    private let lock = NSLock()
    private var accepting = false
    // 下面几个只在 `queue` 上用。
    private var name: RecordingName?
    private var handle: FileHandle?
    private var samples = 0
    private var failed = false
    /// 停下以后压缩、存档要用的地方，先占着。
    private let room = RecordingRoom()
    /// 这一段已经写不进去了，再开也没用。
    var isBroken: Bool { queue.sync { reported } }
    private var reported = false
    /// 写不进去了（多半是手机空间满了），在主线程报一次。
    var onFailure: (@MainActor @Sendable () -> Void)?

    var isOn: Bool { lock.withLock { accepting } }

    /// 开始录。同一次会话暂停后再开始，接着写同一个文件。
    func start(_ name: RecordingName, in files: RecordingFiles?) {
        queue.sync {
            guard self.name != name else { return }
            self.name = name
            samples = 0
            handle = nil
            failed = true
            reported = false
            guard let url = files?.raw(name) else { return }
            if FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [
                .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
            ]) {
                handle = try? FileHandle(forWritingTo: url)
            }
            failed = handle == nil
            if failed { reportFailure() }
        }
        // 要写几 MB，不让主线程等。
        queue.async { [self] in
            guard let files, handle != nil, !failed, room.held == 0 else { return }
            do {
                try room.open(in: files.folder)
                try room.hold(recorded: 0)
            } catch { cutShort() }
        }
        lock.withLock { accepting = true }
    }

    func pause() { lock.withLock { accepting = false } }

    func append(_ block: [Int16]) {
        guard isOn, !block.isEmpty else { return }
        queue.async { [self] in
            guard let handle, !failed else { return }
            do {
                try handle.write(contentsOf: block.withUnsafeBytes { Data($0) })
                samples += block.count
                try room.hold(recorded: samples * 2)
            } catch { cutShort() }
        }
    }

    /// 写不下了：占着的先还回去，录好的这段才压得成、存得进。
    private func cutShort() {
        failed = true
        room.release()
        reportFailure()
    }

    private func reportFailure() {
        reported = true
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated { onFailure?() }
        }
    }

    /// 停下并等最后几块写完。没录过返回 nil。
    func finish() -> Result? {
        pause()
        return queue.sync {
            guard let name else { return nil }
            try? handle?.close()
            room.release()
            let result = Result(name: name, seconds: Double(samples) / Double(AudioFormat.sampleRate), isCut: failed)
            self.name = nil
            handle = nil
            samples = 0
            failed = false
            reported = false
            return result
        }
    }
}

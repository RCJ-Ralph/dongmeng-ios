import SwiftUI
import LiveTransCore

/// 一条记录里的几段录音：播放器里现在是哪一段；「连着播放」放完一段接下一段。
/// 只在换段时通知界面。播放时一秒变十次的在 `playback` 里，谁要看谁自己看。
@MainActor
final class RecordingDeck: ObservableObject {
    let playback = RecordingPlayback()
    /// 播放器里是哪一段（文件名）。
    @Published private(set) var current: String?
    /// 「连着播放」后面还有哪几段。
    private var rest: [(name: String, audio: URL)] = []

    init() {
        playback.hasNext = { [weak self] in self?.rest.isEmpty == false }
        playback.onFinish = { [weak self] in self?.playNext() }
    }

    /// 放进播放器，先不出声。
    func show(_ name: String?, audio: URL?) {
        rest = []
        if current != name { current = name }
        playback.load(audio)
    }

    /// 点一行：正在放就停，停着就接着放；别的那段换进来放。
    func tap(_ name: String, audio: URL?) {
        if name != current { show(name, audio: audio) }
        playback.toggle()
    }

    /// 从第一段开始，一段接一段。
    func playAll(_ takes: [(name: String, audio: URL)]) {
        playback.pause()
        rest = takes
        playNext()
    }

    /// 文件换成了新的：它在播放器里就跟着换。
    func refresh(_ name: String) {
        if current == name { playback.reload() }
    }

    /// 文件要换掉、删掉了：它在播放器里就先拿出来。
    func drop(_ name: String) {
        if current == name { show(nil, audio: nil) }
    }

    func stop() {
        rest = []
        playback.stop()
    }

    private func playNext() {
        while !rest.isEmpty {
            let next = rest.removeFirst()
            if current != next.name { current = next.name }
            playback.load(next.audio)
            playback.playFromStart()
            if playback.isPlaying { return }
        }
        playback.release()
    }
}

/// 记录详情里分段的那张列表，两段以上才有（2026-12-30 Ralph 看过小样定的）。
struct RecordingTakesView: View {
    @ObservedObject var store: HistoryStore
    @ObservedObject var deck: RecordingDeck
    let session: HistorySessionRecord
    /// 话筒开着时不能放。
    let isEnabled: Bool

    @Environment(\.archiveUnit) private var u
    /// 小样是 393 宽，这几页的尺寸按 532 乘 `u`。
    private var p: CGFloat { u * 532 / 393 }

    private var joinedName: String { RecordingName.joined(session.id) }
    private var isJoining: Bool { store.joining.contains(session.id) }

    var body: some View {
        let takes = session.recordings
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                ForEach(Array(takes.enumerated()), id: \.element.fileName) { index, take in
                    row(take.fileName, title: "第 \(index + 1) 段", note: Self.when(take.startedAt, now: store.now), seconds: take.seconds,
                        isFirst: index == 0, id: "archive.take.\(index + 1)")
                }
                if let joined = session.joined {
                    row(joinedName, title: "整段",
                        note: session.newerTakes > 0 ? "少了新的 \(session.newerTakes) 段" : "第 1 至 \(joined.count) 段拼成的",
                        noteColor: session.newerTakes > 0 ? LT.Color.accentLight : LT.Color.secondary, seconds: joined.seconds,
                        isFirst: false, isWhole: true, id: "archive.take.all")
                }
            }
            .background(LT.Color.card)
            .clipShape(RoundedRectangle(cornerRadius: 18 * p, style: .continuous))
            HStack(spacing: 10 * p) {
                key("连着播放", fill: LT.Color.pressed, text: LT.Color.text, id: "archive.takes.play",
                    isOn: isEnabled && takes.contains { store.audio($0.fileName) != nil }) {
                    deck.playAll(takes.compactMap { take in store.audio(take.fileName).map { (take.fileName, $0) } })
                }
                if session.joined == nil || session.newerTakes > 0 || isJoining {
                    key(isJoining ? "正在合成…" : session.joined == nil ? "合成一整段" : "更新整段", fill: LT.Color.primaryButton,
                        text: LT.Color.onLight, id: "archive.takes.join",
                        // 刚停下的那段还在压，等它好了再拼，不会少一段。
                        isOn: !isJoining && takes.allSatisfy { store.audio($0.fileName) != nil }) {
                        deck.drop(joinedName)
                        store.join(session.id)
                    }
                }
            }
            .padding(.top, 10 * p)
            if session.joined != nil {
                Button("删除整段，分段留着") {
                    TapGuard.tap {
                        deck.drop(joinedName)
                        store.removeJoined(session.id)
                        Feel.deleted()
                    }
                }
                .font(LTFont.han(14 * p))
                .foregroundStyle(LT.Color.danger)
                .frame(minHeight: 44)
                .padding(.horizontal, 4 * p)
                .contentShape(Rectangle())
                .buttonStyle(LTPressStyle())
                .disabled(isJoining)
                .accessibilityIdentifier("archive.takes.remove")
            }
        }
        // 合成的时候点开了旧的那份：合成好了就换成新的，不然少了新录的几段。
        .onChange(of: session.joined) { _, joined in
            if joined != nil { deck.refresh(joinedName) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive.takes")
    }

    private func row(_ name: String, title: String, note: String, noteColor: Color = LT.Color.secondary, seconds: Double,
                     isFirst: Bool, isWhole: Bool = false, id: String) -> some View {
        let audio = store.audio(name), isCurrent = deck.current == name
        let canPlay = isEnabled && audio != nil
        return Button {
            deck.tap(name, audio: audio)
        } label: {
            HStack(spacing: 12 * p) {
                Group {
                    if isCurrent { PlayingTakeIcon(playback: deck.playback, side: 20 * p) } else { TakeIcon(isPlaying: false, side: 20 * p) }
                }
                .opacity(canPlay ? 1 : 0.4)
                VStack(alignment: .leading, spacing: 0) {
                    ProjectText.mixed(title, size: 15 * p, scales: true).foregroundStyle(LT.Color.text)
                    ProjectText.mixed(note, size: 12.5 * p, scales: true).foregroundStyle(noteColor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(RecordingName.clock(seconds))
                    .font(LTFont.sora(13.5 * p))
                    .monospacedDigit()
                    .foregroundStyle(LT.Color.secondary)
            }
            .padding(.horizontal, 16 * p)
            .padding(.vertical, 8 * p)
            .frame(minHeight: 58 * p)
            .background(isWhole ? LT.Color.pressed : .clear)
            .overlay(alignment: .top) {
                if !isFirst { Rectangle().fill(LT.Color.hairline).frame(height: 1).padding(.leading, 50 * p) }
            }
            .overlay(alignment: .bottomLeading) {
                if isCurrent { TakeProgress(playback: deck.playback, height: 2 * p) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(LTPressStyle())
        .disabled(!canPlay)
        .accessibilityLabel("\(title)，\(note)，\(RecordingName.spoken(seconds))")
        .accessibilityHint(isCurrent ? "" : "播放")
        .accessibilityIdentifier(id)
    }

    private func key(_ title: String, fill: Color, text: Color, id: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(LTFont.han(15 * p, .medium))
                .foregroundStyle(text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Capsule(style: .continuous).fill(fill))
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(LTPressStyle())
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.5)
        .accessibilityIdentifier(id)
    }

    /// 「今天 15:20」「12月28日 21:09」。
    static func when(_ date: Date, now: Date) -> String { "\(day(date, now: now)) \(ArchiveData.time(date))" }

    static func day(_ date: Date, now: Date) -> String {
        ArchiveData.calendar.isDate(date, inSameDayAs: now) ? "今天" : ArchiveData.monthDay(date)
    }
}

/// 图标跟着播放变，只有正在播放器里的那一行用它。
private struct PlayingTakeIcon: View {
    @ObservedObject var playback: RecordingPlayback
    let side: CGFloat

    var body: some View { TakeIcon(isPlaying: playback.isPlaying, side: side) }
}

private struct TakeProgress: View {
    @ObservedObject var playback: RecordingPlayback
    let height: CGFloat

    var body: some View {
        GeometryReader { geo in
            Rectangle().fill(LT.Color.accent)
                .frame(width: playback.duration > 0 ? geo.size.width * min(1, playback.position / playback.duration) : 0)
        }
        .frame(height: height)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// 播放、暂停，24 格的实心图，照小样的路径。
private struct TakeIcon: View {
    let isPlaying: Bool
    let side: CGFloat

    var body: some View {
        Canvas { context, size in
            let scale = size.width / 24
            let draws = isPlaying ? ["M6 4L10 4L10 20L6 20L6 4Z", "M14 4L18 4L18 20L14 20L14 4Z"] : ["M6 4L20 12L6 20L6 4Z"]
            for draw in draws {
                context.fill(SVGPath.parse(draw).applying(CGAffineTransform(scaleX: scale, y: scale)), with: .color(LT.Color.text))
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

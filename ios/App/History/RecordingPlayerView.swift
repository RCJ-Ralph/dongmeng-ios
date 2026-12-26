import SwiftUI
import LiveTransCore

/// 记录详情里的录音播放器（Figma 组件 `20:3482`，记录详情 20:3574 / 播放中 80:20995）。
/// 532 设计稿上 488×106，尺寸都乘 `archiveUnit`。录音还没压好、文件不在时照样画出来，只是点不动。
struct RecordingPlayerView: View {
    @ObservedObject var playback: RecordingPlayback
    /// 存档里记着的时长，文件还没好时先用它。
    let recordedSeconds: Double
    let audio: URL?
    let title: String
    let isEnabled: Bool
    /// 点左边的气泡：滚到下面的翻译记录。没有文字时是 nil。
    var onTranscript: (() -> Void)?

    @GestureState private var scrub: Double?
    @Environment(\.archiveUnit) private var u

    private var duration: Double { playback.duration > 0 ? playback.duration : recordedSeconds }
    private var shown: Double { min(duration, scrub ?? playback.position) }
    private var fraction: CGFloat { duration > 0 ? CGFloat(min(1, max(0, shown / duration))) : 0 }
    private var canPlay: Bool { isEnabled && playback.isReady }

    var body: some View {
        ZStack(alignment: .topLeading) {
            times.offset(y: 24 * u)
            key(x: 9, y: 76, size: 26, label: "看翻译记录", id: "archive.player.transcript",
                enabled: onTranscript != nil, action: { onTranscript?() }) {
                PlayerIcon.transcript.view(LT.Color.archiveSecondary)
            }
            key(x: 145, y: 72, size: 34, label: "后退 15 秒", id: "archive.player.back",
                enabled: canPlay, action: { playback.skip(-15) }) { skipIcon(.back) }
            key(x: 227, y: 72, size: 34, label: playback.isPlaying ? "暂停" : "播放", id: "archive.player.play",
                enabled: canPlay, action: playback.toggle) {
                (playback.isPlaying ? PlayerIcon.pause : .play).view(LT.Color.icon)
            }
            key(x: 309, y: 72, size: 34, label: "前进 15 秒", id: "archive.player.forward",
                enabled: canPlay, action: { playback.skip(15) }) { skipIcon(.forward) }
            share
            // 最后放：44 高的拖动区压在时间上面。
            track
        }
        .frame(width: 488 * u, height: 106 * u, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive.player")
    }

    private var track: some View {
        let width = 488 * u
        return ZStack(alignment: .leading) {
            Capsule().fill(LT.Color.raised)
            Capsule().fill(LT.Color.accent)
                .frame(width: fraction > 0 ? max(5 * u, width * fraction) : 0)
        }
        .frame(width: width, height: 5 * u)
        .frame(height: 44)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .updating($scrub) { drag, value, _ in value = seconds(at: drag.location.x, width: width) }
            .onEnded { drag in playback.seek(to: seconds(at: drag.location.x, width: width)) },
                 including: canPlay ? .all : .none)
        .offset(y: 2.5 * u - 22)
        .accessibilityElement()
        .accessibilityLabel("播放进度")
        .accessibilityValue("\(RecordingName.spoken(shown))，共 \(RecordingName.spoken(duration))")
        .accessibilityAdjustableAction { direction in
            guard canPlay else { return }
            playback.skip(direction == .increment ? 15 : -15)
        }
        .accessibilityIdentifier("archive.player.track")
    }

    private func seconds(at x: CGFloat, width: CGFloat) -> Double {
        Double(min(1, max(0, x / width))) * duration
    }

    private var times: some View {
        HStack {
            Text(RecordingName.clock(shown))
                .accessibilityIdentifier("archive.player.elapsed")
            Spacer()
            Text("–" + RecordingName.clock(duration - Double(Int(shown))))
                .accessibilityLabel("剩余 " + RecordingName.spoken(duration - Double(Int(shown))))
                .accessibilityIdentifier("archive.player.remaining")
        }
        // 上下都排着东西，字跟着系统放大会压到进度条和按键。
        .font(LTFont.soraFixed(16 * u))
        .monospacedDigit()
        .foregroundStyle(LT.Color.secondary)
        .frame(width: 488 * u, height: 20 * u)
    }

    @ViewBuilder
    private var share: some View {
        let icon = PlayerIcon.share.view(LT.Color.archiveSecondary)
            .frame(width: 26 * u, height: 26 * u)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        Group {
            if let audio, isEnabled {
                ShareLink(item: audio, preview: SharePreview(title)) { icon }
                    .buttonStyle(LTPressStyle())
            } else {
                icon.opacity(0.4)
            }
        }
        .accessibilityLabel("分享录音")
        .accessibilityIdentifier("archive.player.share")
        .offset(x: (453 + 13) * u - 22, y: (76 + 13) * u - 22)
    }

    private func key(x: CGFloat, y: CGFloat, size: CGFloat, label: String, id: String, enabled: Bool,
                     action: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            icon()
                .frame(width: size * u, height: size * u)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(LTPressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
        .offset(x: (x + size / 2) * u - 22, y: (y + size / 2) * u - 22)
    }

    private func skipIcon(_ icon: PlayerIcon) -> some View {
        ZStack {
            icon.view(LT.Color.icon)
            Text("15")
                .font(LTFont.soraFixed(10 * u, .semibold))
                .foregroundStyle(LT.Color.icon)
        }
    }
}

/// 播放器的图标，路径照 Figma 导出，线宽 2。
private enum PlayerIcon {
    case transcript, back, forward, play, pause, share

    func view(_ color: Color) -> PlayerIconView { PlayerIconView(icon: self, color: color) }

    var side: CGFloat {
        switch self {
        case .transcript, .share: 26
        case .back, .forward, .play, .pause: 34
        }
    }

    var isFilled: Bool { self == .play || self == .pause }

    var draws: [String] {
        switch self {
        case .transcript: [
            "M22.75 16.25C22.75 16.82 22.52 17.38 22.12 17.78C21.71 18.19 21.16 18.42 20.58 18.42L7.58 18.42L3.25 22.75L3.25 5.42C3.25 4.84 3.48 4.29 3.88 3.88C4.29 3.48 4.84 3.25 5.42 3.25L20.58 3.25C21.16 3.25 21.71 3.48 22.12 3.88C22.52 4.29 22.75 4.84 22.75 5.42L22.75 16.25Z",
        ]
        case .back: [
            "M7.42 8.96C3.66 13.46 3.52 19.96 7.08 24.61C10.65 29.26 16.97 30.81 22.28 28.33C27.6 25.85 30.47 20.02 29.2 14.29C27.94 8.57 22.86 4.5 17 4.5",
            "M19.4 0.9L15.8 4.5L19.4 8.1",
        ]
        case .forward: [
            "M26.58 8.96C30.34 13.46 30.49 19.96 26.92 24.61C23.35 29.26 17.03 30.81 11.72 28.33C6.41 25.85 3.53 20.02 4.8 14.29C6.07 8.57 11.14 4.5 17 4.5",
            "M14.6 0.9L18.2 4.5L14.6 8.1",
        ]
        case .play: [
            "M8.5 4.25L28.33 17L8.5 29.75L8.5 4.25Z",
        ]
        case .share: [
            "M4.33 13L4.33 21.67C4.33 22.24 4.56 22.79 4.96 23.2C5.37 23.61 5.92 23.83 6.5 23.83L19.5 23.83C20.07 23.83 20.62 23.61 21.03 23.2C21.44 22.79 21.66 22.24 21.66 21.67L21.66 13",
            "M17.34 6.5L13 2.17L8.67 6.5",
            "M13 2.17L13 16.25",
        ]
        case .pause: [
            "M9.92 5.67L12.75 5.67C13.53 5.67 14.17 6.3 14.17 7.09L14.17 26.92C14.17 27.7 13.53 28.34 12.75 28.34L9.92 28.34C9.13 28.34 8.5 27.7 8.5 26.92L8.5 7.09C8.5 6.3 9.13 5.67 9.92 5.67Z",
            "M21.25 5.67L24.08 5.67C24.86 5.67 25.5 6.3 25.5 7.09L25.5 26.92C25.5 27.7 24.86 28.34 24.08 28.34L21.25 28.34C20.46 28.34 19.83 27.7 19.83 26.92L19.83 7.09C19.83 6.3 20.46 5.67 21.25 5.67Z",
        ]
        }
    }
}

private struct PlayerIconView: View {
    let icon: PlayerIcon
    let color: Color

    var body: some View {
        Canvas { context, size in
            let scale = size.width / icon.side
            let transform = CGAffineTransform(scaleX: scale, y: scale)
            for draw in icon.draws {
                let path = SVGPath.parse(draw).applying(transform)
                if icon.isFilled { context.fill(path, with: .color(color)) }
                context.stroke(path, with: .color(color),
                               style: StrokeStyle(lineWidth: 2 * scale, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

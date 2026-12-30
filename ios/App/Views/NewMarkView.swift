import SwiftUI
import LiveTransCore

/// 点回一条旧记录时，上次停的地方那条波浪线和中间的「New」（2026-12-30 Ralph 看过小样定的）。
/// 单向排在上次最后一句底下，跟着字幕滚；面对面画在中线的位置。新翻满三句，等回到最底下再淡掉，空出来的地方收拢。
@MainActor @Observable
final class NewMarkStage {
    /// 画在哪一句后面；nil 是没有。
    private(set) var after: UUID?
    /// 中间那个「New」浮出来多少。
    private(set) var word: CGFloat = 0
    /// 波浪从它两边长出去多少。
    private(set) var drawn: CGFloat = 0
    /// 波浪弯起来多少，0 差不多是平的。
    private(set) var bend: CGFloat = 0
    private(set) var opacity: Double = 1
    /// 占的高度还剩多少。
    private(set) var room: CGFloat = 1
    /// 单向、面对面我方这半正停在最新一句。
    @ObservationIgnored var isAtLatest = true
    @ObservationIgnored private var mark: NewMark?
    @ObservationIgnored private var arriving: Task<Void, Never>?
    @ObservationIgnored private var leaving: Task<Void, Never>?

    var isOn: Bool { after != nil }

    func show(after lines: [SubtitleTranscript.Line], isStill: Bool) {
        clear()
        guard let last = lines.last else { return }
        mark = NewMark(after: lines)
        after = last.id
        // 减弱动态效果：整条一起淡进来。
        if isStill { (word, drawn, bend, opacity) = (1, 1, 1, 0) }
        // 这条线这一刻才放上去，马上改数看不到过程；等页面停稳正好接着动。
        arriving = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(Self.settle))) != nil, let self, !Task.isCancelled else { return }
            guard !isStill else { return withAnimation(.easeOut(duration: 0.28)) { self.opacity = 1 } }
            // 先出现 New，波浪再从它两边往外长，由平变弯（2026-12-30 Ralph：「先出现new然后波浪线往两边展开」）。
            withAnimation(.timingCurve(0.2, 1.3, 0.4, 1, duration: 0.42)) { self.word = 1 }
            withAnimation(.timingCurve(0.22, 0.7, 0.2, 1, duration: 0.9).delay(0.28)) { self.drawn = 1 }
            withAnimation(.timingCurve(0.22, 0.7, 0.2, 1, duration: 1.1).delay(0.28)) { self.bend = 1 }
        }
    }

    /// 点了那一条以后，菜单收好、页面停稳要这么久。
    private static let settle = 0.4

    /// 屏幕上的句子变了：收掉了就跟着没有，新的够了就等着淡掉。
    func update(_ lines: [SubtitleTranscript.Line], isStill: Bool) {
        guard var mark else { return }
        guard mark.index(in: lines) != nil else { return clear() }
        guard leaving == nil else { return }
        mark.update(lines)
        self.mark = mark
        guard mark.isDone else { return }
        leaving = Task { [weak self] in
            // 第三句先滑到位。往回翻着看时画面不动，等回到最底下。
            repeat {
                guard (try? await Task.sleep(for: .seconds(self?.isAtLatest == true ? 0.5 : 0.2))) != nil, !Task.isCancelled else { return }
            } while self?.isAtLatest == false
            guard let self else { return }
            // 波浪先收回 New 里，New 再淡掉，最后文字合拢。
            if !isStill {
                withAnimation(.timingCurve(0.5, 0, 0.3, 1, duration: 0.48)) { self.drawn = 0 }
                guard (try? await Task.sleep(for: .seconds(0.48))) != nil, !Task.isCancelled else { return }
            }
            withAnimation(.easeOut(duration: 0.22)) { self.opacity = 0 }
            guard (try? await Task.sleep(for: .seconds(0.22))) != nil, !Task.isCancelled else { return }
            if !isStill {
                withAnimation(.timingCurve(0.3, 0, 0.1, 1, duration: 0.32)) { self.room = 0 }
                guard (try? await Task.sleep(for: .seconds(0.34))) != nil, !Task.isCancelled else { return }
            }
            clear()
        }
    }

    func clear() {
        arriving?.cancel()
        arriving = nil
        leaving?.cancel()
        leaving = nil
        mark = nil
        guard after != nil else { return }
        after = nil
        word = 0
        drawn = 0
        bend = 0
        opacity = 1
        room = 1
    }
}

/// 一条波浪线，中间写「New」。波宽 16、高 4。
struct NewMarkLine: View {
    let stage: NewMarkStage
    let unit: CGFloat

    static let height: CGFloat = 18
    /// 比 App 的橙柔一点，只用在这里（2026-12-30 Ralph 定）。
    private static let color = Color(.sRGB, red: 208 / 255, green: 138 / 255, blue: 112 / 255)

    var body: some View {
        HStack(spacing: 8 * unit) {
            wave(isLeft: true)
            Text("New")
                .font(LTFont.soraFixed(11 * unit, .semibold))
                .foregroundStyle(Self.color)
                .fixedSize()
                .scaleEffect(0.7 + 0.3 * stage.word)
                .opacity(min(1, max(0, stage.word)))
            wave(isLeft: false)
        }
        .frame(height: Self.height * unit)
        .opacity(stage.opacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("从这里开始是新的")
        .accessibilityIdentifier("newMark")
    }

    /// 两边对称，都从中间那头长出去。
    private func wave(isLeft: Bool) -> some View {
        NewMarkWave(unit: unit, bend: stage.bend)
            .stroke(Self.color.opacity(0.28), style: StrokeStyle(lineWidth: 0.95 * unit, lineCap: .round))
            .mask { Rectangle().scaleEffect(x: max(0.001, stage.drawn), anchor: .leading) }
            .scaleEffect(x: isLeft ? -1 : 1)
            .frame(maxWidth: .infinity)
            .frame(height: 8 * unit)
    }
}

/// 从左边起，一个波 16 宽，上下一共 4。`bend`：从差不多平的长到这么弯，边长边往外挪一个波。
private struct NewMarkWave: Shape {
    let unit: CGFloat
    var bend: CGFloat

    var animatableData: CGFloat {
        get { bend }
        set { bend = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let rise = 4 * unit * (0.15 + 0.85 * bend)
        var x = rect.minX - 16 * unit * (1 - bend), isUp = true
        path.move(to: CGPoint(x: x, y: rect.midY))
        while x < rect.maxX {
            path.addQuadCurve(to: CGPoint(x: x + 8 * unit, y: rect.midY),
                              control: CGPoint(x: x + 4 * unit, y: rect.midY + (isUp ? -rise : rise)))
            x += 8 * unit
            isUp.toggle()
        }
        return path
    }
}

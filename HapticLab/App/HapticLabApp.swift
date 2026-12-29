import SwiftUI
import UIKit

@main struct HapticLabApp: App {
    @StateObject private var player = Player()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            LabView(player: player).preferredColorScheme(.dark)
        }
        .onChange(of: phase, initial: true) { _, phase in
            if phase == .active {
                player.wake()
                player.readyToday()
            } else if phase == .background {
                player.sleep()
            }
        }
    }
}

private enum Ink {
    static let page = Color(red: 0.082, green: 0.082, blue: 0.082)
    static let card = Color(red: 0.125, green: 0.125, blue: 0.122)
    static let key = Color(red: 0.255, green: 0.255, blue: 0.247)
    static let text = Color(red: 0.976, green: 0.976, blue: 0.969)
    static let faint = Color(red: 0.714, green: 0.71, blue: 0.671)
}

struct LabView: View {
    @ObservedObject var player: Player
    /// 选的结果，退出再开还在：「key=中,talk=重」。
    @AppStorage("picks") private var saved = ""
    @AppStorage("level") private var levelName = Level.middle.rawValue
    @State private var isCopied = false

    private static let choices = Level.allCases.map(\.rawValue) + ["不要"]

    private var level: Level { Level(rawValue: levelName) ?? .middle }

    private var picks: [String: String] {
        Dictionary(saved.split(separator: ",").compactMap { part -> (String, String)? in
            let pair = part.split(separator: "=")
            return pair.count == 2 ? (String(pair[0]), String(pair[1])) : nil
        }, uniquingKeysWith: { $1 })
    }

    var body: some View {
        VStack(spacing: 0) {
            top
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(Feel.all) { feel in
                            FeelCard(feel: feel, player: player, level: strength(feel), pick: picks[feel.id],
                                     choices: Self.choices) { choose($0, for: feel) }
                        }
                        Text("手机现在的：361d964。下一版的：正在测的 de2480f5。")
                            .font(.footnote).foregroundStyle(Ink.faint)
                    }
                    .padding(16)
                }
                #if DEBUG
                .onAppear {
                    // 截图用：`-show dial` 一打开就滚到那一张。
                    guard let id = UserDefaults.standard.string(forKey: "show") else { return }
                    DispatchQueue.main.async { reader.scrollTo(id, anchor: .top) }
                }
                #endif
            }
            bottom
        }
        .foregroundStyle(Ink.text)
        .background(Ink.page.ignoresSafeArea())
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("试震").font(.title.bold())
            if !player.isSupported {
                Text("这台设备没有这种震动").foregroundStyle(Ink.faint)
            } else if let problem = player.problem {
                Text(problem).foregroundStyle(Ink.faint)
            } else {
                Text("按下就震。没单独选过的，用下面这一档。").foregroundStyle(Ink.faint)
            }
            Choices(options: Level.allCases.map(\.rawValue), selected: levelName) { levelName = $0 }
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private var bottom: some View {
        Button {
            UIPasteboard.general.string = report
            isCopied = true
        } label: {
            Text(isCopied ? "已复制，去粘贴给 Claude" : "复制结果（选了 \(picks.count) / \(Feel.all.count)）")
                .font(.headline)
                .foregroundStyle(Ink.page)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Ink.text, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(16)
    }

    /// 单独选过就用选的那一档；没选过、选了「不要」的，用最上面那一档。
    private func strength(_ feel: Feel) -> Level { picks[feel.id].flatMap { Level(rawValue: $0) } ?? level }

    /// 再点一次同一个就取消。
    private func choose(_ choice: String, for feel: Feel) {
        var next = picks
        next[feel.id] = next[feel.id] == choice ? nil : choice
        saved = next.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
        isCopied = false
        if next[feel.id] != nil, let picked = Level(rawValue: choice) { player.play(feel, picked) }
    }

    private var report: String {
        let picks = self.picks
        return (["试震结果"] + Feel.all.map { "\($0.name)（\($0.feel)）：\(picks[$0.id] ?? "没选")" }).joined(separator: "\n")
    }
}

private struct FeelCard: View {
    let feel: Feel
    let player: Player
    let level: Level
    let pick: String?
    let choices: [String]
    let onPick: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(feel.name).font(.headline)
                Text(feel.place).font(.footnote).foregroundStyle(Ink.faint)
            }
            Text(feel.say).font(.subheadline).foregroundStyle(Ink.faint)
            PressKey(title: feel.feel, isMain: true) { player.play(feel, level) }
            if case .none = feel.today {
                Text("手机现在的、下一版的，都没有这一下").font(.footnote).foregroundStyle(Ink.faint)
            } else {
                HStack(spacing: 8) {
                    PressKey(title: "手机现在的", isMain: false) { now(feel.today) }
                    PressKey(title: "下一版的", isMain: false) { now(feel.today.next) }
                }
            }
            if !feel.todayNote.isEmpty { Text(feel.todayNote).font(.footnote).foregroundStyle(Ink.faint) }
            if let kind = feel.drag {
                Text(feel.tip).font(.footnote).foregroundStyle(Ink.faint)
                DragBar(kind: kind, player: player, level: level, label: "\(feel.name)，\(feel.tip)").frame(height: 48)
            }
            Choices(options: choices, selected: pick ?? "", onPick: onPick)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func now(_ today: Today) {
        player.playToday(today)
        player.readyToday()
    }
}

private struct Choices: View {
    let options: [String]
    let selected: String
    let onPick: (String) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                Button { onPick(option) } label: {
                    Text(option)
                        .font(.subheadline.weight(option == selected ? .bold : .regular))
                        .foregroundStyle(option == selected ? Ink.text : Ink.faint)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(option == selected ? Ink.key : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Ink.page, in: Capsule())
    }
}

// MARK: - 一碰就响应

/// 手指一碰到就触发，不等松手；从键上开始滑，照样能滚页面。
private struct PressKey: View {
    let title: String
    let isMain: Bool
    let action: () -> Void
    @State private var isDown = false

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isMain ? Ink.page : Ink.text)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(isMain ? Ink.text : Ink.key, in: Capsule())
            .opacity(isDown ? 0.7 : 1)
            .accessibilityHidden(true)
            .overlay { TouchPad(label: title, isDown: $isDown, action: action) }
    }
}

private struct TouchPad: UIViewRepresentable {
    let label: String
    @Binding var isDown: Bool
    let action: () -> Void

    func makeUIView(context: Context) -> Pad { Pad() }

    func updateUIView(_ pad: Pad, context: Context) {
        pad.accessibilityLabel = label
        pad.action = action
        pad.onChange = { isDown = $0 }
    }

    final class Pad: UIView {
        var action: () -> Void = {}
        var onChange: (Bool) -> Void = { _ in }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true
            accessibilityTraits = .button
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            answerAtOnce()
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            action()
            onChange(true)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { onChange(false) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { onChange(false) }

        override func accessibilityActivate() -> Bool {
            action()
            return true
        }
    }
}

private extension UIView {
    /// 滚动页面默认要等一小会儿才把触摸交下来，震动就慢半拍。
    func answerAtOnce() {
        var above = superview
        while let view = above {
            if let scroll = view as? UIScrollView {
                scroll.delaysContentTouches = false
                return
            }
            above = view.superview
        }
    }
}

// MARK: - 拖

private struct DragBar: UIViewRepresentable {
    let kind: DragKind
    let player: Player
    let level: Level
    let label: String

    func makeUIView(context: Context) -> Bar { Bar(kind) }

    func updateUIView(_ bar: Bar, context: Context) {
        bar.player = player
        bar.level = level
        bar.accessibilityLabel = label
    }

    /// 用系统控件的触摸：拖它的时候页面不跟着滚。
    final class Bar: UIControl {
        var player: Player?
        var level = Level.middle
        private let kind: DragKind
        private let feel: DragFeel
        private let rail = UIView(), mark = UIView(), knob = UIView()
        private var value = 0.0, grab = 0.0

        init(_ kind: DragKind) {
            self.kind = kind
            feel = DragFeel(kind)
            super.init(frame: .zero)
            isAccessibilityElement = true
            rail.backgroundColor = UIColor(Ink.key)
            rail.layer.cornerRadius = 3
            mark.backgroundColor = UIColor(Ink.text)
            mark.isHidden = kind == .dial || kind == .lock
            knob.backgroundColor = UIColor(Ink.text)
            knob.layer.cornerRadius = 22
            for view in [rail, mark, knob] {
                view.isUserInteractionEnabled = false
                addSubview(view)
            }
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            answerAtOnce()
        }

        private var room: Double { max(1, Double(bounds.width) - 44) }

        override func layoutSubviews() {
            super.layoutSubviews()
            rail.frame = CGRect(x: 0, y: bounds.midY - 3, width: bounds.width, height: 6)
            mark.frame = CGRect(x: 22 + room * DragFeel.mark / 100 - 1.5, y: bounds.midY - 11, width: 3, height: 22)
            knob.frame = CGRect(x: room * value / 100, y: bounds.midY - 22, width: 44, height: 44)
        }

        override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            let x = Double(touch.location(in: self).x) - 22
            // 按在圆钮上就从那里拖，按在别处圆钮先过来。
            grab = abs(x - room * value / 100) <= 30 ? x - room * value / 100 : 0
            feel.begin(value, at: touch.timestamp)
            follow(touch)
            return true
        }

        override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            follow(touch)
            return true
        }

        override func endTracking(_ touch: UITouch?, with event: UIEvent?) { finish() }
        override func cancelTracking(with event: UIEvent?) { finish() }

        private func follow(_ touch: UITouch) {
            value = min(max((Double(touch.location(in: self).x) - 22 - grab) / room * 100, 0), 100)
            setNeedsLayout()
            if let player { feel.move(value, at: touch.timestamp, player, level) }
        }

        private func finish() {
            player?.release()
            guard kind != .dial else { return }
            value = 0
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) {
                self.setNeedsLayout()
                self.layoutIfNeeded()
            }
        }
    }
}

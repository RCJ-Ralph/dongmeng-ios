import SwiftUI
import LiveTransCore

/// 耳机图标（小样 24 画板，画成 20）。「一人一只」头梁中间断开；哪只在出声哪边变橙。
struct HeadphoneIcon: View {
    var isSplit = false
    var isLeftLit = false
    var isRightLit = false
    var color: Color = LT.Color.icon

    private static let band = SVGPath.parse("M3.2 15.5L3.2 12.3C3.2 7.44 7.14 3.5 12 3.5C16.86 3.5 20.8 7.44 20.8 12.3L20.8 15.5")
    /// 左半边：头梁、耳杯。右半边是它的镜像。
    private static let half = SVGPath.parse("M3.2 15.5L3.2 12.3C3.2 8.84 5.24 5.72 8.4 4.3")
    private static let cup = SVGPath.parse(
        "M3.2 13.6L5.5 13.6C6.605 13.6 7.5 14.495 7.5 15.6L7.5 18.6C7.5 19.705 6.605 20.6 5.5 20.6L5.2 20.6C3.598 20.6 2.3 19.302 2.3 17.7L2.3 14.5C2.3 14.003 2.703 13.6 3.2 13.6Z")

    var body: some View {
        GeometryReader { proxy in
            let k = proxy.size.width / 24, line = StrokeStyle(lineWidth: 1.8 * k, lineCap: .round, lineJoin: .round)
            // 分开的两半各往外挪半点。
            let away: CGFloat = isSplit ? 0.5 : 0
            let left = CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: -away * k, ty: 0)
            let right = CGAffineTransform(a: -k, b: 0, c: 0, d: k, tx: (24 + away) * k, ty: 0)
            ZStack(alignment: .topLeading) {
                if isSplit {
                    Self.half.applying(left).stroke(color, style: line)
                    Self.half.applying(right).stroke(color, style: line)
                } else {
                    Self.band.applying(left).stroke(color, style: line)
                }
                Self.cup.applying(left).fill(isLeftLit ? LT.Color.accent : color)
                Self.cup.applying(right).fill(isRightLit ? LT.Color.accent : color)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

extension HeadphoneUse {
    var title: String { self == .onlyMe ? "只有我戴" : "一人一只" }
    func detail(isSwapped: Bool) -> String {
        if self == .onlyMe { return "对方说的，译文进我的耳机。我说的，译文从手机扬声器放给对方听。" }
        return isSwapped ? "右耳给我，左耳给对方，各听各的译文。" : "左耳给我，右耳给对方，各听各的译文。"
    }
    /// 选了「一人一只」以后提醒一句，和单向翻译连上时说的那句。
    static func tip(isSwapped: Bool) -> String { isSwapped ? "左耳那只给对方" : "右耳那只给对方" }
    static let soloTip = "通过耳机播放"

    /// 问过一次了。
    private static let askedKey = "headphoneAsked"
    static var hasAsked: Bool {
        get {
            #if DEBUG || PREVIEW_BYPASS
            if UserDefaults.standard.bool(forKey: "LTEarsFresh") { return false }
            #endif
            return UserDefaults.standard.bool(forKey: askedKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: askedKey) }
    }
}

extension HeadphoneFace {
    /// 旁白读的：现在怎么戴，或者那句提示。
    var spoken: String { isTip ? tip : use.title }
    /// 收成小圆以后旁白读的：现在怎么戴。圆刚收好时图标还是提示那一份，不能接着读那句提示。
    var spokenAsCircle: String { layout == .solo ? tip : use.title }
    /// 两格换成的那句提示。
    var tip: String { layout == .solo ? HeadphoneUse.soloTip : HeadphoneUse.tip(isSwapped: isSwapped) }
}

/// 耳机连上、拔掉，换了一种翻译，提醒来了、走了，有人开口：都告诉 `HeadphoneCapsule`。
struct HeadphoneFeed: ViewModifier {
    let phones: HeadphoneStage
    /// 胶囊现在画的是面对面那一枚。
    let isFace: Bool
    /// 单向翻译念不念译文；不念就不出耳机小圆。
    let speaksSolo: Bool
    let front: NoticeQueue.Front?
    /// 有人正在说、按着话筒，转盘开着，正在换一种翻译：先不弹。
    let isBusy: Bool
    /// 手指按在胶囊上。
    let isHeld: Bool
    @Binding var capsule: HeadphoneCapsule

    private struct Place: Equatable {
        let scene: HeadphoneCapsule.Scene?
        let isFace: Bool
        let connection: Int
    }

    private struct Turn: Equatable {
        let front: NoticeQueue.Front?
        let isHeld: Bool
        let isBusy: Bool
    }

    private var place: Place {
        let scene: HeadphoneCapsule.Scene? = !phones.isOn ? nil : isFace ? .face(canSplit: phones.canSplit) : speaksSolo ? .solo : nil
        return Place(scene: scene, isFace: isFace, connection: phones.connection)
    }

    func body(content: Content) -> some View {
        let isDue = capsule.isDue(front: front, isBusy: isBusy, isHeld: isHeld)
        let isNext = capsule.isNext(isBusy: isBusy, isHeld: isHeld)
        content
            .task { phones.begin() }
            .onChange(of: place, initial: true) { old, new in
                guard let scene = new.scene else { return capsule.disconnect() }
                let isSameMode = old.isFace == new.isFace
                if capsule.isOn, isSameMode, old.connection == new.connection { return capsule.change(scene) }
                capsule.connect(scene, asks: !(phones.isBack && isSameMode), front: front, isBusy: isBusy)
            }
            .onChange(of: Turn(front: front, isHeld: isHeld, isBusy: isBusy)) { old, turn in
                if turn.isBusy, !old.isBusy { capsule.fold() }
                capsule.update(front: turn.front, isHeld: turn.isHeld, isBusy: turn.isBusy)
            }
            .onChange(of: capsule.hasAsked) { _, asked in if asked { HeadphoneUse.hasAsked = true } }
            .task(id: isDue) {
                guard isDue, (try? await Task.sleep(for: .seconds(HeadphoneCapsule.pause))) != nil, !Task.isCancelled else { return }
                capsule.ask()
            }
            // 收成圆这件事只有耳机这团自己知道：不来看一次，等着的灰的就一直不出来（2026-12-31 测试查出）。
            .task(id: isNext) {
                guard isNext, (try? await Task.sleep(for: .seconds(HeadphoneCapsule.pause))) != nil, !Task.isCancelled else { return }
                capsule.update(front: front, isHeld: isHeld, isBusy: isBusy)
            }
    }
}

/// 「手机音量太小」和「已保存」一样，说一声就自己消失；还没轮到它出来时不算。
struct QuietTimer: ViewModifier {
    let phones: HeadphoneStage
    /// 胶囊里现在说的。
    let front: NoticeQueue.Front?

    /// 还没轮到、展开着、被点成了圆。
    private var isOpen: Bool? { front.flatMap { $0.notice == .quiet ? !$0.isCircle : nil } }

    func body(content: Content) -> some View {
        content
            .task(id: isOpen) {
                guard phones.isQuiet, let isOpen else { return }
                if isOpen, (try? await Task.sleep(for: .seconds(NoticeTiming.saved))) == nil { return }
                guard !Task.isCancelled else { return }
                phones.quietDone()
            }
            .onChange(of: phones.isQuiet) { _, isQuiet in
                if isQuiet { AccessibilityNotification.Announcement(CapsuleNotice.quiet.text).post() }
            }
    }
}

/// 设置里的「面对面戴耳机」：每次连上先用哪种；当场要换就滑胶囊里的白键（2026-12-30 Ralph 定）。
struct HeadphonePage: View {
    let phones: HeadphoneStage
    @AppStorage(HeadphoneUse.key) private var usual = HeadphoneUse.onlyMe

    var body: some View {
        SettingsPage(title: "面对面戴耳机") {
            SettingsSection(footer: "这里选的是每次连上耳机先用哪种，当场要换就滑胶囊里的白键。没连耳机时，译文都从手机扬声器出来。单声道耳机分不了左右，按「只有我戴」放。") {
                ForEach(HeadphoneUse.allCases, id: \.self) { use in
                    if use != HeadphoneUse.allCases.first { SettingsDivider(leading: SettingsMetrics.iconX) }
                    HeadphoneChoice(use: use, isOn: usual == use, isSwapped: phones.isSwapped) { usual = use }
                }
            }
            SettingsSection(footer: "「一人一只」时，打开就是左耳给对方，右耳给我。") {
                SettingsToggleRow(title: "左右对调", icon: AnyView(HeadphoneIcon(isSplit: true)),
                                  isOn: Binding { phones.isSwapped } set: { phones.swap($0) })
                    .accessibilityIdentifier("headphones.swap")
            }
            // 连着蓝牙设备才有：系统分不出是耳机还是音箱。
            if let device = phones.device {
                SettingsSection(title: device.name, footer: "是音箱就打开：译文照手机扬声器那样放，不弹耳机胶囊。只记这一台。") {
                    SettingsToggleRow(title: "当音箱用", icon: AnyView(FigmaIcon.speaker()),
                                      isOn: Binding { device.isLoud } set: { phones.setLoud($0) })
                        .accessibilityIdentifier("headphones.loud")
                }
            }
        }
        .task { phones.begin() }
    }
}

private struct HeadphoneChoice: View {
    let use: HeadphoneUse
    let isOn: Bool
    let isSwapped: Bool
    let choose: () -> Void
    @Environment(\.settingsUnit) private var u

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 12 * u) {
                VStack(alignment: .leading, spacing: 3 * u) {
                    Text(use.title).font(LTFont.hanFixed(16 * u)).foregroundStyle(LT.Color.text)
                    Text(use.detail(isSwapped: isSwapped)).font(LTFont.hanFixed(13 * u)).foregroundStyle(LT.Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                FigmaIcon.Stroke(draws: ["M5 12L10 17L19 8"], viewBox: CGSize(width: 24, height: 24), stroke: 2, color: LT.Color.accent)
                    .frame(width: 22 * u, height: 22 * u)
                    .opacity(isOn ? 1 : 0)
            }
            .padding(.horizontal, SettingsMetrics.iconX * u)
            .padding(.vertical, 14 * u)
            .frame(minHeight: 76 * u)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("headphones.\(use.rawValue)")
    }
}

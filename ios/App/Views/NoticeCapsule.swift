import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import LiveTransCore

/// 胶囊停留多久。截图和界面测试用 `-LTNoticeIdle 60` 放长。
enum NoticeTiming {
    private static let override: Double? = {
        #if DEBUG || PREVIEW_BYPASS
        let value = UserDefaults.standard.double(forKey: "LTNoticeIdle")
        if value > 0 { return value }
        if let screen = LaunchScreen.name, screen.hasPrefix("main-notice") || screen.hasPrefix("f2f-lines") {
            return screen.hasSuffix("-circle") ? 0.5 : 600
        }
        #endif
        return nil
    }()

    /// 多久没人碰就收成圆。
    static var idle: Double { override ?? 4 }
    /// 「录音已保存到本机」多久后消失。
    static var saved: Double { override ?? 2 }
}

/// 转盘展开多少（`progress`）、语言名那一圈长出来多少（`ring`），一帧一帧传给里面，好让胶囊、菜单键和转盘一起弯。
struct Bending<Content: View>: View, Animatable {
    var progress: CGFloat
    var ring: CGFloat
    @ViewBuilder let content: (CGFloat, CGFloat) -> Content

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, ring) }
        set { (progress, ring) = (newValue.first, newValue.second) }
    }

    var body: some View { content(progress, ring) }
}

/// 状态胶囊：左边图标、中间文字、右边白色按键；要点的提示都用这一种（画板「我方状态胶囊 · 状态规范」，2026-12-25 Ralph 定稿）。
///
/// 高 44，和菜单键一样；白键高 36，上、下、右各留 4。整枚沿着 `row` 画：线直它就直，线弯它就弯（2026-12-26 Ralph 定）。
///
/// 出来时先从菜单键后面露出圆、再拉长，收回时倒过来；4 秒没人碰、或者点了别处，就收成圆，点圆再展开。
/// 手指按着不计时。全是弹簧，半路改主意也从当下的样子接着走。用旁白时不自己收。
struct NoticeCapsule: View {
    /// nil 就是现在没有要说的。
    var notice: CapsuleNotice?
    let row: NoticeRow
    let size: CGSize
    /// 最多多长。
    let maxLength: CGFloat
    /// 从菜单键后面滑出来（面对面）；单向播报旁边没有键，只淡入。
    let slides: Bool
    /// 数字一变就重新展开、重新计时：按了用不了的话筒，要让人看到原因。
    var reminder = 0
    /// 说明弹窗开着：点弹窗里的键不算点了别处，也不计时。
    var isExplaining = false
    var onAction: () -> Void
    /// 点文字看原因和错误代码；没有更多可说时是 nil。
    var onDetails: (() -> Void)?

    /// 最新要说的，动画中途回来时看它（闭包里的 `notice` 是当时那一份）。
    @State private var latest: CapsuleNotice?
    /// 正画着的那一种；收回的途中 `notice` 已经是 nil，它还在。
    @State private var shown: CapsuleNotice?
    @State private var reveal: CGFloat
    @State private var isCollapsed = false
    /// 还没拉开，或者正要收走：只剩一个圆。
    @State private var isShut = false
    @State private var ink: CGFloat = 1
    @State private var isPressed = false
    /// 已经弹过一次的用量提醒；让位给别的状态之后回来，直接是圆。
    @State private var shownUsage: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var fontScale: CGFloat = 1

    init(notice: CapsuleNotice?, row: NoticeRow, size: CGSize, maxLength: CGFloat, slides: Bool, reminder: Int = 0, isExplaining: Bool = false,
         onAction: @escaping () -> Void, onDetails: (() -> Void)? = nil) {
        self.notice = notice
        self.row = row
        self.size = size
        self.maxLength = maxLength
        self.slides = slides
        self.reminder = reminder
        self.isExplaining = isExplaining
        self.onAction = onAction
        self.onDetails = onDetails
        // 一进来就有的直接在，不演出来的过程。
        _latest = State(initialValue: notice)
        _shown = State(initialValue: notice)
        _reveal = State(initialValue: notice == nil ? 0 : 1)
    }

    private struct IdleKey: Equatable {
        var text: String?
        var isCollapsed: Bool
        var isPressed: Bool
        var isExplaining: Bool
        var reminder: Int
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let shown {
                let face = NoticeFace(shown, scale: fontScale, maxLength: maxLength)
                NoticeArt(open: isCollapsed || isShut ? 0 : 1, reveal: reveal,
                          length: face.length, ink: ink, press: isPressed ? 1 : 0,
                          face: face, row: row, size: size, slides: slides && !reduceMotion)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                controls(face)
                    .allowsHitTesting(notice != nil)
            }
            TouchWatch(onDown: touchDown, onUp: { setPressed(false) })
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onChange(of: notice) { old, new in change(from: old, to: new) }
        .onChange(of: reminder) { _, _ in
            // 同一下触摸也算「点了别处」，等它处理完再展开，不然刚展开又被收回去。
            DispatchQueue.main.async { setCollapsed(false) }
        }
        .task(id: IdleKey(text: notice?.text, isCollapsed: isCollapsed, isPressed: isPressed,
                          isExplaining: isExplaining, reminder: reminder)) {
            guard let notice else { return }
            if notice.isUsage { shownUsage = notice.text }
            guard notice.collapses, !isCollapsed, !isPressed, !isExplaining, !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(NoticeTiming.idle))
            guard !Task.isCancelled else { return }
            setCollapsed(true)
        }
    }

    // MARK: - 点按

    /// 看不见的点按区域，形状和画出来的一样；旁白也认这几块。
    private func controls(_ face: NoticeFace) -> some View {
        let start = row.end - (isCollapsed ? NoticeRow.height : face.length)
        let whole = row.band(from: start, to: row.end, thickness: NoticeRow.height)
        let box = whole.boundingBoxOfPath
        return ZStack(alignment: .topLeading) {
            if isCollapsed {
                area(whole, in: box) { shape in
                    Button { setCollapsed(false) } label: { Color.clear.contentShape(shape) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(face.notice.text)
                        .accessibilityHint("展开")
                        .accessibilityIdentifier("capsule.notice.circle")
                }
            } else {
                let textEnd = face.keyLength > 0 ? row.end - NoticeFace.keyInset - face.keyLength : row.end
                area(row.band(from: start, to: textEnd, thickness: NoticeRow.height), in: box) { shape in
                    if let onDetails {
                        Button(action: onDetails) { Color.clear.contentShape(shape) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(face.notice.text)
                            .accessibilityHint("查看详情")
                            .accessibilityIdentifier("capsule.notice.text")
                    } else {
                        Color.clear
                            .contentShape(shape)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(face.notice.text)
                            .accessibilityAddTraits(.isStaticText)
                            .accessibilityIdentifier("capsule.notice.text")
                    }
                }
                if let title = face.notice.actionTitle {
                    // 白键四周 4 的边也算按键。
                    area(row.band(from: textEnd, to: row.end, thickness: NoticeRow.height), in: box) { shape in
                        Button(action: act) { Color.clear.contentShape(shape) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(title)
                            .accessibilityIdentifier("capsule.notice.action")
                    }
                }
            }
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capsule.notice")
        .offset(x: box.minX, y: box.minY)
    }

    private func area(_ path: CGPath, in box: CGRect, @ViewBuilder content: (Path) -> some View) -> some View {
        let frame = path.boundingBoxOfPath
        return content(Path(path).offsetBy(dx: -frame.minX, dy: -frame.minY))
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX - box.minX, y: frame.minY - box.minY)
    }

    private func act() {
        guard let notice else { return }
        // 账户已停用：知道了以后只收成圆，提醒还在。去设置也一样，没改权限回来还看得到。
        if notice.staysAfterDismiss || notice.action == .openSettings { setCollapsed(true) }
        if !notice.staysAfterDismiss { onAction() }
    }

    /// 手指落在屏幕上任何地方都会来一下；不影响别的按键和滚动。
    private func touchDown(_ point: CGPoint) {
        guard let shown, notice != nil, !isExplaining else { return }
        let length = isCollapsed ? NoticeRow.height : NoticeFace(shown, scale: fontScale, maxLength: maxLength).length
        if row.band(from: row.end - length, to: row.end, thickness: NoticeRow.height).contains(point) {
            setPressed(true)
        } else if shown.collapses, !UIAccessibility.isVoiceOverRunning {
            setCollapsed(true)
        }
    }

    private func setPressed(_ pressed: Bool) {
        guard isPressed != pressed else { return }
        withAnimation(LT.Motion.noticePress(reduceMotion)) { isPressed = pressed }
    }

    // MARK: - 出来、换一种、收回

    private func setCollapsed(_ collapsed: Bool) {
        guard isCollapsed != collapsed else { return }
        withAnimation(LT.Motion.noticeStretch(reduceMotion, opens: !collapsed)) { isCollapsed = collapsed }
    }

    private func change(from old: CapsuleNotice?, to new: CapsuleNotice?) {
        latest = new
        guard let new else {
            // 先缩成圆，再退到菜单键后面。
            if !reduceMotion {
                withAnimation(LT.Motion.noticeStretch(reduceMotion, opens: false)) { isShut = true }
            }
            let delay = isCollapsed || !slides || reduceMotion ? 0 : 0.14
            withAnimation(LT.Motion.noticeReveal(reduceMotion).delay(delay), completionCriteria: .logicallyComplete) {
                reveal = 0
            } completion: {
                guard latest == nil else { return }
                shown = nil
            }
            return
        }
        let startsCollapsed = new.isUsage && new.collapses && shownUsage == new.text
        guard let shown, old != nil else {
            // 先露出圆，再拉长。画出来以后（下一轮）再动，不然新加进来的直接就是终点的样子。
            self.shown = new
            ink = 1
            isShut = !reduceMotion
            isCollapsed = startsCollapsed
            DispatchQueue.main.async {
                guard latest != nil else { return }
                withAnimation(LT.Motion.noticeReveal(reduceMotion)) { reveal = 1 }
                withAnimation(LT.Motion.noticeStretch(reduceMotion, opens: true).delay(slides && !reduceMotion ? 0.1 : 0)) {
                    isShut = false
                }
            }
            return
        }
        guard shown.text != new.text else {
            self.shown = new
            return
        }
        setCollapsed(startsCollapsed)
        // 旧字先淡掉，再换字、长短接着变，新字淡入。
        withAnimation(.easeOut(duration: 0.1)) {
            ink = 0
        } completion: {
            guard let latest else { return }
            withAnimation(LT.Motion.noticeResize(reduceMotion)) { self.shown = latest }
            withAnimation(.easeOut(duration: 0.18)) { ink = 1 }
        }
    }
}

private extension CapsuleNotice {
    var isUsage: Bool {
        if case .usage = icon { return true }
        return false
    }
}

// MARK: - 尺寸

/// 一种提示排好以后的样子：每个字多宽、在哪。字一个一个放，才能沿着弧走。
private struct NoticeFace {
    struct Glyph: Identifiable {
        let id: Int
        let text: String
        /// 字的正中，从这一行字的左端量。
        let middle: CGFloat
    }

    struct Line {
        var glyphs: [Glyph] = []
        var width: CGFloat = 0
        var fontSize: CGFloat = 0
        /// 行框的中心比基线高多少。
        var rise: CGFloat = 0

        init() {}

        init(_ text: String, weight: LTFont.HanWeight, fontSize: CGFloat) {
            self.fontSize = fontSize
            let font = UIFont(name: weight.name, size: fontSize) ?? .systemFont(ofSize: fontSize)
            rise = (font.ascender + font.descender) / 2
            for (index, character) in text.enumerated() {
                let string = String(character)
                let advance = (string as NSString).size(withAttributes: [.font: font]).width
                glyphs.append(Glyph(id: index, text: string, middle: width + advance / 2))
                width += advance
            }
        }
    }

    /// 图标：左边距、展开时多大、收成圆时多大、到字的间距。
    struct Icon {
        let inset, open, shut, gap: CGFloat
    }

    static let keyInset: CGFloat = 4
    static let keyPadding: CGFloat = 15
    static let keyGap: CGFloat = 12
    static let trailing: CGFloat = 16
    /// 基线比中线低多少（画板 15 号字 5.04、14 号字 5.1）。
    static let textDrop: CGFloat = 5.04 / 15
    static let keyDrop: CGFloat = 5.1 / 14

    let notice: CapsuleNotice
    let icon: Icon
    let text: Line
    let key: Line
    /// 白键多长，没有就是 0。
    let keyLength: CGFloat
    let length: CGFloat

    init(_ notice: CapsuleNotice, scale: CGFloat, maxLength: CGFloat) {
        self.notice = notice
        icon = switch notice.icon {
        case .usage: Icon(inset: 4, open: 36, shut: 44, gap: 10)
        case .spinner: Icon(inset: 12, open: 22, shut: 26, gap: 8)
        default: Icon(inset: 12, open: 20, shut: 20, gap: 8)
        }
        // 胶囊高度固定，系统字号再大也只放大到 1.2 倍。
        let scale = min(1.2, max(0.85, scale))
        key = notice.actionTitle.map { Line($0, weight: .bold, fontSize: 14 * scale) } ?? Line()
        keyLength = notice.actionTitle == nil ? 0 : key.width + Self.keyPadding * 2
        let around = icon.inset + icon.open + icon.gap + (keyLength > 0 ? Self.keyGap + keyLength + Self.keyInset : Self.trailing)
        let room = max(0, maxLength - around)
        // 服务器原话可能很长：先缩到 0.8，再长就截断，全文在点开的弹窗里。
        var line = Line(notice.text, weight: .medium, fontSize: 15 * scale)
        if line.width > room {
            let fontSize = 15 * scale * max(0.8, room / line.width)
            line = Line(notice.text, weight: .medium, fontSize: fontSize)
            var kept = notice.text
            while line.width > room + 0.5, !kept.isEmpty {
                kept.removeLast()
                line = Line(kept + "…", weight: .medium, fontSize: fontSize)
            }
        }
        text = line
        length = around + line.width
    }
}

// MARK: - 画

/// 每一帧都由五个数算出来：拉开多少、露出多少、全长、字多浓、按下多少。弯多少在 `row` 里。
private struct NoticeArt: View, Animatable {
    /// 0 是 44 的圆，1 全拉开。
    var open: CGFloat
    /// 0 藏在菜单键后面，1 完全出来。
    var reveal: CGFloat
    var length: CGFloat
    var ink: CGFloat
    var press: CGFloat

    let face: NoticeFace
    let row: NoticeRow
    let size: CGSize
    let slides: Bool

    typealias Pair = AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>>
    var animatableData: Pair {
        get { Pair(AnimatablePair(open, reveal), AnimatablePair(length, AnimatablePair(ink, press))) }
        set {
            open = newValue.first.first
            reveal = newValue.first.second
            length = newValue.second.first
            ink = newValue.second.second.first
            press = newValue.second.second.second
        }
    }

    private static let height = NoticeRow.height
    /// 滑到菜单键正后面要走多远：键的直径加中间的空。
    private static let hiding = NoticeRow.height + NoticeRow.gap

    private func clamp(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
    /// 从圆的数到拉开的数。
    private func mix(_ shut: CGFloat, _ wide: CGFloat) -> CGFloat { shut + (wide - shut) * max(0, open) }

    var body: some View {
        let end = row.end + (slides ? Self.hiding * (1 - reveal) : 0)
        let start = end - max(Self.height, mix(Self.height, length))
        let middle = row.spot((start + end) / 2).point
        let shownInk = clamp(ink)
        return ZStack(alignment: .topLeading) {
            glass(start, end)
            icon(start)
                .opacity(shownInk)
            line(start, end)
            key(end)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // 里面每一帧的位置都已经算好，不再各自动一遍。
        .transaction { $0.animation = nil }
        .scaleEffect(1 - 0.03 * press, anchor: UnitPoint(x: middle.x / size.width, y: middle.y / size.height))
        .compositingGroup()
        .opacity(clamp(slides ? reveal * 3 : reveal))
    }

    /// 玻璃底：底下垫页面底色，字幕滚到后面也不透上来；边从左上亮到右下。
    @ViewBuilder private func glass(_ start: CGFloat, _ end: CGFloat) -> some View {
        let band = Path(row.band(from: start, to: end, thickness: Self.height))
        let left = row.spot(start).point, right = row.spot(end).point
        let top = min(left.y, right.y, row.apex.y) - Self.height / 2
        let bottom = max(left.y, right.y) + Self.height / 2
        band.fill(LT.Color.page)
            .shadow(color: .black.opacity(0.3), radius: 9, y: 6)
            .shadow(color: .black.opacity(0.24), radius: 1.5, y: 1)
        band.fill(LinearGradient(colors: [LT.Color.text.opacity(0.22), LT.Color.text.opacity(0.17)],
                                 startPoint: unit(0, top), endPoint: unit(0, bottom)))
        Path(row.band(from: start + 0.375, to: end - 0.375, thickness: Self.height - 0.75))
            .stroke(LinearGradient(stops: [
                .init(color: .white.opacity(0.42), location: 0),
                .init(color: .white.opacity(0.20), location: 0.28),
                .init(color: .white.opacity(0.10), location: 0.58),
                .init(color: .white.opacity(0.30), location: 1),
            ], startPoint: unit(left.x, top), endPoint: unit(right.x, bottom)), lineWidth: 0.75)
            // 用量圈收成圆时，圈本身就是边。
            .opacity(face.notice.isUsage ? clamp(open * 3) : 1)
    }

    private func unit(_ x: CGFloat, _ y: CGFloat) -> UnitPoint {
        UnitPoint(x: x / size.width, y: y / size.height)
    }

    private func icon(_ start: CGFloat) -> some View {
        let side = mix(face.icon.shut, face.icon.open)
        let inset = mix((Self.height - face.icon.shut) / 2, face.icon.inset)
        return Group {
            switch face.notice.icon {
            case .spinner: CapsuleSpinner(size: side)
            case .usage(let percent): UsageMeter(percent: percent, color: face.notice.tone.color, size: side)
            default: CapsuleIcon(icon: face.notice.icon, color: face.notice.tone.color).frame(width: side, height: side)
            }
        }
        .modifier(OnRow(spot: row.spot(start + inset + side / 2)))
    }

    private func line(_ start: CGFloat, _ end: CGFloat) -> some View {
        let from = start + face.icon.inset + face.icon.open + face.icon.gap
        let room = end - mix(NoticeFace.keyInset, face.keyLength > 0 ? 16 + face.keyLength : NoticeFace.trailing)
        let shade = clamp(open * 1.6 - 0.5) * clamp(ink)
        let out = face.text.rise - NoticeFace.textDrop * face.text.fontSize
        return ForEach(face.text.glyphs) { glyph in
            let s = from + glyph.middle
            Text(glyph.text)
                .font(LTFont.hanFixed(face.text.fontSize, .medium))
                .foregroundStyle(LT.Color.text)
                .fixedSize()
                .modifier(OnRow(spot: row.spot(s, out: out)))
                // 还没拉到的地方，字从右边一个个淡出来。
                .opacity(shade * clamp((room - s) / 8 + 0.5))
        }
    }

    @ViewBuilder private func key(_ end: CGFloat) -> some View {
        if face.keyLength > 0 {
            let right = end - NoticeFace.keyInset
            let left = right - face.keyLength
            let out = face.key.rise - NoticeFace.keyDrop * face.key.fontSize
            ZStack(alignment: .topLeading) {
                Path(row.band(from: left, to: right, thickness: Self.height - NoticeFace.keyInset * 2))
                    .fill(LT.Color.primaryButton)
                ForEach(face.key.glyphs) { glyph in
                    Text(glyph.text)
                        .font(LTFont.hanFixed(face.key.fontSize, .bold))
                        .foregroundStyle(LT.Color.onLight)
                        .fixedSize()
                        .modifier(OnRow(spot: row.spot(left + NoticeFace.keyPadding + glyph.middle, out: out)))
                }
            }
            .opacity(clamp(open * 2 - 1) * clamp(ink))
        }
    }
}

/// 放到线上：中心在那一点，朝向跟着线转。
private struct OnRow: ViewModifier {
    let spot: PanelBend.Spot

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(Double(spot.degrees)))
            .position(spot.point)
    }
}

// MARK: - 看手指落在哪

/// 只看不抢：手指一落下、全部抬起时各说一声，别的按键、滚动照常。
private struct TouchWatch: UIViewRepresentable {
    var onDown: (CGPoint) -> Void
    var onUp: () -> Void

    func makeUIView(context: Context) -> WatchView { WatchView() }

    func updateUIView(_ view: WatchView, context: Context) {
        view.watcher.onDown = onDown
        view.watcher.onUp = onUp
    }

    final class WatchView: UIView, UIGestureRecognizerDelegate {
        let watcher = TouchWatcher()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            watcher.host = self
            watcher.delegate = self
            watcher.cancelsTouchesInView = false
            watcher.delaysTouchesBegan = false
            watcher.delaysTouchesEnded = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            watcher.view?.removeGestureRecognizer(watcher)
            window?.addGestureRecognizer(watcher)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

private final class TouchWatcher: UIGestureRecognizer {
    weak var host: UIView?
    var onDown: ((CGPoint) -> Void)?
    var onUp: (() -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { onDown?(touch.location(in: host)) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(event) }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(event) }

    private func finish(_ event: UIEvent) {
        let isDown = event.allTouches?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
        guard !isDown else { return }
        onUp?()
        state = .failed
    }
}

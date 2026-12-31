import SwiftUI
import UIKit
import LiveTransCore

/// 胶囊那几行的画面和手指。每枚是一张画好的图，滑动时只挪位置；坐标是点，底边贴着底栏。
final class CapsuleBand: UIView {
    private let stage: CapsuleStage
    private let content = CALayer()
    /// 面对面右边的渐隐，顺着旁边的圆键弯：一张画好的页面底色盖住，不用遮罩，少一次离屏绘制。
    private let cover = CALayer()
    private var coverScale: CGFloat = 0
    private var rows: [(layer: CALayer, chips: [CALayer])] = []
    /// 切换模式的路上画的那些枚，和 `stage.merge.items` 一一对应。
    private let mix = CALayer()
    private var mixed: [CALayer] = []
    private var pressed: CALayer?
    private var items: [String: CapsuleElement] = [:]

    var scale: CGFloat { max(1, traitCollection.displayScale) }

    init(stage: CapsuleStage) {
        self.stage = stage
        super.init(frame: .zero)
        isMultipleTouchEnabled = false
        backgroundColor = .clear
        layer.addSublayer(content)
        layer.addSublayer(mix)
        cover.isHidden = true
        layer.addSublayer(cover)
        stage.band = self
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(powerChanged), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func powerChanged() {
        DispatchQueue.main.async { [weak self] in self?.stage.powerChanged() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        rebuild()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        place()
    }

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private var flow: CapsuleFlow { stage.flow }
    /// 第一行顶上在这一条里多高。
    private var top: CGFloat { bounds.height - CapsuleStage.clearance - flow.height }

    private func chip(_ spot: CapsuleFlow.Spot) -> CALayer? {
        rows.indices.contains(spot.row) && rows[spot.row].chips.indices.contains(spot.place) ? rows[spot.row].chips[spot.place] : nil
    }

    // MARK: - 摆

    /// `isChanging`：胶囊正露着，有一枚存成了卡。画面当场换好，不空一下；`isSliding`：旁边的滑着靠过来。
    func rebuild(isChanging: Bool = false, isSliding: Bool = false) {
        guard window != nil else { return }
        quietly {
            mixed.forEach { $0.removeFromSuperlayer() }
            mixed = []
        }
        if let merge = stage.merge { return start(merge) }
        let before = isSliding ? rows.map { row in
            row.chips.map { (left: $0.frame.minX + row.layer.transform.m41, width: $0.bounds.width, contents: $0.contents) }
        } : []
        quietly {
            rows.forEach { $0.layer.removeFromSuperlayer() }
            pressed = nil
            rows = flow.rows.indices.map { row in
                let line = CALayer(), start = flow.offset(row)
                let chips = (0..<flow.rows[row].count).map { place in
                    let chip = CALayer(), box = flow.frame(row, place)
                    chip.contentsScale = scale
                    chip.contentsGravity = .center
                    chip.frame = CGRect(x: box.minX - start, y: box.minY, width: box.width, height: box.height)
                    line.addSublayer(chip)
                    return chip
                }
                content.addSublayer(line)
                return (line, chips)
            }
        }
        fill(isInstant: !isChanging)
        place()
        guard isSliding else { return }
        for (row, old) in zip(rows, before) {
            for (place, (chip, was)) in zip(row.chips, old).enumerated() {
                let x = chip.frame.minX + row.layer.transform.m41
                if was.width - chip.bounds.width > 0.5 {
                    let index = rows.firstIndex { $0.layer === row.layer } ?? 0
                    narrow(chip, from: was.width, card: flow.rows[index].card(place))
                } else if let contents = was.contents, !isSame(contents, chip.contents) {
                    let change = CABasicAnimation(keyPath: "contents")
                    change.fromValue = contents
                    change.duration = 0.2
                    chip.add(change, forKey: "contents")
                }
                guard abs(x - was.left) > 0.5 else { continue }
                let slide = CABasicAnimation(keyPath: "transform.translation.x")
                slide.fromValue = was.left - x
                slide.toValue = 0
                slide.duration = 0.3
                slide.timingFunction = Self.closing
                chip.add(slide, forKey: "slide")
            }
        }
    }

    /// 切换模式的路上：每一枚自己挪，不分行。
    private func start(_ merge: CapsuleMerge) {
        pressed = nil
        quietly {
            mixed = merge.items.map { item in
                let chip = CALayer()
                chip.contentsScale = scale
                chip.contentsGravity = .center
                chip.anchorPoint = .zero
                chip.bounds = CGRect(x: 0, y: 0, width: item.width, height: CapsuleFlow.height)
                chip.contents = CapsuleFace.image(stage.capsules[item.card], isOn: item.card == stage.selected, scale: scale).cgImage
                mix.addSublayer(chip)
                return chip
            }
        }
        place()
    }

    private func place(_ merge: CapsuleMerge) {
        let push = stage.push, floor = bounds.height - CapsuleStage.clearance - CapsuleFlow.height
        quietly {
            content.isHidden = true
            mix.isHidden = false
            var highest: CGFloat = 0
            for (chip, item) in zip(mixed, merge.items) {
                let spot = merge.origin(item)
                highest = min(highest, spot.y)
                chip.position = CGPoint(x: spot.x + push, y: floor + spot.y)
            }
            // 渐隐从商标键那里长开，跟着卡一起落下来，正落着的那枚不会只盖住下半截。
            let bloom = CapsuleCover.bloom(stage.keyGrowth())
            cover.isHidden = bloom.depth == 0
            cover.opacity = Float(bloom.depth)
            coverRight(from: floor + highest, height: CapsuleFlow.height - highest, push: push, size: bloom.size)
        }
    }

    private func coverRight(from top: CGFloat, height: CGFloat, push: CGFloat, size: CGFloat = 1) {
        if coverScale != scale { drawCover() }
        // 图只画一张，长到几成大就按几成贴，中间拉长的地方不变。
        cover.contentsScale = scale / size
        let reach = CapsuleCover.reach * size
        let left = CapsuleCover.key(fan: stage.follow.fan, notice: stage.follow.notice, page: flow.page) + push - reach
        cover.frame = CGRect(x: left, y: top - CapsuleFace.spill, width: max(reach + 1, bounds.width - left), height: height + 2 * CapsuleFace.spill)
    }

    /// 最中间那一行和最右边那一列可以拉长：切换模式时几行还没落下来，盖的地方高一些，两头还是圆的。
    private func drawCover() {
        let wide = Int((CapsuleCover.reach * scale).rounded(.up)) + 1, high = Int(((CapsuleFlow.height + 2 * CapsuleFace.spill) * scale).rounded()) | 1
        let ink = 21.0
        var bytes = [UInt8](repeating: 0, count: wide * high * 4)
        for y in 0..<high {
            for x in 0..<wide {
                let alpha = CapsuleCover.alpha(x: (CGFloat(x) + 0.5) / scale - CapsuleCover.reach,
                                               y: (CGFloat(y) + 0.5 - CGFloat(high) / 2) / scale)
                let at = (y * wide + x) * 4, shade = UInt8((ink * alpha).rounded())
                bytes[at] = shade
                bytes[at + 1] = shade
                bytes[at + 2] = shade
                bytes[at + 3] = UInt8((255 * alpha).rounded())
            }
        }
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
        cover.contents = CGImage(width: wide, height: high, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: wide * 4, space: space,
                                 bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data,
                                 decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        coverScale = scale
        cover.contentsCenter = CGRect(x: Double(wide - 1) / Double(wide), y: Double(high / 2) / Double(high),
                                      width: 1 / Double(wide), height: 1 / Double(high))
    }

    private static let closing = CAMediaTimingFunction(controlPoints: 0.3, 0.8, 0.3, 1)

    private func isSame(_ one: Any, _ other: Any?) -> Bool { (one as AnyObject) === (other as AnyObject) }

    /// 存成卡以后加号收起来：底从宽变窄，绿勾跟着收、先淡掉。盖在换好的那张上面演，演完拿走。
    private func narrow(_ chip: CALayer, from width: CGFloat, card: Int) {
        guard stage.capsules.indices.contains(card) else { return }
        let isOn = card == stage.selected, to = chip.bounds.width, height = chip.bounds.height, edge = CapsuleFace.edge(isOn: isOn)
        let plate = CALayer(), face = CALayer(), mark = CALayer(), side = CapsuleFace.button
        func shrink(_ layer: CALayer, from: CGFloat, to: CGFloat) {
            let shrink = CABasicAnimation(keyPath: "bounds.size.width")
            shrink.fromValue = from
            shrink.toValue = to
            shrink.duration = 0.3
            shrink.timingFunction = Self.closing
            layer.add(shrink, forKey: "shrink")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [plate, face, mark] in [plate, face, mark].forEach { $0.removeFromSuperlayer() } }
        for layer in [plate, mark] {
            layer.anchorPoint = CGPoint(x: 0, y: 0.5)
            layer.position = CGPoint(x: 0, y: height / 2)
        }
        plate.bounds = CGRect(x: 0, y: 0, width: to, height: height)
        plate.cornerRadius = height / 2
        plate.backgroundColor = CapsuleFace.plate(isOn: isOn).cgColor
        plate.borderWidth = edge.width
        plate.borderColor = edge.color.cgColor
        face.frame = chip.bounds
        face.contentsScale = scale
        face.contentsGravity = .center
        face.contents = CapsuleFace.image(stage.capsules[card], isOn: isOn, scale: scale, isBare: true).cgImage
        mark.position.x = CapsuleFace.buttonFrame(width: width).minX
        mark.bounds = CGRect(x: 0, y: 0, width: 0, height: side)
        mark.contents = CapsuleFace.doneMark(scale: scale).cgImage
        mark.contentsGravity = .center
        mark.contentsScale = scale
        mark.cornerRadius = side / 2
        mark.masksToBounds = true
        mark.opacity = 0
        [plate, face, mark].forEach(chip.addSublayer)
        shrink(plate, from: width, to: to)
        shrink(mark, from: side, to: 0)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.2
        mark.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    /// 把画好的图放上去。还没画好的先空着，画好会再来一次。
    func fill(isInstant: Bool = false) {
        let capsules = stage.capsules
        quietly {
            for row in rows.indices {
                for (place, chip) in rows[row].chips.enumerated() {
                    let card = flow.rows[row].card(place)
                    guard capsules.indices.contains(card) else { continue }
                    let isOn = card == stage.selected
                    guard let image = CapsuleFace.ready(capsules[card], isOn: isOn, scale: scale)
                        ?? (isInstant && LaunchScreen.name == nil ? nil : CapsuleFace.image(capsules[card], isOn: isOn, scale: scale)) else { continue }
                    chip.contents = image.cgImage
                }
            }
        }
    }

    /// 选中的换了一枚：底色淡过去。
    func highlight(from before: Int?, to after: Int?) {
        for row in rows.indices {
            for (place, chip) in rows[row].chips.enumerated() {
                let card = flow.rows[row].card(place)
                guard card == before || card == after, stage.capsules.indices.contains(card) else { continue }
                let next = CapsuleFace.image(stage.capsules[card], isOn: card == after, scale: scale).cgImage
                let change = CABasicAnimation(keyPath: "contents")
                change.fromValue = chip.contents
                change.toValue = next
                change.duration = 0.26
                chip.add(change, forKey: "contents")
                quietly { chip.contents = next }
            }
        }
    }

    /// 挪到这一刻的位置。
    func place() {
        guard bounds.height > 0 else { return }
        if let merge = stage.merge { return place(merge) }
        let outs = stage.dash.outs, exit = stage.exit, push = flow.isFace ? stage.push : 0
        quietly {
            let fan = flow.isFace ? min(1, max(0, stage.follow.fan)) : 0
            content.transform = CATransform3DMakeTranslation(push, top, 0)
            content.opacity = Float(1 - 0.65 * fan)
            content.isHidden = stage.dash.isGone || stage.retreat.isGone
            mix.isHidden = true
            for row in rows.indices where flow.rows.indices.contains(row) {
                rows[row].layer.transform = CATransform3DMakeTranslation(flow.offset(row), 0, 0)
                guard let exit, outs.indices.contains(row) else { continue }
                for (place, chip) in rows[row].chips.enumerated() {
                    let shift = exit.shift(.init(row: row, place: place, card: flow.rows[row].card(place)), out: outs[row])
                    chip.transform = CATransform3DMakeTranslation(shift, 0, 0)
                }
            }
            cover.isHidden = !flow.isFace || rows.isEmpty || content.isHidden
            guard !cover.isHidden else { return }
            cover.opacity = 1
            coverRight(from: top, height: flow.height, push: push)
        }
    }

    // MARK: - 让开、回来

    func hide(_ spot: CapsuleFlow.Spot) { quietly { chip(spot)?.isHidden = true } }
    func show(_ spot: CapsuleFlow.Spot) { quietly { chip(spot)?.isHidden = false } }

    /// 原来就在屏幕外的先藏起来，免得跟着冲进来。
    func hideUnseen() {
        guard let exit = stage.exit else { return }
        quietly {
            for row in rows.indices where flow.rows.indices.contains(row) {
                for (place, chip) in rows[row].chips.enumerated() {
                    let spot = CapsuleFlow.Spot(row: row, place: place, card: flow.rows[row].card(place))
                    chip.isHidden = exit.sides[spot] == nil || exit.sides[spot] == 0 && stage.hero != nil
                }
            }
        }
    }

    func showAll(except hidden: CapsuleFlow.Spot?) {
        quietly {
            for row in rows {
                for chip in row.chips {
                    chip.isHidden = false
                    chip.transform = CATransform3DIdentity
                }
            }
            if let hidden { chip(hidden)?.isHidden = true }
        }
    }

    /// 减弱动态效果：只淡入淡出。
    func fadeIn() {
        fill()
        place()
        showAll(except: nil)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.2
        layer.add(fade, forKey: "fade")
    }

    /// 真的马上收走，留一张影子淡掉。
    func fadeOut() {
        guard let ghost = snapshotView(afterScreenUpdates: false) else { return }
        ghost.isUserInteractionEnabled = false
        addSubview(ghost)
        UIView.animate(withDuration: 0.2, animations: { ghost.alpha = 0 }, completion: { _ in ghost.removeFromSuperview() })
    }

    func press(_ spot: CapsuleFlow.Spot?) {
        let next = spot.flatMap(chip)
        guard next !== pressed else { return }
        func swell(_ chip: CALayer, to size: CGFloat) {
            let press = CABasicAnimation(keyPath: "transform.scale")
            press.fromValue = chip.presentation()?.value(forKeyPath: "transform.scale") ?? 1
            press.toValue = size
            press.duration = 0.2
            press.timingFunction = CAMediaTimingFunction(name: .default)
            chip.add(press, forKey: "press")
            quietly { chip.transform = CATransform3DMakeScale(size, size, 1) }
        }
        if let pressed { swell(pressed, to: 1) }
        if let next, !UIAccessibility.isReduceMotionEnabled { swell(next, to: 0.97) }
        pressed = next
    }

    // MARK: - 自己流

    /// 匀速的循环动画，由系统合成器播，App 这边什么都不用算。
    func stream(from start: CFTimeInterval) {
        for row in rows.indices where flow.rows.indices.contains(row) {
            let period = flow.rows[row].period, pace = flow.pace(row), offset = flow.offset(row)
            let line = rows[row].layer
            let stream = CABasicAnimation(keyPath: "transform.translation.x")
            // 整排一直在 −period…0 之间，左右都不会露出缺口。
            stream.fromValue = pace < 0 ? 0 : -period
            stream.toValue = pace < 0 ? -period : 0
            stream.duration = Double(period / abs(pace))
            stream.repeatCount = .infinity
            stream.beginTime = line.convertTime(start, from: nil)
            stream.timeOffset = Double((pace < 0 ? -offset : offset + period) / abs(pace))
            stream.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            line.add(stream, forKey: "flow")
        }
    }

    func stopFlow() { rows.forEach { $0.layer.removeAnimation(forKey: "flow") } }

    // MARK: - 手指

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard point.y >= top - 4, point.y <= bounds.height, point.x >= 0, stage.isTouchable(at: CGPoint(x: point.x, y: point.y - top)) else { return false }
        return point.x <= (flow.isFace ? stage.edge + stage.push : bounds.width)
    }

    private func spot(_ touch: UITouch) -> CGPoint {
        let point = touch.location(in: self)
        return CGPoint(x: point.x, y: point.y - top)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { stage.touchDown(spot(touch), at: touch.timestamp) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        #if DEBUG
        // 只给界面测试用：手机忙的时候，整个滑动可能只在松手里才有。光让 App 卡住，系统不一定这样送。
        if UserDefaults.standard.bool(forKey: "LTLateMoves") { return }
        #endif
        if let touch = touches.first { stage.touchMoved(spot(touch), at: touch.timestamp) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { stage.touchUp(spot(touch), at: touch.timestamp, isCancelled: false) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { stage.touchUp(spot(touch), at: touch.timestamp, isCancelled: true) }
    }

    // MARK: - 旁白

    /// 每张卡只读一次，重复排的那几遍不读。
    override var accessibilityElements: [Any]? {
        get {
            guard stage.isHome, !stage.retreat.isGone, !stage.isPushedOut else { return [] }
            let flow = stage.flowNow, push = flow.isFace ? stage.push : 0
            var all: [CapsuleElement] = []
            for (index, capsule) in stage.capsules.enumerated() {
                let spot = flow.shown(index)
                let frame = spot.map { flow.frame($0.row, $0.place).offsetBy(dx: push, dy: top) } ?? CGRect(x: 0, y: top, width: 44, height: 44)
                let id = "capsule.\(capsule.pair.sourceLanguage)-\(capsule.pair.targetLanguage)"
                let item = element(id)
                item.accessibilityLabel = capsule.title
                item.accessibilityHint = capsule.isUsable ? "" : "未开通"
                item.accessibilityTraits = index == stage.selected ? [.button, .selected] : capsule.isUsable ? .button : [.button, .notEnabled]
                item.accessibilityFrameInContainerSpace = frame
                item.onActivate = { [stage] in stage.select(index) }
                item.onFocus = { [stage] in stage.show(index) }
                all.append(item)
                guard capsule.canSave, spot != nil else { continue }
                let save = element("capsule.save")
                save.accessibilityLabel = "把\(capsule.title)存成翻译卡"
                save.accessibilityTraits = .button
                save.accessibilityFrameInContainerSpace = CapsuleFace.buttonFrame(width: frame.width).offsetBy(dx: frame.minX, dy: frame.minY)
                save.onActivate = { [stage] in stage.onSave() }
                all.append(save)
            }
            return all
        }
        set {}
    }

    private func element(_ id: String) -> CapsuleElement {
        if let kept = items[id] { return kept }
        let item = CapsuleElement(accessibilityContainer: self)
        item.accessibilityIdentifier = id
        items[id] = item
        return item
    }
}

private final class CapsuleElement: UIAccessibilityElement {
    var onActivate: () -> Void = {}
    var onFocus: () -> Void = {}

    override func accessibilityActivate() -> Bool {
        onActivate()
        return true
    }

    override func accessibilityElementDidBecomeFocused() { onFocus() }
}

struct CapsuleLayer: UIViewRepresentable {
    let stage: CapsuleStage

    func makeUIView(context: Context) -> CapsuleBand { CapsuleBand(stage: stage) }
    func updateUIView(_ view: CapsuleBand, context: Context) {}
}

/// 选中的那枚跟着面板走：面板上来，它缩小、落到转盘指针上，变成那个语言名；面板下去，再长回胶囊。
struct CapsuleFlight: View {
    let stage: CapsuleStage
    let progress: CGFloat
    let language: DialLanguage
    let size: CGSize
    let unit: CGFloat

    var body: some View {
        if let hero = stage.hero, stage.coversPill {
            let u = min(1, max(0, progress / 0.82)), e = u * u * (3 - 2 * u)
            let pill = CGSize(width: (LanguageDial.NameTrack.label(language).length + 2 * NameBelt.pillPadding) * unit, height: NameBelt.pillHeight * unit)
            let bar = size.height - (FaceToFaceLayout.pageHeight - PanelBend.flatTop) * unit
            let from = CGPoint(x: hero.frame.midX, y: bar - CapsuleStage.bandHeight + hero.frame.midY)
            let to = CGPoint(x: DialLayout.namePill.x * unit, y: size.height - (FaceToFaceLayout.pageHeight - NameBelt.pillY(PanelBend(progress))) * unit)
            let width = mix(hero.frame.width, pill.width, e), height = mix(hero.frame.height, pill.height, e)
            ZStack {
                Capsule().fill(Color(red: mix(74, 195, e) / 255, green: mix(74, 194, e) / 255, blue: mix(71, 183, e) / 255))
                // 边：存过的渐渐没了，没存的虚线一直跟到指针上。
                if hero.isLoose {
                    Capsule().strokeBorder(.white.opacity(0.62), style: StrokeStyle(lineWidth: 1, dash: CapsuleFace.dash))
                } else {
                    Capsule().strokeBorder(.white.opacity(0.42 * Double(1 - e)), lineWidth: 1)
                }
                Image(uiImage: hero.image)
                    .scaleEffect(mix(1, 0.6, e))
                    .opacity(1 - Double(min(1, e / 0.45)))
                Text(language.displayName)
                    .font(LTFont.hanFixed(LanguageDial.nameSize * unit, .bold))
                    .foregroundStyle(LT.Color.onLight)
                    .fixedSize()
                    .opacity(Double(min(1, max(0, (e - 0.4) / 0.35))))
            }
            .frame(width: width, height: height)
            .clipShape(HandClip(spill: CapsuleFace.spill * (1 - e)))
            .position(x: mix(from.x, to.x, e), y: mix(from.y, to.y, e))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func mix(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat { a + (b - a) * x }
}

/// 胶囊的形状，左上让出探出去的那张小卡；落到指针上时收齐。
private struct HandClip: Shape {
    let spill: CGFloat

    func path(in rect: CGRect) -> Path {
        let capsule = Path(roundedRect: rect, cornerRadius: rect.height / 2)
        guard spill > 0 else { return capsule }
        return capsule.union(Path(CGRect(x: rect.minX + 6, y: rect.minY - spill, width: min(64, rect.width / 2), height: rect.height / 2 + spill)))
    }
}

/// 胶囊正落在指针上：转盘自己的圆牌先藏起来，不叠两枚。
struct PillGivesWay: ViewModifier {
    @Environment(\.capsuleStage) private var stage

    func body(content: Content) -> some View { content.opacity(stage?.coversPill == true ? 0 : 1) }
}

extension EnvironmentValues {
    @Entry var capsuleStage: CapsuleStage?
}

/// 只有这一小块每帧去看小键、消息和转盘走到哪了，整页不跟着重算。
struct CapsuleFollower: View {
    let stage: CapsuleStage
    let keys: KeyStage
    let notices: NoticeStage
    let menu: MenuStage
    let spin: DialSpin
    let isFace: Bool
    /// 转盘上正选着的那一种。
    let language: DialLanguage
    let width: CGFloat
    let inset: CGFloat
    /// 1pt 画板长度在屏幕上的长度。
    let unit: CGFloat

    /// 专注时「×」在底栏左边，不从那一行上面过，不用退。
    private var retreat: CapsuleStage.Retreat {
        isFace && !keys.isFocused ? .init(share: menu.flow.share, unit: unit) : .init()
    }

    private var follow: CapsuleStage.Follow {
        guard isFace, !keys.isFocused else { return .init() }
        let motion = notices.motion, key = NoticeRow.height
        let out = motion.room, reach = key + (motion.length - key) * max(0, motion.open)
        let right = width - inset - (key + NoticeRow.gap) * out
        return .init(fan: max(0, keys.fan.out(.menu), 2 * keys.fan.out(.record)), notice: out + motion.sideRoom, left: out > 0.001 && motion.open > 0.001 ? right - reach : nil,
                     isOpen: notices.notice != nil && !notices.isCircle && motion.open > 0.03)
    }

    /// 转盘可以转过一圈，按一圈以内的算。
    private var isOnPointer: Bool {
        let turn = CGFloat(DialLanguage.dialOrder.count)
        let away = (spin.index - CGFloat(DialLanguage.index(of: language))).truncatingRemainder(dividingBy: turn)
        return min(abs(away), turn - abs(away)) < 0.01
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: follow, initial: true) { _, next in stage.track(next) }
            .onChange(of: retreat, initial: true) { _, next in stage.retreat(to: next) }
            .onChange(of: isOnPointer, initial: true) { _, isOn in stage.setOnPointer(isOn) }
            .accessibilityHidden(true)
    }
}

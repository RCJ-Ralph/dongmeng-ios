import SwiftUI
import LiveTransCore

/// 设置里的「自定义」（画板「自定义」，2026-12-27 做进 App）：打开 App 时进入哪种翻译，和常用的翻译卡。
/// 整屏一页，顶栏自己画（2026-12-28 Ralph）；「添加翻译卡」还是弹窗：小窗往上长，长出一块带拖动条的弹窗。
/// 改了马上生效、存在手机里，登录着就同步到云端；主页的胶囊跟着变。
struct CustomPage: View {
    let store: PreferencesStore
    /// 截图用：一进来窗口就开着。
    var isAdding = false

    @ObservedObject private var supported = SupportedLanguagesStore.app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var wheels: AddWheels?
    /// 窗口开了多少：0 是接在卡叠下面的小窗，1 占满。
    @State private var open: CGFloat = 0
    /// 轮子展开了多少，比窗口慢半拍。
    @State private var late: CGFloat = 0
    /// 卡叠往下拖过了头，窗口让出来多少。
    @State private var push: CGFloat = 0
    @State private var pullStart: CGFloat?
    /// 从收着到打开，窗口一共走多高。
    @State private var pullHeight: CGFloat = 1
    @State private var isSaving = false
    @State private var isDragging = false
    @State private var saveTicks = 0
    /// 满 12 张时点 ＋：底下那行字亮一下。
    @State private var fullTicks = 0
    @State private var isFullLit = false
    /// 页面滚到哪了，只在打开窗口那一刻看一眼，不跟着刷新。
    @State private var scroll = Scroll()

    private final class Scroll { var y: CGFloat = 0 }

    /// 393 画板上，从顶栏底下量：卡叠从哪开始。
    private static let deckTop: CGFloat = 43.6 + 206 + 43.6
    /// 顶栏多高：键的中心和存档、项目几页一样离安全区顶 23，标题正中到内容 27.2。
    static let head: CGFloat = 23 + 27.2
    private static let space = "custom.page"

    private var pairs: [CardPair] { store.current.languagePairs.filter { $0.languages != nil } }
    private var isFull: Bool { store.current.isFull }
    private var isExpanded: Bool { open > 0.5 }

    var body: some View {
        GeometryReader { proxy in
            let u = proxy.size.width / 393
            ScrollViewReader { reader in
                ScrollView(.vertical, showsIndicators: false) {
                    content(u, size: proxy.size, safe: proxy.safeAreaInsets)
                        .frame(width: proxy.size.width, alignment: .topLeading)
                        .background(GeometryReader { page in
                            Color.clear.onChange(of: page.frame(in: .named(Self.space)).minY, initial: true) { _, y in scroll.y = Self.head - y }
                        })
                }
                .scrollDisabled(isExpanded || isDragging)
                .onChange(of: fullTicks) { _, _ in
                    if reduceMotion {
                        PageFade.cross()
                        reader.scrollTo("custom.end", anchor: .bottom)
                    } else {
                        withAnimation(.easeOut(duration: 0.42)) { reader.scrollTo("custom.end", anchor: .bottom) }
                    }
                }
            }
            .edgeHeader(EdgeLine(y: ArchiveTopBarMetrics.topPadding + ArchiveTopBarMetrics.key, unit: u), shade: isExpanded ? 0 : 1) {
                CustomHeader(isFull: isFull, onBack: { dismiss() }, onAdd: add)
                    .opacity(isExpanded ? 0 : 1)
                    .animation(LT.Motion.quick, value: isExpanded)
                    .allowsHitTesting(!isExpanded)
                    .accessibilityHidden(isExpanded)
            }
            // 弹窗顶上那一条：拖动条、✕、标题、✓，跟着弹窗的上沿走。
            .overlay(alignment: .top) {
                Springing(value: open) { open in
                    // 手还按着时一直留着：拿掉的话收不到松手。
                    if open > 0.02 || pullStart != nil {
                        AddPopupHeader(canSave: note == nil && wheels != nil, onClose: { show(false) }, onSave: save,
                                       onPull: { pull($0, over: travel(u)) }, onRelease: release)
                            .offset(y: Self.head + windowTop(open, u) - scroll.y - AddPopup.head * AddWindow.clamp(open))
                            .opacity(Double(AddWindow.clamp((open - 0.35) / 0.4)))
                            .allowsHitTesting(isExpanded || pullStart != nil)
                    }
                }
            }
            .environment(\.settingsUnit, u)
            .coordinateSpace(name: Self.space)
        }
        .background(LT.Color.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        // 弹窗开着时左上角是 ✕：从左边划不会连整页一起退掉。
        .onChange(of: isExpanded, initial: true) { _, isExpanded in SwipeBack.isPaused = isExpanded }
        .onDisappear { SwipeBack.isPaused = false }
        // 窗口开着时，别的手机加的那张到了，正好满：和自己加满一样，窗口收起来、隐藏，留最底下那行小字。
        .onChange(of: isFull) { _, isFull in
            if isFull, isExpanded, !isSaving { show(false) }
        }
        .feel(.saved, trigger: saveTicks)
        .task { await warmUp() }
        .onAppear {
            if wheels == nil { wheels = AddWheels(pairs: pairs) { [supported] in supported.source == .fixed || $0.isEnabled(in: supported.enabledCodes) } }
            if isAdding { (open, late) = (1, 1) }
        }
        .task(id: fullTicks) {
            guard fullTicks > 0 else { return }
            withAnimation(LT.Motion.appear) { isFullLit = true }
            try? await Task.sleep(for: .seconds(1.1))
            // 又点了一下 ＋：刚亮起来的那次自己会关。
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.5)) { isFullLit = false }
        }
    }

    /// 卡面图先在后台解好，滑动时不现解。
    private func warmUp() async {
        let languages = pairs.map(CardArt.language)
        await Task.detached(priority: .utility) { for language in languages { _ = CardArt.full(language) } }.value
    }

    // MARK: - 页面

    /// 窗口顶边在页面里的高度：收着时接在卡叠下面，占满时停在弹窗顶上那一条底下。
    private func windowTop(_ open: CGFloat, _ u: CGFloat) -> CGFloat {
        AddWindow.mix((Self.deckTop + CardDeck.y(pairs.count) + push) * u, scroll.y + AddPopup.head - Self.head, open)
    }

    /// 从收着到占满，窗口往上走多远。
    private func travel(_ u: CGFloat) -> CGFloat {
        (Self.deckTop + CardDeck.y(pairs.count)) * u - scroll.y - AddPopup.head + Self.head
    }

    private func content(_ u: CGFloat, size: CGSize, safe: EdgeInsets) -> some View {
        let full = (size.height + safe.bottom - AddPopup.head) / u - 8
        let rest = Self.deckTop + CardDeck.y(pairs.count)
        let length = isFull ? rest + 116 + 60 : rest + AddWindow.smallHeight + 24
        return ZStack(alignment: .topLeading) {
            Springing(value: open) { open in
                // 窗口往上长的时候，页面跟着它一起上去、淡掉。
                page(u).opacity(Double(AddWindow.clamp(1 - open * 1.5)))
                    .offset(y: -open * travel(u))
            }
            .allowsHitTesting(open < 0.3)
            .accessibilityHidden(isExpanded)
            Springing(value: open) { open in
                ZStack(alignment: .topLeading) {
                    AddPopup(open: open, unit: u, screen: size.height + safe.top + safe.bottom)
                        .offset(y: scroll.y - Self.head - safe.top)
                    AddPopup.Sheet(open: open, unit: u, height: size.height + safe.bottom)
                        .offset(y: windowTop(open, u) - AddPopup.head * AddWindow.clamp(open))
                }
            }
            if !isFull || isExpanded || isSaving, let wheels {
                Springing(value: late) { late in
                    Springing(value: open) { open in
                        AddWindow(open: open, late: late, wheels: wheels, fullHeight: full, note: note, isSaving: isSaving,
                                  onOpen: { show(true) }, onPull: { pull($0, over: travel(u)) }, onRelease: release)
                            .offset(x: AddWindow.inset(open) * u, y: windowTop(open, u))
                    }
                }
                .transition(.offset(y: 36 * u).combined(with: .opacity))
            }
        }
        .frame(width: size.width, height: max(length * u, size.height - Self.head), alignment: .topLeading)
        .animation(reduceMotion ? LT.Motion.quick : .interpolatingSpring(stiffness: 230, damping: 30), value: pairs.count)
        .overlay(alignment: .bottom) { Color.clear.frame(height: 1).id("custom.end") }
    }

    private func page(_ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "打开 App 时进入") {
                ModePictures(mode: store.current.startMode) { mode in store.edit { $0.startMode = mode } }
            }
            Text("翻译卡")
                .font(LTFont.hanFixed(SettingsMetrics.header * u, .bold))
                .foregroundStyle(LT.Color.secondary)
                .frame(height: SettingsMetrics.header * 1.2 * u, alignment: .leading)
                .padding(.leading, (SettingsMetrics.margin + SettingsMetrics.iconX) * u)
                .padding(.top, SettingsMetrics.headerTop * u)
                .padding(.bottom, SettingsMetrics.headerGap * u)
                .accessibilityAddTraits(.isHeader)
                .edgeBlurred()
            CardDeck(pairs: pairs, hasWindow: !isFull,
                     onArrange: { order in store.edit { $0.arrange(order) } },
                     onRemove: { pair in store.edit { _ = $0.remove(pair) } },
                     isBusy: $isDragging, push: $push)
                .padding(.leading, SettingsMetrics.margin * u)
            if isFull {
                HStack(spacing: 5 * u) {
                    FigmaIcon.Stroke(draws: ["M21.5 12C21.5 17.247 17.247 21.5 12 21.5C6.753 21.5 2.5 17.247 2.5 12C2.5 6.753 6.753 2.5 12 2.5C17.247 2.5 21.5 6.753 21.5 12Z", "M12 7L12 13", "M12 16.8L12 16.9"],
                                     viewBox: CGSize(width: 24, height: 24), stroke: 2, color: isFullLit ? LT.Color.fullLit : LT.Color.fullNote)
                        .frame(width: 13 * u, height: 13 * u)
                    Text(Self.fullNote)
                        .font(LTFont.hanFixed(13 * u))
                }
                .foregroundStyle(isFullLit ? LT.Color.fullLit : LT.Color.fullNote)
                .frame(maxWidth: .infinity)
                .padding(.top, 16 * u)
                .transition(.opacity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("custom.full")
            }
        }
    }

    // MARK: - 添加

    /// 不能打勾的原因。
    private var note: String? {
        guard let wheels else { return nil }
        if store.current.contains(wheels.pair) { return "已创建" }
        return wheels.canUse ? nil : "这种语言还没开通"
    }

    fileprivate static let fullNote = "最多 \(TranslationPreferences.limit) 张，左滑删掉一张再加"

    private var spring: Animation { reduceMotion ? LT.Motion.quick : .interpolatingSpring(stiffness: 230, damping: 27) }

    /// 画板上轮子用一根软弹簧（150/19）追着窗口走，合起来和这一根差不到 3%。
    private var trailing: Animation { reduceMotion ? spring : .interpolatingSpring(stiffness: 70, damping: 13).delay(0.06) }

    private func add() {
        if isFull {
            fullTicks += 1
            AccessibilityNotification.Announcement(Self.fullNote).post()
        } else {
            show(true)
        }
    }

    /// `speed`：手指松开时窗口正以多快在打开，每秒走多少份。
    private func show(_ isOpen: Bool, speed: CGFloat = 0) {
        if isOpen {
            isSaving = false
            wheels?.refresh(pairs)
        }
        let end: CGFloat = isOpen ? 1 : 0
        // 快到头了还甩得很快，不封顶会冲过头再弹回来。
        let flung = max(-15, min(15, Fling.initialVelocity(from: open, to: end, speed: speed)))
        withAnimation(reduceMotion || flung == 0 ? spring : .interpolatingSpring(stiffness: 230, damping: 27, initialVelocity: flung)) { open = end }
        withAnimation(trailing) { late = end }
    }

    private func save() {
        guard note == nil, let pair = wheels?.pair, !isFull else { return }
        saveTicks += 1
        isSaving = true
        store.edit { _ = $0.add(pair) }
        withAnimation(spring) { open = 0 }
        withAnimation(trailing) { late = 0 }
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            // 满 12 张了：窗口往下滑走，换成底下那行小字。
            withAnimation(LT.Motion.appear) { isSaving = false }
        }
    }

    private func pull(_ distance: CGFloat, over height: CGFloat) {
        if pullStart == nil { pullStart = open }
        pullHeight = max(1, height)
        let next = (pullStart ?? 1) - distance / max(1, height)
        open = next > 1 ? 1 + (next - 1) * 0.12 : max(0, next)
        withAnimation(reduceMotion ? nil : .interpolatingSpring(stiffness: 150, damping: 19)) { late = open }
    }

    private func release(_ speed: CGFloat) {
        guard pullStart != nil else { return }
        pullStart = nil
        // 拉过了头时窗口只跟十分之一，速度也一样。
        let pace = -max(-3000, min(3000, speed)) / pullHeight * (open > 1 ? 0.12 : 1)
        show(!isFull && speed < 500 && (open > 0.6 || speed < -500), speed: pace)
    }
}

extension LT.Color {
    static let fullLit = Color(hex: 0xAEACA4)
    static let fullNote = Color(hex: 0x75736C)
}

/// 弹窗的底：窗口往上长时，先是后面整页压黑，再从窗口背后长出一块带圆角的面板，占满时和系统弹窗一样停在状态栏底下。
private struct AddPopup: View {
    let open: CGFloat
    let unit: CGFloat
    /// 整块屏幕多高。
    let screen: CGFloat

    /// 弹窗上沿到里面那块窗口：键的中心离上沿 37，和设置弹窗一样，再加标题到窗口的 31.5。
    static let head: CGFloat = 68.5
    static let keyCenter: CGFloat = 37

    var body: some View {
        Color.black.opacity(0.72 * Double(AddWindow.clamp(open)))
            .frame(width: 393 * unit, height: screen)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    struct Sheet: View {
        let open: CGFloat
        let unit: CGFloat
        let height: CGFloat

        var body: some View {
            let e = AddWindow.clamp(open), inset = AddWindow.mix(16, 0, e) * unit
            UnevenRoundedRectangle(topLeadingRadius: AddWindow.mix(26, 38, e) * unit, topTrailingRadius: AddWindow.mix(26, 38, e) * unit, style: .continuous)
                .fill(LT.Color.page)
                .frame(width: 393 * unit - 2 * inset, height: height)
                .offset(x: inset)
                // 收着时藏在小窗背后，一动就在。
                .opacity(Double(AddWindow.clamp(open * 8)))
                .allowsHitTesting(open > 0.5)
                .accessibilityHidden(true)
        }
    }
}

/// 整页的顶栏：返回、标题、＋。
private struct CustomHeader: View {
    let isFull: Bool
    let onBack: () -> Void
    let onAdd: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            HeaderTitle(text: "自定义")
            HStack {
                CircleKey(label: "返回", id: "settings.back", action: onBack) {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(LT.Color.text)
                }
                Spacer()
                CircleKey(label: "添加翻译卡", id: "custom.add", action: onAdd) { CircleKey<AnyView>.icon(["M5 12L19 12", "M12 5L12 19"], 2.267) }
                    .opacity(isFull ? 0.32 : 1)
                    .accessibilityValue(isFull ? CustomPage.fullNote : "")
            }
            .padding(.horizontal, ArchiveTopBarMetrics.inset)
        }
        .padding(.top, ArchiveTopBarMetrics.topPadding)
        .frame(height: CustomPage.head, alignment: .top)
    }
}

/// 弹窗顶上：拖动条、✕、标题、✓。按住这一条往下拉，和按住窗口上半截一样。
private struct AddPopupHeader: View {
    let canSave: Bool
    let onClose: () -> Void
    let onSave: () -> Void
    let onPull: (CGFloat) -> Void
    let onRelease: (CGFloat) -> Void
    @GestureState private var isPulling = false

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .updating($isPulling) { _, pulling, _ in pulling = true }
                    .onChanged { onPull($0.translation.height) }
                    .onEnded { onRelease($0.velocity.height) })
                .onChange(of: isPulling) { _, isPulling in
                    if !isPulling { afterCancel { if !self.isPulling { onRelease(0) } } }
                }
                .accessibilityHidden(true)
            Capsule().fill(Color(white: 0.36)).frame(width: 36, height: 5).padding(.top, 5)
                .allowsHitTesting(false).accessibilityHidden(true)
            ZStack(alignment: .top) {
                HeaderTitle(text: "添加翻译卡")
                HStack {
                    CircleKey(label: "关闭", id: "custom.cancel", action: onClose) { CircleKey<AnyView>.icon(["M18 6L6 18", "M6 6L18 18"], 2) }
                    Spacer()
                    saveKey
                }
                .padding(.horizontal, ArchiveTopBarMetrics.inset)
            }
            .padding(.top, AddPopup.keyCenter - ArchiveTopBarMetrics.key / 2)
        }
        .frame(height: AddPopup.head, alignment: .top)
    }

    private var saveKey: some View {
        Button(action: onSave) {
            FigmaIcon.Stroke(draws: ["M20 6L9 17L4 12"], viewBox: CGSize(width: 24, height: 24), stroke: 2.28, color: LT.Color.onLight)
                .frame(width: 20, height: 20)
                .frame(width: 44, height: 44)
                .background(Circle().fill(LT.Color.text))
                .contentShape(Circle())
        }
        .buttonStyle(StatsPressStyle())
        .opacity(canSave ? 1 : 0.35)
        .disabled(!canSave)
        .accessibilityLabel("存成翻译卡")
        .accessibilityIdentifier("custom.save")
    }
}

private struct HeaderTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(LTFont.hanFixed(17, .bold))
            .foregroundStyle(LT.Color.text)
            .frame(height: ArchiveTopBarMetrics.key)
            .allowsHitTesting(false)
            .accessibilityAddTraits(.isHeader)
    }
}

/// 44 的圆键：圆底照画板自己画，和存档、项目页的一样。
private struct CircleKey<Icon: View>: View {
    let label: String
    let id: String
    let action: () -> Void
    @ViewBuilder let icon: Icon

    /// 画板的 ✕ 和 ＋：18 见方，线粗 1.5 和 1.7。
    static func icon(_ draws: [String], _ stroke: CGFloat) -> some View {
        FigmaIcon.Stroke(draws: draws, viewBox: CGSize(width: 24, height: 24), stroke: stroke, color: LT.Color.text).frame(width: 18, height: 18)
    }

    var body: some View {
        Button(action: action) {
            icon
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color(red: 1, green: 1, blue: 250 / 255).opacity(0.176)))
                .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.75))
                .contentShape(Circle())
        }
        .buttonStyle(StatsPressStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

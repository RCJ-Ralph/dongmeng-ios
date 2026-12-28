import SwiftUI
import LiveTransCore

/// 设置里的「自定义」（画板「自定义」，2026-12-27 做进 App）：打开 App 时进入哪种翻译，和常用的翻译卡。
/// 改了马上生效、存在手机里，登录着就同步到云端；主页的胶囊跟着变。
struct CustomPage: View {
    let store: PreferencesStore
    /// 截图用：一进来窗口就开着。
    var isAdding = false

    @ObservedObject private var supported = SupportedLanguagesStore.app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    /// 393 画板上，从导航栏底下量：卡叠从哪开始。
    private static let deckTop: CGFloat = 43.6 + 206 + 43.6
    private static let topGap: CGFloat = 4.3
    /// 系统导航栏底下到画板上内容起点差多少（见 `SettingsMetrics.lift`），标题行也差 1.3。
    private static let lift = SettingsMetrics.lift - 1.3
    private static let space = "custom.page"

    private var pairs: [CardPair] { store.current.languagePairs.filter { $0.languages != nil } }
    private var isFull: Bool { store.current.isFull }
    private var isExpanded: Bool { open > 0.5 }

    var body: some View {
        GeometryReader { proxy in
            let u = proxy.size.width / 393
            ScrollViewReader { reader in
                ScrollView(.vertical, showsIndicators: false) {
                    content(u, size: proxy.size, bottom: proxy.safeAreaInsets.bottom)
                        .frame(width: proxy.size.width, alignment: .topLeading)
                        .offset(y: Self.lift)
                        .background(GeometryReader { page in
                            Color.clear.onChange(of: page.frame(in: .named(Self.space)).minY, initial: true) { _, y in scroll.y = -y }
                        })
                }
                .coordinateSpace(name: Self.space)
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
            .environment(\.settingsUnit, u)
            .edgeBar(u, isShaded: !isExpanded)
        }
        .background(LT.Color.page.ignoresSafeArea())
        .settingsTitle(isExpanded ? "添加翻译卡" : "自定义")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .modifier(CustomToolbar(isAdding: isExpanded, canSave: note == nil && wheels != nil, isFull: isFull,
                                onClose: { show(false) }, onAdd: add, onSave: save))
        .interactiveDismissDisabled(isExpanded || isDragging)
        .onChange(of: isExpanded, initial: true) { _, isExpanded in SwipeBack.isPaused = isExpanded }
        .onDisappear { SwipeBack.isPaused = false }
        // 窗口开着时，别的手机加的那张到了，正好满：和自己加满一样，窗口收起来、隐藏，留最底下那行小字。
        .onChange(of: isFull) { _, isFull in
            if isFull, isExpanded, !isSaving { show(false) }
        }
        .sensoryFeedback(.success, trigger: saveTicks)
        .task { await warmUp() }
        .onAppear {
            if wheels == nil { wheels = AddWheels(pairs: pairs) { [supported] in supported.source == .fixed || $0.isEnabled(in: supported.enabledCodes) } }
            if isAdding { (open, late) = (1, 1) }
        }
        .task(id: fullTicks) {
            guard fullTicks > 0 else { return }
            withAnimation(.easeOut(duration: 0.3)) { isFullLit = true }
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

    private func content(_ u: CGFloat, size: CGSize, bottom: CGFloat) -> some View {
        let full = (size.height + bottom - Self.lift) / u - Self.topGap - 8
        let rest = Self.deckTop + CardDeck.y(pairs.count)
        let length = isFull ? rest + 116 + 60 : rest + AddWindow.smallHeight + 24
        return ZStack(alignment: .topLeading) {
            Springing(value: open) { open in
                // 窗口往上长的时候，页面跟着它一起上去、淡掉。
                page(u).opacity(Double(AddWindow.clamp(1 - open * 1.5)))
                    .offset(y: -open * (rest * u - scroll.y - Self.topGap * u))
            }
            .allowsHitTesting(open < 0.3)
            .accessibilityHidden(isExpanded)
            if !isFull || isExpanded || isSaving, let wheels {
                Springing(value: late) { late in
                    Springing(value: open) { open in
                        AddWindow(open: open, late: late, wheels: wheels, fullHeight: full, note: note, isSaving: isSaving,
                                  onOpen: { show(true) }, onPull: { pull($0, over: rest * u - scroll.y - Self.topGap * u) }, onRelease: release)
                            .offset(x: AddWindow.inset(open) * u, y: AddWindow.mix((rest + push) * u, scroll.y + Self.topGap * u, open))
                    }
                }
                .transition(.offset(y: 36 * u).combined(with: .opacity))
            }
        }
        .frame(width: size.width, height: max(length * u, size.height), alignment: .topLeading)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .interpolatingSpring(stiffness: 230, damping: 30), value: pairs.count)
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
                    Text("最多 \(TranslationPreferences.limit) 张，左滑删掉一张再加")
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

    private var spring: Animation { reduceMotion ? .easeOut(duration: 0.22) : .interpolatingSpring(stiffness: 230, damping: 27) }

    /// 画板上轮子用一根软弹簧（150/19）追着窗口走，合起来和这一根差不到 3%。
    private var trailing: Animation { reduceMotion ? spring : .interpolatingSpring(stiffness: 70, damping: 13).delay(0.06) }

    private func add() {
        if isFull { fullTicks += 1 } else { show(true) }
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
            withAnimation(.easeOut(duration: 0.3)) { isSaving = false }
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

/// 右上角 ＋；窗口开着时左边换成 ✕、右边换成 ✓。返回键和别的二级页一样（见 SettingsBackButton）。
/// 页面本身一直是同一个：只换导航栏上的键，窗口长到一半不会被重建。
private struct CustomToolbar: ViewModifier {
    let isAdding: Bool
    let canSave: Bool
    let isFull: Bool
    let onClose: () -> Void
    let onAdd: () -> Void
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented

    /// 画板的 ✕ 和 ＋：18 见方，线粗 1.5 和 1.7。
    private static func icon(_ draws: [String], _ stroke: CGFloat) -> some View {
        FigmaIcon.Stroke(draws: draws, viewBox: CGSize(width: 24, height: 24), stroke: stroke, color: LT.Color.text).frame(width: 18, height: 18)
    }

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(isAdding || isPresented)
            .toolbar {
                if isAdding {
                    ToolbarItem(placement: .topBarLeading) {
                        key("关闭", "custom.cancel", nudge: -1, action: onClose) { Self.icon(["M18 6L6 18", "M6 6L18 18"], 2) }
                    }
                    .bareKey()
                    ToolbarItem(placement: .topBarTrailing) { saveKey }.bareKey()
                } else {
                    if isPresented {
                        ToolbarItem(placement: .topBarLeading) {
                            key("返回", "settings.back", nudge: -1, action: { dismiss() }) {
                                Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(LT.Color.text)
                            }
                        }
                        .bareKey()
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        key("添加翻译卡", "custom.add", nudge: 1, action: onAdd) { Self.icon(["M5 12L19 12", "M12 5L12 19"], 2.267) }
                            .opacity(isFull ? 0.32 : 1)
                    }
                    .bareKey()
                }
            }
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
        .offset(x: Self.inset)
        .opacity(canSave ? 1 : 0.35)
        .disabled(!canSave)
        .accessibilityLabel("存成翻译卡")
        .accessibilityIdentifier("custom.save")
    }

    /// iOS 26 不垫玻璃的键离屏幕边 20，照画板往外挪回 16。
    private static var inset: CGFloat {
        if #available(iOS 26.0, *) { return 4 }
        return 0
    }

    /// `nudge`：往哪边挪，左边的键 −1，右边的 1。
    private func key(_ label: String, _ id: String, nudge: CGFloat, action: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            icon()
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color(red: 1, green: 1, blue: 250 / 255).opacity(0.176)))
                .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.75))
                .contentShape(Circle())
        }
        .buttonStyle(StatsPressStyle())
        .offset(x: nudge * Self.inset)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

private extension ToolbarContent {
    /// 圆底照画板自己画：iOS 26 导航栏给每个键垫的那块玻璃偏暗，和存档、项目页的键不一样。
    @ToolbarContentBuilder func bareKey() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

import SwiftUI
import AVFoundation
import Speech
import LiveTransCore

// MARK: - 存档搜索（21:12478 空搜索 / 21:13118 结果与键盘 / 21:13456 结果）

/// 存档顶栏「搜索」键、侧边菜单「搜索」进来的搜索页。只在本机记录里搜（同步拉下来的也在本机），不走后端：
/// 标题、原文、译文、语言名（中文、英语）和代号（CHN、USA）都能搜。
/// 没输入时显示最近一个月的月历，下面是选中那天的记录；输入后按日期分组列出结果，新的在上，同一天里按时间先后。
/// 搜在后台做（5000 句一次要 63 毫秒）：打字快时只算最后一次，没搜完先留着原来的样子，先后由 `SearchDesk` 管。
struct ArchiveSearchView: View {
    @ObservedObject var store: HistoryStore
    var onClose: () -> Void
    var open: (ArchiveRoute) -> Void

    /// 时间轴里最后看的那天：看完回来，月历选它。
    var viewedDay: ViewedDay?

    @State private var query: String
    private let startsWithQuery: Bool
    /// 只在第一次进来时弹键盘，看完一条回来不再弹。
    @State private var hasShown = false
    @FocusState private var focused: Bool
    @State private var pickedDay: Date?
    @State private var desk: SearchDesk
    @State private var searching: Task<Void, Never>?
    @StateObject private var dictation = SearchDictation()
    @Environment(\.archiveUnit) private var u
    @Environment(\.archiveMicBusy) private var micBusy
    @Environment(\.openURL) private var openURL

    init(store: HistoryStore, initialQuery: String, viewedDay: ViewedDay? = nil, onClose: @escaping () -> Void,
         open: @escaping (ArchiveRoute) -> Void) {
        self.store = store
        self.viewedDay = viewedDay
        self.onClose = onClose
        self.open = open
        _query = State(initialValue: initialQuery)
        startsWithQuery = !initialQuery.isEmpty
        var desk = SearchDesk()
        // 带着词进来的只有截图入口：一进来就要是结果，当场搜。
        if case .start(let job) = desk.want(initialQuery, revision: store.revision),
           let found = Self.search(job.query, library: store.library, rows: Self.rows(store.archive.entries), isStopped: { false }) {
            desk.finish(job, found)
        }
        _desk = State(initialValue: desk)
    }

    /// 点开一条之前先收键盘：不然系统记着，返回时又把它弹出来。
    private func show(_ route: ArchiveRoute) {
        focused = false
        open(route)
    }

    private var calendar: Calendar { ArchiveData.calendar }
    private var needle: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let entries = store.archive
        // 第一个字还没搜完时还是月历；清空了马上回到月历。
        let found = needle.isEmpty ? nil : desk.shown
        ScrollView {
            ZStack(alignment: .top) {
                if let found {
                    results(found, entries.entries).transition(.opacity)
                } else {
                    recentMonth(entries).transition(.opacity)
                }
            }
            .animation(LT.Motion.quick, value: found == nil)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .overlay(alignment: .bottom) { ArchiveBottomFade() }
        .edgeHeader(.archive(u, nil)) { header }
        .background(LT.Color.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if !hasShown, !startsWithQuery { focused = true }
            hasShown = true
            ask()
        }
        .onChange(of: query) { ask() }
        // 搜着的时候有新句子、删了记录、同步到了别的。
        .onChange(of: store.revision) { ask() }
        .onChange(of: viewedDay) { _, viewed in pickedDay = viewed?.day }
        .onDisappear { dictation.stop() }
        // 自己打字了就不再听，免得识别结果盖掉刚打的字。
        .onChange(of: focused) { _, typing in if typing { dictation.cancel() } }
        .alert(dictation.problem?.title ?? "", isPresented: Binding(get: { dictation.problem != nil },
                                                                   set: { if !$0 { dictation.problem = nil } }),
               presenting: dictation.problem) { problem in
            if problem == .denied {
                Button("去设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("取消", role: .cancel) {}
            } else {
                Button("好", role: .cancel) {}
            }
        } message: { problem in
            Text(problem.detail)
        }
    }

    // MARK: 头部（21:12501）：搜索栏 + 关闭键，和存档顶栏同一行、同一套 44pt

    private var header: some View {
        HStack(spacing: 14 * u) {
            HStack(spacing: 12 * u) {
                FigmaIcon.search().frame(width: 24 * u, height: 24 * u)
                TextField("", text: $query, prompt: Text("搜索主题、语言或代号").foregroundStyle(LT.Color.placeholder))
                    .font(LTFont.hanFixed(17 * u, .medium))
                    .foregroundStyle(LT.Color.text)
                    .tint(LT.Color.accent)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("搜索主题、语言或代号")
                    .accessibilityIdentifier("archive.search.field")
                Button {
                    focused = false
                    dictation.toggle { query = $0 }
                } label: {
                    FigmaIcon.mic(color: dictation.listening ? LT.Color.accent : LT.Color.icon)
                        .frame(width: 20 * u, height: 20 * u)
                        .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
                        .contentShape(Rectangle())
                }
                .buttonStyle(LTPressStyle())
                .disabled(micBusy)
                .opacity(micBusy ? 0.4 : 1)
                .accessibilityLabel(dictation.listening ? "停止语音输入" : "语音输入")
                .accessibilityHint(micBusy ? "正在翻译，麦克风被占用" : "")
                .accessibilityIdentifier("archive.search.mic")
            }
            .padding(.leading, 16 * u)
            .frame(height: ArchiveTopBarMetrics.key)
            .background(Capsule(style: .circular).fill(LT.Color.sheet))
            .overlay(Capsule(style: .circular).strokeBorder(LT.Color.pressed, lineWidth: 1))
            .contentShape(Capsule(style: .circular))
            .onTapGesture { focused = true }

            Button {
                // 键盘和这一页一起走，不等这一页淡完才落。
                focused = false
                Keyboard.leave(onClose)
            } label: {
                FigmaIcon.close()
                    .frame(width: 26 * u, height: 26 * u)
                    .frame(width: ArchiveTopBarMetrics.key, height: ArchiveTopBarMetrics.key)
                    .archiveKeyBackground(Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(LTPressStyle())
            .accessibilityLabel("关闭搜索")
            .accessibilityIdentifier("archive.search.close")
        }
        .padding(.horizontal, ArchiveTopBarMetrics.inset)
        .padding(.top, ArchiveTopBarMetrics.topPadding)
        // 和存档顶栏一样高（75），下面的内容从同一条线开始。
        .padding(.bottom, max(75 * u - ArchiveTopBarMetrics.key - ArchiveTopBarMetrics.topPadding, 0))
    }

    // MARK: 没输入：最近一个月（21:12478）

    private func recentMonth(_ entries: ArchiveIndex) -> some View {
        let month = ArchiveData.monthStart(entries.entries.first?.start ?? store.now)
        let picked = pickedDay.flatMap { ArchiveData.monthStart($0) == month ? $0 : nil }
        let day = picked ?? ArchiveData.defaultDay(in: month, today: store.now, entries: entries.entries)
        return VStack(alignment: .leading, spacing: 0) {
            ArchiveMonthTitle(month: calendar.component(.month, from: month), top: 38)
                .padding(.leading, 26 * u)
                .padding(.bottom, 21 * u)
                .accessibilityAddTraits(.isHeader)
                .edgeBlurred()
            MonthGrid(month: month, today: store.now, selected: day, entries: entries, open: { route in TapGuard.tap { show(route) } }) { picked in
                TapGuard.tap {
                    // 键盘会挡住下面的记录。
                    focused = false
                    pickedDay = picked
                }
            }
            .edgeBlurred()
            DayRecordList(day: day, entries: entries, note: store.cloudNote, open: show)
                .padding(.top, 11 * u)
                .padding(.bottom, 120 * u)
        }
    }

    // MARK: 有输入：结果（21:13456）

    /// 搜到的几条、带出的那句、「没有找到」里的词都是同一次搜索的。已经删掉的不显示。
    @ViewBuilder private func results(_ findings: HistoryFindings, _ entries: [ArchiveEntry]) -> some View {
        let found = findings.kept(entries)
        if findings.foundNothing {
            Text(verbatim: "没有找到与「\(findings.query)」相关的记录")
                .font(LTFont.han(17 * u))
                .foregroundStyle(LT.Color.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 60 * u)
                .padding(.horizontal, 26 * u)
                .accessibilityIdentifier("archive.search.empty")
        } else if !found.isEmpty {
            let days = Dictionary(grouping: found) { calendar.startOfDay(for: $0.start) }
                .sorted { $0.key > $1.key }
            LazyVStack(alignment: .leading, spacing: 0) {
                (smallHan("找到 ") + smallSora(String(found.count)) + smallHan(" 条记录"))
                    .foregroundStyle(LT.Color.archiveSecondary)
                    .padding(.top, 19.5 * u)
                    .padding(.leading, 26 * u)
                    .padding(.bottom, 9.5 * u)
                    .accessibilityIdentifier("archive.search.count")
                    .edgeBlurred()
                ForEach(days, id: \.key) { group in
                    dayHeader(group.key).edgeBlurred()
                    ForEach(group.value.sorted { $0.start < $1.start }) { entry in
                        let hit = findings.hits[entry.id]
                        Button { TapGuard.tap { show(.record(entry.id)) } } label: { ArchiveRecordRow(entry: entry, hit: hit) }
                            .buttonStyle(LTPressStyle())
                            .accessibilityLabel(entry.listTitle)
                            .accessibilityValue(entry.spoken("\(ArchiveData.monthDay(entry.start)) \(ArchiveData.time(entry.start))，\(entry.minutes) 分钟"
                                                             + (hit.map { "，对话里有：\($0.text)" } ?? "")))
                            .accessibilityIdentifier("archive.search.result")
                            .edgeBlurred()
                    }
                }
            }
            .padding(.bottom, 120 * u)
        }
    }

    /// 「10月1日 星期四」：数字 Sora SemiBold 13，汉字 Noto Sans SC Bold 13，#B6B5AB。
    private func dayHeader(_ day: Date) -> some View {
        let month = calendar.component(.month, from: day)
        let date = calendar.component(.day, from: day)
        return (smallSora(String(month)) + smallHan("月") + smallSora(String(date)) + smallHan("日 \(ArchiveData.weekday(day))"))
            .foregroundStyle(LT.Color.archiveSecondary)
            .padding(.top, 18.5 * u)
            .padding(.leading, 26 * u)
            .padding(.bottom, 8.5 * u)
            .accessibilityAddTraits(.isHeader)
    }

    private func smallHan(_ text: String) -> Text {
        Text(verbatim: text).font(LTFont.hanFixed(13 * u, .bold))
    }

    private func smallSora(_ text: String) -> Text {
        Text(verbatim: text).font(LTFont.soraFixed(13 * u, .semibold)).tracking(0.5)
    }

    // MARK: 匹配

    /// 框里的字或者记录变了：该搜的去搜，不该搜的停。
    private func ask() {
        switch desk.want(query, revision: store.revision) {
        case .keep: break
        case .stop: searching?.cancel()
        case .start(let job):
            searching?.cancel()
            look(job)
        }
    }

    /// 拿一份现在的记录去后台搜，搜的时候记录再变也不乱。
    private func look(_ job: SearchDesk.Job) {
        let library = store.library, rows = Self.rows(store.archive.entries)
        searching = Task {
            guard let found = await Self.searchInBackground(job.query, library: library, rows: rows) else { return }
            if let next = desk.finish(job, found) { look(next) }
        }
    }

    private static func rows(_ entries: [ArchiveEntry]) -> [HistorySearchRow] {
        entries.map { HistorySearchRow(id: $0.id, title: $0.listTitle, codes: $0.codes) }
    }

    /// 没标主线程的异步方法，系统放到后台跑；外面的任务停了，这里跟着停。
    nonisolated private static func searchInBackground(_ query: String, library: HistoryLibrary, rows: [HistorySearchRow]) async -> HistoryFindings? {
        #if DEBUG
        // 界面测试用：`-LTSearchStall 6` 每次搜之前先等 6 秒。
        let stall = PreviewWait.seconds("LTSearchStall")
        if stall > 0 { try? await Task.sleep(for: .seconds(stall)) }
        #endif
        return search(query, library: library, rows: rows, isStopped: { Task.isCancelled })
    }

    /// 标题、原文、译文、语言 id 用记录库自己的搜索；再加上语言代号（CHN）和语言名（中文、英语、English）。
    /// 标题里没有搜的词、是对话里的一句搜到的，带出那一句（画板 SearchLine）。标题里看得到的不用再带。
    nonisolated private static func search(_ query: String, library: HistoryLibrary, rows: [HistorySearchRow], isStopped: () -> Bool) -> HistoryFindings? {
        library.search(query, in: rows, language: { code, needle in
            DialLanguage.all.first { $0.code == code }?.matches(needle) ?? SearchText.contains(code, needle)
        }, isStopped: isStopped)
    }
}

// MARK: - 正在翻译时麦克风被占用

private struct ArchiveMicBusyKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var archiveMicBusy: Bool {
        get { self[ArchiveMicBusyKey.self] }
        set { self[ArchiveMicBusyKey.self] = newValue }
    }
}

// MARK: - 语音输入搜索词

/// 搜索框里的麦克风：用系统语音识别把说的话变成搜索词（中文）。再点一次、停顿 1.5 秒或离开页面就停。
/// 第一次用会弹系统的语音识别和麦克风授权；没授权或识别不可用时什么也不做。
@MainActor
final class SearchDictation: ObservableObject {
    /// 点了却听不了的原因。
    enum Problem {
        case denied, unavailable

        var title: String { self == .denied ? "还不能用语音输入" : "语音输入暂时用不了" }
        var detail: String {
            self == .denied ? "请在设置里打开「麦克风」和「语音识别」。" : "请检查网络后再试，也可以直接打字搜索。"
        }
    }

    /// 还没开口时多等一会儿；说完停 1.5 秒就收。
    private static let patience: TimeInterval = 5
    private static let pause: TimeInterval = 1.5

    @Published private(set) var listening = false
    @Published var problem: Problem?
    /// 正在等系统的权限框。离开这一页就作废，免得回来后自己开始收音。
    private var asking: UUID?

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    /// 最近一次听的。停下以后它的最后一次修正还收，再早的不收。
    private var latest: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: DispatchWorkItem?

    func toggle(onText: @escaping (String) -> Void) {
        if listening {
            stop()
            return
        }
        guard asking == nil else { return }
        // 刚在系统弹框里选了不允许的，不再追着提示一次。
        let wasDenied = Self.isDenied
        let id = UUID()
        asking = id
        Task {
            let allowed = await Self.authorized()
            guard asking == id else { return }
            asking = nil
            guard allowed else {
                if wasDenied { problem = .denied }
                return
            }
            guard let recognizer, recognizer.isAvailable, start(recognizer, onText: onText) else {
                problem = .unavailable
                return
            }
        }
    }

    /// 不要后面的结果了：自己开始打字，晚到的识别结果不能盖掉刚打的字。
    func cancel() {
        latest = nil
        stop()
    }

    func stop() {
        asking = nil
        silence?.cancel()
        silence = nil
        guard listening else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        listening = false
        AudioSessionSetup.endDictation()
    }

    /// 之前就关掉了其中一项，系统不会再问。
    private static var isDenied: Bool {
        [.denied, .restricted].contains(SFSpeechRecognizer.authorizationStatus())
            || AVAudioApplication.shared.recordPermission == .denied
    }

    private static func authorized() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    private func start(_ recognizer: SFSpeechRecognizer, onText: @escaping (String) -> Void) -> Bool {
        let request = SFSpeechAudioBufferRecognitionRequest()
        guard open(request) else { return false }
        armSilence(after: Self.patience)
        task = Self.recognize(recognizer, request) { [weak self, weak request] text, done in
            guard let self, let request, self.latest === request else { return }
            let isCurrent = self.request === request
            if let text, !text.isEmpty {
                onText(text)
                if isCurrent { self.armSilence(after: Self.pause) }
            }
            if done, isCurrent { self.stop() }
        }
        return true
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 界面测试用：只收声音，不识别，也就不用语音识别的权限。
    func openForTest() -> Bool { open(SFSpeechAudioBufferRecognitionRequest()) }
    #endif

    /// 打开话筒，声音交给识别。
    private func open(_ request: SFSpeechAudioBufferRecognitionRequest) -> Bool {
        guard AudioSessionSetup.beginDictation() else { return false }
        request.shouldReportPartialResults = true
        let input = engine.inputNode
        Self.tap(input, into: request)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            return false
        }
        self.request = request
        latest = request
        listening = true
        return true
    }

    /// 录音回调在音频线程上跑，不能带主线程隔离，所以放在 nonisolated 里装。
    nonisolated private static func tap(_ input: AVAudioInputNode, into request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
        }
    }

    /// 识别结果在后台线程回来，取出文字后切回主线程。
    nonisolated private static func recognize(_ recognizer: SFSpeechRecognizer,
                                              _ request: SFSpeechAudioBufferRecognitionRequest,
                                              update: @escaping @MainActor (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let done = error != nil || (result?.isFinal ?? false)
            Task { @MainActor in update(text, done) }
        }
    }

    /// 这么久没有新的识别结果就停。
    private func armSilence(after seconds: TimeInterval) {
        silence?.cancel()
        let item = DispatchWorkItem { [weak self] in Task { @MainActor in self?.stop() } }
        silence = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }
}

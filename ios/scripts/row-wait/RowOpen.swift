import SwiftUI
import UIKit
import Observation

/// 从菜单点开一页的那一行：手指一碰就亮、就开始准备，松手那一页马上滑进来（2026-12-30 Ralph：「菜单和打断规则都做」）。
/// 滑走、长按就作废。那一行亮到页面盖住它、返回以后才灭，由 `opened` 管。项目在用；别的行要用，照样给 `MenuRow` 一份。
@MainActor @Observable
final class RowOpener {
    /// 手指碰着的那一行。
    private(set) var lit: String?
    /// 松手的那一刻，按手指自己的时间。开页用掉。
    @ObservationIgnored private var lifted: TimeInterval?
    @ObservationIgnored private var down: (id: String, at: CGPoint, drop: () -> Void)?
    /// 手指碰到的那一刻，按手指自己的时间。
    @ObservationIgnored private var pressed = 0.0
    /// 这一下按得够久，是长按菜单，不是点。主线程卡住时系统会把它当成点一下，开页前要再看一眼。
    @ObservationIgnored private var isHeld = false
    @ObservationIgnored private var waiting: Task<Void, Never>?

    /// 晚这么一点才亮：快速划列表时手指早就动了，不会一路闪。
    private static let wait = 0.06
    /// 按到这么久就是长按菜单了。
    private static let hold = 0.5
    /// 挪了这么远就是在滑。列表自己要 10 才开始滚。
    private static let slop: CGFloat = 8

    func touch(_ id: String, at point: CGPoint, time: TimeInterval, prepare: () -> Void, drop: @escaping () -> Void) {
        cancel()
        isHeld = false
        lifted = nil
        pressed = time
        down = (id, point, drop)
        RowTrace.begin()
        prepare()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.wait))
            guard !Task.isCancelled else { return }
            self?.lit = id
            RowTrace.note("亮")
            try? await Task.sleep(for: .seconds(Self.hold - Self.wait))
            guard !Task.isCancelled else { return }
            self?.cancel()
        }
    }

    func move(to point: CGPoint) {
        guard let down, hypot(point.x - down.at.x, point.y - down.at.y) > Self.slop else { return }
        cancel()
    }

    func lift(isCancelled: Bool, at time: TimeInterval) {
        // 按手指自己的时间算按了多久：App 正忙、晚收到，也不会把长按当成点，或者把点当成长按。
        isHeld = !isCancelled && time - pressed >= Self.hold
        if isHeld {
            // 只管紧跟着的那一下点击，不留给以后用旁白、键盘点的。
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.3))
                self?.isHeld = false
            }
        }
        guard let down else { return }
        guard !isCancelled, !isHeld else { return cancel() }
        waiting?.cancel()
        self.down = nil
        lifted = time
        // 点得再快也看得到亮一下；真的开了页，由 `opened` 接着亮。
        lit = down.id
        RowTrace.note("抬")
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.1))
            if !Task.isCancelled { self?.lit = nil }
        }
    }

    /// 要开页了：从松手算起。用旁白、键盘点的没有手指，从现在算。刚才那一下是长按就不开。
    func open() -> Bool {
        guard !isHeld else {
            isHeld = false
            return false
        }
        EdgeDoor.asked = lifted ?? CACurrentMediaTime()
        lifted = nil
        RowTrace.note("开")
        // 故意写坏：每次松手都干等 1.5 秒，主线程自己几乎没算。
        Thread.sleep(forTimeInterval: 1.5)
        return true
    }

    private func cancel() {
        waiting?.cancel()
        waiting = nil
        lit = nil
        guard let down else { return }
        self.down = nil
        down.drop()
        RowTrace.note("作废")
    }
}

/// 手指碰着时先在后台备好的那一页的内容。存档一变就不算数了，`clear`。
@MainActor @Observable
final class PagePrep<Page: Sendable> {
    private var ready: (id: String, page: Page)?
    /// 正在备哪一页。
    private(set) var working: String?
    @ObservationIgnored private var turn = 0

    func start(_ id: String, _ make: @escaping @Sendable () -> Page) {
        guard working != id, ready?.id != id else { return }
        turn += 1
        let turn = self.turn
        ready = nil
        working = id
        Task.detached(priority: .userInitiated) { [weak self] in
            let page = make()
            await self?.finish(turn, id, page)
        }
    }

    func page(_ id: String) -> Page? { ready?.id == id ? ready?.page : nil }

    func clear() {
        guard working != nil || ready != nil else { return }
        turn += 1
        working = nil
        ready = nil
    }

    private func finish(_ turn: Int, _ id: String, _ page: Page) {
        guard turn == self.turn else { return }
        ready = (id, page)
        working = nil
    }
}

/// 从菜单点开的一页，先进来的是底色、返回键、右上角的键和标题；里面的等页面停稳、也备好了再淡出来。
/// `isIn` 之前里面的东西还没建，第一次排版很轻，松手就能滑。
struct LateContent<Content: View>: View {
    let isIn: Bool
    /// 不是从菜单点开的，一直在，不淡。
    let fades: Bool
    @ViewBuilder let content: () -> Content
    @State private var isShown = false

    var body: some View {
        if isIn {
            content()
                .opacity(isShown || !fades ? 1 : 0)
                .task {
                    guard fades, !isShown else { return }
                    // 先排好一遍再淡，不然排版会吃掉前几帧，看着像闪出来。
                    try? await Task.sleep(for: .milliseconds(30))
                    RowTrace.note("内容")
                    withAnimation(LT.Motion.appear) { isShown = true }
                }
        }
    }
}

#if DEBUG || PREVIEW_BYPASS
/// 只给界面测试看：那一行什么时候亮、什么时候松手、页面什么时候开始滑、内容什么时候出来。
/// 读屏元素 debug.row，每碰一次一段，像「亮0.061 抬0.090 开0.092 滑0.121 停0.482 内容0.530 | …」，都从手指碰到算起。
@MainActor
final class RowTrace: ObservableObject {
    static let shared = RowTrace()
    @Published private(set) var text = ""
    private var began: Double?
    private var hog: Timer?
    /// 从手指碰到起，主线程被占了几轮。
    private var rounds = 0
    private var workedThen = 0.0
    private static var worked: Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }

    static func begin() {
        shared.rounds = 0
        shared.workedThen = worked
        shared.began = CACurrentMediaTime()
        shared.text = String((shared.text.isEmpty ? "碰" : shared.text + " | 碰").suffix(4_000))
        shared.keepBusy()
    }

    /// 每一刻后面跟一笔「滑算0.212」：从碰到起主线程自己算了多久。测试机忙，排队等着的时间不算在里面。
    static func note(_ name: String) {
        guard let began = shared.began else { return }
        shared.text += String(format: " %@%.3f %@算%.3f", name, CACurrentMediaTime() - began, name, worked - shared.workedThen)
        if shared.hog != nil { shared.text += " \(name)忙\(shared.rounds)" }
    }

    /// `-LTHog 0.06`：从手指碰到起 3 秒，主线程每忙 0.06 秒才空 0.01 秒。每一刻后面多记一笔「滑忙7」：到这时忙过几轮。
    /// 数轮数不数秒：测试机慢，同一轮要更久，轮数不变。
    private func keepBusy() {
        let load = UserDefaults.standard.double(forKey: "LTHog")
        guard load > 0 else { return }
        hog?.invalidate()
        let end = CACurrentMediaTime() + 3
        let timer = Timer(timeInterval: 0.01, repeats: true) { timer in
            if CACurrentMediaTime() > end { return timer.invalidate() }
            Thread.sleep(forTimeInterval: load)
            MainActor.assumeIsolated { RowTrace.shared.rounds += 1 }
        }
        RunLoop.main.add(timer, forMode: .common)
        hog = timer
    }
}

struct RowTraceElement: View {
    @ObservedObject private var trace = RowTrace.shared

    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel("点开一行的记录")
            .accessibilityValue(trace.text)
            .accessibilityIdentifier("debug.row")
    }
}
#else
@MainActor
enum RowTrace {
    static func begin() {}
    static func note(_ name: String) {}
}
#endif

#if PERF_PANEL
import SwiftUI
import UIKit

/// 性能小窗：屏幕最底边一行小灰字，左边帧数和掉帧，右边处理器和发热（2026-12-30 Jason 看过图定的）。
///
/// 只在打测试包时编进来（`LT_EXTRA_CONDITIONS=PERF_PANEL`），正式包里没有这个文件的任何代码。平时关着，在设置页最下面打开。
/// 帧数从主线程每次刷新时数，开着时屏幕会一直按最高帧数走，比平时费电：比耗电时要关掉它。
@MainActor
final class PerfPanel: NSObject {
    static let shared = PerfPanel()
    static let key = "perfPanel"

    /// 一秒里的数。
    private struct Second {
        let at: Date
        let frames: Int
        let missed: Int
        let cpu: Int
        let heat: String
        let isSaving: Bool
    }

    private var window: UIWindow?
    private let left = UILabel(), right = UILabel()
    private var link: CADisplayLink?
    /// 这一秒从哪一刻算起，数到几帧，掉了几帧；下一帧该在哪一刻来。
    private var began: CFTimeInterval = 0
    private var frames = 0, missed = 0
    private var due: CFTimeInterval = 0
    /// 最近十分钟。
    private var seconds: [Second] = []
    private static let kept = 600

    private override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(rest), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// 测试包里总有；自己调试时要带 `-LTPerf YES`，不然截图里会多出一块。
    static var isOffered: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "LTPerf")
        #else
        true
        #endif
    }

    private static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    /// 打开、关上开关，或者 App 刚打开时看一次。
    func apply() { Self.isOn ? show() : hide() }

    private func show() {
        if window == nil {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
            // 只有这么高，不盖住整屏：状态栏的样子照旧由 App 的页面决定，手指也都穿过去。
            let size = scene.screen.bounds.size, height: CGFloat = 14
            let strip = UIWindow(windowScene: scene)
            strip.frame = CGRect(x: 0, y: size.height - 5 - height, width: size.width, height: height)
            strip.windowLevel = .statusBar + 1
            strip.isUserInteractionEnabled = false
            strip.backgroundColor = .clear
            let page = UIViewController()
            page.view.backgroundColor = .clear
            strip.rootViewController = page
            for (label, side) in [(left, NSTextAlignment.left), (right, .right)] {
                label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
                label.textColor = UIColor(LT.Color.secondary)
                label.textAlignment = side
                label.isAccessibilityElement = false
                page.view.addSubview(label)
            }
            // 中间让开底下那条横线。
            let edge: CGFloat = 34, width = size.width / 2 - 67 - edge - 4
            left.frame = CGRect(x: edge, y: 0, width: width, height: height)
            right.frame = CGRect(x: size.width - edge - width, y: 0, width: width, height: height)
            #if DEBUG
            page.view.isAccessibilityElement = true
            page.view.accessibilityLabel = "性能小窗"
            page.view.accessibilityIdentifier = "debug.perf"
            #endif
            strip.isHidden = false
            window = strip
        }
        guard link == nil, UIApplication.shared.applicationState != .background else { return }
        restart()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func hide() {
        rest()
        window?.isHidden = true
        window = nil
        seconds = []
    }

    /// 退到后台、关掉时，不留逐帧刷新。
    @objc private func rest() {
        link?.invalidate()
        link = nil
    }

    @objc private func wake() { apply() }

    private func restart() {
        began = 0
        due = 0
        frames = 0
        missed = 0
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        guard began > 0 else {
            began = now
            due = link.targetTimestamp
            return
        }
        frames += 1
        // 比说好的那一刻晚了几格，就是掉了几帧。
        if link.duration > 0 { missed += max(0, Int(((now - due) / link.duration).rounded())) }
        due = link.targetTimestamp
        let passed = now - began
        guard passed >= 1 else { return }
        let second = Second(at: Date(), frames: Int((Double(frames) / passed).rounded()), missed: missed, cpu: Self.cpu(), heat: Self.heat,
                            isSaving: ProcessInfo.processInfo.isLowPowerModeEnabled)
        seconds.append(second)
        if seconds.count > Self.kept { seconds.removeFirst(seconds.count - Self.kept) }
        began = now
        frames = 0
        missed = 0
        left.text = "\(second.frames) 帧  掉 \(second.missed)"
        right.text = "CPU \(second.cpu)%  \(second.heat)"
        #if DEBUG
        window?.rootViewController?.view.accessibilityValue = report
        #endif
    }

    /// 每个线程用了多少，加起来；两个核都占满是 200。
    private static func cpu() -> Int {
        var list: thread_act_array_t?
        var count = mach_msg_type_number_t(0)
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return 0 }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: list)), vm_size_t(Int(count) * MemoryLayout<thread_act_t>.stride))
        }
        let words = MemoryLayout<thread_basic_info_data_t>.size / MemoryLayout<integer_t>.size
        var total = 0
        for index in 0..<Int(count) {
            var info = thread_basic_info_data_t()
            var size = mach_msg_type_number_t(words)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: words) {
                    thread_info(list[index], thread_flavor_t(THREAD_BASIC_INFO), $0, &size)
                }
            }
            if result == KERN_SUCCESS, info.flags & TH_FLAGS_IDLE == 0 { total += Int(info.cpu_usage) }
            mach_port_deallocate(mach_task_self_, list[index])
        }
        return total * 100 / Int(TH_USAGE_SCALE)
    }

    private static var heat: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "正常"
        case .fair: "偏热"
        case .serious: "很热"
        case .critical: "过热"
        @unknown default: "不明"
        }
    }

    /// 复制出去的：只有机型、系统、版本和每秒的数。不带说过的话、译文、账户。
    var report: String {
        var machine = utsname()
        uname(&machine)
        let model = withUnsafeBytes(of: &machine.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—", build = info?["CFBundleVersion"] as? String ?? "—"
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "HH:mm:ss"
        let head = "LiveTrans \(version)（\(build)） \(model) iOS \(UIDevice.current.systemVersion) 最高 \(UIScreen.main.maximumFramesPerSecond) 帧"
        let rows = seconds.map { "\(clock.string(from: $0.at)) \($0.frames) \($0.missed) \($0.cpu)% \($0.heat)\($0.isSaving ? " 省电" : "")" }
        return ([head, "时间 帧 掉帧 CPU 发热"] + rows + MicTiming.lines).joined(separator: "\n")
    }
}

/// 设置页最下面的开关，复制在它下面。
struct PerfSection: View {
    @AppStorage(PerfPanel.key) private var isOn = false
    @State private var isCopied = false

    var body: some View {
        SettingsSection(footer: "只有测试包里有。开着时屏幕一直按最高帧数刷新，比平时费电。复制的是最近十分钟的数，不带翻译内容和账户信息。") {
            SettingsToggleRow(title: "性能小窗", icon: AnyView(FigmaIcon.chartLine()), isOn: $isOn)
                .accessibilityIdentifier("perf.toggle")
            if isOn {
                SettingsDivider()
                Button {
                    UIPasteboard.general.string = PerfPanel.shared.report
                    isCopied = true
                } label: {
                    SettingsRow(title: "复制性能记录", value: isCopied ? "已复制" : nil, icon: AnyView(FigmaIcon.chartLine()), chevron: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("perf.copy")
            }
        }
        .onChange(of: isOn) { PerfPanel.shared.apply() }
        .task(id: isCopied) {
            guard isCopied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            isCopied = false
        }
    }
}
#endif

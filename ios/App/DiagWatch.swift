// 只在诊断分支里：记主线程停了多久、停在哪，和每一下震动花了多久。
import AVFoundation
import Darwin
import ObjectiveC
import UIKit
import os

enum DiagWatch {
    static let noFeel = false // FEEL
    private static let log = Logger(subsystem: "lt.diag", category: "watch")
    private static var mainPort: thread_t = 0
    private static let born = CACurrentMediaTime()

    static func say(_ text: String) {
        let line = String(format: "ASK %.2f ", CACurrentMediaTime() - born) + text
        log.fault("\(line, privacy: .public)")
    }

    static func start() {
        mainPort = mach_thread_self()
        say("开始 震动=\(!noFeel)")
        wrap()
        let thread = Thread { watch() }
        thread.name = "diag-watch"
        thread.qualityOfService = .userInteractive
        thread.start()
        raw()
    }

    // MARK: - 每一下震动

    private static var calls = 0
    private static func timed(_ name: String, _ body: () -> Void) {
        calls += 1
        let n = calls
        if noFeel { return say("震动 \(n) \(name) 关着") }
        say("震动 \(n) \(name) 开始")
        let t = CACurrentMediaTime()
        body()
        say(String(format: "震动 \(n) \(name) 用了 %.3f 秒", CACurrentMediaTime() - t))
    }

    private static func swap(_ cls: AnyClass, _ name: String, _ make: (Selector, IMP) -> Any) {
        let sel = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(cls, sel) else { return say("没有 \(cls) \(name)") }
        let old = method_getImplementation(method)
        method_setImplementation(method, imp_implementationWithBlock(make(sel, old)))
    }

    private static func wrap() {
        typealias F0 = @convention(c) (AnyObject, Selector) -> Void
        typealias F1 = @convention(c) (AnyObject, Selector, CGFloat) -> Void
        typealias FI = @convention(c) (AnyObject, Selector, Int) -> Void
        typealias FP = @convention(c) (AnyObject, Selector, CGPoint) -> Void
        typealias F2 = @convention(c) (AnyObject, Selector, CGFloat, CGPoint) -> Void
        func none(_ cls: AnyClass, _ name: String) {
            swap(cls, name) { sel, old in
                let f = unsafeBitCast(old, to: F0.self)
                let block: @convention(block) (AnyObject) -> Void = { me in timed(name) { f(me, sel) } }
                return block
            }
        }
        none(UIFeedbackGenerator.self, "prepare")
        none(UISelectionFeedbackGenerator.self, "selectionChanged")
        none(UIImpactFeedbackGenerator.self, "impactOccurred")
        swap(UIImpactFeedbackGenerator.self, "impactOccurredWithIntensity:") { sel, old in
            let f = unsafeBitCast(old, to: F1.self)
            let block: @convention(block) (AnyObject, CGFloat) -> Void = { me, a in timed("impact:") { f(me, sel, a) } }
            return block
        }
        swap(UINotificationFeedbackGenerator.self, "notificationOccurred:") { sel, old in
            let f = unsafeBitCast(old, to: FI.self)
            let block: @convention(block) (AnyObject, Int) -> Void = { me, a in timed("notice:") { f(me, sel, a) } }
            return block
        }
        swap(UISelectionFeedbackGenerator.self, "selectionChangedAtLocation:") { sel, old in
            let f = unsafeBitCast(old, to: FP.self)
            let block: @convention(block) (AnyObject, CGPoint) -> Void = { me, p in timed("selection@") { f(me, sel, p) } }
            return block
        }
        swap(UIImpactFeedbackGenerator.self, "impactOccurredAtLocation:") { sel, old in
            let f = unsafeBitCast(old, to: FP.self)
            let block: @convention(block) (AnyObject, CGPoint) -> Void = { me, p in timed("impact@") { f(me, sel, p) } }
            return block
        }
        swap(UIImpactFeedbackGenerator.self, "impactOccurredWithIntensity:atLocation:") { sel, old in
            let f = unsafeBitCast(old, to: F2.self)
            let block: @convention(block) (AnyObject, CGFloat, CGPoint) -> Void = { me, a, p in timed("impact:@") { f(me, sel, a, p) } }
            return block
        }
    }

    // MARK: - 主线程答不答话

    private final class Box { var isAnswered = false }

    private static func watch() {
        while true {
            let box = Box(), sent = CACurrentMediaTime()
            DispatchQueue.main.async { box.isAnswered = true }
            var next = 1.5
            while !box.isAnswered {
                usleep(50_000)
                let gone = CACurrentMediaTime() - sent
                if gone > next {
                    next = gone + 6
                    say(String(format: "主线程 %.1f 秒没答话", gone))
                    threads()
                    stack()
                }
            }
            let gone = CACurrentMediaTime() - sent
            if gone > 0.7 { say(String(format: "主线程停了 %.2f 秒", gone)) }
            usleep(200_000)
        }
    }

    /// 每条线程在跑还是在等，不用停住它。
    private static func threads() {
        var list: thread_act_array_t?, count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return }
        var out: [String] = []
        for i in 0..<Int(count) {
            var info = thread_basic_info(), size = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
            let ok = withUnsafeMutablePointer(to: &info) { p in
                p.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { thread_info(list[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &size) }
            }
            guard ok == KERN_SUCCESS else { continue }
            var name = [CChar](repeating: 0, count: 64)
            if let p = pthread_from_mach_thread_np(list[i]) { pthread_getname_np(p, &name, 64) }
            let who = list[i] == mainPort ? "主线程" : String(cString: name)
            // 1 跑 2 停 3 等 4 等（叫不醒）5 挂起
            if info.run_state != 3 || list[i] == mainPort { out.append("\(who)=\(info.run_state)") }
        }
        say("线程 \(count) 条，不在普通等待的：" + out.joined(separator: " "))
    }

    private static func stack() {
        #if arch(x86_64)
        say("取主线程的栈")
        var frames = [UInt64](repeating: 0, count: 70), n = 0
        thread_suspend(mainPort)
        var state = x86_thread_state64_t()
        var size = mach_msg_type_number_t(MemoryLayout<x86_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &state) { p in
            p.withMemoryRebound(to: natural_t.self, capacity: Int(size)) { thread_get_state(mainPort, thread_state_flavor_t(x86_THREAD_STATE64), $0, &size) }
        }
        if ok == KERN_SUCCESS {
            frames[0] = state.__rip
            n = 1
            var fp = state.__rbp
            while n < 70, fp != 0, fp % 8 == 0 {
                var pair: (UInt64, UInt64) = (0, 0), got: vm_size_t = 0
                let read = withUnsafeMutablePointer(to: &pair) { vm_read_overwrite(mach_task_self_, vm_address_t(fp), 16, vm_address_t(UInt(bitPattern: $0)), &got) }
                guard read == KERN_SUCCESS, pair.1 != 0 else { break }
                frames[n] = pair.1
                n += 1
                guard pair.0 > fp else { break }
                fp = pair.0
            }
        }
        thread_resume(mainPort)
        guard n > 0 else { return say("取不到栈 \(ok)") }
        for i in 0..<n {
            var info = Dl_info()
            guard dladdr(UnsafeRawPointer(bitPattern: UInt(frames[i])), &info) != 0 else { continue }
            let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
            let name = info.dli_sname.map { String(cString: $0) } ?? "?"
            say("栈 \(i) \(image) \(name.prefix(150))")
        }
        #endif
    }

    // MARK: - 直接量

    private static func raw() {
        guard let mode = UserDefaults.standard.string(forKey: "LTRaw") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
            say("直接量 \(mode)")
            let pick = UISelectionFeedbackGenerator()
            func after(_ s: Double, _ body: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: body) }
            switch mode {
            case "prepare":
                pick.prepare()
                after(4) { pick.selectionChanged(); after(2) { pick.selectionChanged(); say("量完") } }
            case "audio":
                let t = CACurrentMediaTime()
                let route = AVAudioSession.sharedInstance().currentRoute.outputs.count
                say(String(format: "音频会话 %d 个出口，用了 %.3f 秒", route, CACurrentMediaTime() - t))
                after(4) { pick.selectionChanged(); after(2) { pick.selectionChanged(); say("量完") } }
            default:
                pick.selectionChanged()
                after(3) { pick.selectionChanged(); after(2) { UIImpactFeedbackGenerator(style: .medium).impactOccurred(); say("量完") } }
            }
        }
    }
}

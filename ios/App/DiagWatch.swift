// 只在诊断分支里：记主线程停了多久、停在哪，触摸发生和送到的时间，谁拿走了焦点。
import AVFoundation
import Darwin
import ObjectiveC
import UIKit
import os

enum DiagWatch {
    private static let log = Logger(subsystem: "lt.diag", category: "watch")
    private static var mainPort: thread_t = 0
    private static let born = CACurrentMediaTime()

    static func say(_ text: String) {
        let line = String(format: "ASK %.2f ", CACurrentMediaTime() - born) + text
        log.fault("\(line, privacy: .public)")
    }

    static func start() {
        mainPort = mach_thread_self()
        say("开始")
        if UserDefaults.standard.bool(forKey: "LTWarmText") {
            // 对照用：系统弹窗的字要先过一遍「认电话、日期、网址」，第一次很慢。先在后台跑一遍。
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) {
                let from = CACurrentMediaTime(), text = "删除这个项目？里面的 3 条记录会保留。"
                let kinds: NSTextCheckingResult.CheckingType = [.link, .phoneNumber, .date, .address]
                _ = (try? NSDataDetector(types: kinds.rawValue))?.matches(in: text, range: NSRange(text.startIndex..., in: text))
                say(String(format: "预备文字识别 用了 %.2f 秒", CACurrentMediaTime() - from))
            }
        }
        wrap()
        let thread = Thread { watch() }
        thread.name = "diag-watch"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    // MARK: - 触摸几点到、谁拿走焦点

    private static func swap(_ cls: AnyClass, _ name: String, _ make: (Selector, IMP) -> Any) {
        let sel = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(cls, sel) else { return say("没有 \(cls) \(name)") }
        let old = method_getImplementation(method)
        method_setImplementation(method, imp_implementationWithBlock(make(sel, old)))
    }

    private static func wrap() {
        typealias FE = @convention(c) (AnyObject, Selector, UIEvent) -> Void
        swap(UIApplication.self, "sendEvent:") { sel, old in
            let f = unsafeBitCast(old, to: FE.self)
            let block: @convention(block) (AnyObject, UIEvent) -> Void = { me, event in
                let now = ProcessInfo.processInfo.systemUptime
                for touch in event.type == .touches ? event.allTouches ?? [] : [] where touch.phase != .stationary {
                    let p = touch.location(in: nil), name = ["按下", "移动", "停", "松手", "取消"][min(touch.phase.rawValue, 4)]
                    say(String(format: "触摸 %@ (%.0f,%.0f) 发生在 %.3f，晚到 %.3f 秒", name, p.x, p.y, touch.timestamp, now - touch.timestamp))
                }
                f(me, sel, event)
            }
            return block
        }
        typealias FB = @convention(c) (AnyObject, Selector) -> Bool
        for name in ["becomeFirstResponder", "resignFirstResponder"] {
            swap(UITextField.self, name) { sel, old in
                let f = unsafeBitCast(old, to: FB.self)
                let block: @convention(block) (AnyObject) -> Bool = { me in
                    let had = (me as? UITextField)?.isFirstResponder ?? false
                    let ok = f(me, sel)
                    say("焦点 \(name) 原来=\(had) 结果=\(ok)")
                    if name == "resignFirstResponder", had {
                        for (i, line) in Thread.callStackSymbols.prefix(34).enumerated() { say("焦点栈 \(i) \(line.prefix(190))") }
                    }
                    return ok
                }
                return block
            }
        }
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification, UIResponder.keyboardWillHideNotification,
                     UIResponder.keyboardDidHideNotification, UIApplication.willResignActiveNotification, UIApplication.didBecomeActiveNotification,
                     UIWindow.didResignKeyNotification, UIWindow.didBecomeKeyNotification, UITextField.textDidBeginEditingNotification,
                     UITextField.textDidEndEditingNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                say("通知 \(name.rawValue) \(note.object.map { String(describing: type(of: $0)) } ?? "")")
            }
        }
    }

    // MARK: - 主线程答不答话

    private final class Box { var isAnswered = false }

    private static func watch() {
        while true {
            let box = Box(), sent = CACurrentMediaTime()
            DispatchQueue.main.async { box.isAnswered = true }
            var next = 0.3
            while !box.isAnswered {
                usleep(20_000)
                let gone = CACurrentMediaTime() - sent
                if gone > next {
                    next = gone + 0.5
                    say(String(format: "主线程 %.1f 秒没答话", gone))
                    threads()
                    stack()
                }
            }
            let gone = CACurrentMediaTime() - sent
            if gone > 0.25 { say(String(format: "主线程停了 %.2f 秒", gone)) }
            usleep(50_000)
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
        for i in 0..<n where i < 12 || i % 2 == 0 || i > n - 4 {
            var info = Dl_info()
            guard dladdr(UnsafeRawPointer(bitPattern: UInt(frames[i])), &info) != 0 else { continue }
            let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
            let name = info.dli_sname.map { String(cString: $0) } ?? "?"
            say("栈 \(i) \(image) \(name.prefix(150))")
        }
        #endif
    }
}

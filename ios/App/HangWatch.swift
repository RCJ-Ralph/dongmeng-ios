#if DEBUG
import Foundation

/// 只在取证的那一份里：主线程超过 8 秒没回应，就在电脑上留个记号，脚本看见了去记它停在哪一行。
enum HangWatch {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var time = Date()
        var last: Date { lock.withLock { time } }
        private var count = 0
        /// 返回是不是第一次回应。
        func answer() -> Bool { lock.withLock { time = Date(); count += 1; return count == 1 } }
    }

    static func begin() {
        let box = Box(), pid = ProcessInfo.processInfo.processIdentifier, born = Date()
        let mark = "/tmp/lt-hang-\(pid)", log = "/tmp/lt-hang.log"
        func note(_ text: String) {
            let line = Data((text + "\n").utf8)
            if let file = FileHandle(forWritingAtPath: log) { file.seekToEndOfFile(); file.write(line); try? file.close() }
            else { try? line.write(to: URL(fileURLWithPath: log)) }
        }
        let thread = Thread {
            var isStuck = false, asked = Date.distantPast
            while true {
                if Date().timeIntervalSince(asked) > 0.25 { asked = Date(); DispatchQueue.main.async {
                    if box.answer() { note("\(pid) 打开后 \(Int(Date().timeIntervalSince(born) * 10)) 个十分之一秒第一次回应 \(Date())") }
                } }
                let late = Date().timeIntervalSince(box.last)
                if late > 8, !isStuck {
                    isStuck = true
                    try? Data().write(to: URL(fileURLWithPath: mark))
                    note("\(pid) 打开后 \(Int(box.last.timeIntervalSince(born) * 10)) 个十分之一秒起没回应 \(Date())")
                } else if late < 1, isStuck {
                    isStuck = false
                    try? FileManager.default.removeItem(atPath: mark)
                    note("\(pid) 又回应了 \(Date())")
                }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        let hold = UserDefaults.standard.double(forKey: "LTHangSelf")
        if hold > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { Thread.sleep(forTimeInterval: hold) } }
    }
}
#endif

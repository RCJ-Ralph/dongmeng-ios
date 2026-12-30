#if DEBUG
import UIKit

/// 取证：App 收到的每一次触摸，什么时候按下、晚了多久才收到、落在哪个视图上；松手 1 秒后有没有盖上来的页面。只在单独的批次里用。
enum TouchLog {
    static func begin() {
        guard let old = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.sendEvent(_:))),
              let new = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.lt_sendEvent(_:))) else { return note("没换上") }
        method_exchangeImplementations(old, new)
        note("打开")
    }

    static func note(_ text: String) {
        let line = Data((String(format: "%d %.2f ", ProcessInfo.processInfo.processIdentifier, Date().timeIntervalSince1970) + text + "\n").utf8), path = "/tmp/lt-touch.log"
        if let file = FileHandle(forWritingAtPath: path) { file.seekToEndOfFile(); file.write(line); try? file.close() }
        else { try? line.write(to: URL(fileURLWithPath: path)) }
    }
}

extension UIApplication {
    @objc func lt_sendEvent(_ event: UIEvent) {
        for touch in event.allTouches ?? [] where touch.phase == .began || touch.phase == .ended || touch.phase == .cancelled {
            let name = touch.phase == .began ? "按下" : touch.phase == .ended ? "松手" : "取消", at = touch.location(in: nil)
            let late = ProcessInfo.processInfo.systemUptime - touch.timestamp
            TouchLog.note(String(format: "%@ %.0f,%.0f 晚%.3f ", name, at.x, at.y, late) + (touch.view.map { String(String(describing: type(of: $0)).prefix(60)) } ?? "没有视图"))
            guard touch.phase != .began else { continue }
            let root = touch.window?.rootViewController
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { TouchLog.note(root?.presentedViewController == nil ? "1 秒后：没有盖上来的" : "1 秒后：有盖上来的") }
        }
        lt_sendEvent(event)
    }
}
#endif

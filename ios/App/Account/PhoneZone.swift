import Combine
import UIKit

/// 手机现在的时区，和「今天」变了的通知：过了零点、飞到别的时区。用量那几页按它算哪天是今天。
enum PhoneZone {
    static var now: TimeZone {
        #if DEBUG || PREVIEW_BYPASS
        if let forced { return forced }
        #endif
        return .current
    }

    /// 开着的页面听到了，按新的今天重算。
    static var changes: some Publisher<Notification, Never> {
        let center = NotificationCenter.default
        return center.publisher(for: UIApplication.significantTimeChangeNotification)
            .merge(with: center.publisher(for: .NSSystemTimeZoneDidChange))
            .receive(on: DispatchQueue.main)
    }

    #if DEBUG || PREVIEW_BYPASS
    /// 界面测试用：`-LTZone Pacific/Kiritimati` 当作在这里；测试那边发一声 `moveName`，就当作落地在 `-LTZoneThen` 写的地方。
    private static var forced: TimeZone?
    private static let moveName = "com.livetrans.test.zone"

    static func listenForTest() {
        guard let first = UserDefaults.standard.string(forKey: "LTZone").flatMap(TimeZone.init(identifier:)) else { return }
        forced = first
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.async { PhoneZone.landForTest() }
        }, moveName as CFString, nil, .deliverImmediately)
    }

    private static func landForTest() {
        guard let next = UserDefaults.standard.string(forKey: "LTZoneThen").flatMap(TimeZone.init(identifier:)) else { return }
        forced = next
        NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
    }
    #endif
}

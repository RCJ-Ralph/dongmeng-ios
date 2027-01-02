import LiveTransCore
import UIKit

/// 本机报给后端的设备信息：平台、型号市场名、App 版本。
/// iOS 16 起 UIDevice.name 只返回「iPhone」（读用户起的名字要专门的权限），所以用型号代码换市场名。
enum DeviceIdentity {
    @MainActor
    static func report(installId: String) -> DeviceReport {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String
        return DeviceReport(installId: installId, platform: platform, model: model, appVersion: version, virtual: virtual)
    }

    /// 每个请求自报的「哪个 App、哪个版本、哪个系统」。
    @MainActor
    static var userAgent: String {
        let info = Bundle.main.infoDictionary
        return AppAgent.value(version: info?["CFBundleShortVersionString"] as? String, commit: info?["LTCommit"] as? String,
                              system: UIDevice.current.systemVersion)
    }

    /// iOS App 只认得出自己是不是跑在 Xcode 模拟器里；安卓模拟器、电脑虚拟机由各自的客户端上报。
    static var virtual: String? {
        #if targetEnvironment(simulator)
        return "simulator"
        #else
        return nil
        #endif
    }

    @MainActor
    static var platform: String {
        if ProcessInfo.processInfo.isiOSAppOnMac { return "macos" }
        return UIDevice.current.userInterfaceIdiom == .pad ? "ipados" : "ios"
    }

    @MainActor
    static var model: String {
        if ProcessInfo.processInfo.isiOSAppOnMac { return "Mac" }
        let code = machineCode
        if let name = names[code] { return name }
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    }

    /// 型号代码，例如 "iPhone17,1"；模拟器里取它模拟的机型。
    static var machineCode: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    /// 支持 iOS 17 的 iPhone。新机型认不出时退回「iPhone」，不影响使用。
    static let names: [String: String] = [
        "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
        "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE",
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,6": "iPhone SE",
        "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus", "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus", "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,5": "iPhone 16e",
        "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air", "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max",
    ]
}

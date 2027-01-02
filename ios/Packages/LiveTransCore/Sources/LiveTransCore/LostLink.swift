import Foundation

/// 出错是不是因为网断了。
public enum LostLink {
    /// 底层的断线错误，比如 53（连接中断）、57（连接已经没了）。翻译的连接断掉时系统会不会直接给这一类，没在真机上核实，给了也认得。
    private static let codes: Set<Int32> = [
        EPIPE, ENETDOWN, ENETUNREACH, ENETRESET, ECONNABORTED, ECONNRESET, ENOTCONN, ETIMEDOUT, ECONNREFUSED, EHOSTDOWN, EHOSTUNREACH,
    ]

    public static func isCause(of error: Error) -> Bool {
        if error is URLError { return true }
        let error = error as NSError
        return error.domain == NSPOSIXErrorDomain && codes.contains(Int32(clamping: error.code))
    }
}

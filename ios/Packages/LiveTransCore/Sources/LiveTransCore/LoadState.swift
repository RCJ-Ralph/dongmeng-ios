import Foundation

/// 从服务器拉的一项内容：还没拉、正在拉、拉到了、没拉到。
public enum LoadState<Value: Equatable>: Equatable {
    case idle
    case loading
    case loaded(Value)
    case failed(String)

    public var value: Value? {
        if case .loaded(let value) = self { return value }
        return nil
    }

    /// 没拉到，页面上写着原因。
    public var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    /// 重新拉却失败了：已经显示的内容留着，不换成一行错误。登录过期例外，要让人知道得重新登录。
    public func afterFailure(_ error: Error, message: String) -> LoadState {
        guard value != nil, (error as? CloudAPIError)?.requiresLogin != true else { return .failed(message) }
        return self
    }
}

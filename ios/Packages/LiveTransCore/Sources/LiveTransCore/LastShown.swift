/// 翻到还没取到的一页时，先留着哪一页的内容。
/// 只认最后真正显示过的那一页：连着快翻时一直是它，晚到的旧页进不来；取不到就不留了，不拿旧数字冒充。
public struct LastShown<Page: Equatable>: Equatable {
    public enum State: Equatable { case waiting, ready, failed }

    /// 最后真正显示过的那一页。
    public private(set) var page: Page?
    /// 等过一会儿才到的那一页：到了以后柱子要长出来。
    public private(set) var waited: Page?

    public init() {}

    public mutating func see(_ current: Page, _ state: State) {
        switch state {
        case .waiting:
            waited = current
        case .ready:
            page = current
            if waited != current { waited = nil }
        case .failed:
            page = nil
            waited = nil
        }
    }

    /// 这会儿该拿哪一页的内容出来：到了就是自己，还在等就是留着的那一页，取不到就没有。
    public func source(for current: Page, _ state: State) -> Page? {
        switch state {
        case .ready: return current
        case .waiting: return page
        case .failed: return nil
        }
    }
}

/// 提示冒出来时要不要震一下：真正露出来那一刻才震，一条只震一次（2026-12-28 Ralph 定）。
///
/// 被菜单盖着、或者还在等小键收回去时不震，露出来再震；没露出来就没了的不震。
/// 正在收音时手机不自己震（2026-12-29）：这时冒出来的看得见就行，收完音也不补。
public struct NoticeBell: Equatable, Sendable {
    /// 上一次露在外面的是哪一个。
    private var shown: NoticeQueue.Front?

    public init() {}

    /// 正显示的换了、或者盖住和露出来的时候叫一次。
    public mutating func rings(_ front: NoticeQueue.Front?, isHidden: Bool, isListening: Bool = false) -> Bool {
        guard !isHidden else {
            // 盖着的时候好了；再出问题算新的一条。
            if front == nil { shown = nil }
            return false
        }
        defer { shown = front }
        return front?.alerts(after: shown) == true && !isListening
    }
}

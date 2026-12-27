import XCTest
@testable import LiveTransCore

/// 画板「状态胶囊 · 几个一起来」上的八种情形，加上几种容易出错的。
final class NoticeQueueTests: XCTestCase {
    private let offline = CapsuleNotice.failure("网络不可用")
    private let timeout = CapsuleNotice.failure("翻译连接超时")
    private let device = CapsuleNotice.failure("已在另一台设备开始翻译")
    private let denied = CapsuleNotice.failure("麦克风权限已关闭")
    private let login = CapsuleNotice.failure("登录已过期")
    private let disabled = CapsuleNotice.failure("这个账户已停用")
    private let expired = CapsuleNotice.failure("套餐已到期")
    private let usage80 = CapsuleNotice.usage(percent: 80)!
    private let usage100 = CapsuleNotice.usage(percent: 100)!

    private func check(_ queue: NoticeQueue, _ notice: CapsuleNotice?, circle: Bool = false,
                       _ message: String = "", line: UInt = #line) {
        XCTAssertEqual(queue.front?.notice, notice, message, line: line)
        if notice != nil { XCTAssertEqual(queue.front?.isCircle, circle, message, line: line) }
    }

    /// 连着几句没翻成：黄色不排队，只留最新的一个。
    func testOnlyTheLatestFailedSentence() {
        var queue = NoticeQueue([timeout])
        queue.fold()
        check(queue, timeout, circle: true)
        queue.update([offline])
        check(queue, offline, "新的一句没翻成，重新弹出来")
        queue.update([])
        check(queue, nil)
    }

    /// 两个红色一起来：点掉第一个，第二个再出来；没点掉只是收成圆，第二个不出来。
    func testRedsComeOneAfterAnother() {
        var queue = NoticeQueue([.textCut, .recordingCut])
        check(queue, .recordingCut)
        queue.fold()
        check(queue, .recordingCut, circle: true)
        queue.open()
        check(queue, .recordingCut)
        queue.update([.textCut])
        check(queue, .textCut)
        queue.update([])
        check(queue, nil)
    }

    /// 黄色时来了红色：红色马上顶上；红色解决以后黄色只回来一个圆。
    func testRedTakesOverFromYellow() {
        var queue = NoticeQueue([timeout])
        let turn = queue.front?.turn
        queue.update([timeout, .textCut])
        check(queue, .textCut)
        XCTAssertNotEqual(queue.front?.turn, turn, "停留时间从头算")
        queue.update([timeout])
        check(queue, timeout, circle: true)
    }

    /// 云端历史已满是黄色：排在红的后面、别的黄色前面，和「部分记录未保存」各算各的。
    func testCloudFullQueuesAsYellow() {
        var queue = NoticeQueue([timeout, .cloudFull, .textCut])
        check(queue, .textCut)
        queue.update([timeout, .cloudFull])
        check(queue, .cloudFull)
        queue.fold()
        check(queue, timeout)
        queue.update([.cloudFull])
        check(queue, .cloudFull, circle: true)
    }

    func testYellowWaitsForRed() {
        var queue = NoticeQueue([.textCut])
        queue.update([.textCut, timeout])
        check(queue, .textCut)
        queue.update([timeout])
        check(queue, timeout, "还没看过，正常弹出来")
    }

    /// 点不掉的（没权限、账户停用、用量、套餐）收成圆就算看过，让后面的先出来，都看完再变回圆。
    func testUnsolvableOnesStepAside() {
        for stuck in [denied, disabled, usage100, expired] {
            var queue = NoticeQueue([stuck, .recordingCut])
            check(queue, stuck, stuck.text)
            queue.fold()
            check(queue, .recordingCut, stuck.text)
            queue.update([stuck])
            check(queue, stuck, circle: true, stuck.text)
        }
    }

    /// 没权限又按话筒：原因重新展开，不管正显示什么。
    func testMicrophoneReasonComesBack() {
        var queue = NoticeQueue([denied, .recordingCut])
        queue.fold()
        check(queue, .recordingCut)
        queue.remindMicrophone()
        check(queue, denied)
        let turn = queue.front?.turn
        queue.remindMicrophone()
        check(queue, denied)
        XCTAssertNotEqual(queue.front?.turn, turn, "再按一次，重新计时")
        queue.fold()
        check(queue, .recordingCut, "没点掉的还在")
        queue.update([.recordingCut])
        queue.remindMicrophone()
        check(queue, .recordingCut, "已经有权限了，按话筒什么都不变")
    }

    /// 排着的自己好了，就不再出来。
    func testSolvedOnesNeverShow() {
        var queue = NoticeQueue([login, .textCut])
        check(queue, login)
        queue.update([login])
        queue.update([])
        check(queue, nil)
    }

    /// 「已保存」不排队：有没看过的就不说；只剩圆时照样说一声，再变回圆。
    func testSavedOnlySpeaksWhenFree() {
        var queue = NoticeQueue([offline])
        queue.update([offline, .saved])
        check(queue, offline)
        queue.update([.saved])
        check(queue, nil, "过了就不补说")
        queue.update([])
        queue.update([.saved])
        check(queue, .saved, "下一次照样说")

        queue = NoticeQueue([usage80])
        queue.fold()
        queue.update([usage80, .saved])
        check(queue, .saved)
        queue.update([usage80])
        check(queue, usage80, circle: true)

        queue = NoticeQueue([.saved])
        queue.update([.saved, .recordingCut])
        check(queue, .recordingCut)
        queue.update([.saved])
        check(queue, nil)
    }

    /// 越根本的越先。
    func testOrderAmongReds() {
        let reds = [disabled, login, denied, usage100, expired, device, .recordingCut, .textCut, .usage(percent: 90)!]
        for (index, notice) in reds.enumerated() {
            for later in reds[(index + 1)...] where later.kind != notice.kind {
                XCTAssertEqual(NoticeQueue([later, notice]).front?.notice, notice, "\(notice.text) 先于 \(later.text)")
            }
        }
        XCTAssertEqual(NoticeQueue([.connecting, timeout]).front?.notice, timeout)
    }

    /// 同样要紧的不抢正显示的位置。
    func testEqualsDoNotInterrupt() {
        var queue = NoticeQueue([.textCut])
        queue.update([.textCut, denied])
        check(queue, .textCut)
    }

    /// 用量：数字变了不重新弹，换了颜色才弹；看过以后，中途不显示一阵再回来还是圆。
    func testUsageStaysQuietOnceSeen() {
        var queue = NoticeQueue([usage80])
        queue.fold()
        queue.update([.usage(percent: 85)!])
        check(queue, .usage(percent: 85), circle: true)
        queue.update([])
        queue.update([.usage(percent: 86)!])
        check(queue, .usage(percent: 86), circle: true)
        queue.update([.usage(percent: 90)!])
        check(queue, .usage(percent: 90))
    }

    /// 点的是正往回收的那一个：点不掉的算看过了，回来只是一个圆。
    func testTappingTheOneOnItsWayBack() {
        var queue = NoticeQueue([usage80])
        queue.update([usage80, .textCut])
        queue.acknowledge(usage80)
        check(queue, .textCut)
        queue.update([usage80])
        check(queue, usage80, circle: true)
    }

    /// 自己冒出来的黄色、红色震一下；点掉以后接着出来的、收成圆的、不是出问题的都不震。
    func testOnlyFreshTroubleAlerts() {
        var queue = NoticeQueue()
        func alerts(_ change: (inout NoticeQueue) -> Void) -> Bool {
            let previous = queue.front
            change(&queue)
            return queue.front?.alerts(after: previous) ?? false
        }
        XCTAssertFalse(alerts { $0.update([.connecting]) })
        XCTAssertTrue(alerts { $0.update([timeout]) })
        XCTAssertFalse(alerts { $0.fold() })
        XCTAssertFalse(alerts { $0.open() })
        XCTAssertTrue(alerts { $0.update([timeout, .recordingCut, .textCut]) }, "红的顶掉黄的")
        XCTAssertFalse(alerts { $0.update([timeout, .textCut]) }, "点掉一个，下一个接着出来")
        XCTAssertFalse(alerts { $0.update([timeout]) })
        XCTAssertFalse(alerts { $0.update([]) })
        XCTAssertFalse(alerts { $0.update([.saved]) })
    }
}

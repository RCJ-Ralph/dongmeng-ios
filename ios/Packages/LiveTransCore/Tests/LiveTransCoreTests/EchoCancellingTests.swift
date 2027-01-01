import XCTest
@testable import LiveTransCore

final class EchoCancellingTests: XCTestCase {
    /// 手机外放时开。有线耳机只在扬声器也要出声时开；蓝牙的先不开，免得变成电话音质（2026-12-30 Ralph 定）。
    func testWhenItIsNeeded() {
        for sharesSpeaker in [false, true] {
            XCTAssertTrue(EchoCancelling.isNeeded(on: .phone, sharesSpeaker: sharesSpeaker))
            XCTAssertEqual(EchoCancelling.isNeeded(on: .wired, sharesSpeaker: sharesSpeaker), sharesSpeaker)
            XCTAssertFalse(EchoCancelling.isNeeded(on: .bluetooth, sharesSpeaker: sharesSpeaker))
        }
    }

    /// 当音箱用：按设备记住，同一台放音乐和打电话的两个编号算一台。
    func testLoudDevicesAreRemembered() {
        let defaults = UserDefaults(suiteName: "loud-test")!
        defaults.removePersistentDomain(forName: "loud-test")
        XCTAssertFalse(LoudDevices.contains("00:11:22-tacl", in: defaults))
        LoudDevices.set("00:11:22-tacl", isLoud: true, in: defaults)
        LoudDevices.set("00:11:22-tacl", isLoud: true, in: defaults)
        XCTAssertTrue(LoudDevices.contains("00:11:22-tacl", in: defaults))
        XCTAssertTrue(LoudDevices.contains("00:11:22-tsco", in: defaults))
        XCTAssertFalse(LoudDevices.contains("00:11:33-tacl", in: defaults), "别的设备照常问")
        LoudDevices.set("00:11:22-tsco", isLoud: false, in: defaults)
        XCTAssertFalse(LoudDevices.contains("00:11:22-tacl", in: defaults))
        XCTAssertEqual(LoudDevices.name("my-speaker"), "my-speaker")
    }

    /// 低于两成才提醒；说完就走，排在黄的后面、绿的前面。
    func testQuietSpeaker() {
        XCTAssertTrue(SpeakerVolume.isTooLow(0))
        XCTAssertTrue(SpeakerVolume.isTooLow(0.19))
        XCTAssertFalse(SpeakerVolume.isTooLow(0.2))
        for isFocused in [false, true] { XCTAssertNil(CapsuleNotice.quiet.dwell(isFocused: isFocused)) }
        XCTAssertEqual(NoticeQueue([.quiet, .textCut]).front?.notice, .textCut)
        XCTAssertEqual(NoticeQueue([.saved, .quiet]).front?.notice, .quiet)
        XCTAssertNil(CapsuleNotice.quiet.action)
    }

    /// 偶尔停一两次照常接着开；一直停才不消回声。
    func testGivesUpOnlyWhenTheEngineKeepsStopping() {
        for stops in 0...5 { XCTAssertFalse(EchoCancelling.givesUp(stops: stops)) }
        XCTAssertTrue(EchoCancelling.givesUp(stops: 6))
    }

    /// 单向念到一半拔掉耳机就停；没插拔、刚插上、面对面的不归这条管。
    func testUnpluggingCutsOneWaySpeech() {
        XCTAssertTrue(SpeechResume.isCut(isSolo: true, headphonesBefore: true, headphonesNow: false))
        XCTAssertFalse(SpeechResume.isCut(isSolo: true, headphonesBefore: true, headphonesNow: true))
        XCTAssertFalse(SpeechResume.isCut(isSolo: true, headphonesBefore: false, headphonesNow: false))
        XCTAssertFalse(SpeechResume.isCut(isSolo: true, headphonesBefore: false, headphonesNow: true))
        XCTAssertFalse(SpeechResume.isCut(isSolo: false, headphonesBefore: true, headphonesNow: false))
    }

    /// 耳机没插拔就接着念，最多三次；插拔过一次都不接。
    func testSpeechResumesOnlyWhileHeadphonesStayTheSame() {
        for headphones in [false, true] {
            for resumes in 0..<SpeechResume.limit {
                XCTAssertTrue(SpeechResume.isAllowed(resumes: resumes, headphonesBefore: headphones, headphonesNow: headphones))
            }
            XCTAssertFalse(SpeechResume.isAllowed(resumes: SpeechResume.limit, headphonesBefore: headphones, headphonesNow: headphones))
            XCTAssertFalse(SpeechResume.isAllowed(resumes: 0, headphonesBefore: headphones, headphonesNow: !headphones))
        }
    }

    func testBacklogEndsWithItsLastPiece() {
        var backlog = SpeechBacklog()
        let first = backlog.add([1], speaker: .near), second = backlog.add([2], speaker: .near)
        XCTAssertFalse(backlog.finish(first.id))
        XCTAssertFalse(backlog.isEmpty)
        XCTAssertTrue(backlog.finish(second.id))
        XCTAssertTrue(backlog.isEmpty)
    }

    /// 换地方以后，内容和先后不变；原来那边迟到的「放完了」不能把新排的扣掉。
    func testMovingKeepsTheOrderAndIgnoresOldCallbacks() {
        var backlog = SpeechBacklog()
        let done = backlog.add([1], speaker: .near)
        let old = [backlog.add([2], speaker: .near), backlog.add([3], speaker: .far)]
        _ = backlog.finish(done.id)
        let new = backlog.renew()
        XCTAssertEqual(new.map(\.samples), [[2], [3]])
        XCTAssertEqual(new.map(\.speaker), [.near, .far])
        for item in old { XCTAssertFalse(backlog.finish(item.id)) }
        XCTAssertEqual(backlog.items, new)
        XCTAssertFalse(backlog.finish(new[0].id))
        XCTAssertTrue(backlog.finish(new[1].id))
    }

    /// 按话筒停掉以后，迟到的「放完了」也不算；下一句照常排。
    func testStoppingForgetsEverything() {
        var backlog = SpeechBacklog()
        let old = backlog.add([1], speaker: .near)
        backlog.clear()
        XCTAssertTrue(backlog.isEmpty)
        let next = backlog.add([2], speaker: .far)
        XCTAssertFalse(backlog.finish(old.id))
        XCTAssertEqual(backlog.items, [next])
    }

    /// 按话筒：正念着的那一轮整个拿掉，后面排着的留下，迟到的「放完了」不算数。
    func testSkippingKeepsTheNextSentence() {
        var backlog = SpeechBacklog()
        let a = UUID(), b = UUID()
        let old = [backlog.add([1], speaker: .near, turn: a), backlog.add([2], speaker: .near, turn: a), backlog.add([3], speaker: .far, turn: b)]
        XCTAssertEqual(backlog.playing, a)
        XCTAssertEqual(backlog.turns, [a, b])
        let rest = backlog.skip()
        XCTAssertEqual(rest.map(\.samples), [[3]])
        XCTAssertEqual(rest.map(\.speaker), [.far])
        XCTAssertEqual(backlog.playing, b)
        for item in old { XCTAssertFalse(backlog.finish(item.id)) }
        XCTAssertEqual(backlog.items, rest)
        XCTAssertTrue(backlog.skip().isEmpty)
        XCTAssertTrue(backlog.isEmpty)
        XCTAssertTrue(backlog.skip().isEmpty, "没在念也不出错")
    }

    /// 没标是哪一轮的（单向翻译）：一起停。
    func testSkippingWithoutTurnsStopsEverything() {
        var backlog = SpeechBacklog()
        _ = backlog.add([1], speaker: nil)
        _ = backlog.add([2], speaker: nil)
        XCTAssertTrue(backlog.skip().isEmpty)
        XCTAssertTrue(backlog.isEmpty)
    }

    /// 要靠回声消除的就是这两种：话筒开着，译文却正在念。
    /// 一、按下时上一句还没开始念，按着的时候它的译文到了。「一按话筒就停播」只停正在念的，这句照常念。
    func testTheSentenceBeforeCanSpeakWhileTheMicrophoneIsOpen() {
        var timeline = ConversationTimeline()
        let before = UUID(), talking = UUID()
        timeline.begin(before, side: .near)
        timeline.silence()
        timeline.begin(talking, side: .far)
        XCTAssertEqual(timeline.audio(before, data: Data([1])).map(\.data), [Data([1])])
    }

    /// 二、说得很久自动换了一段，前一段翻好了，人还在说。
    func testAnEarlierPartCanSpeakWhileTheSamePersonGoesOn() {
        var timeline = ConversationTimeline()
        let part = UUID(), next = UUID()
        timeline.begin(part, side: .near)
        timeline.begin(next, side: .near)
        XCTAssertEqual(timeline.audio(part, data: Data([1])).map(\.data), [Data([1])])
    }

    /// 「一按话筒就停播」不变：正在念的停掉，后面传来的也不念。
    func testPressingStillStopsWhatIsBeingSpoken() {
        var timeline = ConversationTimeline()
        let speaking = UUID()
        timeline.begin(speaking, side: .near)
        XCTAssertFalse(timeline.audio(speaking, data: Data([1])).isEmpty)
        timeline.silence()
        XCTAssertTrue(timeline.audio(speaking, data: Data([2])).isEmpty)
    }

    /// 外放、又没有回声消除时，有人说话要先停念；讨论、短频快一样。
    func testOnlyTheSpeakerWithoutCancellingYields() {
        XCTAssertTrue(EchoCancelling.mustYield(isCancelling: false, headphones: false))
        XCTAssertFalse(EchoCancelling.mustYield(isCancelling: false, headphones: true), "戴着耳机收不进去")
        XCTAssertFalse(EchoCancelling.mustYield(isCancelling: true, headphones: false), "消着回声照念")
    }
}

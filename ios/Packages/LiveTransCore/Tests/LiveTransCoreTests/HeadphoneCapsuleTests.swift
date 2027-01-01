import XCTest
@testable import LiveTransCore

/// 耳机那团和状态提醒在同一行里怎么排（2026-12-30 Ralph 看过小样定的）。
final class HeadphoneCapsuleTests: XCTestCase {
    private let red = CapsuleNotice.failure("登录已过期"), yellow = CapsuleNotice.failure("翻译连接超时"), grey = CapsuleNotice.connecting
    private let face = HeadphoneCapsule.Scene.face(canSplit: true)

    private func open(_ notice: CapsuleNotice) -> NoticeQueue.Front { .init(notice: notice, isCircle: false, turn: 1) }
    private func circle(_ notice: CapsuleNotice) -> NoticeQueue.Front { .init(notice: notice, isCircle: true, turn: 1) }
    private func shown(_ capsule: HeadphoneCapsule, _ front: NoticeQueue.Front? = nil, use: HeadphoneUse = .onlyMe) -> NoticeQueue.Front? {
        capsule.first(front, use: use)
    }

    private func connected(_ scene: HeadphoneCapsule.Scene? = nil, asked: Bool = false, asks: Bool = true, front: NoticeQueue.Front? = nil,
                           isBusy: Bool = false) -> HeadphoneCapsule {
        var capsule = HeadphoneCapsule(hasAsked: asked)
        capsule.connect(scene ?? face, asks: asks, front: front, isBusy: isBusy)
        return capsule
    }

    func testColoursAreWhatTheTestsAssume() {
        XCTAssertEqual(red.tone, .danger)
        XCTAssertEqual(yellow.tone, .warning)
        XCTAssertGreaterThan(grey.urgency, yellow.urgency)
        XCTAssertEqual(CapsuleNotice.saved.tone, .success)
    }

    func testNothingWithoutHeadphones() {
        let capsule = HeadphoneCapsule()
        XCTAssertNil(shown(capsule))
        XCTAssertEqual(shown(capsule, open(red)), open(red), "没连耳机和现在一样")
        XCTAssertNil(capsule.second(circle(red)))
    }

    func testFirstTimeHasBothNamesAndStaysLonger() {
        var capsule = connected()
        XCTAssertEqual(shown(capsule)?.isCircle, false)
        XCTAssertEqual(shown(capsule)?.notice.headphones?.layout, .full)
        XCTAssertEqual(shown(capsule)?.notice.dwell(isFocused: false), 7)
        capsule.rest()
        XCTAssertEqual(shown(capsule)?.isCircle, true, "没选，7 秒后收成小圆")
        XCTAssertEqual(shown(capsule)?.notice.headphones?.layout, .full, "收的路上样子不变")
        capsule.disconnect()
        XCTAssertNil(shown(capsule))
        capsule.connect(face, asks: true, front: nil, isBusy: false)
        XCTAssertEqual(shown(capsule)?.notice.headphones?.layout, .short, "以后没选中的只留图标")
        XCTAssertEqual(shown(capsule)?.notice.dwell(isFocused: true), 4)
    }

    /// 一分钟内断开又连回来，和单声道的耳机：只有小圆。
    func testOnlyACircle() {
        let back = connected(asks: false), mono = connected(.face(canSplit: false))
        for capsule in [back, mono] {
            XCTAssertEqual(shown(capsule)?.isCircle, true)
            XCTAssertFalse(capsule.isDue(front: nil, isBusy: false, isHeld: false))
        }
        XCTAssertEqual(shown(mono, use: .oneEach)?.notice.headphones?.use, .onlyMe)
        XCTAssertEqual(shown(mono)?.notice.headphones?.canChoose, false)
    }

    func testChannelsChangingDoesNotAskAgain() {
        var capsule = connected()
        capsule.fold()
        capsule.change(.face(canSplit: false))
        XCTAssertFalse(capsule.isOpen)
        capsule.change(face)
        XCTAssertFalse(capsule.isOpen)
        XCTAssertFalse(capsule.isDue(front: nil, isBusy: false, isHeld: false))
    }

    func testChoosingOneEachTellsWhichEar() {
        var capsule = connected()
        let turn = shown(capsule)?.turn
        capsule.choose(.oneEach, changed: true)
        XCTAssertNotEqual(shown(capsule, use: .oneEach)?.turn, turn, "停留时间从头算")
        XCTAssertEqual(shown(capsule, use: .oneEach)?.notice.headphones?.dwell, HeadphoneCapsule.chosenDwell)
        capsule.rest()
        XCTAssertEqual(shown(capsule, use: .oneEach)?.notice.headphones?.isTip, true)
        XCTAssertEqual(shown(capsule, use: .oneEach)?.notice.headphones?.dwell, 2.5)
        capsule.rest()
        XCTAssertEqual(shown(capsule, use: .oneEach)?.isCircle, true)
        // 本来就是「一人一只」，又点了一下：不再提示。
        capsule.ask()
        capsule.choose(.oneEach, changed: false)
        capsule.rest()
        XCTAssertEqual(shown(capsule, use: .oneEach)?.isCircle, true)
        capsule.ask()
        capsule.choose(.onlyMe, changed: true)
        capsule.rest()
        XCTAssertEqual(shown(capsule)?.isCircle, true, "「只有我戴」不用提示")
    }

    func testSoloOnlyTells() {
        var capsule = connected(.solo)
        XCTAssertEqual(shown(capsule, use: .oneEach)?.notice.headphones?.layout, .solo)
        XCTAssertEqual(shown(capsule)?.notice.headphones?.canChoose, false)
        XCTAssertEqual(shown(capsule)?.notice.dwell(isFocused: false), 2.4)
        capsule.rest()
        XCTAssertEqual(shown(capsule)?.isCircle, true, "一直留着小圆")
        XCTAssertFalse(capsule.hasAsked, "单向没让人选，不算问过")
    }

    func testTalkingFoldsRightAway() {
        var capsule = connected()
        capsule.fold()
        XCTAssertFalse(capsule.isOpen)
        XCTAssertTrue(capsule.hasAsked)
    }

    func testMoreUrgentTakesOverAndHeadphonesAskAgain() {
        for notice in [red, yellow] {
            var capsule = connected()
            capsule.update(front: open(notice), isHeld: false, isBusy: false)
            XCTAssertEqual(shown(capsule, open(notice)), open(notice))
            XCTAssertNil(capsule.second(open(notice)))
            XCTAssertFalse(capsule.isDue(front: open(notice), isBusy: false, isHeld: false))
            capsule.update(front: nil, isHeld: false, isBusy: false)
            XCTAssertTrue(capsule.isDue(front: nil, isBusy: false, isHeld: false), "没选过，点掉以后再问一次")
            XCTAssertFalse(capsule.isDue(front: nil, isBusy: true, isHeld: false), "有人在说话先不出来")
            capsule.ask()
            XCTAssertTrue(capsule.isOpen)
        }
        var capsule = connected(asked: true)
        capsule.update(front: open(red), isHeld: false, isBusy: false)
        capsule.update(front: nil, isHeld: false, isBusy: false)
        XCTAssertFalse(capsule.isDue(front: nil, isBusy: false, isHeld: false), "选过的不再问")
    }

    func testGreyWaits() {
        var capsule = connected()
        capsule.update(front: open(grey), isHeld: false, isBusy: false)
        XCTAssertTrue(capsule.isOpen, "「正在连接」不抢")
        capsule.fold()
        capsule.update(front: open(grey), isHeld: false, isBusy: true)
        XCTAssertNotNil(shown(capsule, open(grey))?.notice.headphones, "有人在说，也等着")
        capsule.update(front: open(grey), isHeld: false, isBusy: false)
        XCTAssertEqual(shown(capsule, open(grey)), open(grey))
    }

    /// 耳机展开着的时候来了灰的：一收成圆就轮到它，有人在说、手指按着时再等等。
    func testGreyIsNextOnceFolded() {
        var capsule = connected()
        XCTAssertFalse(capsule.isNext(isBusy: false, isHeld: false), "没有灰的在等")
        capsule.update(front: open(grey), isHeld: false, isBusy: false)
        XCTAssertFalse(capsule.isNext(isBusy: false, isHeld: false), "还展开着")
        capsule.fold()
        XCTAssertTrue(capsule.isNext(isBusy: false, isHeld: false))
        XCTAssertFalse(capsule.isNext(isBusy: true, isHeld: false))
        XCTAssertFalse(capsule.isNext(isBusy: false, isHeld: true))
        XCTAssertEqual(shown(capsule, open(grey))?.isCircle, true, "隔一下，先看到小圆")
        capsule.update(front: open(grey), isHeld: false, isBusy: false)
        XCTAssertEqual(shown(capsule, open(grey)), open(grey))
        XCTAssertFalse(capsule.isNext(isBusy: false, isHeld: false), "已经在说了")
        capsule.update(front: nil, isHeld: false, isBusy: false)
        XCTAssertFalse(capsule.isNext(isBusy: false, isHeld: false))
        XCTAssertEqual(shown(capsule)?.isCircle, true, "说完还是小圆")

        var gone = connected()
        gone.update(front: open(grey), isHeld: false, isBusy: false)
        gone.update(front: nil, isHeld: false, isBusy: false)
        gone.fold()
        XCTAssertFalse(gone.isNext(isBusy: false, isHeld: false), "等的时候自己没了，就不说了")

        var saved = connected()
        saved.update(front: open(.saved), isHeld: false, isBusy: false)
        saved.fold()
        XCTAssertFalse(saved.isNext(isBusy: false, isHeld: false), "绿的跳过，不补")
    }

    func testSavedIsSkippedWhileOpen() {
        var capsule = connected()
        capsule.update(front: open(.saved), isHeld: false, isBusy: false)
        capsule.fold()
        capsule.update(front: open(.saved), isHeld: false, isBusy: false)
        XCTAssertNotNil(shown(capsule, open(.saved))?.notice.headphones, "这一次不说了")
        capsule.update(front: nil, isHeld: false, isBusy: false)
        capsule.update(front: open(.saved), isHeld: false, isBusy: false)
        XCTAssertEqual(shown(capsule, open(.saved)), open(.saved), "下一次照常说")
    }

    func testNothingSwapsUnderAFinger() {
        var capsule = connected()
        capsule.update(front: open(red), isHeld: true, isBusy: false)
        XCTAssertTrue(capsule.isOpen)
        capsule.update(front: open(red), isHeld: false, isBusy: false)
        XCTAssertFalse(capsule.isOpen)
    }

    func testTwoCirclesSideBySide() {
        var capsule = connected()
        XCTAssertNil(capsule.second(circle(yellow)), "展开着的时候只有它")
        capsule.fold()
        XCTAssertNotNil(shown(capsule, circle(yellow))?.notice.headphones)
        XCTAssertEqual(capsule.second(circle(yellow)), yellow)
        // 点了提醒圆：有人在说也拉开。
        capsule.yield()
        capsule.update(front: open(yellow), isHeld: true, isBusy: true)
        XCTAssertEqual(shown(capsule, open(yellow)), open(yellow))
    }

    func testWaitsForWhatIsAlreadyThere() {
        for capsule in [connected(front: open(yellow)), connected(front: circle(red)), connected(isBusy: true)] {
            XCTAssertFalse(capsule.isOpen)
        }
        var capsule = connected(front: open(yellow))
        capsule.update(front: circle(yellow), isHeld: false, isBusy: false)
        XCTAssertTrue(capsule.isDue(front: circle(yellow), isBusy: false, isHeld: false), "黄的收成圆就算看过")
        XCTAssertFalse(connected(front: circle(red)).isDue(front: circle(red), isBusy: false, isHeld: false), "红的没点掉不问")
    }

    func testFocusKeepsNoCircle() {
        var capsule = connected()
        XCTAssertNotNil(capsule.first(nil, use: .onlyMe, isFocused: true)?.notice.headphones, "专注时也让他选")
        capsule.fold()
        XCTAssertNil(capsule.first(nil, use: .onlyMe, isFocused: true))
        XCTAssertEqual(capsule.first(circle(yellow), use: .onlyMe, isFocused: true), circle(yellow))
        XCTAssertNil(capsule.second(circle(yellow), isFocused: true))
    }

    func testLitSides() {
        XCTAssertTrue(HeadphoneFace(use: .onlyMe, sounding: [.bothEars]).isLeftLit)
        let both = HeadphoneFace(use: .oneEach, sounding: [.leftEar, .rightEar]), speaker = HeadphoneFace(use: .onlyMe, sounding: [.speaker])
        XCTAssertTrue(both.isLeftLit && both.isRightLit)
        XCTAssertFalse(speaker.isLeftLit || speaker.isRightLit, "从扬声器出来的，耳机不亮")
        XCTAssertFalse(HeadphoneFace(use: .oneEach, sounding: [.rightEar]).isLeftLit)
    }

    // MARK: - 推白键

    /// 每 0.01 秒一步，从 `from` 挪到 `to`，松手前停 `rest` 秒。
    private func slide(from: CGFloat, to: CGFloat, steps: Int, knob: CGFloat, rest: Double = 0, isCancelled: Bool = false) -> HeadphoneUse? {
        var slide = HeadphoneSlide(at: from, time: 0, isCircle: false), time = 0.0
        for step in 1...steps {
            time = Double(step) * 0.01
            let x = from + (to - from) * CGFloat(step) / CGFloat(steps)
            if slide.starts(at: x) { slide.begin(at: x, time: time, knob: knob) }
            if slide.isSliding { _ = slide.move(to: x, time: time, run: 108) }
        }
        return slide.isSliding ? slide.end(time: time + rest, isCancelled: isCancelled).use : nil
    }

    func testATinyMoveIsATap() {
        XCTAssertNil(slide(from: 100, to: 97, steps: 5, knob: 1))
    }

    func testFollowsTheFinger() {
        var slide = HeadphoneSlide(at: 200, time: 0, isCircle: false)
        XCTAssertTrue(slide.starts(at: 195))
        slide.begin(at: 195, time: 0.01, knob: 1)
        XCTAssertEqual(slide.move(to: 195, time: 0.02, run: 108).knob, 1, "刚开始不跳")
        XCTAssertEqual(slide.move(to: 141, time: 0.5, run: 108).knob, 0.5, accuracy: 0.001)
    }

    /// 滑过四成就换，慢慢松手；不到就回去。
    func testPastFourTenths() {
        XCTAssertEqual(slide(from: 200, to: 145, steps: 60, knob: 1, rest: 0.2), .oneEach)
        XCTAssertEqual(slide(from: 200, to: 165, steps: 60, knob: 1, rest: 0.2), .onlyMe)
        XCTAssertEqual(slide(from: 100, to: 155, steps: 60, knob: 0, rest: 0.2), .onlyMe)
        XCTAssertEqual(slide(from: 100, to: 135, steps: 60, knob: 0, rest: 0.2), .oneEach)
    }

    func testAQuickFlickCounts() {
        XCTAssertEqual(slide(from: 200, to: 175, steps: 4, knob: 1), .oneEach)
        XCTAssertEqual(slide(from: 200, to: 175, steps: 4, knob: 1, rest: 0.2), .onlyMe, "停住再松手不算拨")
        XCTAssertEqual(slide(from: 200, to: 120, steps: 4, knob: 1, isCancelled: true), .onlyMe, "被系统打断的按原来的")
    }

    // MARK: - 单向：提醒在右，耳机在左

    /// 红的、黄的来了，耳机收成小圆，留在旁边。
    func testSoloKeepsTheEarBesideTheNotice() {
        var capsule = connected(.solo)
        XCTAssertEqual(capsule.soloEar(use: .onlyMe)?.isCircle, false, "刚连上说一句")
        XCTAssertNil(capsule.soloNotice(nil))
        capsule.update(front: open(red), isHeld: false, isBusy: false)
        XCTAssertEqual(capsule.soloNotice(open(red)), open(red))
        XCTAssertEqual(capsule.soloEar(use: .onlyMe)?.isCircle, true)
        capsule.update(front: circle(red), isHeld: false, isBusy: false)
        XCTAssertEqual(capsule.soloNotice(circle(red)), circle(red))
        XCTAssertEqual(capsule.soloEar(use: .onlyMe)?.isCircle, true)
        capsule.disconnect()
        XCTAssertEqual(capsule.soloNotice(circle(red)), circle(red))
        XCTAssertNil(capsule.soloEar(use: .onlyMe))
    }

    /// 灰的等耳机那句说完；绿的这一次不说。
    func testSoloGreyWaitsForTheEar() {
        var capsule = connected(.solo)
        capsule.update(front: open(grey), isHeld: false, isBusy: false)
        XCTAssertNil(capsule.soloNotice(open(grey)))
        XCTAssertEqual(capsule.soloEar(use: .onlyMe)?.isCircle, false)
        capsule.rest()
        XCTAssertTrue(capsule.isNext(isBusy: false, isHeld: false))
        capsule.update(front: open(grey), isHeld: false, isBusy: false)
        XCTAssertEqual(capsule.soloNotice(open(grey)), open(grey))
        XCTAssertEqual(capsule.soloEar(use: .onlyMe)?.isCircle, true)

        var skips = connected(.solo)
        skips.update(front: open(.saved), isHeld: false, isBusy: false)
        XCTAssertNil(skips.soloNotice(open(.saved)))
    }

    /// 点右边的提醒圆：耳机那句马上收。
    func testSoloNoticeOpensOverTheEar() {
        var capsule = connected(.solo)
        XCTAssertEqual(capsule.soloNotice(circle(yellow)), circle(yellow), "收成圆的不挡耳机那句")
        capsule.yield()
        XCTAssertEqual(capsule.soloNotice(open(yellow)), open(yellow))
        XCTAssertEqual(capsule.soloEar(use: .onlyMe)?.isCircle, true)
    }

    /// 单向的图标不分哪只在出声；面对面没有这一行。
    func testSoloEarIsNeverLit() {
        let face = connected(.solo).soloEar(use: .onlyMe)?.notice.headphones
        XCTAssertEqual(face?.layout, .solo)
        XCTAssertEqual(face?.isLeftLit, false)
        XCTAssertEqual(face?.isRightLit, false)
        XCTAssertNil(connected().soloEar(use: .onlyMe))
    }
}

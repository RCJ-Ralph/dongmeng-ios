import XCTest
@testable import LiveTransCore

/// 面对面戴耳机（2026-12-30 Ralph 定的规则）。
final class HeadphoneSpeechTests: XCTestCase {
    private let ears = SpeechSwitch(exit: .ears), speaker = SpeechSwitch(exit: .speaker)

    /// 每句一轮：`near` 是我说的（对方听），`far` 是对方说的（我听）。
    private func queue(_ use: HeadphoneUse, _ sides: SubtitleTranscript.Side..., pieces: Int = 2) -> (EarQueue, [UUID]) {
        var queue = EarQueue(use: use), turns: [UUID] = []
        for (number, side) in sides.enumerated() {
            let turn = UUID()
            turns.append(turn)
            for piece in 0..<pieces { queue.add([Int16(number * 10 + piece)], speaker: side, line: turn, turn: turn) }
        }
        return (queue, turns)
    }

    private func played(_ step: EarQueue.Step) -> [Int] {
        guard case .play(let pieces) = step else { return [] }
        return pieces.map { Int($0.item.samples[0]) }
    }

    private func finishAll(_ queue: inout EarQueue, _ step: EarQueue.Step) {
        guard case .play(let pieces) = step else { return XCTFail("没在念") }
        for piece in pieces { queue.finish(piece.item.id) }
    }

    func testWhoHearsWhat() {
        let mine = EarQueue(use: .onlyMe), each = EarQueue(use: .oneEach)
        XCTAssertEqual(mine.place(for: .init(hearing: .far)), .bothEars, "对方说的进我两只耳机")
        XCTAssertEqual(mine.place(for: .init(hearing: .near)), .speaker, "我说的从手机放给对方")
        XCTAssertEqual(each.place(for: .init(hearing: .far)), .leftEar, "左耳我")
        XCTAssertEqual(each.place(for: .init(hearing: .near)), .rightEar, "右耳对方")
        XCTAssertEqual(SpeechPlace.leftEar.frame(16_384).right, 0)
        XCTAssertEqual(SpeechPlace.rightEar.frame(16_384).left, 0)
        XCTAssertEqual(SpeechPlace.speaker.frame(16_384).left, 0.5)
    }

    func testOneEachPlaysBothAtOnce() {
        var (queue, turns) = self.queue(.oneEach, .far, .near)
        XCTAssertEqual(Set(played(queue.next(ears))), [0, 1, 10, 11])
        XCTAssertEqual(Set(queue.places), [.leftEar, .rightEar])
        XCTAssertEqual(queue.voiced, Set(turns))
        XCTAssertEqual(queue.next(ears), .rest, "交出去的不给第二遍")
    }

    /// 同一只耳朵里还是一句接一句。
    func testOneEarTakesTurns() {
        var (queue, _) = self.queue(.oneEach, .far, .far)
        let first = queue.next(ears)
        XCTAssertEqual(played(first), [0, 1])
        finishAll(&queue, first)
        XCTAssertEqual(played(queue.next(ears)), [10, 11])
    }

    func testOnlyMeSwitchesBetweenSentences() {
        var (queue, _) = self.queue(.onlyMe, .far, .near)
        let first = queue.next(ears)
        XCTAssertEqual(played(first), [0, 1], "我说的那句要换到手机，等这句念完")
        XCTAssertEqual(queue.next(ears), .rest)
        finishAll(&queue, first)
        XCTAssertEqual(queue.next(ears), .move(to: .speaker))
        XCTAssertFalse(queue.isSounding, "没换好不算在念")
        XCTAssertEqual(played(queue.next(speaker)), [10, 11], "换好从第一个字念")
        XCTAssertEqual(queue.places, [.speaker])
    }

    func testTalkingStopsWhatThatPersonHears() {
        for (side, stays) in [(SubtitleTranscript.Side.near, SpeechPlace.rightEar), (.far, .leftEar)] {
            var (queue, turns) = self.queue(.oneEach, .far, .near)
            _ = queue.next(ears)
            let cut = queue.talk(side)
            XCTAssertEqual(cut.turns, [side == .near ? turns[0] : turns[1]])
            XCTAssertEqual(cut.stopped.count, 1)
            XCTAssertEqual(queue.places, [stays], "另一边不受影响")
        }
        var (mine, turns) = self.queue(.onlyMe, .near)
        _ = mine.next(speaker)
        XCTAssertEqual(mine.talk(.far).turns, Set(turns), "只有我戴：对方按下停扬声器")
        XCTAssertTrue(mine.isEmpty, "不补念")
    }

    func testWhatIsQueuedWaitsForRelease() {
        var (queue, _) = self.queue(.oneEach, .far, .far)
        _ = queue.next(ears)
        _ = queue.talk(.near)
        XCTAssertEqual(queue.next(ears), .rest)
        _ = queue.talk(nil)
        XCTAssertEqual(played(queue.next(ears)), [10, 11])
    }

    /// 手机放出来又没有消回声：会被话筒收进去再翻一遍，按着时不放。
    func testAloudWaitsWithoutEchoCancelling() {
        var (queue, _) = self.queue(.onlyMe, .near)
        _ = queue.talk(.near)
        XCTAssertEqual(queue.next(speaker), .rest)
        queue.isCancelling = true
        XCTAssertEqual(played(queue.next(speaker)), [0, 1])
    }

    /// 蓝牙先不消回声：不管谁那边的话筒开着，按住还是锁定，扬声器都不出声，期间新到的也不出，松手以后按先后念。
    func testSpeakerStaysSilentWhileAnyMicrophoneIsOpen() {
        for side in [SubtitleTranscript.Side.near, .far] {
            var (queue, turns) = self.queue(.onlyMe, .near, .near)
            XCTAssertEqual(played(queue.next(speaker)), [0, 1])
            XCTAssertEqual(queue.talk(side).turns, [turns[0]], "正在念的那句断掉")
            XCTAssertEqual(queue.next(speaker), .rest, "排着的等")
            queue.add([50], speaker: .near, turn: UUID())
            queue.add([60], speaker: .near, turn: UUID())
            XCTAssertEqual(queue.next(speaker), .rest, "话筒开着时新到的也等")
            XCTAssertTrue(queue.places.isEmpty)
            XCTAssertTrue(queue.talk(side).turns.isEmpty, "锁定时一句接一句，再看一次也不丢")
            _ = queue.talk(nil)
            var heard: [Int] = []
            while case .play(let pieces) = queue.next(speaker) {
                XCTAssertTrue(pieces.allSatisfy { $0.place == .speaker })
                heard += pieces.map { Int($0.item.samples[0]) }
                pieces.forEach { queue.finish($0.item.id) }
            }
            XCTAssertEqual(heard, [10, 11, 50, 60], "断掉的不补念，其余按先后")
        }
    }

    /// 换不回耳机，本来进耳机的也从扬声器出来：一样不能出声。
    func testStuckOnTheSpeakerCountsAsAloud() {
        var road = SpeechSwitch(exit: .speaker)
        XCTAssertFalse(road.isStuckAloud)
        _ = road.want(.ears, at: 0)
        XCTAssertFalse(road.isStuckAloud, "还在换")
        XCTAssertTrue(road.giveUp(at: 3))
        XCTAssertTrue(road.isStuckAloud)
        var (queue, turns) = self.queue(.onlyMe, .far, .far)
        XCTAssertEqual(played(queue.next(road)), [0, 1])
        XCTAssertEqual(queue.talk(.far).turns, [turns[0]], "对方开着话筒，也会收进去")
        XCTAssertEqual(queue.next(road), .rest)
        _ = queue.talk(nil)
        XCTAssertEqual(played(queue.next(road)), [10, 11])
        road.arrived(.ears)
        XCTAssertFalse(road.isStuckAloud, "换回来了")
    }

    /// 念到一半话筒的引擎停了，剩下的还没接上，这时又不消回声了：剩下的半句不要，不能松手以后冒出来。
    func testHalfASentenceIsNotLeftForLater() {
        var (queue, turns) = self.queue(.onlyMe, .near, .near)
        queue.isCancelling = true
        _ = queue.talk(.near)
        _ = queue.next(speaker)
        queue.finish(1)
        queue.renew()
        queue.isCancelling = false
        XCTAssertEqual(queue.next(speaker), .rest)
        XCTAssertEqual(queue.talk(.near).turns, [turns[0]])
        _ = queue.talk(nil)
        XCTAssertEqual(played(queue.next(speaker)), [10, 11])
    }

    func testSwitchesEarlyOnlyWhenIWearBoth() {
        var mine = EarQueue(use: .onlyMe), each = EarQueue(use: .oneEach)
        XCTAssertNil(mine.early)
        _ = mine.talk(.near)
        XCTAssertEqual(mine.early, .speaker)
        _ = mine.talk(.far)
        XCTAssertEqual(mine.early, .ears)
        _ = each.talk(.near)
        XCTAssertNil(each.early)
        var (busy, _) = self.queue(.onlyMe, .far)
        _ = busy.next(ears)
        _ = busy.talk(.far)
        XCTAssertNil(busy.early, "念着的时候不换")
    }

    func testChangingTheUseWaitsForTheNextSentence() {
        var (queue, turns) = self.queue(.oneEach, .far)
        _ = queue.next(ears)
        queue.use = .onlyMe
        queue.add([5], speaker: .far, turn: turns[0])
        queue.add([20], speaker: .far, turn: UUID())
        guard case .play(let same) = queue.next(ears) else { return XCTFail("同一句接着念") }
        XCTAssertEqual(same.map(\.place), [.leftEar])
        for id in 1...3 { queue.finish(id) }
        guard case .play(let next) = queue.next(ears) else { return XCTFail("下一句") }
        XCTAssertEqual(next.map(\.place), [.bothEars])
    }

    func testUnpluggingKeepsOnlyTheSpeaker() {
        var (each, turns) = self.queue(.oneEach, .far, .near)
        _ = each.next(ears)
        let gone = each.unplug()
        XCTAssertEqual(gone.turns, Set(turns))
        XCTAssertTrue(gone.rest.isEmpty)
        XCTAssertTrue(each.isEmpty)
        var (mine, both) = self.queue(.onlyMe, .near, .far)
        _ = mine.next(speaker)
        mine.finish(1)
        let left = mine.unplug()
        XCTAssertEqual(left.turns, [both[1]])
        XCTAssertEqual(left.rest.map { $0.samples[0] }, [1], "扬声器那句念完")
    }

    func testEngineStopGivesTheRestAgain() {
        var (queue, _) = self.queue(.oneEach, .far, .near)
        _ = queue.next(ears)
        queue.finish(1)
        queue.renew()
        queue.finish(2)
        XCTAssertEqual(Set(played(queue.next(ears))), [1, 10, 11], "原来那边再来的「放完了」不算数")
        XCTAssertEqual(queue.drain().map { $0.samples[0] }, [1, 10, 11], "先后不变")
    }

    // MARK: - 左右对调、只念给对方的那一句

    func testSwappedEars() {
        var (queue, turns) = self.queue(.oneEach, .far)
        _ = queue.next(ears)
        queue.isSwapped = true
        XCTAssertEqual(queue.place(for: .init(hearing: .far)), .rightEar, "右耳我")
        XCTAssertEqual(queue.place(for: .init(hearing: .near)), .leftEar, "左耳对方")
        queue.add([5], speaker: .far, turn: turns[0])
        queue.add([20], speaker: .far, turn: UUID())
        guard case .play(let same) = queue.next(ears) else { return XCTFail("同一句接着念") }
        XCTAssertEqual(same.map(\.place), [.leftEar], "念到一半不换")
        for id in 1...3 { queue.finish(id) }
        guard case .play(let next) = queue.next(ears) else { return XCTFail("下一句") }
        XCTAssertEqual(next.map(\.place), [.rightEar])
        queue.use = .onlyMe
        XCTAssertEqual(queue.place(for: .init(hearing: .far)), .bothEars, "只有我戴不分左右")
    }

    func testSwapIsRemembered() {
        let name = "HeadphoneSwapTests", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertFalse(HeadphoneUse.isSwapped(in: defaults), "默认右耳给对方")
        defaults.set(true, forKey: HeadphoneUse.swapKey)
        XCTAssertTrue(HeadphoneUse.isSwapped(in: defaults))
    }

    func testGreetingGoesOnlyToThePartner() throws {
        var queue = EarQueue(use: .oneEach)
        let id = try XCTUnwrap(queue.greet())
        XCTAssertTrue(queue.greet([1], in: id))
        guard case .play(let pieces) = queue.next(ears) else { return XCTFail("没念") }
        XCTAssertEqual(pieces.map(\.place), [.rightEar], "我这只不响")
        XCTAssertTrue(queue.voiced.isEmpty, "不对应屏幕上任何一句")
        XCTAssertTrue(queue.endGreeting(), "正念着，要停")
        XCTAssertTrue(queue.isEmpty)
        XCTAssertFalse(queue.greet([2], in: id), "停了以后，剩下的不要")
        XCTAssertFalse(queue.endGreeting())
    }

    func testGreetingGivesWay() {
        var mine = EarQueue(use: .onlyMe)
        XCTAssertNil(mine.greet(), "只有我戴不念")
        var (busy, _) = self.queue(.oneEach, .far)
        XCTAssertNil(busy.greet(), "有译文要念")
        var held = EarQueue(use: .oneEach)
        _ = held.talk(.far)
        XCTAssertNil(held.greet(), "有人按着话筒")
    }

    func testGreetingLines() {
        XCTAssertEqual(HeadphoneGreeting.line(for: "zh")?.text, "译文会从这里念给您听。")
        XCTAssertEqual(HeadphoneGreeting.line(for: "en-US"), HeadphoneGreeting.line(for: "en"))
        XCTAssertNil(HeadphoneGreeting.line(for: nil), "语言没选好")
        for unsure in ["km", "lo", "my", "fil"] { XCTAssertNil(HeadphoneGreeting.line(for: unsure), unsure) }
    }

    // MARK: - 换从哪边出声

    func testSpeechWaitsForTheSwitch() {
        var road = SpeechSwitch(exit: .ears)
        XCTAssertFalse(road.want(.ears, at: 0), "本来就在这边")
        XCTAssertTrue(road.want(.speaker, at: 0))
        XCTAssertFalse(road.want(.speaker, at: 1), "叫过了，不重复叫")
        XCTAssertFalse(road.canSpeak(.speaker), "没换好先等着")
        XCTAssertFalse(road.canSpeak(.ears), "正在换，两边都不念")
        road.arrived(.ears)
        XCTAssertFalse(road.canSpeak(.speaker), "别的变化不算换好")
        road.arrived(.speaker)
        XCTAssertTrue(road.canSpeak(.speaker))
        XCTAssertFalse(road.canSpeak(.ears))
    }

    func testGivesUpAfterThreeSeconds() {
        var road = SpeechSwitch(exit: .ears)
        XCTAssertTrue(road.want(.speaker, at: 10))
        XCTAssertFalse(road.giveUp(at: 12.9))
        XCTAssertTrue(road.giveUp(at: 13))
        XCTAssertTrue(road.canSpeak(.speaker), "从现在能出声的地方念")
        XCTAssertFalse(road.want(.speaker, at: 14), "不再试")
    }

    // MARK: - 连上、断开

    func testEveryConnectionStartsFromTheUsual() {
        var link = HeadphoneLink(usual: .onlyMe)
        XCTAssertTrue(link.connect(channels: 2, usual: .onlyMe, at: 0))
        XCTAssertFalse(link.connect(channels: 2, usual: .onlyMe, at: 1), "本来就连着")
        link.choose(.oneEach)
        link.disconnect(at: 100)
        XCTAssertFalse(link.connect(channels: 2, usual: .onlyMe, at: 159), "1 分钟内连回来不再问")
        XCTAssertEqual(link.use, .oneEach)
        link.disconnect(at: 200)
        XCTAssertTrue(link.connect(channels: 2, usual: .onlyMe, at: 260))
        XCTAssertEqual(link.use, .onlyMe)
    }

    func testMonoCannotSplit() {
        var link = HeadphoneLink(usual: .oneEach)
        link.connect(channels: 1, usual: .oneEach, at: 0)
        XCTAssertFalse(link.canSplit)
        XCTAssertEqual(link.use, .onlyMe)
    }

    func testNewSpeechWaitsTwoSecondsAfterUnplugging() {
        var link = HeadphoneLink(usual: .oneEach)
        XCTAssertNil(link.waits(at: 0), "没连过不用等")
        link.connect(channels: 2, usual: .oneEach, at: 0)
        XCTAssertNil(link.waits(at: 1))
        link.disconnect(at: 10)
        XCTAssertEqual(link.use, .oneEach, "等的时候还知道本来该从哪里出")
        XCTAssertEqual(link.waits(at: 11), 1)
        XCTAssertNil(link.waits(at: 12))
    }

    func testUsualIsRemembered() {
        let name = "HeadphoneSpeechTests", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(HeadphoneUse.usual(in: defaults), .onlyMe)
        HeadphoneUse.oneEach.makeUsual(in: defaults)
        XCTAssertEqual(HeadphoneUse.usual(in: defaults), .oneEach)
    }
}

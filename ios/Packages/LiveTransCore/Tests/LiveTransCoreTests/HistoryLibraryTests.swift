import XCTest
@testable import LiveTransCore

/// 合并规则照安卓端 `LocalHistoryRepository`：本机删除优先、标题按更新时间。云端满了的见 `HistorySyncTests`。
final class HistoryLibraryTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_796_515_200)

    private func turn(_ id: String, _ text: String, at offset: TimeInterval = 0) -> HistoryTurnRecord {
        HistoryTurnRecord(id: id, sourceLanguage: "zh", targetLanguage: "en", sourceText: text, translatedText: "T:\(text)",
                          completedAt: t0.addingTimeInterval(offset))
    }

    private func page(_ json: String) throws -> HistoryPage {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(HistoryPage.self, from: Data(json.utf8))
    }

    func testPayloadMatchesAndroidContract() throws {
        let record = turn("t", "你好")
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: record.payload()) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["source_language", "target_language", "source_text", "translated_text", "completed_at_millis"])
        XCTAssertEqual(object["completed_at_millis"] as? Int64, 1_796_515_200_000)
        XCTAssertEqual(HistoryTurnRecord(id: "t", payload: record.payload()), record)
    }

    func testRecordCreatesSessionOnFirstTurnAndQueuesUpload() {
        var library = HistoryLibrary()
        library.record(turn("t1", "一"), sessionId: "s", kind: .faceToFace, startedAt: t0)
        library.record(turn("t2", "二", at: 5), sessionId: "s", kind: .faceToFace, startedAt: t0)
        // 同一轮再定稿一次是覆盖，不是追加。
        library.record(turn("t2", "二改", at: 6), sessionId: "s", kind: .faceToFace, startedAt: t0)
        XCTAssertEqual(library.sessions.count, 1)
        XCTAssertEqual(library.sessions[0].turns.map(\.sourceText), ["一", "二改"])
        XCTAssertEqual(library.sessions[0].displayTitle, "面对面翻译")
        XCTAssertEqual(library.outbox.map(\.kind), [.turnUpsert, .turnUpsert, .turnUpsert])
    }

    func testOtherLanguagesSkipHomeAndRepeats() {
        func turn(_ id: String, _ source: String, _ target: String) -> HistoryTurnRecord {
            HistoryTurnRecord(id: id, sourceLanguage: source, targetLanguage: target, sourceText: "a", translatedText: "b", completedAt: t0)
        }
        let session = HistorySessionRecord(kind: .faceToFace, createdAt: t0,
                                           turns: [turn("1", "fr", "zh"), turn("2", "zh", "fr"), turn("3", "zh", "en")])
        XCTAssertEqual(session.otherLanguages(home: "zh"), ["fr", "en"])
        XCTAssertEqual(session.otherLanguages(home: "en"), ["fr", "zh"])
        XCTAssertEqual(HistorySessionRecord(kind: .solo, createdAt: t0).otherLanguages(home: "zh"), [])
    }

    func testNewestSessionFirst() {
        var library = HistoryLibrary()
        library.record(turn("a", "旧"), sessionId: "old", kind: .solo, startedAt: t0)
        library.record(turn("b", "新"), sessionId: "new", kind: .solo, startedAt: t0.addingTimeInterval(60))
        XCTAssertEqual(library.sessions.map(\.id), ["new", "old"])
        XCTAssertEqual(library.sessions[0].displayTitle, "同传翻译")
    }

    func testDeleteDropsPendingUploadsAndBlocksResurrection() throws {
        var library = HistoryLibrary()
        library.record(turn("t", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        library.delete("s")
        XCTAssertTrue(library.sessions.isEmpty)
        XCTAssertEqual(library.outbox.map(\.kind), [.sessionDelete])
        // 云端还带着旧内容：不能复活，也不能再在本机记。
        let payload = turn("t", "一").payload().base64EncodedString()
        library.apply(try page(#"{"changes":[{"cursor":5,"session":{"id":"s","created_at":"2026-12-06T00:00:00Z"},"turn":{"id":"t","session_id":"s","created_at":"2026-12-06T00:00:00Z","payload":"\#(payload)"}}],"next_cursor":5,"has_more":false}"#))
        XCTAssertTrue(library.sessions.isEmpty)
        XCTAssertFalse(library.record(turn("t2", "二"), sessionId: "s", kind: .solo, startedAt: t0))
        XCTAssertEqual(library.cursor, 5)
    }

    func testPullAddsSyncedSessionAndRemoteDeleteRemovesIt() throws {
        var library = HistoryLibrary()
        let payload = turn("t", "云端").payload().base64EncodedString()
        library.apply(try page(#"{"changes":[{"cursor":1,"session":{"id":"r","created_at":"2026-12-06T00:00:00Z","title":"会议","title_updated_at":"2026-12-06T00:00:01Z"},"turn":{"id":"t","session_id":"r","created_at":"2026-12-06T00:00:00Z","payload":"\#(payload)"}}],"next_cursor":1,"has_more":false}"#))
        XCTAssertEqual(library.sessions.first?.kind, .synced)
        XCTAssertEqual(library.sessions.first?.displayTitle, "会议")
        XCTAssertEqual(library.sessions.first?.turns.first?.sourceText, "云端")
        library.apply(try page(#"{"changes":[{"cursor":2,"session":{"id":"r","created_at":"2026-12-06T00:00:00Z","deleted_at":"2026-12-06T01:00:00Z"}}],"next_cursor":2,"has_more":false}"#))
        XCTAssertTrue(library.sessions.isEmpty)
        XCTAssertTrue(library.tombstones.contains("r"))
    }

    /// 本机上传的一轮带会话类型和开始时间；换设备拉下来时还原，不用服务器收到的时间。
    func testSessionStartAndKindTravelWithTurns() throws {
        var library = HistoryLibrary()
        let started = t0.addingTimeInterval(-600)
        library.record(turn("t", "一"), sessionId: "s", kind: .faceToFace, startedAt: started)
        let sent = try XCTUnwrap(library.outbox.first?.payload.flatMap { Data(base64Encoded: $0) })
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: sent) as? [String: Any])
        XCTAssertEqual(object["session_kind"] as? String, "face_to_face")
        XCTAssertEqual(object["session_started_at_millis"] as? Int64, 1_796_514_600_000)
        XCTAssertEqual(HistoryTurnRecord(id: "t", payload: sent), turn("t", "一"))

        var other = HistoryLibrary()
        let payload = sent.base64EncodedString()
        // 服务器的 created_at 比真实开始晚一个小时（离线后才推上去）。
        other.apply(try page(#"{"changes":[{"cursor":1,"session":{"id":"s","created_at":"2026-12-06T01:00:00Z"},"turn":{"id":"t","session_id":"s","created_at":"2026-12-06T01:00:00Z","payload":"\#(payload)"}}],"next_cursor":1,"has_more":false}"#))
        XCTAssertEqual(other.session("s")?.kind, .faceToFace)
        XCTAssertEqual(other.session("s")?.createdAt, started)
        XCTAssertEqual(other.session("s")?.displayTitle, "面对面翻译")
    }

    /// 安卓端上传的没有会话信息：开始时间至少不晚于最早的一轮。
    func testSyncedSessionWithoutContextStartsAtFirstTurn() throws {
        var library = HistoryLibrary()
        let payload = turn("t", "云端", at: -300).payload().base64EncodedString()
        library.apply(try page(#"{"changes":[{"cursor":1,"session":{"id":"r","created_at":"2026-12-06T01:00:00Z"},"turn":{"id":"t","session_id":"r","created_at":"2026-12-06T01:00:00Z","payload":"\#(payload)"}}],"next_cursor":1,"has_more":false}"#))
        XCTAssertEqual(library.session("r")?.kind, .synced)
        XCTAssertEqual(library.session("r")?.createdAt, t0.addingTimeInterval(-300))
    }

    /// 别的设备删掉的会话和项目：本机还没推的修改不能再提到它们，不然服务器一直拒绝，后面的都推不上去。
    /// 正要移进那个项目的记录改成移出来：云端可能还把它算在更早的项目里（2027-01-02）。
    func testRemoteDeleteDropsPendingEdits() throws {
        var library = HistoryLibrary()
        library.record(turn("t", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        library.record(turn("k", "留着"), sessionId: "keep", kind: .solo, startedAt: t0)
        let project = try XCTUnwrap(library.createProject(name: "项目", color: 1, sourceLanguage: nil, targetLanguage: nil))
        library.move("keep", to: project.id)
        library.acknowledge(library.outbox)
        library.rename("s", to: "新标题", at: t0)
        library.rename("keep", to: "还在", at: t0)
        library.move("keep", to: nil)
        library.move("keep", to: project.id)
        library.apply(try page(#"{"changes":[{"cursor":6,"session":{"id":"s","created_at":"2026-12-06T00:00:00Z","deleted_at":"2026-12-07T00:00:00Z"}},{"cursor":7,"project":{"id":"\#(project.id)","created_at":"2026-12-06T00:00:00Z","updated_at":"2026-12-07T00:00:00Z","deleted_at":"2026-12-07T00:00:00Z"}}],"next_cursor":7,"has_more":false}"#), includesProjects: true)
        XCTAssertNil(library.session("s"))
        XCTAssertEqual(library.outbox.map(\.kind), [.titlePatch, .sessionProject])
        XCTAssertEqual(library.outbox.map(\.sessionId), ["keep", "keep"])
        XCTAssertEqual(library.outbox.map(\.projectId), [nil, nil], "删掉的项目一处都不提")
    }

    /// 改了还没推上去时以本机为准；推上去以后听云端的，手机的钟快了也一样。
    func testPendingTitleWinsUntilPushed() throws {
        var library = HistoryLibrary()
        library.record(turn("t", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        library.rename("s", to: "本机标题", at: t0.addingTimeInterval(100))
        library.apply(try page(#"{"changes":[{"cursor":3,"session":{"id":"s","created_at":"2026-12-06T00:00:00Z","title":"旧标题","title_updated_at":"2026-12-06T00:00:50Z"}}],"next_cursor":3,"has_more":false}"#))
        XCTAssertEqual(library.session("s")?.title, "本机标题")
        library.acknowledge(library.outbox)
        // 本机记的改名时间比真的晚了一小时。
        library.rename("s", to: "钟快的手机改的", at: t0.addingTimeInterval(3600))
        library.acknowledge(library.outbox)
        library.apply(try page(#"{"changes":[{"cursor":4,"session":{"id":"s","created_at":"2026-12-06T00:00:00Z","title":"新标题","title_updated_at":"2026-12-06T00:10:00Z"}}],"next_cursor":4,"has_more":false}"#))
        XCTAssertEqual(library.session("s")?.title, "新标题")
    }

    /// 云端满了照样记，也照样排队（2026-12-27 Ralph 定）；知道腾出地方之前，句子先不推。
    func testFullCloudStillRecords() {
        var library = HistoryLibrary()
        library.record(turn("t", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        library.acknowledge(library.outbox)
        library.record(turn("t2", "二"), sessionId: "s2", kind: .solo, startedAt: t0)
        library.markFull()
        XCTAssertTrue(library.record(turn("t3", "三"), sessionId: "s2", kind: .solo, startedAt: t0))
        XCTAssertEqual(library.session("s2")?.turns.count, 2)
        XCTAssertEqual(library.unsyncedTurnCount, 2)
        XCTAssertTrue(library.nextBatch(includesProjects: true).isEmpty)
        library.delete("s")
        XCTAssertTrue(library.quotaExceeded, "删的还没推上去，云端还满着")
        let deletion = library.nextBatch(includesProjects: true)
        XCTAssertEqual(deletion.map(\.kind), [.sessionDelete])
        library.acknowledge(deletion)
        XCTAssertEqual(library.nextBatch(includesProjects: true).map(\.turnId), ["t2", "t3"])
    }

    /// 退出登录时交出去的：删除在前，云端有的那几场的改名也带上；没传上去的句子、云端没见过的那场的改名不带。
    func testLeavingHandsOverDeletionsAndEdits() throws {
        var library = HistoryLibrary()
        library.record(turn("t1", "旧的"), sessionId: "old", kind: .solo, startedAt: t0)
        library.record(turn("t2", "不要的"), sessionId: "gone", kind: .solo, startedAt: t0)
        library.acknowledge(library.outbox)
        XCTAssertTrue(library.farewell.isEmpty, "都推上去了，没有要带的")
        library.record(turn("t3", "没传的"), sessionId: "new", kind: .solo, startedAt: t0)
        library.rename("new", to: "云端没见过", at: t0)
        library.rename("old", to: "改过名", at: t0)
        let project = try XCTUnwrap(library.createProject(name: "项目", color: 1, sourceLanguage: nil, targetLanguage: nil))
        library.move("old", to: project.id)
        library.delete("gone")
        XCTAssertEqual(library.farewell.map(\.kind), [.sessionDelete, .titlePatch, .projectUpsert, .sessionProject])
        XCTAssertEqual(library.farewell.map(\.sessionId), ["gone", "old", nil, "old"])
        XCTAssertEqual(library.unsyncedTurnCount, 1, "只是看一眼，队列不动")
    }

    func testAcknowledgeRemovesOnlySentOperations() {
        var library = HistoryLibrary()
        library.record(turn("t1", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        let sent = library.outbox
        library.record(turn("t2", "二"), sessionId: "s", kind: .solo, startedAt: t0)
        library.acknowledge(sent)
        XCTAssertEqual(library.outbox.map(\.turnId), ["t2"])
    }

    func testTitleValidationMessages() {
        XCTAssertEqual(HistoryLibrary.titleError("  "), "标题不能为空")
        XCTAssertEqual(HistoryLibrary.titleError("a\nb"), "标题不能包含换行")
        XCTAssertEqual(HistoryLibrary.titleError(String(repeating: "字", count: 81)), "标题最多 80 个字符")
        XCTAssertNil(HistoryLibrary.titleError(String(repeating: "字", count: 80)))
    }

    func testSearchCoversTitleTextAndLanguage() {
        var library = HistoryLibrary()
        library.record(turn("t", "洗手间在哪"), sessionId: "s", kind: .faceToFace, startedAt: t0)
        XCTAssertEqual(library.visibleSessions(matching: "洗手间").count, 1)
        XCTAssertEqual(library.visibleSessions(matching: "t:洗手").count, 1)
        XCTAssertEqual(library.visibleSessions(matching: "EN").count, 1)
        XCTAssertEqual(library.visibleSessions(matching: "面对面").count, 1)
        XCTAssertTrue(library.visibleSessions(matching: "机场").isEmpty)
    }

    func testSearchIgnoresAccentsAndWidth() {
        var library = HistoryLibrary()
        library.record(turn("t", "Un café à Hải Phòng, ＡＢＣ 仓库"), sessionId: "s", kind: .solo, startedAt: t0)
        for word in ["cafe", "CAFÉ", "hai phong", "abc", "ＡＢＣ"] {
            XCTAssertEqual(library.visibleSessions(matching: word).count, 1, word)
        }
        XCTAssertEqual(library.session("s")?.searchHit("cafe")?.match, "café")
        XCTAssertTrue(library.visibleSessions(matching: "caff").isEmpty)
    }

    func testDeleteAllKeepsTheOneBeingRecorded() {
        var library = HistoryLibrary()
        library.record(turn("a", "一"), sessionId: "live", kind: .solo, startedAt: t0)
        library.record(turn("b", "二"), sessionId: "old", kind: .solo, startedAt: t0)
        library.deleteAll(except: "live")
        XCTAssertEqual(library.visibleSessions().map(\.id), ["live"])
        // 接着说的话还存得进去。
        XCTAssertTrue(library.record(turn("c", "三"), sessionId: "live", kind: .solo, startedAt: t0))
        XCTAssertFalse(library.record(turn("d", "四"), sessionId: "old", kind: .solo, startedAt: t0))
        library.deleteAll()
        XCTAssertTrue(library.visibleSessions().isEmpty)
    }

    func testSearchHitShowsTheSentence() {
        func hit(_ texts: [String], _ query: String) -> HistorySearchHit? {
            let turns = texts.enumerated().map { turn("t\($0.offset)", $0.element) }
            return HistorySessionRecord(kind: .solo, createdAt: t0, title: "清关", turns: turns).searchHit(query)
        }
        let first = hit(["船期确认了吗？", "这批货在海关抽查", "海关放行了"], " 海关 ")
        XCTAssertEqual(first?.before, "这批货在")
        XCTAssertEqual(first?.match, "海关")
        XCTAssertEqual(first?.after, "抽查")
        // 只有标题、语言对得上时没有这一句。
        XCTAssertNil(hit(["船期确认了吗？"], "清关"))
        XCTAssertNil(hit(["船期确认了吗？"], "  "))
        // 换行并成一行；大小写不一样也算，显示句子里的写法。
        XCTAssertEqual(hit(["第一行\nABC 仓库"], "abc")?.text, "第一行 ABC 仓库")
        XCTAssertEqual(hit(["第一行\nABC 仓库"], "abc")?.match, "ABC")
    }

    func testSearchHitCutsALongLeadIn() {
        let chinese = HistorySearchHit("我们昨天已经把所有的文件都交给了货代，他们说海关还要再看一遍", matching: "海关")
        XCTAssertEqual(chinese?.before, "…都交给了货代，他们说")
        XCTAssertEqual(chinese?.after, "还要再看一遍")
        let english = HistorySearchHit("Please remember to tell the truck driver that the container is late", matching: "Container")
        XCTAssertEqual(english?.before, "…driver that the ")
        XCTAssertEqual(english?.match, "container")
    }

    /// 截短时不从一个词、一个数中间切开：阿拉伯语切开字形会变，数字切开就成了另一个数。
    func testSearchHitDoesNotCutAWordOrANumber() {
        func lead(_ before: String, _ word: String) -> String? { HistorySearchHit(before + word, matching: word)?.before }
        for (before, word) in [("أخبر السائق من فضلك أن الحاويات المستوردة كلها ", "تأخرت"), ("기사님께 컨테이너 도착시간이 변경되었다고 ", "전해주세요"),
                               ("कृपया ड्राइवर को बताइए कि अंतरराष्ट्रीय मालवाहक ", "कंटेनर")] {
            guard let shown = lead(before, word) else { XCTFail("没搜到：\(word)"); continue }
            XCTAssertTrue(shown.hasPrefix("…"), shown)
            let words = before.split(separator: " "), kept = shown.dropFirst().split(separator: " ")
            XCTAssertEqual(Array(words.suffix(kept.count)), kept, shown)
        }
        XCTAssertEqual(lead("The booking number you asked me about is 403218776509 from port ", "Haiphong"), "…from port ")
        XCTAssertEqual(lead("我刚才在电话里跟他们确认过了，订单号是4032187765091234已经到", "海关"), "…已经到")
        // 前面整段就是一个数：还是要看得到后面几位。
        XCTAssertEqual(lead("1234567890123456789012345678901234567890", "ABC"), "…12345678901234567890")
    }

    /// 带千分位、小数点、负号的数和日期、电话，整个算一个数：要么完整，要么整个不显示，不能剩下另一个数。
    func testSearchHitDoesNotLeaveAnotherNumber() {
        func lead(_ before: String, _ word: String = "Haiphong") -> String? { HistorySearchHit(before + word, matching: word)?.before }
        XCTAssertEqual(lead("我昨天跟司机确认过，这批货一共1,250箱都已经到了码头"), "…箱都已经到了码头")
        XCTAssertEqual(lead("The price we agreed on last week was 1,250 dollars each at "), "…dollars each at ")
        XCTAssertEqual(lead("我昨天跟司机确认过，合同上写的是2026-12-31前送到了码头"), "…前送到了码头")
        XCTAssertEqual(lead("我昨天跟司机确认过了，每箱是3.14公斤都已经到了码头"), "…公斤都已经到了码头")
        XCTAssertEqual(lead("Call him again on this new number 0412 345 678 right after "), "…right after ")
        // 负号跟着数走：没切到就留着，切在负号后面就整个不显示。
        XCTAssertEqual(lead("我昨天跟司机确认过，冷柜温度要-5度才能送到码头去了"), "…-5度才能送到码头去了")
        XCTAssertEqual(lead("我昨天跟司机确认过，冷柜温度要-5度才能送到A码头去了"), "…度才能送到A码头去了")
        // 没切到的照样完整。
        XCTAssertEqual(lead("我昨天跟司机确认过，合同上写的是2026-12-31之前到码头"), "…2026-12-31之前到码头")
        XCTAssertEqual(lead("我们昨天已经把文件交给货代了，一共是1,250", "箱"), "…货代了，一共是1,250")
    }

    /// 切在一个词中间、后面又没有空格：从后面第一个标点（或者不用空格的文字）断开。
    func testSearchHitBreaksAWordWithoutSpaces() {
        func lead(_ before: String) -> String? { HistorySearchHit(before + "Haiphong", matching: "Haiphong")?.before }
        XCTAssertEqual(lead("看这里 https://example.com/tracking/"), "…com/tracking/")
        XCTAssertEqual(lead("我昨天已经跟你们说过了containerships已经到了"), "…已经到了")
        // 后面连标点也没有：还是留最后 20。
        XCTAssertEqual(lead("abcdefghijklmnopqrstuvwxyzabcdefghijklmnop"), "…wxyzabcdefghijklmnop")
    }

    /// 各种文字、表情、网址都搜得到，原话一个字不少。网址前面太长，从标点处断开，别的例子都要完整。
    func testSearchFindsEveryScript() {
        let address = "看这里 https://example.com/tracking/ABC123456789?lang=zh 就行"
        for (text, word) in [("الحاوية وصلت إلى الميناء أمس", "الميناء"), ("ตู้คอนเทนเนอร์มาถึงท่าเรือแล้ว", "ท่าเรือ"), ("កុងតឺន័រមកដល់កំពង់ផែហើយ", "កំពង់ផែ"),
                             ("ຕູ້ຄອນເທນເນີມາຮອດທ່າເຮືອແລ້ວ", "ທ່າເຮືອ"), ("ကွန်တိန်နာ ဆိပ်ကမ်းသို့ ရောက်ပြီ", "ဆိပ်ကမ်း"), ("कंटेनर कल बंदरगाह पहुँच गया", "बंदरगाह"),
                             ("컨테이너가 어제 항구에 도착했어요", "항구"), ("コンテナは昨日港に着きました", "港"), ("货到了 👨‍👩‍👧 都很高兴 👍🏽", "👨‍👩‍👧"), ("货到了 👨‍👩‍👧 都很高兴 👍🏽", "👍🏽"),
                             (address, "abc123456789"), ("订单PO-2026号，共1,250箱", "1,250"),
                             ("cafe\u{301} 在码头边", "café")] {
            var library = HistoryLibrary()
            library.record(turn("t", text), sessionId: "s", kind: .solo, startedAt: t0)
            XCTAssertEqual(library.visibleSessions(matching: word).count, 1, word)
            let hit = HistorySearchHit(text, matching: word)
            XCTAssertEqual(hit?.text, text == address ? "…com/tracking/ABC123456789?lang=zh 就行" : text, word)
            XCTAssertEqual(hit?.match.lowercased(), word.lowercased(), word)
        }
    }

    // MARK: 项目

    func testProjectLifecycleQueuesOperationsInOrder() throws {
        var library = HistoryLibrary()
        library.record(turn("t", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        let project = try XCTUnwrap(library.createProject(name: " 海防港 ", color: 0xC99A5B, sourceLanguage: "zh", targetLanguage: "en"))
        XCTAssertEqual(project.name, "海防港")
        library.move("s", to: project.id)
        XCTAssertEqual(library.sessions(inProject: project.id).map(\.id), ["s"])
        var renamed = project
        renamed.name = "海防港 · 进口"
        library.updateProject(renamed)
        // 旧的 upsert 就地换成新的，只留最新一份，而且还排在「移入」前面（服务器先见到项目）。
        XCTAssertEqual(library.outbox.map(\.kind), [.turnUpsert, .projectUpsert, .sessionProject])
        XCTAssertEqual(library.outbox[1].projectId, project.id)
        library.deleteProject(project.id)
        XCTAssertNil(library.sessions[0].projectId)
        XCTAssertTrue(library.projects.isEmpty)
        // 删了的项目，还没推上去的修改和移入都不推（移入服务器没见过的项目会被拒）。
        XCTAssertEqual(library.outbox.map(\.kind), [.turnUpsert, .projectDelete])
    }

    func testNewSessionInProjectQueuesMoveAfterFirstTurn() {
        var library = HistoryLibrary()
        let project = library.createProject(name: "样品与质检", color: 0xA88DB5, sourceLanguage: "zh", targetLanguage: "ko")!
        library.record(turn("t1", "一"), sessionId: "s", kind: .solo, startedAt: t0, projectId: project.id)
        library.record(turn("t2", "二", at: 5), sessionId: "s", kind: .solo, startedAt: t0, projectId: project.id)
        XCTAssertEqual(library.sessions[0].projectId, project.id)
        XCTAssertEqual(library.outbox.map(\.kind), [.projectUpsert, .turnUpsert, .sessionProject, .turnUpsert])
    }

    func testProjectNameValidation() {
        var library = HistoryLibrary()
        XCTAssertEqual(HistoryProject.nameError("  "), "项目名称不能为空")
        XCTAssertNil(library.createProject(name: "", color: 0, sourceLanguage: nil, targetLanguage: nil))
        XCTAssertNotNil(HistoryProject.nameError(String(repeating: "长", count: 41)))
        XCTAssertTrue(library.outbox.isEmpty)
    }

    func testPullAppliesProjectsAndAssignmentsOnlyWhenProjectAware() throws {
        var library = HistoryLibrary()
        library.record(turn("t", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        library.acknowledge(library.outbox)
        let document = HistoryProject(id: "p", name: "海防港", color: 0xC99A5B).document().base64EncodedString()
        let json = #"{"changes":[{"cursor":3,"project":{"id":"p","created_at":"2026-12-06T00:00:00Z","updated_at":"2026-12-06T00:00:00Z","payload":"\#(document)"}},{"cursor":4,"session":{"id":"s","created_at":"2026-12-06T00:00:00Z","project_id":"p"}}],"next_cursor":4,"has_more":false}"#
        library.apply(try page(json), includesProjects: true)
        XCTAssertEqual(library.projects.map(\.name), ["海防港"])
        XCTAssertEqual(library.sessions[0].projectId, "p")
        // 不带 projects=1 拉到的会话没有 project_id，不能把本机的归属清掉。
        library.apply(try page(#"{"changes":[{"cursor":5,"session":{"id":"s","created_at":"2026-12-06T00:00:00Z"}}],"next_cursor":5,"has_more":false}"#))
        XCTAssertEqual(library.sessions[0].projectId, "p")
        // 云端删了项目：项目没了，记录还在，回到不在项目里。
        library.apply(try page(#"{"changes":[{"cursor":6,"project":{"id":"p","created_at":"2026-12-06T00:00:00Z","updated_at":"2026-12-06T00:00:00Z","deleted_at":"2026-12-06T01:00:00Z"}}],"next_cursor":6,"has_more":false}"#), includesProjects: true)
        XCTAssertTrue(library.projects.isEmpty)
        XCTAssertNil(library.sessions[0].projectId)
        XCTAssertEqual(library.sessions.count, 1)
        // 删了的项目不会被旧的拉取复活。
        library.apply(try page(json), includesProjects: true)
        XCTAssertTrue(library.projects.isEmpty)
        XCTAssertNil(library.sessions[0].projectId)
    }

    func testPendingLocalMoveWinsOverPulledAssignment() throws {
        var library = HistoryLibrary()
        library.record(turn("t", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        let project = library.createProject(name: "甲", color: 0xC77A6B, sourceLanguage: nil, targetLanguage: nil)!
        library.move("s", to: project.id)
        library.apply(try page(#"{"changes":[{"cursor":2,"session":{"id":"s","created_at":"2026-12-06T00:00:00Z","project_id":null}}],"next_cursor":2,"has_more":false}"#), includesProjects: true)
        XCTAssertEqual(library.sessions[0].projectId, project.id)
    }

    /// 老版本存的文件没有项目字段，照样能读。
    func testLibraryWithoutProjectFieldsStillDecodes() throws {
        let old = #"{"sessions":[{"id":"s","kind":"solo","createdAt":0,"turns":[]}],"outbox":[{"operationId":"o","kind":"session.delete","sessionId":"s"}],"tombstones":[],"cursor":3,"quotaExceeded":false}"#
        let library = try JSONDecoder().decode(HistoryLibrary.self, from: Data(old.utf8))
        XCTAssertEqual(library.sessions.map(\.id), ["s"])
        XCTAssertNil(library.sessions[0].projectId)
        XCTAssertEqual(library.outbox.map(\.kind), [.sessionDelete])
        XCTAssertTrue(library.projects.isEmpty)
        XCTAssertEqual(library.cursor, 3)
    }

    /// 排着的句子都推上去（或者都删掉）了，才算不满。
    func testFullEndsWhenNothingWaits() {
        var library = HistoryLibrary()
        library.markFull()
        XCTAssertFalse(library.quotaExceeded, "没有等着的句子")
        library.record(turn("t1", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        library.record(turn("t2", "二"), sessionId: "s", kind: .solo, startedAt: t0)
        library.markFull()
        library.acknowledge(Array(library.outbox.prefix(1)))
        XCTAssertTrue(library.quotaExceeded)
        library.delete("s")
        XCTAssertFalse(library.quotaExceeded)
    }

    /// 服务器不收的那一条不再推，别的照常排着，本机的内容还在。
    func testSkippingARefusedOperationKeepsTheRest() {
        var library = HistoryLibrary()
        library.record(turn("t1", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        library.record(turn("t2", "二"), sessionId: "s", kind: .solo, startedAt: t0)
        let ids = library.outbox.map(\.operationId)
        XCTAssertGreaterThan(ids.count, 1)
        XCTAssertTrue(library.skip(ids[0]))
        XCTAssertEqual(library.outbox.map(\.operationId), Array(ids.dropFirst()))
        XCTAssertFalse(library.skip(ids[0]), "队列里没有了")
        XCTAssertEqual(library.unsyncedTurnCount, 2, "不收的那句也没到云端")
        XCTAssertEqual(library.sessions.first?.turns.count, 2)
    }

    func testLibraryRoundTripsThroughJSON() throws {
        var library = HistoryLibrary()
        library.record(turn("t", "一"), sessionId: "s", kind: .solo, startedAt: t0)
        library.delete("other")
        let project = try XCTUnwrap(library.createProject(name: "甲", color: 0xC77A6B, sourceLanguage: "zh", targetLanguage: "en"))
        library.move("s", to: project.id)
        let data = try JSONEncoder().encode(library)
        XCTAssertEqual(try JSONDecoder().decode(HistoryLibrary.self, from: data), library)
    }
}

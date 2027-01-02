import XCTest

/// 面对面外放时的回声消除：接线对不对。模拟器听不出消得干不干净，那要在真手机上试。
final class EchoCheckUITests: XCTestCase {
    /// 每次换新引擎（2）和在原来的引擎上接着开（3），看话筒的引擎要开几回才稳。只记，不判。
    func testHowOftenTheEngineStops() {
        for round in 1...9 {
            for level in round < 9 ? ["3"] : ["2"] { print("ECHO 第\(round)遍 做法\(level) \(check(["-LTEchoFix", level]))") }
        }
    }

    func testSpeechAndMicrophoneShareOneEngine() {
        let text = check()
        print("ECHO \(text)")
        for part in ["消回声：开", "收到声音：是", "放完：是", "停播后还在收：是", "关话筒接着放：是", "开话筒接着放：是", "4 秒都念了：是", "最后还消着：是"] {
            XCTAssertTrue(text.contains(part), "\(part)。实际：\(text)")
        }
    }

    /// 念到一半来电话：停掉没念完的，挂断以后不突然接着念，话筒接着收，新的一句照常念。
    func testACallStopsTheSpeech() {
        print("ECHO 来电话，不停掉的旧做法 \(check(["-LTEchoCall", "YES", "-LTCallKeeps", "YES"]))")
        let text = check(["-LTEchoCall", "YES"])
        print("ECHO 来电话 \(text)")
        for place in ["自己的引擎", "话筒的引擎"] {
            XCTAssertTrue(text.contains("\(place)：先在念是，打断就停是，挂断不接着念是"), "\(place)。实际：\(text)")
        }
        XCTAssertTrue(text.contains("挂断后话筒还在收：是"), text)
        XCTAssertFalse(text.contains("新的一句念完：否"), text)
    }

    /// 来电话耽搁的那几句都不念，剩下的声音恢复以后才到也不念；之后新的一句从头念完（2026-12-30 Ralph 定）。
    /// 讨论和短频快走的是同一段代码（`FaceToFaceSession`），一起在 face 里测。
    func testLateSpeechAfterACallIsDropped() {
        for kind in ["face", "solo"] {
            let text = check(["-LTEchoCall", kind], within: 240)
            print("ECHO 来电话 \(kind) \(text)")
            for name in ["很快恢复", "很久才恢复"] {
                for part in ["先在念", "打断就停"] { XCTAssertTrue(text.contains("\(name)：\(part) 对"), "\(kind) \(name)：\(part)。实际：\(text)") }
            }
            for name in ["很快恢复", "很久才恢复", "断两次", "没说恢复"] {
                XCTAssertTrue(text.contains("\(name)：耽搁的都不念 对"), "\(kind) \(name)。实际：\(text)")
            }
            for name in ["很快恢复", "很久才恢复", "断两次", "没说恢复", "没在念"] {
                for part in ["新的照常念", "念完了"] { XCTAssertTrue(text.contains("\(name)：\(part) 对"), "\(kind) \(name)：\(part)。实际：\(text)") }
            }
        }
    }

    /// 以前的做法放进同一套检查，要查得出冒出来的半句，说明检查是管用的。
    func testTheOldWayLetsLateSpeechIn() {
        for kind in ["face", "solo"] {
            let text = check(["-LTEchoCall", kind, "-LTCallLate", "YES"], within: 240)
            print("ECHO 来电话 旧做法 \(kind) \(text)")
            XCTAssertTrue(text.contains("很快恢复：耽搁的都不念 错"), "\(kind)。实际：\(text)")
        }
    }

    /// 外放、没有回声消除：有人按着话筒就不念，断掉的不补念，后面排着的、新到的松手按顺序念。讨论、短频快一样；戴着耳机时停我听的那边（2026-12-30 Ralph 定）。
    func testSpeechWaitsWithoutEchoCancelling() {
        let text = check(["-LTEchoCall", "duo", "-LTEchoNever", "YES"], within: 240)
        print("ECHO 没有回声消除 \(text)")
        for name in ["短频快：说话时没有声音", "短频快：松手按顺序念", "讨论：说话时没有声音", "讨论：松手按顺序念", "断掉的不冒半句",
                     "滑过去还停着", "滑过去松手都念", "话筒还关着也马上停", "话筒开好还停着", "话筒开好：松手念后面的",
                     "说话时来电话：耽搁的都不念", "说话时来电话：新的照常念", "说话时来电话：念完了",
                     "戴着耳机：短频快按下就停", "戴着耳机：短频快松手念后面的", "戴着耳机：讨论按下就停", "戴着耳机：讨论松手念后面的"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
        let old = check(["-LTEchoCall", "duo", "-LTEchoNever", "YES", "-LTEchoTalksOver", "YES"], within: 240)
        print("ECHO 没有回声消除 旧做法 \(old)")
        for name in ["短频快：说话时没有声音", "讨论：说话时没有声音", "滑过去还停着"] {
            XCTAssertTrue(old.contains("\(name) 错"), "旧做法要查得出不一样。实际：\(old)")
        }
    }

    /// 消着回声：短频快边听边念，按下也不停；讨论只停正在念的那句，后面的接着念，断掉的不冒半句（2026-12-30 Ralph 定）。
    func testPressingWithEchoCancelling() {
        let text = check(["-LTEchoCall", "duo"], within: 240)
        print("ECHO 消着回声 \(text)")
        for name in ["短频快：按下不停", "短频快：按着照念新的", "短频快：都念完", "讨论：排着的接着念", "讨论：断掉的不冒半句", "讨论：同一轮新的一句照念"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 面对面连着耳机：两种戴法各从哪边出、谁按话筒停谁、念到一半换戴法、拔掉又连回来（2026-12-30 Ralph 定）。
    func testHeadphones() {
        let text = check(["-LTEchoCall", "ears"], within: 240)
        print("ECHO 戴耳机 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["默认只有我戴", "只有我戴：对方说的", "只有我戴：进两只耳机", "只有我戴：没换好不念", "只有我戴：换好从头念", "只有我戴：从手机出",
                     "对方按下：先换回耳机", "我按下：先换到手机", "只有我戴：对方按下停手机的", "只有我戴：停掉的不补念", "换不成：先等", "换不成：3 秒后照念",
                     "一人一只：对方说的进左耳", "一人一只：我说的进右耳", "一人一只：两边同时念", "一人一只：我按下只停我的",
                     "一人一只：我按着，我那只安静", "一人一只：松手再念", "一人一只：对方按下只停对方的", "左右对调：我说的进左耳", "一人一只：不等对方那句",
                     "念到一半换戴法：这句不变", "念到一半换戴法：下一句才换", "拔掉：马上停", "拔掉：断掉的不冒半句", "拔掉：新的先等",
                     "拔掉：没连回来从手机念", "拔掉：从手机出", "连回来：接着用刚才选的", "马上连回来：等着的照念", "马上连回来：进耳机",
                     "拔掉时正从手机念：念完", "有线：只有我戴消回声", "有线：我按着，扬声器照念", "有线：念完", "有线：一人一只不消",
                     "当音箱用：不算耳机", "不当音箱用：又算耳机"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 按着话筒没说话：松手三个点就收掉，声音照样送去翻，晚到的字还会出来，也不挡后面那句念；有声音的照旧占着等
    /// （2026-12-31 真机：连按几次，好几句一直停在三个点）。
    func testSilentTalksLeaveNoDots() {
        let text = check(["-LTEchoCall", "quiet"], within: 240)
        print("ECHO 按着不说话 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        XCTAssertFalse(text.contains(" 错"), text)
        for name in ["按着时先占一句", "没声音：松手就收掉", "没声音：照样送去翻", "晚到的字按先后显示", "没声音的不挡后面", "晚到的等念完再念",
                     "有声音：照旧占着", "滑过去：只收没声音的", "滑过去：后一轮照旧占着", "滑过去没说：只留前一轮"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 短频快按着不放、一句话不说，在两个说话键之间来回滑 10 次（2026-12-31 Ralph 真机上的操作）：滑走的三个点马上收掉，
    /// 松手一句不留，之后马上说的一句照常出字、照常念。
    func testSlidingBackAndForthInSilence() {
        let text = check(["-LTEchoCall", "slide"], within: 240)
        print("ECHO 来回滑不说话 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        XCTAssertFalse(text.contains(" 错"), text)
        XCTAssertEqual(text.components(separatedBy: "滑走的马上收掉 对").count - 1, 10, text)
        for name in ["最多只有按着的这一方", "松手一句不留", "滑过去的直接结束", "按下的那轮照样送", "滑了十次一条没连", "说的这句连上了",
                     "说的这句占着等", "说的这句出字", "说的这句马上念",
                     "念的时候空的还没收完", "最后只有说的这句"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 说到一半从 Wi-Fi 换到蜂窝：中间有一会儿没有网，这句不丢、话筒不停；从头就没有网照旧马上提示（2027-01-02）。
    func testChangingNetworksKeepsTheSentence() {
        let text = check(["-LTEchoCall", "move"], within: 240)
        print("ECHO 说到一半换网络 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        XCTAssertFalse(text.contains(" 错"), text)
        for name in ["断了：马上重接", "还没接上：接着试", "还没接上：话筒不停", "松手以后：接着试", "接上了：声音一个不少", "接上了：出字",
                     "长谈：接着收、接着试", "长谈：从断的那一刻算 10 秒", "从头没网：马上提示",
                     "一直写着正在连接", "一直没网：10 秒到点就停", "一直没网：大约每秒一次", "卡在握手里：10 秒到点就停", "卡在申请会话里：10 秒到点就停",
                     "断着时换人说：接着收、接着试", "断着时换人说：接上了两句都在", "断着时滑过去说：接着收、接着试", "断着时滑过去说：一起停、只提示一次",
                     "到点只提示一次", "接上以后等译文不算在内", "服务重启：过了 10 秒还在等", "服务重启：起来了接着翻"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 短频快滑过去：听到有人说话、或者录满 0.8 秒才去连翻译服务，开头的声音不丢；授权照旧提前申请（2026-12-31）。
    func testSlidingLinksOnlyForSpeech() {
        let text = check(["-LTEchoCall", "links"], within: 240)
        print("ECHO 滑过去什么时候连 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        XCTAssertFalse(text.contains(" 错"), text)
        for name in ["按下的第一句马上连", "滑过去那一下还没连", "马上说：只连一条", "马上说：半秒内就连", "马上说：开头不丢", "马上说：照样送去翻"] {
            XCTAssertEqual(text.components(separatedBy: "\(name) 对").count - 1, 3, "\(name)。实际：\(text)")
        }
        for name in ["停半秒才说：开口以前没连", "停半秒才说：只连一条", "停半秒才说：开头不丢", "停半秒才说：照样出字",
                     "停 0.8 秒才说：只连一条", "停 0.8 秒才说：开头不丢", "停 0.8 秒才说：照样出字", "刚开口就滑走：照样连",
                     "录满：照样连", "录满：照样送", "录满：声音都在", "录满：出了字再显示", "有授权时没报正在连",
                     "途中回来：按下就申请", "途中回来：第一句连上", "途中回来：没开口的不连", "途中回来：开了口的连", "途中回来：只申请一次",
                     "快到期：滑过去就申请", "快到期：没开口不连", "快到期：没说就结束", "申请不到：没开口不提示", "申请不到：开了口才提示"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 自己说到一半来电话：已经说的照样翻、照样存，只出字不念；一点声音都没收到才请人再说一次（2026-12-30 Ralph 定）。
    func testWhatWasSaidBeforeACallIsKept() {
        let face = check(["-LTEchoCall", "talk"], within: 240)
        print("ECHO 说到一半来电话 \(face)")
        for name in ["没接：已经说的送去翻", "没接：只出字不念", "没接：存得下来", "没接：接着说的照常念", "没接：没有提示",
                     "接了：已经说的送去翻", "接了：不请人再说", "没收到声音：请人再说"] {
            XCTAssertTrue(face.contains("\(name) 对"), "\(name)。实际：\(face)")
        }
        let solo = check(["-LTEchoCall", "talksolo"], within: 240)
        print("ECHO 说到一半来电话 单向 \(solo)")
        for name in ["半句收尾", "字照出", "只出字不念", "新的照常念", "没在说就不补"] {
            XCTAssertTrue(solo.contains("\(name) 对"), "单向 \(name)。实际：\(solo)")
        }
    }

    /// 这一段结束：最后一句最多等 20 秒，存回原来那段，不串到新开的里；只关麦照旧 5 秒（2026-12-30 Ralph 定）。
    func testTheLastSentenceIsWaitedFor() {
        let text = check(["-LTEchoCall", "end"], within: 240)
        print("ECHO 结束并保存 \(text)")
        for name in ["面对面：8 秒还在等", "面对面：存回原来那段", "面对面：没串到新的里", "面对面：留底的时间从开口算", "面对面：翻完就断开", "面对面：17 秒还在等",
                     "面对面：20 秒后不等了", "单向：只关麦 5 秒", "单向：晚到的存进去", "单向：20 秒后不等了",
                     "单向：时间从第一句算", "单向：存了就清屏"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 最后一句还没翻好就结束，又点回刚才那条，或者换了语言接着说：译文晚到了也要回到屏幕上，只存一份。
    func testALateSentenceComesBackToTheScreen() {
        let text = check(["-LTEchoCall", "late"])
        print("ECHO 晚到的一句 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["单向：点回来先有翻好的", "单向：晚到的回到屏幕上", "单向：新说的排在后面", "单向：存档里一句一份", "单向：不串到别的记录里",
                     "单向：关了马上又开，两句都在", "单向：关了马上又开，两句都存",
                     "换语言：晚到的译文补上", "换语言：没存两份", "面对面：晚到的回到屏幕上", "面对面：还是对方说的",
                     "面对面：又开口以后才到的也在，按说的先后", "面对面：再说也不掉", "面对面：存档里一句一份"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 面对面第一次按下：界面马上显示在听，话筒也要在这一下就去开，晚开多久就少收多久。没按之前不开，橙点不提前亮。
    func testTheFirstPressOpensTheMicrophoneAtOnce() {
        let text = check(["-LTEchoCall", "press"])
        print("ECHO 第一次按下 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["没按不开话筒", "一按下就去开话筒", "第一次收到声音", "开着时再按收到声音", "离开就关", "回来就去开", "回来马上按收到声音"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
        XCTAssertEqual(text.components(separatedBy: "按下到第一段声音").count - 1, 3, "三次按下各记一行。实际：\(text)")
    }

    /// 面对面两边挨着用：抢着按、一松手另一边马上按、锁着时换人。句子归对边、都存下来；没翻成的那句，等停下来要说得出来。
    func testBothSidesTalkingBackToBack() {
        let text = check(["-LTEchoCall", "sides"])
        print("ECHO 两边挨着说 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["抢着按：先按的接着收", "抢着按：后按的松手不打断", "马上换人：我那句照样送去翻", "马上换人：归我这边", "马上换人：对方接着收",
                     "锁着时换人：那句照样送去翻", "字倒着到：照说的先后排", "字倒着到：各归各边", "没翻成：不打断正在说的", "没翻成：又开口了也不打断",
                     "没翻成：停下来就提示", "没翻成：看过的不再提", "存档：三句都在", "存档：各归各边", "存档：语言没反",
                     "还没说话：停录音就回到没开始的样子", "说得很轻：还没出字也不算没说过", "说得很轻：出了字照样显示"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 面对面说得很轻就停录音：还在翻先不收，翻完一句都没有照样回到没开始的样子；翻出来了、又开口了、没翻成都不收。
    func testStoppingARecordingWithNothingHeard() {
        let text = check(["-LTEchoCall", "blank"], within: 180) { app, report in
            for round in 1...5 {
                let isReady = NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "等停录音 \(round)", "没查成")
                self.expectation(for: isReady, evaluatedWith: report)
                self.waitForExpectations(timeout: 60)
                let key = app.buttons["f2f.record"]
                XCTAssertTrue(key.waitForExistence(timeout: 10), "第 \(round) 回主屏没摆出来。\(report.label)")
                XCTAssertEqual(key.label, "停止录音", "第 \(round) 回没在录音。\(report.label)")
                key.tap()
            }
        }
        print("ECHO 停录音 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["没说过：停录音就收掉", "说得很轻：还在翻就先不收", "翻完一句都没有：照样收掉", "翻出来了：对话接着",
                     "又开口了：正说着不收", "又开口了：说完也不收", "没翻成：提示还在"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 存档里放录音：来电话、拔耳机、拖到头都停对地方；放着录音回到面对面，刚开的话筒不能跟着关掉；同一条连点两下删除，还撤得回来。
    func testPlayingARecordingAndGoingBack() {
        let text = check(["-LTEchoCall", "replay"])
        print("ECHO 放录音 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["放得出来", "来电话就停在原处", "再点接着放", "拔耳机就停", "拖到最右停在头上", "到头了再点从头来", "停下就把声音还回去",
                     "放着录音回来，话筒没被关掉", "回来按下收到声音",
                     "说完搜索词就把声音还回去", "说着搜索词回来，话筒没被关掉", "说着搜索词回来，按下收到声音",
                     "连点两下删除：还没真删", "撤销以后还在", "接着删别的：上一条当场删掉", "不撤销就真删"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 各种语言的字幕一行实际多高：只打印，不判。很长的网址、没有空格的长词要折行，不能超出去。
    func testLineHeightsOfEveryLanguage() {
        let text = check(["-LTEchoCall", "text"])
        print("ECHO 行高 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["网址：折行不超宽", "中文里的网址：折行不超宽", "一个长词：折行不超宽"] {
            XCTAssertTrue(text.contains("；\(name) 对"), "\(name)。实际：\(text)")
        }
        XCTAssertGreaterThanOrEqual(text.components(separatedBy: "行高 ").count - 1, 22, text)
    }

    /// 单向还在「正在连接」就按回主页，25 秒后回来：接着连，不能说失败，也不能说麦克风被占用。
    func testLeavingWhileConnectingGoesOnAfterwards() {
        let text = check(["-LTEchoCall", "leave"]) { app, report in
            self.expectation(for: NSPredicate(format: "label == %@", "可以离开了"), evaluatedWith: report)
            self.waitForExpectations(timeout: 30)
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended, "没离开：\(app.state.rawValue)")
            Thread.sleep(forTimeInterval: 25)
            app.activate()
        }
        print("ECHO 正在连接时离开 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["回来还在连，没说失败", "重新去连了一次", "回来 16 秒还在连", "一直连不上还是会停"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 甲点了「恢复购买」还没好就换成乙登录：甲的购买不能交到乙的名下，提示也不能弹给乙。
    func testRestoringStaysWithWhoeverAsked() {
        let text = check(["-LTEchoCall", "plans"])
        print("ECHO 恢复购买时换人 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["没换人照旧恢复", "换人后键马上能点", "甲的购买没有交给乙", "等 App Store 时换人，没有提示", "甲的收尾不动乙的", "乙自己恢复照旧",
                     "甲没买过也不跟乙说", "等服务器时换人，没有替乙交", "等服务器时换人，没有提示"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 账户那份数据，一个接口卡住时别的照样出来；上次没写完的半截录音文件，打开 App 时清掉。
    /// 退出的设备不被晚到的名单放回来；翻译卡的海报跟着语言走，清了缓存也还在。
    func testOneStuckAnswerDoesNotHoldTheRest() {
        let text = check(["-LTEchoCall", "pages"])
        print("ECHO 一个接口卡住 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["一个卡住，套餐照样出来", "用量也照样出来", "半截的清掉了", "别的录音都在",
                     "退出的设备马上不见", "晚到的名单不把它放回来", "先问后到的名单不要",
                     "海报出来了", "清了缓存再成为默认，海报还在", "换了方向，海报跟着换"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 一段对话只存一条记录，录音是里面的分段；换了语言另起一条（2026-12-30 Ralph 定）。
    func testOneTalkIsOneRecord() {
        let text = check(["-LTEchoCall", "record"], within: 240)
        print("ECHO 一条记录 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        for name in ["录完就有一条", "第二段录音还是这一条", "录音前后的都在，按说的先后", "从第一句算起", "换了语言另起一条", "结束时存回这一条",
                     "存了就清屏", "删了以后再说的另起一条",
                     "录着时在别处删了，声音换到新的一条", "再录一段，也存进新的一条", "这时被关掉，再打开两段都在", "再打开时长也对"] {
            XCTAssertTrue(text.contains("单向：\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// 单向翻译外放译文时照样听、照样送去翻；没有回声消除的照旧先不送（2026-12-30 Ralph 定）。
    func testOneWayListensWhileSpeaking() {
        let text = check(["-LTEchoCall", "through"], within: 240)
        print("ECHO 边念边听 \(text)")
        for name in ["消着回声", "没念时在听", "外放时在念", "外放时照样听", "念完在听", "念完声音还在来", "引擎停了自己重开", "还是这一段",
                     "关了念译文：平时那样收", "关了念译文：在听", "再打开：又消上", "戴耳机：不消回声", "戴耳机：念时照样听",
                     "拔掉耳机", "拔掉耳机：在听", "念到一半插耳机：不冒半句", "念到一半插耳机：新的照念",
                     "念到一半拔耳机：马上停", "念到一半拔耳机：不冒半句", "念到一半拔耳机：新的照念", "停下"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
        let plain = check(["-LTEchoCall", "through", "-LTEchoNever", "YES"], within: 240)
        print("ECHO 边念边听 没有回声消除 \(plain)")
        for name in ["没有回声消除", "没念时在听", "外放时在念", "外放时不送", "念完在听", "念完声音还在来", "戴耳机：念时照样听", "拔掉耳机：在听",
                     "念到一半拔耳机：马上停", "念到一半拔耳机：不冒半句", "念到一半拔耳机：新的照念"] {
            XCTAssertTrue(plain.contains("\(name) 对"), "没有回声消除：\(name)。实际：\(plain)")
        }
    }

    /// 单向翻译断网：录着音就一直接、不停录音，间隔慢慢拉开；没录音还是 20 秒（2026-12-30 Ralph 定）；刚接上又断的最多再试 10 秒（2027-01-02）。
    func testRecordingGoesOnWhileOffline() {
        let text = check(["-LTEchoCall", "link"], within: 240)
        print("ECHO 断网 \(text)")
        XCTAssertTrue(text.hasPrefix("查完了"), text)
        XCTAssertFalse(text.contains(" 错"), text)
        for name in ["没录音：20 秒后停下", "刚接上又断：先不提示", "刚接上又断：写着正在连接", "刚接上又断：大约每秒一次", "刚接上又断：10 秒到点就停",
                     "又断一次还是同一个 10 秒", "断着时来电话：挂断以后接着试", "打着电话又断：这一段还在", "没配好：马上提示", "录着音：没停", "录着音：还没停", "停录音 20 秒后停下"] {
            XCTAssertTrue(text.contains("\(name) 对"), "\(name)。实际：\(text)")
        }
    }

    /// `within`：一整套要查多久，不是某一步的宽限。
    private func check(_ extra: [String] = [], within limit: TimeInterval = 120,
                       during: ((XCUIApplication, XCUIElement) -> Void)? = nil) -> String {
        let app = XCUIApplication()
        app.launchArguments = ["-LTEchoCheck", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["允许", "好", "Allow", "OK"])).firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let report = app.staticTexts["debug.echo"]
        XCTAssertTrue(report.waitForExistence(timeout: 30))
        during?(app, report)
        let ended = NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "查完了", "没查成")
        expectation(for: ended, evaluatedWith: report)
        waitForExpectations(timeout: limit)
        return report.label
    }
}

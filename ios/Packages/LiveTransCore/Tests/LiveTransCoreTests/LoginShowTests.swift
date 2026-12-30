import XCTest
@testable import LiveTransCore

/// 标准答案是画板「打开 App 的三种情况」自己跑出来的数：每 1/60 秒走一步，挑一些帧记下来（Resources/LoginShow.json）。
/// 只有两处不是画板的：登录成功从两下改成一下，登录着打开的落下改成 0.75（2026-12-30 Jason 定的登录震动）。
final class LoginShowTests: XCTestCase {
    private struct Golden: Decodable {
        struct Phrase: Decodable { let lang: String, duration: Double, moments: [Double] }
        struct Frame: Decodable {
            let n: Int
            /// 每个点 8 个数：左、上、宽、高、红、绿、蓝、透明度。
            let pieces: [Double]
            let balls: [Double]
            let hop, ring, word, line, shift: [Double]?
            let caret: Double?
            let stops: [[Double]]?
            let els: [[Double]]
            /// 底栏还差多少、话筒图标、它的大小、顶上的键、问候语露出多少。
            let home: [Double]?
        }
        struct Run: Decodable {
            let name: String, frames: [Frame], touches: [[Mixed]]
        }
        enum Mixed: Decodable {
            case number(Double), text(String)
            init(from decoder: Decoder) throws {
                let box = try decoder.singleValueContainer()
                if let number = try? box.decode(Double.self) { self = .number(number) } else { self = .text(try box.decode(String.self)) }
            }
        }
        let phrases: [Phrase]
        let runs: [Run]
    }

    private static let golden: Golden? = Bundle.module.url(forResource: "LoginShow", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Golden.self, from: $0) }

    /// 分字、分词以画板量到的为准，系统版本不同时这两样会有出入。
    private func show(_ scene: LoginShow.Scene, _ golden: Golden) -> LoginShow {
        let phrases = zip(LoginPhrase.bySpeakers, golden.phrases).map { phrase, board in
            LoginPhrase(phrase.language, rows: phrase.rows,
                        rhythm: TypingRhythm(count: board.moments.count, duration: board.duration, moments: board.moments))
        }
        var show = LoginShow(scene, phrases: LoginPhrase.order(phone: "zh-Hans", in: phrases))
        // 画板对数时没有字体，每个字按编码个数算 20 宽。
        show.widths = show.phrases.map { $0.text.map { Double($0.unicodeScalars.count) * 20 } }
        return show
    }

    /// 每一步开始前手指做什么，和生成标准答案时一样。
    private func act(_ run: String, _ step: Int, _ show: inout LoginShow) {
        switch (run, step) {
        case ("login", 217):
            show.beginSignIn()
            show.succeed(least: 1.6)
        case ("touch", 203): show.tap(x: 236, y: 262)
        case ("touch", 330..<420):
            let u = Double(step - 330) / 90
            show.rub(x: 196.5 + cos(u * 9.4 + 3.1) * (104 - 62 * u), y: 302 + sin(u * 9.4 + 3.1) * (96 - 60 * u))
        case ("touch", 420): show.lift()
        case ("touch", 455): show.swipe(-150)
        case ("touch", 520): show.swipe(150)
        case ("touch", 560): show.lean(x: 0.8, y: -0.5)
        case ("touch", 640): show.lean(x: 0, y: 0)
        default: break
        }
    }

    func testMatchesTheBoard() throws {
        let golden = try XCTUnwrap(Self.golden)
        for run in golden.runs {
            var show = show(run.name == "home" ? .home : .welcome, golden), touches: [LoginShow.Touch] = [], step = 0
            for expected in run.frames {
                while step < expected.n {
                    step += 1
                    act(run.name, step, &show)
                    show.step(1.0 / 60)
                    touches += show.takeTouches()
                }
                let place = "\(run.name) 第 \(step) 帧"
                compare(show, expected, place)
                if testRun?.failureCount ?? 0 > 12 { return }
            }
            compare(touches, run.touches, run.name)
        }
    }

    private func compare(_ show: LoginShow, _ board: Golden.Frame, _ place: String) {
        let frame = show.frame
        func same(_ a: [Double], _ b: [Double], _ accuracy: Double, _ what: String) {
            guard a.count == b.count else { return XCTFail("\(place) \(what)：\(a.count) 个数，画板 \(b.count) 个") }
            if let i = a.indices.first(where: { abs(a[$0] - b[$0]) > accuracy }) {
                XCTFail("\(place) \(what) 第 \(i) 个数：\(a[i])，画板 \(b[i])")
            }
        }
        var spots: [Double] = [], colors: [Double] = [], lights: [Double] = []
        for piece in frame.pieces {
            spots += [piece.x - piece.width / 2, piece.y - piece.height / 2, piece.width, piece.height]
            colors += [piece.red, piece.green, piece.blue]
            lights.append(piece.opacity)
        }
        func pick(_ slots: Range<Int>) -> [Double] { board.pieces.indices.filter { slots.contains($0 % 8) }.map { board.pieces[$0] } }
        same(spots, pick(0..<4), 0.0061, "点")
        same(colors, pick(4..<7), 0.51, "颜色")
        same(lights, pick(7..<8), 0.00061, "透明度")

        same((frame.word?.balls ?? []).flatMap { [$0.x, $0.y, $0.radiusX, $0.radiusY] }, board.balls, 0.0061, "字标的点")
        same(frame.hop.map { [$0.x, $0.y, $0.radiusX, $0.radiusY] } ?? [], (board.hop ?? []).prefix(4).map { $0 }, 0.0061, "跳起来的点")
        same(frame.hop.map { [$0.angle] } ?? [], (board.hop ?? []).suffix(1).map { $0 }, 0.061, "跳的方向")
        same(frame.ring.map { [$0.radius, $0.width, $0.opacity] } ?? [], board.ring ?? [], 0.061, "荡开的圈")
        if let word = board.word, let mine = frame.word { same([mine.opacity, mine.y, mine.scale], word, 0.0061, "字标") }

        let left = 90.332, width = 4616 * 0.046
        func share(_ x: Double) -> Double { max(0, min(1, (x - left + 60) / (width + 120))) }
        let reveal = frame.word?.reveal
        same(reveal.map { [share($0.from), 0, share($0.solidFrom), $0.opacity, share($0.solidTo), $0.opacity, share($0.to), 0] } ?? [],
             (board.stops ?? []).flatMap { $0 }, 1e-6, "字标露出来的一段")

        for (row, slot) in [0, 2, 3].enumerated() where board.els.indices.contains(slot) && show.scene != .home {
            same([frame.buttons[row].opacity], [board.els[slot][0]], 0.0061, "按钮 \(row)")
        }
        same(frame.home.map { [$0.rise, $0.icon, $0.iconScale, $0.keys, $0.greeting] } ?? [], board.home ?? [], 0.0061, "主页")

        guard show.scene != .home, let line = board.line else { return }
        let phrase = LoginPhrase.bySpeakers[Int(line[0])]
        XCTAssertEqual(show.phrase.language, phrase.language, "\(place) 哪一句")
        XCTAssertEqual(frame.line.letters, Int(line[1]), "\(place) 打出几个字")
        if let caret = board.caret { same([frame.line.caret], [caret], 0.0061, "光标") }
        // 这一句的分字和画板一样时，才比整行挪了多少。
        if let shift = board.shift, phrase.text.count == show.phrase.rhythm.count {
            same(Array(frame.line.shifts.prefix(shift.count)), shift, 0.061, "整行挪动")
        }
    }

    private func compare(_ touches: [LoginShow.Touch], _ board: [[Golden.Mixed]], _ name: String) {
        guard touches.count == board.count else {
            return XCTFail("\(name) 震了 \(touches.count) 下，画板 \(board.count) 下：\(touches.map(\.kind.rawValue))")
        }
        for (touch, expected) in zip(touches, board) {
            guard case .number(let time) = expected[0], case .number(let strength) = expected[1], case .text(let kind) = expected[2] else {
                return XCTFail("\(name) 标准答案读不懂")
            }
            XCTAssertEqual(touch.time, time, accuracy: 0.001, "\(name) \(kind)")
            XCTAssertEqual(touch.strength, strength, accuracy: 0.001, "\(name) \(kind)")
            XCTAssertEqual(touch.kind.rawValue, kind, name)
        }
    }

    func testPhrasesStartWithThePhoneLanguage() {
        func first(_ phone: String) -> [String] { LoginPhrase.order(phone: phone).prefix(4).map(\.language) }
        XCTAssertEqual(first("zh-Hans-CN"), ["zh", "en", "hi", "es"])
        XCTAssertEqual(first("en-AU"), ["en", "zh", "hi", "es"])
        XCTAssertEqual(first("ja_JP"), ["ja", "en", "zh", "hi"])
        XCTAssertEqual(first("tl"), ["fil", "en", "zh", "hi"])
        // 没有这种语言的，从英语开始。
        XCTAssertEqual(first("he"), ["en", "zh", "hi", "es"])
        XCTAssertEqual(Set(LoginPhrase.order(phone: "fr").map(\.language)).count, 27)
        XCTAssertEqual(Set(LoginPhrase.bySpeakers.map(\.language)), Set(GreetingLibrary.languages))
    }

    /// 登录要多久就转多久；成功以后收成一点，落到话筒，主页接上。
    func testSignInWaitsForTheServer() {
        var show = LoginShow(.page, phrases: LoginPhrase.order(phone: "zh"))
        func run(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { show.step(1.0 / 60) } }
        run(1)
        XCTAssertTrue(show.isOpen)
        show.beginSignIn()
        run(5)
        XCTAssertTrue(show.isSigningIn)
        XCTAssertNil(show.frame.home)
        XCTAssertEqual(show.frame.line.opacity, 0)
        show.succeed()
        run(1.5)
        XCTAssertNotNil(show.frame.home)
        XCTAssertFalse(show.isOver)
        run(2.5)
        XCTAssertTrue(show.isOver)
        XCTAssertEqual(show.frame.home?.rise ?? 9, 0, accuracy: 0.01)
        XCTAssertEqual(show.takeTouches().map(\.kind).drop { $0 != .press }, [.press, .success, .land])
    }

    /// 用邮箱登录成功（画板 EmailNew）：不转圈，37 个点从里往外弹成橙色的六边形，半秒后收拢；收拢以后和用 Apple 登录一模一样。
    func testEmailSignInArrives() {
        var mail = LoginShow(.page, phrases: LoginPhrase.order(phone: "zh")), apple = mail
        // 不用 1/60：收拢后的几个时刻正好落在整帧上，小数误差会让两边差一帧。
        let step = 1.0 / 59
        mail.arrive()
        XCTAssertTrue(mail.isSigningIn)
        XCTAssertTrue(mail.isArriving)
        var clock = 0.0, point: Double?, home: Double?, landed: Double?
        while !mail.isOver, clock < 6 {
            mail.step(step)
            clock += step
            let frame = mail.frame
            // 登录页的字标、那句话、按钮都不出来。
            XCTAssertEqual(frame.word?.opacity ?? 0, 0)
            XCTAssertEqual(frame.line.opacity, 0)
            XCTAssertTrue(frame.buttons.allSatisfy { $0.opacity == 0 })
            if frame.hop == nil {
                for piece in frame.pieces where piece.opacity > 0 {
                    XCTAssertEqual([piece.red, piece.green, piece.blue], [249, 128, 79], "一出来就是橙的")
                }
            }
            if clock < 0.06 { XCTAssertTrue(frame.pieces.allSatisfy { $0.opacity == 0 }, "表单先让开一点") }
            if abs(clock - 0.15) < step / 2 {
                XCTAssertGreaterThan(frame.pieces.map(\.opacity).max() ?? 0, 0.1, "里圈先出来")
                XCTAssertEqual(frame.pieces.filter { $0.opacity == 0 }.count, 18, "最外一圈还没到")
            }
            if frame.hop != nil, point == nil { point = clock }
            if frame.home != nil, home == nil { home = clock }
            if (frame.home?.greeting ?? 0) > 0, landed == nil { landed = clock }
        }
        // 0.5 秒开始收，再过 0.4 秒成一点、0.5 秒主页垫上、1.2 秒落到话筒。
        XCTAssertEqual(point ?? 9, 0.9, accuracy: 0.05)
        XCTAssertEqual(home ?? 9, 1.0, accuracy: 0.05)
        XCTAssertEqual(landed ?? 9, 1.7, accuracy: 0.05)
        XCTAssertEqual(clock, 3.1, accuracy: 0.05)
        XCTAssertEqual(mail.frame.home?.rise ?? 9, 0, accuracy: 0.01)
        XCTAssertEqual(mail.takeTouches().map(\.kind), [.success, .land], "成功一下，落下一下")

        // 从成一点起逐帧对：和 Apple 登录的那一段一样。
        mail = LoginShow(.page, phrases: LoginPhrase.order(phone: "zh"))
        mail.arrive()
        apple.beginSignIn()
        apple.succeed()
        for show in [0, 1] {
            var left = 600
            while (show == 0 ? mail.frame.hop : apple.frame.hop) == nil, left > 0 {
                if show == 0 { mail.step(step) } else { apple.step(step) }
                left -= 1
            }
        }
        for frame in 0..<120 {
            let a = mail.frame, b = apple.frame
            XCTAssertEqual(a.hop?.x ?? -1, b.hop?.x ?? -1, accuracy: 0.01, "第 \(frame) 帧")
            XCTAssertEqual(a.hop?.y ?? -1, b.hop?.y ?? -1, accuracy: 0.01, "第 \(frame) 帧")
            XCTAssertEqual(a.hop?.radiusX ?? -1, b.hop?.radiusX ?? -1, accuracy: 0.01, "第 \(frame) 帧")
            XCTAssertEqual(a.ring?.radius ?? -1, b.ring?.radius ?? -1, accuracy: 0.01, "第 \(frame) 帧")
            XCTAssertEqual(a.home?.rise ?? -1, b.home?.rise ?? -1, accuracy: 0.01, "第 \(frame) 帧")
            XCTAssertEqual(a.home?.greeting ?? -1, b.home?.greeting ?? -1, accuracy: 0.001, "第 \(frame) 帧")
            XCTAssertEqual(a.home?.keys ?? -1, b.home?.keys ?? -1, accuracy: 0.001, "第 \(frame) 帧")
            mail.step(step)
            apple.step(step)
        }
    }

    /// 登录成功以后点一下：很快就落到话筒，落下以后恢复平常的速度。用 Apple、用邮箱都一样；还在等服务器时点了没用。
    func testSkippingAfterSignIn() {
        let step = 1.0 / 60
        for isMail in [true, false] {
            var show = LoginShow(.page, phrases: LoginPhrase.order(phone: "zh"))
            if isMail {
                show.arrive()
            } else {
                show.beginSignIn()
                show.skip()
                for _ in 0..<60 { show.step(step) }
                XCTAssertFalse(show.isLeaving, "还没登录成功")
                XCTAssertNil(show.frame.home, "点了也不往前跑")
                show.succeed()
            }
            for _ in 0..<6 { show.step(step) }
            XCTAssertTrue(show.isLeaving)
            XCTAssertEqual(show.takeTouches().map(\.kind).filter { $0 != .press }, [.success])
            show.skip()
            var taken = 0.0
            while (show.frame.home?.greeting ?? 0) == 0, taken < 5 {
                show.step(step)
                taken += step
            }
            XCTAssertLessThan(taken, 0.4, isMail ? "邮箱" : "Apple")
            var rest = 0.0
            while !show.isOver, rest < 5 {
                show.step(step)
                rest += step
            }
            XCTAssertEqual(rest, 1.4, accuracy: 0.05, "落下以后照平常放完")
            XCTAssertEqual(show.takeTouches().map(\.kind), [.land], "点了以后只剩落下那一下")
            XCTAssertEqual(show.frame.home?.rise ?? 9, 0, accuracy: 0.01)
        }
    }

    /// 放到一半切到后台：直接停在主页，不补震动。
    func testSettlingInTheBackground() {
        for moment in [0, 10, 50, 80, 101, 120] {
            var show = LoginShow(.page, phrases: LoginPhrase.order(phone: "zh"))
            show.arrive()
            for _ in 0..<moment { show.step(1.0 / 60) }
            show.settle()
            XCTAssertTrue(show.isOver, "第 \(moment) 帧")
            XCTAssertNil(show.frame.hop)
            for _ in 0..<120 { show.step(1.0 / 60) }
            XCTAssertTrue(show.takeTouches().isEmpty, "第 \(moment) 帧：错过的不补")
            XCTAssertEqual(show.frame.home?.rise ?? 9, 0, accuracy: 0.01)
        }
        var waiting = LoginShow(.page, phrases: LoginPhrase.order(phone: "zh"))
        waiting.beginSignIn()
        waiting.step(1.0 / 60)
        waiting.settle()
        XCTAssertFalse(waiting.isOver, "还在等服务器，不能进主页")
    }


    /// 登录没成：标志、字、按钮都退回原来的样子，还能再按。
    func testFailedSignInComesBack() {
        var show = LoginShow(.page, phrases: LoginPhrase.order(phone: "zh"))
        func run(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { show.step(1.0 / 60) } }
        run(1)
        show.beginSignIn()
        run(1)
        show.fail()
        XCTAssertFalse(show.isSigningIn)
        run(0.5)
        XCTAssertEqual(show.busy, 0)
        XCTAssertEqual(show.frame.line.opacity, 1)
        XCTAssertEqual(show.frame.buttons[0].opacity, 1, accuracy: 0.001)
        show.beginSignIn()
        XCTAssertTrue(show.isSigningIn)
    }

    /// 开场点一下就跳过；登录着的快进到落下。
    func testSkippingTheOpening() {
        var welcome = LoginShow(.welcome, phrases: LoginPhrase.order(phone: "zh"))
        welcome.step(1.0 / 60)
        XCTAssertFalse(welcome.isOpen)
        welcome.skip()
        XCTAssertTrue(welcome.isOpen)
        var home = LoginShow(.home, phrases: LoginPhrase.order(phone: "zh"))
        home.step(1.0 / 60)
        home.skip()
        for _ in 0..<20 { home.step(1.0 / 60) }
        XCTAssertNotNil(home.frame.home)
        let felt = home.takeTouches()
        XCTAssertEqual(felt.map(\.kind), [.land])
        XCTAssertEqual(felt.first?.strength, 0.75, "登录着打开，落下轻一点")
    }

    /// 震的那一帧就是看到的那一帧：成功是橙点放出来的第一帧，落下是橙点碰到话筒、开始荡开一圈的第一帧。平常放、快进都一样。
    func testLandingIsFeltWhenItIsSeen() {
        for (isMail, rate, skips) in [(true, 60.0, false), (true, 59, false), (true, 120, true), (false, 60, false), (false, 60, true)] {
            var show = LoginShow(.page, phrases: LoginPhrase.order(phone: "zh"))
            let name = "\(isMail ? "邮箱" : "Apple") \(rate) 帧\(skips ? " 快进" : "")"
            if isMail { show.arrive() } else { show.beginSignIn(); show.succeed() }
            var before = show.frame, felt: [LoginShow.Touch.Kind] = [], steps = 0
            while !show.isOver, steps < 1000 {
                if skips, felt.last == .success { show.skip() }
                show.step(1 / rate)
                steps += 1
                for touch in show.takeTouches() where touch.kind != .press {
                    felt.append(touch.kind)
                    if touch.kind == .success {
                        if isMail { XCTAssertEqual(steps, 1, name) }
                        XCTAssertTrue(show.isLeaving, name)
                    } else {
                        XCTAssertNil(before.ring, "\(name)：前一帧还没碰到")
                        XCTAssertNotNil(show.frame.ring, "\(name)：这一帧碰到了")
                        XCTAssertEqual(show.frame.hop?.x ?? 0, show.layout.micX, accuracy: 0.01, name)
                        XCTAssertEqual(show.frame.hop?.y ?? 0, show.layout.micY, accuracy: 0.01, name)
                    }
                    XCTAssertEqual(touch.strength, 1, name)
                }
                before = show.frame
            }
            XCTAssertEqual(felt, [.success, .land], name)
        }
    }

    /// 只有账户或密码不对算「填错了」；没网、超时、服务忙、点得太频繁、账户停用都不是。
    func testOnlyAWrongPasswordIsWrong() {
        XCTAssertTrue(CloudAPIError(statusCode: 401, code: "invalid_credentials").isWrongPassword)
        for (status, code) in [(429, "rate_limited"), (403, "account_disabled"), (503, "service_unavailable"), (500, "internal_error"), (401, "session_expired")] {
            XCTAssertFalse(CloudAPIError(statusCode: status, code: code).isWrongPassword, code)
        }
    }

    /// 用 Apple 登录没成：没网、超时、服务忙轻一点；验证没通过、账户停用这些不轻。
    func testOnlyBusyOrOfflineIsSoft() {
        for (status, code) in [(429, "rate_limited"), (500, "internal_error"), (503, "service_unavailable")] {
            XCTAssertTrue(CloudAPIError.isBusyOrOffline(CloudAPIError(statusCode: status, code: code)), code)
        }
        for code in [URLError.Code.timedOut, .notConnectedToInternet, .networkConnectionLost] {
            XCTAssertTrue(CloudAPIError.isBusyOrOffline(URLError(code)), "\(code)")
        }
        for (status, code) in [(401, "invalid_apple_token"), (403, "account_disabled"), (409, "email_in_use")] {
            XCTAssertFalse(CloudAPIError.isBusyOrOffline(CloudAPIError(statusCode: status, code: code)), code)
        }
        XCTAssertFalse(CloudAPIError.isBusyOrOffline(CancellationError()))
    }

    /// 减弱动态效果：没有开场，标志不动，点一下直接换一句；登录成功马上进主页。
    func testReduceMotion() {
        var show = LoginShow(.welcome, phrases: LoginPhrase.order(phone: "zh"), isCalm: true)
        let first = show.frame
        XCTAssertEqual(first.pieces.count, 37)
        XCTAssertEqual(first.line.letters, 5)
        for _ in 0..<120 { show.step(1.0 / 60) }
        XCTAssertEqual(show.frame.pieces, first.pieces)
        show.tap(x: 196, y: 302)
        XCTAssertEqual(show.phrase.language, "en")
        show.beginSignIn()
        show.succeed()
        for _ in 0..<120 { show.step(1.0 / 60) }
        XCTAssertTrue(show.isOver)
        XCTAssertEqual(show.takeTouches().map(\.kind).filter { [.success, .land].contains($0) }, [.success], "只留成功那一下")
    }

    /// 矮屏（iPhone SE）上从上到下不叠在一起。
    /// 没人碰时才走 60 帧；开场、摸着标志、拖着那句话、登录时要跟得上手指和屏幕。
    func testRestsOnlyWhenNobodyTouches() {
        var show = LoginShow(.welcome, phrases: LoginPhrase.order(phone: "zh"))
        func run(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { show.step(1.0 / 60) } }
        run(1)
        XCTAssertFalse(show.isResting, "开场")
        run(3)
        XCTAssertTrue(show.isResting)
        show.rub(x: 196, y: show.frame.pieces[18].y)
        run(0.2)
        XCTAssertFalse(show.isResting, "摸着")
        show.lift()
        run(2)
        XCTAssertTrue(show.isResting, "松开以后")
        show.drag(40)
        XCTAssertFalse(show.isResting, "拖着")
        show.swipe(0)
        run(2)
        XCTAssertTrue(show.isResting)
        show.beginSignIn()
        XCTAssertFalse(show.isResting, "登录中")

        var home = LoginShow(.home, phrases: [])
        for _ in 0..<30 { home.step(1.0 / 60) }
        XCTAssertFalse(home.isResting)
    }

    func testFitsShortScreens() {
        for (width, height) in [(375.0, 667.0), (375, 812), (393, 852), (402, 874), (430, 932), (440, 956)] {
            let layout = LoginShow.Layout(width: width, height: height), place = "\(width)×\(height)"
            var show = LoginShow(.page, phrases: LoginPhrase.order(phone: "zh"), layout: layout)
            var top = Double.infinity, bottom = 0.0
            for _ in 0..<(60 * 17) {
                show.step(1.0 / 60)
                for piece in show.frame.pieces where show.isOpen {
                    top = min(top, piece.y - piece.height / 2)
                    bottom = max(bottom, piece.y + piece.height / 2)
                }
            }
            XCTAssertGreaterThan(top, layout.word + 14, place)
            XCTAssertLessThan(bottom, layout.text + 6, place)
            // 两行字的底到 Apple 按钮的顶。
            XCTAssertLessThan(layout.text + 92, layout.height - 195, place)
        }
    }

    /// 登录着打开不打字：给不给那 27 句，每一帧、每一下震动都一样。
    func testSignedInOpeningNeedsNoPhrases() {
        var full = LoginShow(.home, phrases: LoginPhrase.bySpeakers), bare = LoginShow(.home, phrases: LoginPhrase.unused)
        for step in 0..<360 {
            full.step(1.0 / 60)
            bare.step(1.0 / 60)
            XCTAssertEqual(full.frame, bare.frame, "第 \(step) 帧")
            XCTAssertEqual(full.takeTouches(), bare.takeTouches(), "第 \(step) 帧")
        }
        XCTAssertTrue(bare.isOver)
    }
}

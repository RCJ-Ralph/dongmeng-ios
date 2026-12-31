import XCTest
@testable import LiveTransCore

/// 标准答案是小样自己的 pet.js 跑出来的数：每 1/60 秒走一步，每 10 步记一次（Resources/Jerboa.json）。
final class JerboaTests: XCTestCase {
    private struct Golden: Decodable {
        struct Part: Decodable { let mood: String, count: Int, look: [Double], acts: [String], drowsy: Double }
        let name: String, calm: Bool, seed: Int, plan: [Part], frames: [[Double]]
    }

    private func golden() throws -> [Golden] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Jerboa", withExtension: "json"))
        return try JSONDecoder().decode([Golden].self, from: Data(contentsOf: url))
    }

    private let moods: [String: Jerboa.Mood] = ["type": .type, "pw": .cover, "peek": .peek, "wait": .wait, "bad": .wrong, "ok": .happy, "sleep": .sleep]

    private func act(_ name: String, _ pet: inout Jerboa) {
        switch name {
        case "ball": pet.hasBall = true
        case "arrive":
            pet.kick(-190)
            pet.wink()
            pet.flick(0)
            pet.flick(1)
        case "key": pet.flick(1, 0.5)
        case "flick1": pet.flick(1, 0.9)
        case "squeeze": pet.squeeze(-3)
        case "hit": pet.squeeze(9)
        case "win":
            pet.jump(200)
            pet.kick(130)
        case "jump": pet.jump(190)
        case "poke":
            pet.jump(290)
            pet.flick(0)
            pet.flick(1)
        default: XCTFail("不认得 \(name)")
        }
    }

    /// 一帧里挑出来对的数，次序和生成标准答案时一样。轮廓只挑两头和中间各一对点。
    private func numbers(_ frame: Jerboa.Frame) -> [Double] {
        var all = [frame.hop, frame.scaleX, frame.scaleY, frame.slant]
        for part in frame.parts {
            switch part {
            case let .outline(points, _):
                if points == Jerboa.Shape.body { continue }
                let n = Jerboa.leafSteps, back = n + Jerboa.capSteps
                for k in [0, n / 2, n, back, back + n / 2, back + n] { all += [points[k].x, points[k].y] }
            case let .oval(x, y, radiusX, radiusY, ink, _):
                all += [x, y, radiusX]
                // 尾巴上的橙点和眼里的光是正圆，只记一个半径。
                if ink == .ink || radiusX != radiusY { all.append(radiusY) }
            case let .line(points, _, _):
                all += [points[0].x, points[0].y, points[points.count - 1].x, points[points.count - 1].y]
            }
        }
        return all
    }

    func testMatchesTheSample() throws {
        for run in try golden() {
            var pet = Jerboa(isCalm: run.calm, seed: run.seed), n = 0, worst = 0.0, seen = 0
            for part in run.plan {
                for name in part.acts { act(name, &pet) }
                pet.drowsy = part.drowsy
                let mood = try XCTUnwrap(moods[part.mood]), look = part.look.isEmpty ? nil : SIMD2(part.look[0], part.look[1])
                for _ in 0..<part.count {
                    pet.step(1.0 / 60, mood, look: look)
                    n += 1
                    guard n % 10 == 0 else { continue }
                    let mine = numbers(pet.frame), theirs = run.frames[seen]
                    seen += 1
                    XCTAssertEqual(mine.count, theirs.count, "\(run.name) 第 \(n) 步：画的东西一样多")
                    guard mine.count == theirs.count else { return }
                    for (k, pair) in zip(mine, theirs).enumerated() {
                        worst = max(worst, abs(pair.0 - pair.1))
                        if abs(pair.0 - pair.1) > 0.02 { return XCTFail("\(run.name) 第 \(n) 步第 \(k) 个数：\(pair.0)，小样 \(pair.1)") }
                    }
                }
            }
            XCTAssertEqual(seen, run.frames.count, run.name)
            print("JERBOA \(run.name)：\(seen) 帧，差得最多 \(worst)")
        }
    }

    /// 一片叶子的轮廓是连着的，没有断开、打折。
    func testOutlineIsWhole() {
        let curve = [SIMD2(-17.0, -66), SIMD2(-18, -98), SIMD2(-30, -124), SIMD2(-40, -146)]
        let points = Jerboa.leaf(curve, Jerboa.Shape.earWidth)
        XCTAssertEqual(points.count, 2 * (Jerboa.leafSteps + Jerboa.capSteps))
        for k in points.indices {
            let gap = points[(k + 1) % points.count] - points[k]
            XCTAssertLessThan((gap * gap).sum().squareRoot(), 4, "第 \(k) 段")
        }
    }
}

final class JerboaSceneTests: XCTestCase {
    private func scene(isCalm: Bool = false) -> JerboaScene {
        JerboaScene(.init(x: 290, y: 236, scale: 0.9, logo: .init(x: 153, y: 85.2, radius: 2.75), error: SIMD2(80, 372), key: SIMD2(201, 501)),
                    isCalm: isCalm, seed: 11)
    }

    private func run(_ scene: inout JerboaScene, _ seconds: Double, _ each: (JerboaScene) -> Void = { _ in }) {
        for _ in 0..<Int((seconds * 60).rounded()) {
            scene.step(1.0 / 60)
            each(scene)
        }
    }

    /// 走进来、光标在第一格。
    private func ready(isCalm: Bool = false) -> JerboaScene {
        var all = scene(isCalm: isCalm)
        all.enter()
        all.focus(.name)
        all.moveCaret(x: 34, y: 262)
        run(&all, 2)
        return all
    }

    private func hasBall(_ frame: JerboaScene.Frame) -> Bool {
        frame.pet?.parts.contains { if case .oval(_, _, 10, 10, .orange, _) = $0 { true } else { false } } ?? false
    }

    // MARK: 注册页

    /// 换到填验证码：原地一跳，站到第 5 格上，不捂眼，看着光标；换回来站回原处。
    func testTurnsToTheCode() {
        var all = ready()
        all.typedEmail(isEmpty: false)
        run(&all, 1)
        all.wait()
        run(&all, 1)
        all.turn(to: .code, standingAt: 295.74, isNameEmpty: false)
        all.moveCaret(x: 43.1, y: 266)
        var highest = 0.0, last = 0.0
        run(&all, 1) { now in
            highest = min(highest, now.frame.pet?.hop ?? 0)
            XCTAssertLessThan(abs(now.frame.shift - last), 1.2, "滑过去，不跳过去")
            last = now.frame.shift
        }
        XCTAssertLessThan(highest, -8, "跳了一下")
        XCTAssertEqual(all.frame.shift, 5.74, accuracy: 0.05)
        XCTAssertEqual(all.pet.mood, .type, "填验证码不捂眼")
        XCTAssertNil(all.frame.bubble, "填着邮箱，不打招呼")
        all.fail(isWrong: true)
        run(&all, 1)
        XCTAssertEqual(all.pet.mood, .wrong)
        all.typedCode()
        run(&all, 1)
        XCTAssertEqual(all.pet.mood, .type, "一改动耳朵就起来")
        all.turn(to: .password, isNameEmpty: false)
        run(&all, 1)
        XCTAssertEqual(all.pet.mood, .cover, "补密码照样捂眼")
        XCTAssertEqual(all.frame.shift, 0, accuracy: 0.05)
        all.turn(to: .code, standingAt: 295.74, isNameEmpty: false, isWrong: true)
        run(&all, 1)
        XCTAssertEqual(all.pet.mood, .wrong, "错满 5 次退回来，耳朵还掉着")
    }

    /// 橙点是从现在站的地方飞走的，不是从原来的地方。
    func testFliesFromWhereItStands() {
        var all = ready()
        all.turn(to: .code, standingAt: 295.74, isNameEmpty: false)
        run(&all, 2)
        XCTAssertTrue(all.win())
        for _ in 0..<60 {
            let tip = all.pet.tip.x
            all.step(1.0 / 60)
            guard let flown = all.takeFlight() else { continue }
            return XCTAssertEqual(flown.x, 295.74 + tip, accuracy: 0.05)
        }
        XCTFail("橙点没飞出去")
    }

    /// 减弱动态效果：直接在那里。
    func testCalmTurnDoesNotSlide() {
        var all = ready(isCalm: true)
        all.turn(to: .code, standingAt: 295.74, isNameEmpty: false)
        all.step(1.0 / 60)
        XCTAssertEqual(all.frame.shift, 5.74, accuracy: 0.001)
    }

    /// 橙点一路连着：从字标出发，在框沿上弹一下，落到尾巴尖；它冒出来以前框后面什么都没有。
    func testBallComesFromTheLogo() {
        var all = scene(), last = SIMD2(153, 85.2), low = 0.0, hasLanded = false
        XCTAssertFalse(all.isBallAway)
        all.enter()
        XCTAssertTrue(all.isBallAway, "字标上的那一颗马上让开")
        run(&all, 2) { now in
            if let ball = now.frame.ball {
                XCTAssertFalse(hasLanded, "落上去就不再飞")
                let spot = SIMD2(ball.x, ball.y), gap = spot - last
                XCTAssertLessThan((gap * gap).sum().squareRoot(), 22, "没有跳开")
                last = spot
                low = max(low, ball.y)
            } else {
                hasLanded = true
            }
        }
        XCTAssertEqual(low, 230, accuracy: 3, "弹在框沿上")
        XCTAssertTrue(hasLanded)
        XCTAssertTrue(hasBall(all.frame), "到了尾巴上")
        XCTAssertFalse(all.frame.isBehind, "站稳了")
        XCTAssertEqual(all.frame.bubble?.text, "你好")
        XCTAssertEqual(last.x, 290 + all.pet.tip.x, accuracy: 20)
    }

    func testPasswordIsCovered() {
        var all = ready()
        all.focus(.password)
        run(&all, 0.5)
        XCTAssertEqual(all.pet.mood, .cover)
        all.typed(isNameEmpty: false, isPasswordEmpty: false)
        run(&all, 20)
        XCTAssertEqual(all.pet.mood, .cover, "打密码时一直捂着，不睡")
        all.show(true)
        run(&all, 0.3)
        XCTAssertEqual(all.pet.mood, .peek)
        all.show(false)
        run(&all, 0.3)
        XCTAssertEqual(all.pet.mood, .cover)
        XCTAssertEqual(all.frame.bubble?.text, "我没看")
        // 切走 App 自动盖回去：不说话。
        all.show(true)
        run(&all, 3)
        all.cover()
        run(&all, 0.3)
        XCTAssertEqual(all.pet.mood, .cover)
        XCTAssertNil(all.frame.bubble)
    }

    /// 只有账户或密码不对才掉耳朵。没网、服务忙：看一眼报错，再捂回去。
    func testOnlyAWrongPasswordDropsTheEars() {
        for isWrong in [true, false] {
            var all = ready()
            all.focus(.password)
            all.typed(isNameEmpty: false, isPasswordEmpty: false)
            all.show(true)
            all.wait()
            run(&all, 1)
            XCTAssertEqual(all.pet.mood, .wait)
            all.fail(isWrong: isWrong)
            var seen = Set<Jerboa.Mood>()
            run(&all, 1) { seen.insert($0.pet.mood) }
            XCTAssertEqual(seen, [isWrong ? .wrong : .type])
            run(&all, 5) { seen.insert($0.pet.mood) }
            XCTAssertEqual(seen.contains(.wrong), isWrong)
            // 密码不对时看着的密码也盖回去了；没网的不动，还是看着。
            XCTAssertEqual(all.pet.mood, isWrong ? .wrong : .peek)
            all.typed(isNameEmpty: false, isPasswordEmpty: false)
            run(&all, 0.2)
            XCTAssertEqual(all.pet.mood, isWrong ? .cover : .peek, "再打字")
        }
    }

    /// 换账户的提示上点取消：回到捂眼。
    func testDecliningCoversAgain() {
        var all = ready()
        all.wait()
        run(&all, 0.5)
        all.resume()
        run(&all, 0.5)
        XCTAssertEqual(all.pet.mood, .cover)
    }

    /// 登录成功：蹦一下，0.32 秒以后橙点离开尾巴，只交出来一次；它缩回框后面，最后什么都不剩。
    func testWinHandsTheBallOver() throws {
        var all = ready()
        all.focus(.password)
        all.wait()
        run(&all, 1)
        XCTAssertTrue(all.win())
        XCTAssertFalse(all.win(), "只有一次")
        var steps = 0
        var ball: LoginShow.Ball?
        while ball == nil, steps < 60 {
            all.step(1.0 / 60)
            steps += 1
            ball = all.takeFlight()
        }
        let flown = try XCTUnwrap(ball)
        XCTAssertEqual(Double(steps) / 60, 0.32, accuracy: 0.03)
        XCTAssertEqual(flown.radiusX, 9, accuracy: 0.01)
        XCTAssertEqual(flown.x, 368, accuracy: 25, "从尾巴尖走")
        XCTAssertFalse(hasBall(all.frame), "尾巴上那颗没了")
        XCTAssertNil(all.takeFlight())
        run(&all, 2)
        XCTAssertNil(all.frame.pet)
        XCTAssertTrue(all.isGone)
    }

    /// 橙点还在路上就登录成功了：接不了，照原来的放。
    func testWinTooEarly() {
        var all = scene()
        XCTAssertFalse(all.win())
        all.enter()
        run(&all, 0.3)
        XCTAssertFalse(all.win())
        all.vanish()
        XCTAssertNil(all.frame.pet)
        XCTAssertNil(all.frame.ball)
        XCTAssertTrue(all.isGone)
    }

    /// 点返回：橙点回到字标；马上又进来也接得上。
    func testLeavingReturnsTheBall() {
        for wait in [0.2, 0.7, 2] {
            var all = scene()
            all.enter()
            run(&all, wait)
            all.leave()
            run(&all, 0.2)
            XCTAssertTrue(all.isBallAway, "\(wait)：还在路上")
            all.enter()
            run(&all, 2.5)
            XCTAssertTrue(hasBall(all.frame), "\(wait)：又回到尾巴上")
            all.leave()
            run(&all, 2)
            XCTAssertFalse(all.isBallAway, "\(wait)")
            XCTAssertTrue(all.isGone, "\(wait)")
            XCTAssertNil(all.frame.ball)
            XCTAssertNil(all.frame.bubble)
        }
    }

    /// 没人碰：先犯困，13 秒睡着，好久以后停下来不再算；一碰就醒。
    func testSleepsAndStops() {
        var all = ready()
        run(&all, 14)
        XCTAssertEqual(all.pet.mood, .sleep)
        XCTAssertFalse(all.isStill)
        XCTAssertFalse(all.isLively)
        run(&all, 35)
        XCTAssertTrue(all.isStill)
        all.typed(isNameEmpty: false, isPasswordEmpty: true)
        XCTAssertFalse(all.isStill)
        run(&all, 0.1)
        XCTAssertEqual(all.pet.mood, .type)
    }

    /// 减弱动态效果：不跳不弹，每一步都已经在该在的地方。
    func testCalmDoesNotMove() {
        var all = ready(isCalm: true)
        XCTAssertTrue(hasBall(all.frame))
        run(&all, 6) { now in
            XCTAssertEqual(now.frame.pet?.hop, 0)
            XCTAssertEqual(now.frame.pet?.scaleX, 0.9)
            XCTAssertEqual(now.frame.dent, 0)
        }
        all.poke()
        run(&all, 1) { XCTAssertEqual($0.frame.pet?.hop, 0) }
        all.wait()
        run(&all, 0.2)
        all.fail(isWrong: true)
        run(&all, 1)
        let before = all.frame.pet
        all.step(1.0 / 60)
        XCTAssertEqual(all.frame.pet?.parts.count, before?.parts.count)
        XCTAssertEqual(all.pet.mood, .wrong)
    }

    /// 站在哪：402 宽和小样一样；窄一点的缩小，不碰标题，也不出屏幕；太挤就不出来。
    func testFits() throws {
        let sample = try XCTUnwrap(JerboaScene.Layout.fit(width: 402, titleEnd: 186, top: 62, box: 236))
        XCTAssertEqual(sample.scale, 0.9, accuracy: 0.001)
        XCTAssertEqual(sample.x, 290, accuracy: 0.5)
        for (width, top, box) in [(375.0, 20.0, 197.0), (393, 59, 236), (440, 62, 240), (320, 20, 197)] {
            let place = try XCTUnwrap(JerboaScene.Layout.fit(width: width, titleEnd: 186, top: top, box: box), "\(width)")
            XCTAssertLessThanOrEqual(place.x + 108 * place.scale, width - 14.9)
            XCTAssertGreaterThanOrEqual(place.x - 106 * place.scale, 193.9)
        }
        XCTAssertNil(JerboaScene.Layout.fit(width: 320, titleEnd: 186, top: 20, box: 100))
    }

    /// 耳朵往两边搭得最远、尾巴甩得最远，都在留出来的地方里。
    func testStaysInItsRoom() {
        var all = ready(), left = 0.0, right = 0.0, up = 0.0
        func look(_ now: JerboaScene) {
            guard let pet = now.frame.pet else { return }
            for part in pet.parts {
                guard case let .outline(points, _) = part else { continue }
                for point in points {
                    let x = (point.x + pet.slant * point.y) * pet.scaleX
                    left = min(left, x)
                    right = max(right, x)
                    if pet.hop == 0 { up = min(up, point.y * pet.scaleY) }
                }
            }
        }
        run(&all, 20, look)
        all.typed(isNameEmpty: false, isPasswordEmpty: true)
        run(&all, 2, look)
        all.focus(.password)
        run(&all, 2, look)
        all.wait()
        run(&all, 2, look)
        all.fail(isWrong: true)
        run(&all, 4, look)
        print("JERBOA 往左 \(left) 往右 \(right) 往上 \(up)")
        XCTAssertGreaterThan(left, -106 * 0.9 - 1, "没碰到标题")
        XCTAssertLessThan(right, 108 * 0.9 + 1, "没出屏幕")
        XCTAssertGreaterThan(up, -174, "没碰到状态栏")
    }

    /// 从尾巴尖飞来的，弹开以后每一步都和原来的一样，只是晚了飞过去的那一段；成功那一下在离开尾巴的那一帧。
    func testOnlyTheStartChanges() {
        func arrival(_ origin: LoginShow.Ball?) -> LoginShow {
            var show = LoginShow(.page, phrases: LoginPhrase.order(phone: "zh-Hans"))
            show.arrive(from: origin)
            return show
        }
        var plain = arrival(nil), flown = arrival(.init(x: 360, y: 160, radius: 9))
        let step = LoginShow.approach / 25
        var touches: [LoginShow.Touch.Kind] = [], last = SIMD2(360.0, 160)
        for k in 0..<25 {
            XCTAssertTrue(flown.isApproaching)
            flown.step(step)
            let now = flown.takeTouches().map(\.kind)
            if k == 0 { XCTAssertEqual(now, [.success], "离开尾巴就震") } else { XCTAssertEqual(now, []) }
            touches += now
            guard let hop = flown.frame.hop else { return XCTFail("第 \(k) 步橙点不见了") }
            let gap = SIMD2(hop.x, hop.y) - last
            XCTAssertLessThan((gap * gap).sum().squareRoot(), 26, "没有跳开")
            last = SIMD2(hop.x, hop.y)
        }
        XCTAssertEqual(last.x, 196.5, accuracy: 0.5)
        XCTAssertEqual(last.y, flown.layout.mark, accuracy: 0.5)
        func same(_ a: [Double]?, _ b: [Double]?, _ k: Int) {
            XCTAssertEqual(a == nil, b == nil, "第 \(k) 步：有没有")
            for (x, y) in zip(a ?? [], b ?? []) { XCTAssertEqual(x, y, accuracy: 0.01, "第 \(k) 步") }
        }
        // 1/61 秒一步，不会正好踩在换段的那一刻上。
        for k in 0..<260 {
            plain.step(1.0 / 61)
            flown.step(1.0 / 61)
            touches += flown.takeTouches().map(\.kind)
            for (a, b) in zip(plain.frame.pieces, flown.frame.pieces) {
                XCTAssertEqual(a.x, b.x, accuracy: 0.01, "第 \(k) 步")
                XCTAssertEqual(a.width, b.width, accuracy: 0.01, "第 \(k) 步")
            }
            same(plain.frame.home.map { [$0.rise, $0.icon, $0.iconScale, $0.greeting, $0.keys] },
                 flown.frame.home.map { [$0.rise, $0.icon, $0.iconScale, $0.greeting, $0.keys] }, k)
            if k > 25 {
                same(plain.frame.hop.map { [$0.x, $0.y, $0.radiusX, $0.radiusY] }, flown.frame.hop.map { [$0.x, $0.y, $0.radiusX, $0.radiusY] }, k)
            }
        }
        XCTAssertEqual(touches, [.success, .land], "还是成功一下、落下一下")
        XCTAssertTrue(flown.isOver)
    }
}

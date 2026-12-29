import CoreGraphics
import Testing
@testable import LiveTransCore

/// 侧边菜单的动作。对照的数是用画板自己的代码一帧一帧（1/60 秒）算出来的。
@Suite struct MenuFlowTests {
    /// 认得及时不跳；认得晚，多走的那段补上，方向跟着手指。
    @Test func lateRecognitionCatchesUp() {
        #expect(MenuFlow.caughtUp(14, slop: 14) == 0)
        #expect(MenuFlow.caughtUp(26, slop: 14) == 0)
        #expect(MenuFlow.caughtUp(208, slop: 14) == 182)
        #expect(MenuFlow.caughtUp(-9, slop: 8) == 0)
        #expect(MenuFlow.caughtUp(-120, slop: 8) == -100)
    }

    private func run(_ flow: inout MenuFlow, _ frames: Int, to goal: MenuFlow.Goal, isCalm: Bool = false) {
        for _ in 0..<frames { _ = flow.step(1.0 / 60, to: goal, isCalm: isCalm) }
    }

    private func check(_ flow: MenuFlow, share: CGFloat, rows: [CGFloat], hit: CGFloat? = nil, new: CGFloat? = nil,
                       _ location: SourceLocation = #_sourceLocation) {
        #expect(abs(flow.share - share) < 0.001, "页面 \(flow.share)", sourceLocation: location)
        for (far, out) in zip([0, 0.25, 0.5, 1] as [CGFloat], rows) {
            #expect(abs(flow.row(far).out - out) < 0.004, "离手指 \(far)：\(flow.row(far).out)", sourceLocation: location)
        }
        if let hit { #expect(abs(flow.row(0.5, isHit: true).out - hit) < 0.004, sourceLocation: location) }
        if let new { #expect(abs(flow.newLength - new) < 0.004, sourceLocation: location) }
    }

    /// 从手指那里荡开：近的先到，远的慢半拍；页面到位以后「新建翻译」才拉长。
    @Test func opensLikeARipple() {
        var flow = MenuFlow()
        let open = MenuFlow.Goal(isOpen: true)
        run(&flow, 6, to: open)
        check(flow, share: 0.44146, rows: [0.38153, 0.18051, 0.07115, 0.00417], new: 0)
        run(&flow, 6, to: open)
        check(flow, share: 0.82016, rows: [0.97145, 0.87849, 0.72749, 0.3757], new: 0)
        run(&flow, 6, to: open)
        check(flow, share: 0.96106, rows: [1.00156, 1.00066, 0.98056, 0.83166], new: 0.44232)
        run(&flow, 18, to: open)
        check(flow, share: 1.00095, rows: [1, 1, 1, 1.00253], new: 1.00913)
        run(&flow, 9, to: open)
        let isMoving = flow.step(1.0 / 60, to: open)
        #expect(!isMoving)
        #expect(flow.share == 1)
    }

    /// 关上：整体快收，点中的那一行最后走。
    @Test func tappedRowLeavesLast() {
        var flow = MenuFlow(settled: .init(isOpen: true))
        run(&flow, 4, to: .init())
        check(flow, share: 0.69915, rows: [0.89631, 0.89631, 0.89631, 0.89631], hit: 1, new: 0.27421)
        run(&flow, 4, to: .init())
        check(flow, share: 0.36836, rows: [0.29091, 0.29091, 0.29091, 0.29091], hit: 0.88602)
        run(&flow, 4, to: .init())
        check(flow, share: 0.17561, rows: [0.03475, 0.03475, 0.03475, 0.03475], hit: 0.37576)
        run(&flow, 40, to: .init())
        #expect(flow == MenuFlow())
    }

    /// 半路反悔：都从当下的位置折回，不跳。
    @Test func turnsBackHalfway() {
        var flow = MenuFlow()
        run(&flow, 10, to: .init(isOpen: true))
        let before = flow.share
        run(&flow, 1, to: .init())
        #expect(abs(flow.share - before) < 0.08)
        run(&flow, 3, to: .init())
        check(flow, share: 0.57689, rows: [0.65007, 0.62615, 0.59509, 0.53841])
        run(&flow, 4, to: .init())
        check(flow, share: 0.31456, rows: [0.15862, 0.15605, 0.1527, 0.14658])
    }

    /// 搜索框拉长时「新建翻译」收走、商标让开；取消以后缩回去。
    @Test func searchStretches() {
        var flow = MenuFlow(settled: .init(isOpen: true))
        run(&flow, 6, to: .init(isOpen: true, isSearching: true))
        #expect(abs(flow.searchLength - 0.48259) < 0.002)
        #expect(abs(flow.newLength - 0.45431) < 0.002)
        run(&flow, 6, to: .init(isOpen: true, isSearching: true))
        #expect(abs(flow.searchLength - 0.87345) < 0.002)
        run(&flow, 18, to: .init(isOpen: true, isSearching: true))
        #expect(abs(flow.searchLength - 1.00384) < 0.002)
        #expect(flow.titleGone == 1)
        #expect(flow.newKey == 0)
        run(&flow, 6, to: .init(isOpen: true, isSlim: true))
        #expect(abs(flow.searchLength - 0.43201) < 0.002)
        run(&flow, 6, to: .init(isOpen: true, isSlim: true))
        #expect(abs(flow.searchLength - 0.11647) < 0.002)
        #expect(flow.newLength == 0, "往下看列表时是一个圆")
    }

    /// 跟手；松手看位置加速度，没划够弹回。
    @Test func dragDecidesByPlaceAndSpeed() {
        var flow = MenuFlow()
        flow.grab()
        flow.drag(to: 0.4)
        #expect(flow.share == 0.4)
        run(&flow, 3, to: .init())
        #expect(flow.share == 0.4, "手指没动，页面不动")
        var slow = flow
        let slowOpens = slow.drop(velocity: 0)
        #expect(!slowOpens)
        var quick = flow
        let quickOpens = quick.drop(velocity: 1.2)
        #expect(quickOpens)
        flow.drag(to: 1.2)
        #expect(abs(flow.share - 1.03) < 0.0001, "拉过头有拉不动的感觉")
        flow.drag(to: -0.3)
        #expect(flow.share == 0)
    }

    /// 减弱动态效果：不滑不弹，只跟着页面淡。
    @Test func calmOnlyFades() {
        var flow = MenuFlow()
        run(&flow, 6, to: .init(isOpen: true), isCalm: true)
        #expect(abs(flow.share - 0.1 / 0.22) < 0.001)
        let row = flow.row(0.5)
        #expect(row.shift == 0 && row.textShift == 0)
        #expect(row.opacity > 0 && row.opacity < 1)
        run(&flow, 8, to: .init(isOpen: true), isCalm: true)
        #expect(flow.share == 1)
    }

    /// 贴着页面边的两枚键不会被切掉，全开时正好在自己的位置。
    @Test func edgeKeysStayInside() {
        #expect(MenuFlow(settled: .init(isOpen: true)).edgeShift == 0)
        var flow = MenuFlow()
        flow.grab()
        flow.drag(to: 0.5)
        #expect(abs(flow.edgeShift + 155.13) < 0.001)
        #expect(flow.searchKey == 0)
    }

    /// 三条横线弯成「×」。
    @Test func barsTurnIntoCross() {
        let bars = MenuBars(share: 0).lines, cross = MenuBars(share: 1).lines
        #expect(bars.map(\.from) == [CGPoint(x: 2.5, y: 5), CGPoint(x: 2.5, y: 10), CGPoint(x: 2.5, y: 15)])
        #expect(bars.map(\.to) == [CGPoint(x: 17.5, y: 5), CGPoint(x: 12.5, y: 10), CGPoint(x: 14.17, y: 15)])
        #expect(abs(cross[0].from.x - 4.77) < 0.0001 && abs(cross[0].to.y - 15.23) < 0.0001)
        #expect(abs(cross[2].from.y - 15.23) < 0.0001 && abs(cross[2].to.y - 4.77) < 0.0001)
        #expect(cross[1].opacity == 0)
    }

    /// 商标键：菜单开着时是「×」，小键收得更快。
    @Test func brandKeyFollowsMenu() {
        var fan = KeyFan(settled: .init(isOpen: true))
        var plain = fan
        for _ in 0..<10 {
            _ = fan.step(1.0 / 60, to: .init(menuFold: 1, isHurried: true))
            _ = plain.step(1.0 / 60, to: .init())
        }
        #expect(fan.fold == 1, "一直是「×」")
        #expect(fan.out(.zoom) < plain.out(.zoom) / 2)
        for _ in 0..<60 { _ = fan.step(1.0 / 60, to: .init(menuFold: 1, isHurried: true)) }
        #expect(!fan.isOut)
        #expect(KeyFan(settled: .init(menuFold: 1)).fold == 1)
        for _ in 0..<60 { _ = fan.step(1.0 / 60, to: .init()) }
        #expect(fan.fold == 0)
    }

    /// 菜单打开时胶囊收得更快。
    @Test func capsuleHurriesAway() {
        for style in [NoticeMotion.Style.split, .beside] {
            var usual = NoticeMotion(settled: .init(notice: .textCut, isOpen: true, length: 200), style: style)
            var quick = usual
            for _ in 0..<12 {
                _ = usual.step(1.0 / 60, to: .init(length: 200), style: style)
                _ = quick.step(1.0 / 60, to: .init(length: 200, haste: 0.58), style: style)
            }
            #expect(quick.open < usual.open)
        }
    }
}

@Suite struct MenuListTests {
    private let list = MenuList(folders: [
        .init(id: "port", name: "海防港 · 进口", records: [
            .init(id: "a", name: "清关文件准备", language: "日语", sentence: "报关单还缺一份原产地证明。"),
            .init(id: "b", name: "港口提货", language: "英语", sentence: "您好"),
        ]),
        .init(id: "fair", name: "河内展会", records: [.init(id: "c", name: "展位搭建", language: "越南语")]),
        .init(id: "empty", name: "港务", records: []),
    ], recents: [
        .init(id: "d", language: "法语", sentence: "请问地铁站怎么走？"),
        .init(id: "e", language: "英语", sentence: "Hello, where is the PORT?"),
    ])

    @Test func emptyQueryKeepsAll() {
        let all = list.sift("  ")
        #expect(all.isAll && !all.isEmpty && all.hasRecents)
        #expect(all.has(folder: "fair") && all.has(record: "whatever"))
    }

    /// 项目名对上，里面的都留。
    @Test func folderNameKeepsEverythingInside() {
        let sifted = list.sift("海防")
        #expect(sifted.folders == ["port"])
        #expect(sifted.records == ["a", "b"])
        #expect(!sifted.hasRecents)
    }

    /// 只有里面某一条对上，就只留那一条；空项目按名字也找得到。
    @Test func recordKeepsOnlyItself() {
        #expect(list.sift("提货").records == ["b"])
        #expect(list.sift("提货").folders == ["port"])
        #expect(list.sift("港务").folders == ["empty"])
    }

    /// 语言、第一句话都算，不分大小写。
    @Test func languageAndSentenceCount() {
        #expect(list.sift("英语").records == ["b", "e"])
        #expect(list.sift("port").records == ["e"])
        #expect(list.sift("port").hasRecents)
        #expect(list.sift("地铁").records == ["d"])
        #expect(list.sift("没有的东西").isEmpty)
    }
}

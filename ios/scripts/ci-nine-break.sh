#!/usr/bin/env bash
# 对照用：第九批的修正改回原来的样子。core 只改核心包，ui 连 App 一起改。改的只是测试机上的这一份。每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - "$1" <<'P'
import sys
jobs=[
 ('Packages/LiveTransCore/Sources/LiveTransCore/EmailSignUp.swift',[
  ('        wait = Double(max(0, seconds))\n        resendAt = now.addingTimeInterval(wait)\n        expiresAt = lastsFor.flatMap { $0 > 0 ? now.addingTimeInterval(Double($0)) : nil }\n        // 换了邮箱的，前一个邮箱那次重新发送也不用再等：它晚到了不算，没有别的地方会收尾。\n        isResending = false\n        if isAwaited {\n            asked = nil\n            isBusy = false\n            openCode()\n        } else if step == .code, !isBusy, !canRetry {\n            // 等的时候填了旧的、错了：格子空出来填新的。没交上去、还能「重试」的可能就是新的，留着。\n            if problem != nil { dropFull() }\n            problem = nil\n        }\n    }\n\n',
   '        wait = Double(max(0, seconds))\n        resendAt = now.addingTimeInterval(wait)\n        expiresAt = lastsFor.flatMap { $0 > 0 ? now.addingTimeInterval(Double($0)) : nil }\n        if isAwaited {\n            asked = nil\n            isBusy = false\n            openCode()\n        } else {\n            isResending = false\n            if step == .code, !isBusy { problem = nil }\n        }\n    }\n\n'),
  ('            // 马上可以再点一次。\n            isResending = false\n            resendAt = nil\n            if step == .code, !isBusy {\n                if problem == .wrong { dropFull() }\n                problem = reason\n            }\n        }\n    }\n\n',
   '            // 马上可以再点一次。\n            isResending = false\n            resendAt = nil\n            if step == .code, !isBusy { problem = reason }\n        }\n    }\n\n'),
  ('        problem = isSpent ? .wrong : nil\n    }\n\n    /// 六格都占着、这个又不能再交了：空出来。\n    private mutating func dropFull() {\n        if code.count == Self.length { code = "" }\n    }\n\n    private mutating func returnToCode() {\n        step = .code\n        code = ""\n',
   '        problem = isSpent ? .wrong : nil\n    }\n\n    private mutating func returnToCode() {\n        step = .code\n        code = ""\n'),
 ]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/SubtitleTranscript.swift',[
  ('\n    /// A new socket can reuse segment numbers, including when the speaker switches.\n    public mutating func beginSession() {\n        // 占着的那一行是上一段的最后一句的，它晚到时还要用：两句不能共一个编号。\n        nextLineID = nil\n        numberedLines.removeAll()\n        sourceIndex = lines.count\n        translationIndex = lines.count\n',
   '\n    /// A new socket can reuse segment numbers, including when the speaker switches.\n    public mutating func beginSession() {\n        numberedLines.removeAll()\n        sourceIndex = lines.count\n        translationIndex = lines.count\n'),
  ('            }\n        }\n        lines = lines.enumerated().filter { $0.offset < sessionStart || $0.element.completedAt != nil }.map(\\.element)\n        // 换了连接，接着说的还是那一句。\n        let place = nextLineID\n        beginSession()\n        nextLineID = place\n        return kept\n    }\n\n',
   '            }\n        }\n        lines = lines.enumerated().filter { $0.offset < sessionStart || $0.element.completedAt != nil }.map(\\.element)\n        beginSession()\n        return kept\n    }\n\n'),
 ]),
]
if sys.argv[1]=='ui': jobs+=[
 ('App/Account/AccountCenterModel.swift',[
  ('        guard let api else { return }\n        if devices.value == nil { devices = .loading }\n        let before = devicesFetched\n        devicesAsked += 1\n        let ticket = devicesAsked\n        let latest = await Self.fetch { try await api.devices() }\n        // 退出一台之前问的、后问的已经先到了的：名单是旧的，不要。\n        guard ticket > devicesShown else { return }\n        devices = Self.settle(devices, latest)\n        switch latest {\n        case .success:\n            devicesShown = ticket\n            devicesFetched += 1\n            devicesOutdated = false\n        case .failure(let error):\n',
   '        guard let api else { return }\n        if devices.value == nil { devices = .loading }\n        let before = devicesFetched\n        let latest = await Self.fetch { try await api.devices() }\n        devices = Self.settle(devices, latest)\n        switch latest {\n        case .success:\n            devicesFetched += 1\n            devicesOutdated = false\n        case .failure(let error):\n'),
  ('\n    /// 拉到过几次设备列表。\n    private var devicesFetched = 0\n    /// 问设备列表时取的号，和显示着的那次的号。\n    private var devicesAsked = 0\n    private var devicesShown = 0\n\n    /// 用量页热力图要最近 `UsageHeatmap.weeks` 周的会话。\n    /// 后端只有分页的会话列表，没有按天汇总的接口：每页 50 条往前翻，翻到窗口以外或者没有了为止，\n',
   '\n    /// 拉到过几次设备列表。\n    private var devicesFetched = 0\n\n    /// 用量页热力图要最近 `UsageHeatmap.weeks` 周的会话。\n    /// 后端只有分页的会话列表，没有按天汇总的接口：每页 50 条往前翻，翻到窗口以外或者没有了为止，\n'),
  ('                if devices.value?.contains(where: { $0.id == device.id }) == true { return AppModel.describe(error) }\n            } catch { return AppModel.describe(error) }\n        }\n        devicesShown = devicesAsked\n        if case .loaded(let list) = devices { devices = .loaded(list.filter { $0.id != device.id }) }\n        return nil\n    }\n',
   '                if devices.value?.contains(where: { $0.id == device.id }) == true { return AppModel.describe(error) }\n            } catch { return AppModel.describe(error) }\n        }\n        if case .loaded(let list) = devices { devices = .loaded(list.filter { $0.id != device.id }) }\n        return nil\n    }\n'),
  ('        if let api {\n            do { try await api.signOutOtherDevices() } catch { return AppModel.describe(error) }\n        }\n        devicesShown = devicesAsked\n        if case .loaded(let list) = devices { devices = .loaded(list.filter { $0.installId == installId }) }\n        return nil\n    }\n',
   '        if let api {\n            do { try await api.signOutOtherDevices() } catch { return AppModel.describe(error) }\n        }\n        if case .loaded(let list) = devices { devices = .loaded(list.filter { $0.installId == installId }) }\n        return nil\n    }\n'),
 ]),
 ('App/Account/AccountCenterView.swift',[
  ('            Image(systemName: "chevron.right")\n                .font(.system(size: 14 * u, weight: .semibold))\n                .foregroundStyle(StatsColor.chevron)\n                .accessibilityHidden(true)\n        }\n        .frame(height: 52 * u)\n        .contentShape(Rectangle())\n',
   '            Image(systemName: "chevron.right")\n                .font(.system(size: 14 * u, weight: .semibold))\n                .foregroundStyle(StatsColor.chevron)\n        }\n        .frame(height: 52 * u)\n        .contentShape(Rectangle())\n'),
  ('    var name: String\n\n    var body: some View {\n        Image(decorative: name).renderingMode(.original).resizable().scaledToFit()\n    }\n}\n\n',
   '    var name: String\n\n    var body: some View {\n        Image(name).renderingMode(.original).resizable().scaledToFit()\n    }\n}\n\n'),
  ('\n    var body: some View {\n        if let asset {\n            Image(decorative: asset).resizable().interpolation(.high).scaledToFit()\n        } else if platform == "macos" {\n            // 系统的 Apple 标，染成标题白。登录键那张 AppleLogoBlack.pdf 自带白底，染色后整块变白（2026-12-16 CI 截图）。\n            Image(systemName: "applelogo").resizable().scaledToFit()\n                .foregroundStyle(LT.Color.text)\n                .accessibilityHidden(true)\n                .padding(5)\n        } else if platform == "linux" {\n            DeviceBrandMark(name: "BrandLinux").padding(3)\n',
   '\n    var body: some View {\n        if let asset {\n            Image(asset).resizable().interpolation(.high).scaledToFit()\n        } else if platform == "macos" {\n            // 系统的 Apple 标，染成标题白。登录键那张 AppleLogoBlack.pdf 自带白底，染色后整块变白（2026-12-16 CI 截图）。\n            Image(systemName: "applelogo").resizable().scaledToFit()\n                .foregroundStyle(LT.Color.text)\n                .padding(5)\n        } else if platform == "linux" {\n            DeviceBrandMark(name: "BrandLinux").padding(3)\n'),
 ]),
 ('App/Account/UsageStatsPage.swift',[
  ('            }\n            .frame(width: 17 * u, height: 17 * u)\n            .rotationEffect(.degrees(up ? 180 : 0))\n            // 图标是「向下」转过来的，旁白只念后面的字：「多」「少」已经说了。\n            .accessibilityHidden(true)\n            Text(text)\n                .font(LTFont.hanFixed(17 * u))\n                .foregroundStyle(LT.Color.value)\n',
   '            }\n            .frame(width: 17 * u, height: 17 * u)\n            .rotationEffect(.degrees(up ? 180 : 0))\n            Text(text)\n                .font(LTFont.hanFixed(17 * u))\n                .foregroundStyle(LT.Color.value)\n'),
  ('                    Image(systemName: "chevron.right")\n                        .font(.system(size: 13 * u, weight: .semibold))\n                        .foregroundStyle(StatsColor.chevron)\n                        .accessibilityHidden(true)\n                }\n            }\n            .frame(height: 56 * u)\n',
   '                    Image(systemName: "chevron.right")\n                        .font(.system(size: 13 * u, weight: .semibold))\n                        .foregroundStyle(StatsColor.chevron)\n                }\n            }\n            .frame(height: 56 * u)\n'),
 ]),
 ('App/Account/UsageStatsViews.swift',[
  ('    var body: some View {\n        Group {\n            if UIImage(named: "Flags/\\(code)") != nil {\n                Image(decorative: "Flags/\\(code)").resizable().scaledToFill()\n            } else {\n                StatsColor.gray\n            }\n',
   '    var body: some View {\n        Group {\n            if UIImage(named: "Flags/\\(code)") != nil {\n                Image("Flags/\\(code)").resizable().scaledToFill()\n            } else {\n                StatsColor.gray\n            }\n'),
 ]),
 ('App/History/HistoryView.swift',[
  ('            Image(systemName: "exclamationmark.icloud")\n                .font(.system(size: 19))\n                .foregroundStyle(LT.Color.warning)\n                .accessibilityHidden(true)\n                .frame(width: 22, height: 22)\n            VStack(alignment: .leading, spacing: 2) {\n                Text("云端历史已满").font(LTFont.han(16)).foregroundStyle(LT.Color.text)\n',
   '            Image(systemName: "exclamationmark.icloud")\n                .font(.system(size: 19))\n                .foregroundStyle(LT.Color.warning)\n                .frame(width: 22, height: 22)\n            VStack(alignment: .leading, spacing: 2) {\n                Text("云端历史已满").font(LTFont.han(16)).foregroundStyle(LT.Color.text)\n'),
 ]),
 ('App/Subscriptions/PlansView.swift',[
  ('    }\n\n    var body: some View {\n        // 只是画面：不写明的话旁白会念出图片的文件名。\n        Image(decorative: image)\n            .resizable()\n            .aspectRatio(410.0 / 617.0, contentMode: .fit)\n            .overlay(alignment: .topTrailing) {\n',
   '    }\n\n    var body: some View {\n        Image(image)\n            .resizable()\n            .aspectRatio(410.0 / 617.0, contentMode: .fit)\n            .overlay(alignment: .topTrailing) {\n'),
 ]),
 ('App/Views/Custom/PairCard.swift',[
  ('        .onChange(of: isDefault) { _, isDefault in if isDefault { write(0.46, after: 0.09) } }\n        .onAppear { if writesIn { write(0.42, after: 0.07) } }\n        .task(id: language) {\n            // 自己留一份：缓存随时会被系统清掉，留着的也可能还是上一种语言的。\n            if let ready = CardArt.ready(language) { return picture = ready }\n            let language = language\n            let image = await Task.detached(priority: .userInitiated) { CardArt.full(language) }.value\n            guard !Task.isCancelled else { return }\n',
   '        .onChange(of: isDefault) { _, isDefault in if isDefault { write(0.46, after: 0.09) } }\n        .onAppear { if writesIn { write(0.42, after: 0.07) } }\n        .task(id: language) {\n            guard CardArt.ready(language) == nil else { return }\n            let language = language\n            let image = await Task.detached(priority: .userInitiated) { CardArt.full(language) }.value\n            guard !Task.isCancelled else { return }\n'),
 ]),
 ('App/Views/Launch/EmailSignUpStage.swift',[
  ('        }\n    }\n\n    /// 重新发送有了结果，原来填错的那个清掉了：格子也跟着空出来。\n    private func makeRoom() {\n        guard flow.step == .code, revealed > flow.code.count else { return }\n        filling?.cancel()\n        filling = nil\n        revealed = flow.code.count\n        batch += 1\n        pet?.typedCode()\n        lookAtCell()\n    }\n\n    private func lookAtCell() {\n        let index = min(EmailSignUp.length - 1, flow.code.count)\n        pet?.moveCaret(CGPoint(x: cells.minX + CodeCells.center(index, in: cells.width), y: cells.minY + 30))\n',
   '        }\n    }\n\n    private func lookAtCell() {\n        let index = min(EmailSignUp.length - 1, flow.code.count)\n        pet?.moveCaret(CGPoint(x: cells.minX + CodeCells.center(index, in: cells.width), y: cells.minY + 30))\n'),
  ('            let ticket = try await app.sendEmailCode(to: address)\n            flow.sent(to: address, resendAfter: ticket.resendAfter, lastsFor: ticket.expiresIn, at: Date())\n            moved(from: was.step == .email ? .email : flow.step)\n            makeRoom()\n        } catch {\n            Self.log.error("send: \\(EmailSignUp.trace(error), privacy: .public)")\n            // 上一次其实发出去了，只是回应丢在路上：人手里有验证码，带去填。\n            if flow.cameAnyway(to: address, error, at: Date()) {\n                moved(from: was.step == .email ? .email : flow.step)\n                return makeRoom()\n            }\n            let old = flow\n            flow.notSent(to: address, error, saying: app.loginMessage(for: error))\n            makeRoom()\n            guard flow.problem != nil, flow.problem != old.problem else { return }\n            // 填邮箱那一屏没发出去，跳鼠只是不等了；填验证码那一屏看一眼报错。\n            if flow.step == .email, flow.problem == .unfinished { pet?.check() } else { pet?.fail(isWrong: false, looking: flow.step == .code ? 1.2 : 0) }\n',
   '            let ticket = try await app.sendEmailCode(to: address)\n            flow.sent(to: address, resendAfter: ticket.resendAfter, lastsFor: ticket.expiresIn, at: Date())\n            moved(from: was.step == .email ? .email : flow.step)\n        } catch {\n            Self.log.error("send: \\(EmailSignUp.trace(error), privacy: .public)")\n            // 上一次其实发出去了，只是回应丢在路上：人手里有验证码，带去填。\n            if flow.cameAnyway(to: address, error, at: Date()) { return moved(from: was.step == .email ? .email : flow.step) }\n            let old = flow\n            flow.notSent(to: address, error, saying: app.loginMessage(for: error))\n            guard flow.problem != nil, flow.problem != old.problem else { return }\n            // 填邮箱那一屏没发出去，跳鼠只是不等了；填验证码那一屏看一眼报错。\n            if flow.step == .email, flow.problem == .unfinished { pet?.check() } else { pet?.fail(isWrong: false, looking: flow.step == .code ? 1.2 : 0) }\n'),
 ]),
 ('App/TranslationController.swift',[
  ('var isBlank: Bool { lines.isEmpty && !hasPending }',
   'var isBlank: Bool { lines.isEmpty }'),
 ]),
 ('App/Audio/AudioIO.swift',[
  ('static func endDictation() { end(.record) }',
   'static func endDictation() { queue.async { deactivateOnQueue() } }'),
 ]),
]
# blank 只拿掉「翻完一句都没有就收」这一处。
if sys.argv[1]=='blank': jobs=[
 ('App/Views/MainView.swift',[
  ('if translator.isBlank { endConversation() } else { endsIfBlank = translator.hasPending }',
   'if translator.isBlank { endConversation() }'),
 ]),
]
for p,pairs in jobs:
    t=open(p,encoding='utf-8',newline='').read()
    for a,b in pairs:
        n=t.count(a)
        if n!=1: raise SystemExit(f'{p}：要换的地方有 {n} 处：{a}')
        t=t.replace(a,b)
    open(p,'w',encoding='utf-8',newline='').write(t); print(f'改了 {len(pairs)} 处',p)
P

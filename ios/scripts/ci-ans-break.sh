#!/usr/bin/env bash
# 对照用。ui：开话筒、正在连接时离开、恢复购买认人、回来再取一次、账户几样一起问、清半截录音，六处修正拿掉；别的：核心包里「是不是同一次登录」那八处核对拿掉。改的只是测试机上的这一份。每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - "${1:-core}" <<'P'
import sys
if sys.argv[1]=='ui': jobs=[
 ('App/FaceToFaceSession.swift',[('if AudioSessionSetup.isMicrophoneAllowed {','if AudioSessionSetup.isMicrophoneAllowed, stopped {')]),
 ('App/TranslationController.swift',[('guard phase == .connecting, !connectsOnReturn else { return }','guard phase == .connecting, connectsOnReturn else { return }')]),
 ('App/Subscriptions/SubscriptionStore.swift',[('return person == now\n','return person == now || !now.isEmpty\n'),
  ('signedTransactions: Array(signed.prefix(20)), for: asker.person)','signedTransactions: Array(signed.prefix(20)))'),
  ('        busy = false\n        userID = nil\n','        userID = nil\n')]),
 ('App/Account/RetriesWhenBack.swift',[('guard isMissing else { return }','guard isMissing, scenePhase == .background else { return }')]),
 ('App/Account/AccountCenterModel.swift',[('        async let plan: Void = refreshPlan(api)\n        _ = await (who, plan)\n','        await who\n        await refreshPlan(api)\n')]),
 ('App/Audio/AudioRecorder.swift',[('where url.lastPathComponent.hasSuffix(Self.half) {','where url.lastPathComponent.hasSuffix("none" + Self.half) {')])]
else: jobs=[('Packages/LiveTransCore/Sources/LiveTransCore/CloudAPI.swift',[
 ('guard started == signIns else {','guard started >= 0 else {'),
 ('guard started == signIns || isSamePerson else {','guard started >= 0 || isSamePerson else {'),
 ('if signIn != nil, started != signIns {','if signIn != nil, started < 0 {'),
 ('owner.lowercased() != user { return nil }','owner.isEmpty, user.isEmpty { return nil }'),
 ('user != owner.lowercased() { return nil }','owner.isEmpty, user.isEmpty { return nil }'),
 ('person != user { throw','person.isEmpty, user.isEmpty { throw'),
]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/AccountAPI.swift',[('guard asked == signIns || isSamePerson else {','guard asked >= 0 || isSamePerson else {'),('guard asked == signIns else {','guard asked >= 0 else {')])]
for p,pairs in jobs:
    t=open(p,encoding='utf-8',newline='').read()
    for a,b in pairs:
        n=t.count(a)
        if n!=1: raise SystemExit(f'{p}：要换的地方有 {n} 处：{a}')
        t=t.replace(a,b)
    open(p,'w',encoding='utf-8',newline='').write(t); print(f'改了 {len(pairs)} 处',p)
P

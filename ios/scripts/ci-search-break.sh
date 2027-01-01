#!/usr/bin/env bash
# 对照用。ui：用量几页跟到新的今天（三处）、没翻成的提示再记着，四处修正拿掉，没搜完就先说没有找到；别的：「是不是同一次登录」八处核对、换时区还是同一天、搜索不切开词和数字、后台搜索的六处规矩拿掉。改的只是测试机上的这一份。每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - "${1:-core}" <<'P'
import sys
if sys.argv[1]=='ui': jobs=[
 ('App/Account/UsageStatsPage.swift',[('.onReceive(PhoneZone.changes) { _ in _ = store.renewIfOutdated() }','.onReceive(PhoneZone.changes) { _ in }')]),
 ('App/Account/AccountCenterView.swift',[('.onReceive(PhoneZone.changes) { _ in model.dayChanged() }','.onReceive(PhoneZone.changes) { _ in }')]),
 ('App/Account/UsageLangDetailPage.swift',[('{ old, _ in stay(from: old) }','{ _, _ in }')]),
 ('App/TranslationController.swift',[('missedError = missedError ?? shown.message','missedError = nil')]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/HistorySearch.swift',[('return .start(job)','shown = HistoryFindings(query: query, ids: [], hits: [:]); return .start(job)')])]
else: jobs=[('Packages/LiveTransCore/Sources/LiveTransCore/CloudAPI.swift',[
 ('guard started == signIns else {','guard started >= 0 else {'),
 ('guard started == signIns || isSamePerson else {','guard started >= 0 || isSamePerson else {'),
 ('if signIn != nil, started != signIns {','if signIn != nil, started < 0 {'),
 ('owner.lowercased() != user { return nil }','owner.isEmpty, user.isEmpty { return nil }'),
 ('user != owner.lowercased() { return nil }','owner.isEmpty, user.isEmpty { return nil }'),
 ('person != user { throw','person.isEmpty, user.isEmpty { throw'),
]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/AccountAPI.swift',[('guard asked == signIns || isSamePerson else {','guard asked >= 0 || isSamePerson else {'),('guard asked == signIns else {','guard asked >= 0 else {')]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/SameDay.swift',[('return startOfDay(for: here.date(from: noon) ?? date)','return startOfDay(for: here.date(from: noon) == nil ? date : date)')]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/HistoryLibrary.swift',[('if isDigit(previous), isDigit(first) {','if used < 0, isDigit(previous), isDigit(first) {'),
  ('} else if isSpaced(previous), isSpaced(first), let','} else if previous.isCased, first.isCased, let')]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/HistorySearch.swift',[('return .start(job)','shown = HistoryFindings(query: query, ids: [], hits: [:]); return .start(job)'),
  ('guard running == job else { return nil }','guard job.number > 0 else { return nil }'),
  ('if let running, running.query == query { return .keep }','if let running, running.query.isEmpty { return .keep }'),
  ('rows.filter { found.contains($0.id) }','rows.filter { found.contains($0.id) || !found.isEmpty }'),
  ('if isStopped() { return nil }','if isStopped(), ids.count > rows.count { return nil }'),
  ('if !SearchText.contains(row.title, needle) {','if !row.id.isEmpty {')])]
for p,pairs in jobs:
    t=open(p,encoding='utf-8',newline='').read()
    for a,b in pairs:
        n=t.count(a)
        if n!=1: raise SystemExit(f'{p}：要换的地方有 {n} 处：{a}')
        t=t.replace(a,b)
    open(p,'w',encoding='utf-8',newline='').write(t); print(f'改了 {len(pairs)} 处',p)
P

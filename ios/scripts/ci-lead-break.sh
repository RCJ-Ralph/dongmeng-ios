#!/usr/bin/env bash
# 对照用：核心包里第六批、第八批、翻译卡左滑、搜索结果截短的规矩一次全改坏。改的只是测试机上的这一份。每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - <<'P'
K='Packages/LiveTransCore/Sources/LiveTransCore/BusyWait.swift'
jobs=[('Packages/LiveTransCore/Sources/LiveTransCore/CloudAPI.swift',[
 ('guard started == signIns else {','guard started >= 0 else {'),
 ('guard started == signIns || isSamePerson else {','guard started >= 0 || isSamePerson else {'),
 ('if signIn != nil, started != signIns {','if signIn != nil, started < 0 {'),
 ('owner.lowercased() != user { return nil }','owner.isEmpty, user.isEmpty { return nil }'),
 ('user != owner.lowercased() { return nil }','owner.isEmpty, user.isEmpty { return nil }'),
 ('person != user { throw','person.isEmpty, user.isEmpty { throw'),
]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/AccountAPI.swift',[('guard asked == signIns || isSamePerson else {','guard asked >= 0 || isSamePerson else {'),('guard asked == signIns else {','guard asked >= 0 else {')]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/SameDay.swift',[('return startOfDay(for: here.date(from: noon) ?? date)','return startOfDay(for: here.date(from: noon) == nil ? date : date)')]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/HistoryLibrary.swift',[('if isInsideNumber(before, at: start) {','if used < 0, isInsideNumber(before, at: start) {'),
  ('} else if isSpaced(before[before.index(before: start)]), isSpaced(before[start]) {','} else if before[before.index(before: start)].isCased, before[start].isCased {'),
  ('start = space ?? mark ?? start','start = space ?? start')]),
 ('Packages/LiveTransCore/Sources/LiveTransCore/HistorySearch.swift',[('return .start(job)','shown = HistoryFindings(query: query, ids: [], hits: [:]); return .start(job)'),
  ('guard running == job else { return nil }','guard job.number > 0 else { return nil }'),
  ('if let running, running.query == query { return .keep }','if let running, running.query.isEmpty { return .keep }'),
  ('rows.filter { found.contains($0.id) }','rows.filter { found.contains($0.id) || !found.isEmpty }'),
  ('if isStopped() { return nil }','if isStopped(), ids.count > rows.count { return nil }'),
  ('if !SearchText.contains(row.title, needle) {','if !row.id.isEmpty {')])]
jobs+=[(K,[
  ('limit: TimeInterval = 10','limit: TimeInterval = 20'),('gap: TimeInterval = 1\n','gap: TimeInterval = 4\n'),
  ('let start = since ?? now\n        since = start\n        return now <','let start = now\n        since = start\n        return now <'),
  ('if isRecording, isDue(at: now)','if isRecording, shortSince == nil, isDue(at: now)'),
  ('if cause != .lost { meetsService = true }','if cause != .lost { meetsService = false }')])]
jobs+=[('Packages/LiveTransCore/Sources/LiveTransCore/TouchGap.swift',[('static let rest: TimeInterval = 1\n','static let rest: TimeInterval = 1_000\n')])]
for p,pairs in jobs:
    t=open(p,encoding='utf-8',newline='').read()
    for a,b in pairs:
        n=t.count(a)
        if n!=1: raise SystemExit(f'{p}：要换的地方有 {n} 处：{a}')
        t=t.replace(a,b)
    open(p,'w',encoding='utf-8',newline='').write(t); print(f'改了 {len(pairs)} 处',p)
P

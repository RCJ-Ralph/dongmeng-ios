#!/usr/bin/env bash
# 对照用。core：接着试 10 秒的规矩改坏；ten：接着试 10 秒改回原来的样子；eight：等着删的那条只在「历史」那页挡、录着被删以后声音文件不改名，两处改回原来的样子。改的只是测试机上的这一份。每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - "${1:-eight}" <<'P'
import sys
K='Packages/LiveTransCore/Sources/LiveTransCore/BusyWait.swift'
if sys.argv[1]=='core': jobs=[(K,[
  ('limit: TimeInterval = 10','limit: TimeInterval = 20'),('gap: TimeInterval = 1\n','gap: TimeInterval = 4\n'),
  ('let start = since ?? now\n        since = start\n        return now <','let start = now\n        since = start\n        return now <'),
  ('if isRecording, isDue(at: now)','if isRecording, shortSince == nil, isDue(at: now)'),
  ('if cause != .lost { meetsService = true }','if cause != .lost { meetsService = false }')])]
elif sys.argv[1]=='ten': jobs=[(K,[
  ('return hasLinked ? lost : .unreachable','return .unreachable'),
  ('let lost = hasLinked && !isLinked ? Cause.lost : .dropped','let lost = hasLinked && !isLinked ? Cause.unreachable : .dropped'),
  ('offline.contains(code) { return .lost }','offline.contains(code) { return .unreachable }'),
  ('public var deadline: Date? { isLost && !meetsService','public var deadline: Date? { isLost && !meetsService && QuickRetry.limit < 0')]),
 ('App/FaceToFaceSession.swift',[('var isOffline: Bool { needsLink || (retry.isLost && !waitsForSpeech) }','var isOffline: Bool { needsLink }')]),
 ('App/TranslationController.swift',[('guard !isSetup, shortLinks.dropped(at: now) != nil else { return false }','guard !isSetup, shortLinks.dropped(at: now) == nil else { return false }')])]
else: jobs=[
 ('App/History/HistoryStore.swift',[('ArchiveIndex(hidden == nil ? entries : entries.filter { $0.id != hidden })','ArchiveIndex(hidden == nil ? entries : entries)'),
  ('if name != take, recordings?.rename(take, to: name) == true { liveTake = name }','if name != take, recordings == nil { liveTake = name }')]),
 ('App/History/HistoryView.swift',[('for entry in store.archive.entries {','for entry in store.archive.entries where entry.id != store.pendingDeletion?.id {')]),
 ('App/TranslationController.swift',[('RecordingName(sessionId: history?.library.current(archive.id) ?? archive.id, kind: kind','RecordingName(sessionId: archive.id, kind: kind')])]
for p,pairs in jobs:
    t=open(p,encoding='utf-8',newline='').read()
    for a,b in pairs:
        n=t.count(a)
        if n!=1: raise SystemExit(f'{p}：要换的地方有 {n} 处：{a}')
        t=t.replace(a,b)
    open(p,'w',encoding='utf-8',newline='').write(t); print(f'改了 {len(pairs)} 处',p)
P

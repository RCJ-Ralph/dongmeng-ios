#!/usr/bin/env bash
# 对照用：停下录音时在排队前就看会话归谁、同一条连点两下删除第二下当真删，两处改回原来的样子。改的只是测试机上的这一份。每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - <<'P'
jobs=[
 ('App/Audio/RecordingPlayback.swift',[('AudioSessionSetup.endPlayback()','if AVAudioSession.sharedInstance().category == .playback { AudioSessionSetup.deactivate() }')]),
 ('App/History/HistoryStore.swift',[('guard session.id != pendingDeletion?.id else { return }','guard !session.id.isEmpty else { return }')])]
for p,pairs in jobs:
    t=open(p,encoding='utf-8',newline='').read()
    for a,b in pairs:
        n=t.count(a)
        if n!=1: raise SystemExit(f'{p}：要换的地方有 {n} 处：{a}')
        t=t.replace(a,b)
    open(p,'w',encoding='utf-8',newline='').write(t); print(f'改了 {len(pairs)} 处',p)
P

#!/usr/bin/env bash
# 对照用。core 把占多少、收不收垃圾改坏，授权到几点直接用服务器的时间，底层断线错误不认，删了项目不告诉云端移出来，晚到的一句不找前面那句；ui 让录音不再占地方、更新整段后播放器不换新的、晚到的一句不补回屏幕，和原来一样。改的只是测试机上的这一份。
# 每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - "$1" <<'P'
import sys
C='Packages/LiveTransCore/Sources/LiveTransCore/RecordingRoom.swift'
core=[
 (C,'base + recorded / share','base + recorded / 64'),
 (C,'        defer { try? FileManager.default.removeItem(at: url) }\n',''),
 ('Packages/LiveTransCore/Sources/LiveTransCore/CloudAPI.swift','grant.expiresAt = grant.expiresAt.map(reply.onThisPhone)','grant.expiresAt = grant.expiresAt.map { $0 }'),
 ('Packages/LiveTransCore/Sources/LiveTransCore/LostLink.swift','error.domain == NSPOSIXErrorDomain','error.domain.isEmpty'),
 ('Packages/LiveTransCore/Sources/LiveTransCore/HistoryLibrary.swift','outbox[index] = .moveSession(id, to: nil)','_ = id; outbox.remove(at: index)'),
 ('Packages/LiveTransCore/Sources/LiveTransCore/SubtitleTranscript.swift','.last(where: shown.contains))','.last { _ in !shown.isEmpty })'),
]
ui=[('App/Audio/AudioRecorder.swift','guard let files, handle != nil, !failed, room.held == 0 else { return }','guard let files, files.folder.path.isEmpty else { return }'),
 ('App/History/RecordingTakes.swift','if joined != nil { deck.refresh(joinedName) }','if joined != nil, joinedName.isEmpty { deck.refresh(joinedName) }'),
 ('App/TranslationController.swift','soloWhole.id == whole.id || splitRecords.contains(whole.id) else','soloWhole == whole else'),
 ('App/TranslationController.swift','            session.onLate = { [weak self] in self?.addLate($0, from: $1) }\n','')]
for p,a,b in {'core':core,'ui':ui}[sys.argv[1]]:
    t=open(p,encoding='utf-8',newline='').read(); n=t.count(a)
    if n!=1: raise SystemExit(f'{p}：要换的地方有 {n} 处')
    open(p,'w',encoding='utf-8',newline='').write(t.replace(a,b)); print('改了',p)
P

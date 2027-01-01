#!/usr/bin/env bash
# 对照用：把五处修正拿掉。core 拿掉核心包里的规则；ui 只拿掉 App 里用到规则的那五行，核心包不动。改的只是测试机上的这一份。
# 每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - "$1" <<'P'
import sys
C='Packages/LiveTransCore/Sources/LiveTransCore/'
core=[
 # 又甩了一下还照原来的对准
 (C+'GlideFinish.swift','        return touched && (moving || !isThere) ? .reread : .align\n','        return .align\n'),
 # 说太频繁就是太频繁
 (C+'EmailSignUp.swift','        sent(to: address, resendAfter: seconds, at: now)\n        return true\n','        return false\n'),
 # 服务器说的还要等几秒不读
 (C+'CloudAPI.swift','retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) })','retryAfter: nil)'),
 # 不记得连上过
 (C+'BusyWait.swift','        hasLinked = true\n        isLinked = true\n','        isLinked = true\n'),
 # 拔了耳机也不算断
 (C+'EchoCancelling.swift','        isSolo && headphonesBefore && !headphonesNow\n','        false\n'),
 # 退出时没有要交出去的
 (C+'HistoryLibrary.swift','        return outbox.filter { $0.kind == .sessionDelete } + kept\n','        return Array(kept.prefix(0))\n'),
 # 交给它也不送
 (C+'CloudAPI.swift','        await hand(history, as: &current)\n',''),
]
ui=[
 ('App/Views/FaceToFace/SplitRoll.swift','        roll?.finish.touch()\n',''),
 ('App/Views/Launch/EmailSignUpStage.swift','            if flow.cameAnyway(to: address, error, at: Date()) { return moved(from: was.step == .email ? .email : flow.step) }\n',''),
 ('App/FaceToFaceSession.swift','            turn.retry.linked()\n','            break\n'),
 ('App/Audio/AudioIO.swift','        if SpeechResume.isCut(isSolo: isSounding, headphonesBefore: before, headphonesNow: headphones) { cut() }\n','        _ = before\n'),
 ('App/AppModel.swift','        let waiting = history.farewell()\n','        let waiting: [HistoryOperation] = []\n'),
]
for path,old,new in {'core':core,'ui':ui}[sys.argv[1]]:
    b=open(path,'rb').read(); crlf=b'\r\n' in b; t=b.decode('utf-8').replace('\r\n','\n')
    if t.count(old)!=1: sys.exit('没换上：%s，找到 %d 处'%(path,t.count(old)))
    t=t.replace(old,new); open(path,'wb').write((t.replace('\n','\r\n') if crlf else t).encode('utf-8'))
    print('拿掉了',path)
P

#!/usr/bin/env bash
# 对照用：断着时接着说、断着时来电话，两处修正改回原来的样子。改的只是测试机上的这一份。每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - <<'P'
jobs=[
 ('App/FaceToFaceSession.swift',[('?? .distantPast) }) else { return }\n        turn.retry = lost.retry.carriedOn()','?? .distantPast) }), QuickRetry.limit < 0 else { return }\n        turn.retry = lost.retry.carriedOn()')]),
 ('App/TranslationController.swift',[('挂断以后再接，都重新算。\n        shortLinks.reset()\n','挂断以后再接，都重新算。\n'),
  ('现在重新接。\n        shortLinks.reset()\n','现在重新接。\n')])]
for p,pairs in jobs:
    t=open(p,encoding='utf-8',newline='').read()
    for a,b in pairs:
        n=t.count(a)
        if n!=1: raise SystemExit(f'{p}：要换的地方有 {n} 处：{a}')
        t=t.replace(a,b)
    open(p,'w',encoding='utf-8',newline='').write(t); print(f'改了 {len(pairs)} 处',p)
P

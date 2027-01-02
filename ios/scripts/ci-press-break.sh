#!/usr/bin/env bash
# 对照用：把「登录」键改回去，碰到那一处又拿「现在」当新的一次触摸。改的只是测试机上的这一份，要正好换上两处，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - <<'P'
for p in ['App/Views/EmailSignUpView.swift','App/Views/EmailLoginView.swift']:
    s=open(p,encoding='utf8',newline='').read(); a='PressOrder.down { Hand.press() }'
    assert s.count(a)==1,(p,s.count(a))
    open(p,'w',encoding='utf8',newline='').write(s.replace(a,'PressOrder.down { Hand.touched(at: ProcessInfo.processInfo.systemUptime); Hand.press() }'))
print('换上了 2 处')
P

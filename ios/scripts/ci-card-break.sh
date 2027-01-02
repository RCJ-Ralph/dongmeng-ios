#!/usr/bin/env bash
# 对照用。core：停多久都不算接错；card：卡叠不看这一条。改的只是测试机上的这一份。每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - "$1" <<'P'
import sys
if sys.argv[1]=='core': p,a,b='Packages/LiveTransCore/Sources/LiveTransCore/TouchGap.swift','static let rest: TimeInterval = 1\n','static let rest: TimeInterval = 1_000\n'
else: p,a,b='App/Views/Custom/CardDeck.swift','pan.dropsStrays = true\n','pan.dropsStrays = false\n'
t=open(p,encoding='utf-8',newline='').read(); n=t.count(a)
if n!=1: raise SystemExit(f'{p}：要换的地方有 {n} 处：{a}')
open(p,'w',encoding='utf-8',newline='').write(t.replace(a,b)); print('改了 1 处',p)
P

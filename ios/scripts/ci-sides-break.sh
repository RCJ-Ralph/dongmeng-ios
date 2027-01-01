#!/usr/bin/env bash
# 对照用：没翻成的提示不再记着，改回原来的样子。改的只是测试机上的这一份。要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - <<'P'
p='App/TranslationController.swift'; a='missedError = missedError ?? shown.message'
t=open(p,encoding='utf-8',newline='').read(); n=t.count(a)
if n!=1: raise SystemExit(f'{p}：要换的地方有 {n} 处：{a}')
open(p,'w',encoding='utf-8',newline='').write(t.replace(a,'missedError = nil')); print('改了 1 处',p)
P

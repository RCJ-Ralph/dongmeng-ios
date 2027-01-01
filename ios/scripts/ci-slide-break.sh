#!/usr/bin/env bash
# 对照用：字由 App 带着走时，照样答某一句的开头。改的只是测试机上的这一份。要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - <<'P'
import sys
path='App/Views/FaceToFace/SplitRoll.swift'; old='        if let y = roll.carriedTo {\n'; new='        if false, let y = roll.carriedTo {\n'
b=open(path,'rb').read(); crlf=b'\r\n' in b; t=b.decode('utf-8').replace('\r\n','\n')
if t.count(old)!=1: sys.exit('没换上：找到 %d 处'%t.count(old))
t=t.replace(old,new); open(path,'wb').write((t.replace('\n','\r\n') if crlf else t).encode('utf-8'))
print('改了',path)
P

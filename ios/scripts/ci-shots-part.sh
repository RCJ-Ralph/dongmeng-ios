#!/usr/bin/env bash
# 逐屏截图分成两份各自拍（PART=screens-1 / screens-2）。两份都从 ci-screenshots.sh 原样切出来，
# 不另写一份清单；切完再拼回去必须和原文件一字不差，拼不回去就直接算没过。
# 多做的只有一件：每一屏打开用了几秒、拍完用了几秒，都记下来，最后列出最慢的 15 屏。
set -euo pipefail
python3 - "$PART" <<'P'
import sys
part = sys.argv[1]
src = open("scripts/ci-screenshots.sh", encoding="utf-8").read()
def at(mark):
    assert src.count(mark) == 1, (src.count(mark), mark)
    return src.index(mark)
first = at("\nfor screen in welcome ") + 1
rest = src.index("\ndone\n", first) + len("\ndone\n")
copies = at("\ncp screenshots/main.png ") + 1
head, one, two, tail = src[:first], src[first:rest], src[rest:copies], src[copies:]
assert head + one + two + tail == src
body = {"screens-1": head + one + tail, "screens-2": head + two}[part]
def swap(a, b):
    global body
    assert body.count(a) == 1, (body.count(a), a)
    body = body.replace(a, b)
swap("\nset -euo pipefail\n", "\nset -euo pipefail\n. scripts/ci-shot.sh\n. scripts/ci-shot-times.sh\n")
slow = '  if [ $((SECONDS - start)) -gt 4 ]; then echo "打开得慢：$((SECONDS - start)) 秒"; fi\n'
swap(slow, slow + '  LT_OPENED=$((SECONDS - start))\n')
open("scripts/ci-screenshots-part.sh", "w", encoding="utf-8", newline="\n").write(body)
P
bash scripts/ci-screenshots-part.sh

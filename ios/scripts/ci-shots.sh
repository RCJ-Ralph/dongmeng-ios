#!/usr/bin/env bash
# 逐屏截图分份并行：PART=s1..s3 各拍两张长单子的三分之一，第 3 份再拍单子以外的；narrow 只拍小屏。和 ci-screenshots.sh 拍的一张不少。
set -euo pipefail
if [ "$PART" = narrow ]; then exec scripts/ci-narrow.sh; fi
python3 - "${PART#s}" > "$RUNNER_TEMP/shots.sh" <<'PY'
import re, sys
part = int(sys.argv[1]) - 1
text = open('scripts/ci-screenshots.sh', encoding='utf-8').read()
head, tail = text.split('# 录一段弹出设置的视频', 1)
rest = '# 录一段弹出设置的视频' + tail.split('# 375 宽的窄屏', 1)[0]
lists = re.findall(r'^for screen in (.+); do$', head, re.M)
assert len(lists) == 2, len(lists)
for names in lists:
    names_ = names.split()
    head = head.replace('for screen in ' + names + '; do', 'for screen in ' + ' '.join(names_[part::3]) + '; do')
rest = '\n'.join(l + ' 2>/dev/null || true' if l.startswith('cp ') else l for l in rest.split('\n'))
print(head + (rest if part == 2 else ''))
PY
grep -E "^for screen" "$RUNNER_TEMP/shots.sh" | awk '{print NF-4 " 屏"}'
bash "$RUNNER_TEMP/shots.sh"

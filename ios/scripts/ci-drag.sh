#!/usr/bin/env bash
# 跑 ci-custom.sh，App 和测试都不改，只在旁边记：
# 1. 系统触摸日志（手指按下、松开 App 收没收到）；2. 测试 25 秒没动静时，App、桌面、画面服务各在等什么，机器忙不忙。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results/stuck
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b > /dev/null
xcrun simctl spawn "$U" log stream --level debug --style compact --predicate '(process == "LiveTrans" AND subsystem == "com.apple.UIKit" AND (category == "EventDispatch" OR category CONTAINS "Touch" OR category CONTAINS "Gesture")) OR (process == "backboardd" AND category CONTAINS "Touch")' > results/touch.txt 2>&1 & T=$!
( while [ ! -f results/stop-watch ]; do sleep 5
  echo "$(date -u +%T) $(uptime | sed 's/.*load averages*: //')" >> results/stuck/load.txt
  [ -f results/test.log ] || continue
  age=$(( $(date +%s) - $(stat -f %m results/test.log) )); [ $age -ge 25 ] && [ $age -lt 200 ] || continue
  p=$(pgrep -f "LiveTrans.app/LiveTrans" | head -1); n=$(date -u +%H%M%S); f=results/stuck/$n
  { echo "$(date -u +%T) 停了 $age 秒；最后一行：$(tail -1 results/test.log)"; uptime; ps -Ao pid,pcpu,state,etime,time,comm -r | head -16; vm_stat | head -8; sysctl vm.swapusage; } > $f.txt 2>&1
  [ -n "$p" ] && { ps -o pid,pcpu,state,etime,time,command -p $p >> $f.txt; sample $p 1 -file $f-app.txt > /dev/null 2>&1; }
  for q in SpringBoard backboardd; do x=$(pgrep -x $q | head -1); [ -n "$x" ] && sample $x 1 -file $f-$q.txt > /dev/null 2>&1; done
  sleep 15; done ) & W=$!
xcrun simctl spawn "$U" log stream --level debug --style compact --predicate 'eventMessage CONTAINS "DRAGLOG"' > results/drag.txt 2>&1 & D=$!
sed -i '' 's/^more) .*/more) T=(DragProbeTests);;/' scripts/ci-custom.sh; grep -q "T=(DragProbeTests)" scripts/ci-custom.sh || exit 1
PART=more scripts/ci-custom.sh; s=$?; kill $D 2>/dev/null
grep -h "^DRAG" results/test.log; grep -c DRAGLOG results/drag.txt; grep "系统认出 1\|抬手" results/drag.txt | cut -c1-200 | head -150
touch results/stop-watch; wait $W; kill $T 2>/dev/null
echo "没动静的次数：$(ls results/stuck/*[0-9].txt 2>/dev/null | wc -l)"; for f in results/stuck/*[0-9].txt; do [ -f "$f" ] && head -2 "$f" | cut -c1-240; done
exit $s

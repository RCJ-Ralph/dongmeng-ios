#!/usr/bin/env bash
# testRecordingTimeMovesIntoKeys 在第 4 组里过了所有检查，关 App 时 62 秒没关掉。
# 反复跑这一条；关了 4 秒还没关掉就当场抓：进程还在不在、什么状态、每个线程停在哪、系统日志怎么说。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
mkdir -p screenshots/.requests-0
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & SHOTS=$!
# $1 日志 $2 名字
catch() {
  local seen=0 since=0 last="" l pid
  while [ ! -f results/$2.over ]; do
    l=$(grep -E "^ +t = " "$1" 2>/dev/null | tail -1)
    if [ "$l" != "$last" ]; then last=$l; since=$SECONDS; seen=0; fi
    case "$l" in *"Terminate com.livetrans.ios:"*)
      pid=${l##*:}
      if [ $seen -lt 3 ] && [ $((SECONDS - since)) -ge $((4 + seen * 12)) ]; then
        seen=$((seen + 1))
        { echo "#### $2 第 $seen 次抓，关了 $((SECONDS - since)) 秒，$(date -u +%T)，$(uptime | sed 's/.*load/load/')"; echo "$l"
          ps -o pid,ppid,state,%cpu,etime,command -p "$pid" | cut -c1-160 || echo "进程已经不在"
          ps -axo %cpu,state,comm -r | head -8 | cut -c1-120; } >> results/$2-term.txt 2>&1
        ( sample "$pid" 2 -file results/$2-sample-$seen.txt >/dev/null 2>&1 & s=$!; ( sleep 25; kill -9 $s 2>/dev/null ) & wait $s 2>/dev/null )
      fi;; esac
    sleep 1
  done
}
for k in 1 2 3 4 5 6 7 8; do
  n=run-$k
  xcrun simctl spawn "$U" log stream --style compact --predicate '(process IN {"SpringBoard","runningboardd","launchd_sim","testmanagerd","ReportCrash"} AND eventMessage CONTAINS[c] "com.livetrans.ios" AND (eventMessage CONTAINS[c] "terminat" OR eventMessage CONTAINS[c] "exit" OR eventMessage CONTAINS[c] "kill" OR eventMessage CONTAINS[c] "watchdog"))' > results/$n-sys.log 2>&1 & L=$!
  : > results/$n.log; catch results/$n.log $n & C=$!
  for i in 1 2 3; do
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/testRecordingTimeMovesIntoKeys CODE_SIGNING_ALLOWED=NO > results/$n.log 2>&1
    grep -q "^Test Case.*started" results/$n.log && break; echo "$n 第 $i 次没能开始"; done
  touch results/$n.over; wait $C; kill $L 2>/dev/null
  echo "== $n $(date -u +%T) $(uptime | sed 's/.*load/load/')"
  grep -E "Test Case.*(passed|failed)|error: -" results/$n.log | cut -c1-260
  awk '/^ +t = /{v=$3+0; if(p) printf "   关 App 用了 %.1f 秒\n", v-q; p=($0 ~ /Terminate com/); q=v}' results/$n.log
  if [ -f results/$n-term.txt ]; then cat results/$n-term.txt; for s in results/$n-sample-*.txt; do [ -f "$s" ] && { echo "-- $s"; sed -n '/Call graph/,/Total number/p' "$s" | cut -c1-170 | head -60; }; done; tail -25 results/$n-sys.log | cut -c1-240; fi
done
touch results/stop; wait $SHOTS
exit 0

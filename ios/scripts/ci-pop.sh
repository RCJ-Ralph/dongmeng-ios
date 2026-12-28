#!/usr/bin/env bash
# 卡住时抓 App 主线程。每次采样都限时，绝不让采样自己卡住。
set -uo pipefail
sed -i '' 's/if linesMode == mode, !linesAreClosed, translator.hasUnsaved || translator.hasPending {/if linesMode == mode, !linesAreClosed {/' App/Views/MainView.swift; grep -c 'linesAreClosed {' App/Views/MainView.swift
U=$(cat .sim-udid); mkdir -p screenshots results; touch .t0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
echo "编译好 $SECONDS"; xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; xcrun simctl ui "$U" appearance dark; xcrun simctl status_bar "$U" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req); t=$SECONDS
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; echo "$(date +%T) 截图 $n $((SECONDS - t)) 秒" >> results/shots.log; done; sleep 0.2; done ) & W=$!
# 每 5 秒：App 累计用了多少处理器时间、整台机器多忙。
( while [ ! -f results/stop ]; do { date +%T; uptime | sed 's/.*load/load/'; ps -Ao pid,pcpu,time,state,comm | grep "LiveTrans.app/LiveTrans$" | cut -c1-40; ps -Ao pcpu,comm -r | sed -n 2,5p | sed 's#/.*/##'; } >> results/ps.log 2>/dev/null; sleep 5; done ) & P=$!
# 测试日志 12 秒没动静：采 App 一次，最多等 25 秒就放弃。最多 25 次。
( n=0; last=x; quiet=$SECONDS; while [ ! -f results/stop ]; do sleep 3
    [ -f results/ui.log ] || continue; size=$(stat -f %z results/ui.log); [ "$size" != "$last" ] && { last=$size; quiet=$SECONDS; continue; }
    [ $((SECONDS - quiet)) -ge 12 ] && [ $n -lt 25 ] || continue
    A=$(ps -Ao pid,comm | grep "LiveTrans.app/LiveTrans$" | awk '{print $1}' | tail -1); [ -n "$A" ] || { quiet=$SECONDS; continue; }
    n=$((n + 1)); f=results/hang-$n; { date +%T; tail -2 results/ui.log; } > $f.txt
    # 隔 5 秒取两次主线程在做什么，前后各记一次累计处理器时间和状态：时间在涨是「忙」，不涨是「等」。
    for k in a b; do { echo "$k $(date +%T) $(ps -o pcpu=,time=,state= -p "$A")"; } >> $f.txt
      sample "$A" 1 10 -mayDie -file "$f$k.sample" >/dev/null 2>&1 & s=$!; for _ in $(seq 1 25); do kill -0 $s 2>/dev/null || break; sleep 1; done; kill -9 $s 2>/dev/null
      echo "$k 完 $(date +%T) $(ps -o pcpu=,time=,state= -p "$A")" >> $f.txt; sleep 5; done
    # 对照：同一刻模拟器自己答不答话。
    c=$SECONDS; xcrun simctl spawn "$U" launchctl version >/dev/null 2>&1 & s=$!; for _ in $(seq 1 25); do kill -0 $s 2>/dev/null || break; sleep 1; done; kill -9 $s 2>/dev/null
    echo "模拟器答话用了 $((SECONDS - c)) 秒" >> $f.txt; quiet=$SECONDS
  done ) & V=$!
T=-only-testing:LiveTransUITests/InteractionTests
ONLY="$T/testAskSwitch -retry-tests-on-failure -test-iterations 2"
for i in 1 2 3; do
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build $ONLY CODE_SIGNING_ALLOWED=NO >> results/ui.log 2>&1
  grep -q "^Test Case.*started" results/ui.log && break; echo "第 $i 次没能开始" ; done
touch results/stop; wait $W $P; kill $V 2>/dev/null; sleep 3
find ~/Library/Logs/DiagnosticReports "$HOME/Library/Developer/CoreSimulator/Devices/$U/data/Library/Logs" -type f -name 'LiveTrans*' -newer .t0 2>/dev/null | head -8 | while read -r f; do cp "$f" results/; echo "记录 $(basename "$f")"; done
xcrun simctl spawn "$U" log show --last 45m --style compact --predicate 'process == "LiveTrans" AND (messageType == error OR messageType == fault) AND NOT eventMessage CONTAINS "kAXErrorInvalidUIElement"' 2>/dev/null | cut -c1-500 | tail -600 > results/app.log
grep -E "^ASK|Test Case.*(passed|failed)|error:" results/ui.log | cut -c1-200; ls screenshots | wc -l; exit 0

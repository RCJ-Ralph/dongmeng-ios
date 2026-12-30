#!/usr/bin/env bash
# 卡住时抓现场：App、画面服务、桌面各在做什么，机器忙不忙。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; touch .t0
xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1 || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
echo "编译好 $SECONDS"; xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; xcrun simctl ui "$U" appearance dark; xcrun simctl status_bar "$U" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req); t=$SECONDS
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; echo "$(date +%T) 截图 $n $((SECONDS - t)) 秒" >> results/shots.log; done; sleep 0.2; done ) & W=$!
# 日志 30 秒没动静就是卡住了：不管忙不忙，都把 App、画面服务、桌面在做什么抓下来（最多 6 次）。
( n=0; last=x; quiet=$(date +%s); while [ ! -f results/stop ]; do sleep 5
    { date +%T; ps -Ao pid,pcpu,rss,etime,comm -r | head -7; } >> results/ps.log
    [ -f results/ui.log ] || continue; size=$(stat -f %z results/ui.log); [ "$size" != "$last" ] && { last=$size; quiet=$(date +%s); continue; }
    if [ $(( $(date +%s) - quiet )) -ge 30 ] && [ $n -lt 6 ]; then n=$((n + 1)); quiet=$(date +%s); A=$(pgrep -f "LiveTrans.app/LiveTrans( |$)" | head -1)
      { date +%T; tail -3 results/ui.log; echo "App=$A"; ps -o pid,pcpu,rss,etime -p "${A:-1}"; sysctl vm.swapusage; vm_stat | head -6; } > "results/hang-$n.txt"
      for p in $A $(pgrep -f "CoreSimulator.*backboardd" | head -1) $(pgrep -f "SpringBoard.app/SpringBoard" | head -1); do sample "$p" 3 -mayDie -file "results/hang-$n-$p.sample" >/dev/null 2>&1; done; fi
  done ) & V=$!
T=-only-testing:LiveTransUITests/InteractionTests
case "$PART" in q) ONLY="$T/testNoticeCapsule $T/testSwitchingWithKeysOpen $T/testMenuKeyTakesTapsJustOutside $T/testCapsulesSurviveRapidChanges $T/testFaceToFacePanelExpandsAndCollapses";; *) ONLY="$T/testAsk";; esac
TEST_RUNNER_LT_ASK=$PART xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build $ONLY CODE_SIGNING_ALLOWED=NO > results/ui.log 2>&1
touch results/stop; wait $W; kill $V 2>/dev/null
sleep 5; find ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports "$HOME/Library/Developer/CoreSimulator/Devices/$U/data/Library/Logs" -type f \( -name '*.ips' -o -name '*.crash' -o -name '*.spin' -o -name '*.hang' \) -newer .t0 2>/dev/null | head -12 | while read -r f; do cp "$f" results/; echo "记录 $(basename "$f")"; done
xcrun simctl spawn "$U" log show --last 25m --style compact --predicate '(process == "SpringBoard" OR process == "runningboardd") AND eventMessage CONTAINS "livetrans" AND (eventMessage CONTAINS[c] "terminat" OR eventMessage CONTAINS[c] "watchdog" OR eventMessage CONTAINS[c] "exited" OR eventMessage CONTAINS[c] "crash")' 2>/dev/null | tail -60 | cut -c1-500 > results/why.log
# App 自己退出时，把它最后说的话留下。
xcrun simctl spawn "$U" log show --last 40m --style compact --predicate 'process == "LiveTrans" AND (messageType == error OR messageType == fault)' 2>/dev/null | cut -c1-600 | tail -400 > results/app.log
grep -E "^ASK|Test Case.*(passed|failed)|error:" results/ui.log | cut -c1-200; ls screenshots | wc -l; exit 0

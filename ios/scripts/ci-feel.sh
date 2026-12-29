#!/usr/bin/env bash
# 对照：同样的点按，震动开着 / 关着，主线程停多久、停在哪；再直接量第一下震动。
set -uo pipefail
[ "$PART" = off ] && sed -i '' 's/noFeel = false/noFeel = true/' App/DiagWatch.swift; grep -n "noFeel = " App/DiagWatch.swift
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
echo "编译好 $SECONDS"; xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & W=$!
( while [ ! -f results/stop ]; do { date +%T; uptime | sed 's/.*load/load/'; ps -Ao pid,pcpu,time,state,comm | grep "LiveTrans.app/LiveTrans$" | cut -c1-40; } >> results/ps.log 2>/dev/null; sleep 5; done ) &
xcrun simctl spawn "$U" log stream --style compact --predicate 'subsystem == "lt.diag"' > results/diag.log 2>&1 & L=$!
T=-only-testing:LiveTransUITests/InteractionTests
for i in 1 2 3; do
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build $T/testCapsulesSurviveRapidChanges $T/testFaceToFacePanelExpandsAndCollapses -test-iterations 3 CODE_SIGNING_ALLOWED=NO >> results/ui.log 2>&1
  grep -q "^Test Case.*started" results/ui.log && break; echo "第 $i 次没能开始" ; done
grep -E "Test Case.*(passed|failed)|error:" results/ui.log | cut -c1-220
for i in 1 2; do for m in direct prepare audio; do
  xcrun simctl terminate "$U" com.livetrans.ios >/dev/null 2>&1; echo "== $m $i $(date +%T)" >> results/diag.log
  xcrun simctl launch "$U" com.livetrans.ios -LTScreen main -LTRaw $m >/dev/null 2>&1
  n=$(grep -c 量完 results/diag.log); for _ in $(seq 1 30); do sleep 3; [ "$(grep -c 量完 results/diag.log)" -gt "$n" ] && break; done; sleep 2
done; done
touch results/stop; kill $L 2>/dev/null; wait $W
sed 's/^[0-9-]* \([0-9:.]*\).*ASK/\1 ASK/' results/diag.log | grep -E "==|ASK" | grep -v " 栈 " | cut -c1-240 | tail -400
exit 0

#!/usr/bin/env bash
# 第 11 轮没过的两条各跑 5 遍，同时录系统日志：焦点是谁拿走的，键盘进程有没有退出。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl spawn "$U" log stream --style compact --predicate '(process == "LiveTrans" AND (eventMessage CONTAINS[c] "responder" OR eventMessage CONTAINS[c] "keyboard" OR category CONTAINS[c] "keyboard")) OR process == "ReportCrash" OR (process == "SpringBoard" AND eventMessage CONTAINS[c] "exited") OR (process == "launchd_sim" AND eventMessage CONTAINS[c] "exited")' > results/focus.log 2>&1 & l=$!
for t in testProjectEditorSwapsLanguagesAndFocusesName testLongSentenceRestsAtItsEnd; do
  for i in 1 2 3 4 5; do
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/$t CODE_SIGNING_ALLOWED=NO > results/$t-$i.log 2>&1
    echo "$(date -u +%T) $t $i $(grep -E "Test Case.*(passed|failed)|error: -" results/$t-$i.log | cut -c1-240 | tail -2 | tr '\n' ' ')"
  done
done
kill $l 2>/dev/null
grep -iE "crash|exited|resign|InputUI|kbd" results/focus.log | cut -c1-260 | tail -80
exit 0
